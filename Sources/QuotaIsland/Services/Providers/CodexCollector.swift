import Foundation

/// Collecteur pour OpenAI Codex CLI (`~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`).
///
/// Gère fidèlement :
/// - Les deltas cumulatifs sur `total_token_usage` (évite le double-comptage des `token_count` répétés)
/// - Les snapshots `rate_limits` (`primary` 5h et `secondary` 7j / 10080 min) avec `used_percent` et `resets_at`.
public struct CodexCollector: ProviderCollector {
    public let provider: AIProviderID = .codex

    public init() {}

    public func collect(configuration: ProviderConfiguration, now: Date) async -> CollectorResult {
        let sessionsDir = resolveSessionsDirectory(customPath: configuration.customDataPath)
        let oneYearAgo = now.addingTimeInterval(-366 * 86400)
        let files = CollectorHelpers.enumerateFiles(
            in: sessionsDir,
            extensions: ["jsonl"],
            modifiedAfter: oneYearAgo,
            maxFiles: 1_500
        )

        var events: [TokenUsageEvent] = []
        var latestRateLimitTimestamp: Date = .distantPast
        var latestPrimaryWindow: QuotaWindow?
        var latestSecondaryWindow: QuotaWindow?
        var latestModel: String?

        for file in files {
            parseRolloutFile(
                file,
                since: oneYearAgo,
                into: &events,
                latestRateLimitTimestamp: &latestRateLimitTimestamp,
                latestPrimary: &latestPrimaryWindow,
                latestSecondary: &latestSecondaryWindow,
                latestModel: &latestModel
            )
        }

        // Si le serveur Codex a renvoyé un snapshot `rate_limits` encore actif
        if let primary = latestPrimaryWindow {
            let effectivePrimary: QuotaWindow
            if let resets = primary.resetsAt, resets <= now {
                effectivePrimary = QuotaWindow(label: primary.label, remainingFraction: 1.0, resetsAt: nil)
            } else {
                effectivePrimary = primary
            }

            var secondaries: [QuotaWindow] = []
            if let sec = latestSecondaryWindow {
                if let resets = sec.resetsAt, resets <= now {
                    secondaries.append(QuotaWindow(label: sec.label, remainingFraction: 1.0, resetsAt: nil))
                } else {
                    secondaries.append(sec)
                }
            }

            let snapshot = CollectorHelpers.applyManualOverrideIfNeeded(
                snapshot: ProviderQuotaSnapshot(
                    provider: provider,
                    remainingFraction: effectivePrimary.remainingFraction,
                    primaryWindowLabel: effectivePrimary.label,
                    resetsAt: effectivePrimary.resetsAt,
                    secondaryWindows: secondaries,
                    source: .localLogs,
                    lastUpdated: now,
                    activeModel: latestModel ?? "Codex"
                ),
                configuration: configuration
            )
            return CollectorResult(snapshot: snapshot, events: events)
        }

        // Fallback si rate_limits est null dans les fichiers rollout récents
        if !events.isEmpty {
            let est = CollectorHelpers.estimateRemainingFromBudget(
                events: events,
                configuration: configuration,
                now: now
            )
            let snapshot = CollectorHelpers.applyManualOverrideIfNeeded(
                snapshot: ProviderQuotaSnapshot(
                    provider: provider,
                    remainingFraction: est.remainingFraction,
                    primaryWindowLabel: est.windowLabel,
                    resetsAt: est.resetsAt,
                    source: .localLogs,
                    lastUpdated: now,
                    activeModel: latestModel ?? events.max(by: { $0.timestamp < $1.timestamp })?.model,
                    statusMessage: "Estimé via rollout Codex"
                ),
                configuration: configuration
            )
            return CollectorResult(snapshot: snapshot, events: events)
        }

        let emptySnapshot = CollectorHelpers.applyManualOverrideIfNeeded(
            snapshot: ProviderQuotaSnapshot(
                provider: provider,
                remainingFraction: 1.0,
                primaryWindowLabel: "5h",
                source: .unavailable,
                lastUpdated: now,
                statusMessage: "Aucune session ~/.codex/sessions"
            ),
            configuration: configuration
        )
        return CollectorResult(snapshot: emptySnapshot, events: [])
    }

    private func resolveSessionsDirectory(customPath: String) -> URL {
        let trimmed = customPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return CollectorHelpers.expandPath(trimmed)
        }
        if let codexHome = ProcessInfo.processInfo.environment["CODEX_HOME"], !codexHome.isEmpty {
            return CollectorHelpers.expandPath(codexHome).appendingPathComponent("sessions")
        }
        return CollectorHelpers.homeDirectory.appendingPathComponent(".codex/sessions")
    }

    private func parseRolloutFile(
        _ url: URL,
        since cutoff: Date,
        into events: inout [TokenUsageEvent],
        latestRateLimitTimestamp: inout Date,
        latestPrimary: inout QuotaWindow?,
        latestSecondary: inout QuotaWindow?,
        latestModel: inout String?
    ) {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return }
        let fallbackDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()

        var sessionModel = "codex"
        var prevInput = 0
        var prevOutput = 0
        var prevCached = 0
        var prevReasoning = 0

        for (lineIndex, rawLine) in content.split(separator: "\n", omittingEmptySubsequences: true).enumerated() {
            guard rawLine.contains("token_count") || rawLine.contains("rate_limits") || rawLine.contains("model") else {
                continue
            }
            guard let data = rawLine.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }

            let payload = (obj["payload"] as? [String: Any]) ?? obj
            if let model = (payload["model"] as? String) ?? ((payload["info"] as? [String: Any])?["model"] as? String) {
                sessionModel = model
                latestModel = model
            }

            let eventType = (payload["type"] as? String) ?? (obj["type"] as? String) ?? ""
            guard eventType == "token_count" || payload["rate_limits"] != nil || payload["info"] != nil else {
                continue
            }

            let timestamp = CollectorHelpers.parseDate(obj["timestamp"] ?? payload["timestamp"]) ?? fallbackDate

            // 1. Extraction des rate_limits (primary / secondary)
            if let rateLimits = payload["rate_limits"] as? [String: Any], timestamp >= latestRateLimitTimestamp {
                if let primaryDict = rateLimits["primary"] as? [String: Any],
                   let usedPct = CollectorHelpers.doubleValue(primaryDict["used_percent"]) {
                    let minutes = CollectorHelpers.intValue(primaryDict["window_minutes"])
                    let label = formatWindowMinutes(minutes, defaultLabel: "5h")
                    let resetsAt = CollectorHelpers.parseDate(primaryDict["resets_at"])
                    latestPrimary = QuotaWindow(
                        label: label,
                        remainingFraction: max(0.0, min(1.0, 1.0 - usedPct / 100.0)),
                        resetsAt: resetsAt
                    )
                    latestRateLimitTimestamp = timestamp
                }
                if let secDict = rateLimits["secondary"] as? [String: Any],
                   let usedPct = CollectorHelpers.doubleValue(secDict["used_percent"]) {
                    let minutes = CollectorHelpers.intValue(secDict["window_minutes"])
                    let label = formatWindowMinutes(minutes, defaultLabel: "7j")
                    let resetsAt = CollectorHelpers.parseDate(secDict["resets_at"])
                    latestSecondary = QuotaWindow(
                        label: label,
                        remainingFraction: max(0.0, min(1.0, 1.0 - usedPct / 100.0)),
                        resetsAt: resetsAt
                    )
                }
            }

            // 2. Calcul du delta incrémental à partir de `total_token_usage`
            let info = (payload["info"] as? [String: Any]) ?? payload
            if let totalUsage = info["total_token_usage"] as? [String: Any] {
                let totalInput = CollectorHelpers.intValue(totalUsage["input_tokens"])
                let totalOutput = CollectorHelpers.intValue(totalUsage["output_tokens"])
                let totalCached = CollectorHelpers.intValue(totalUsage["cached_input_tokens"])
                let totalReasoning = CollectorHelpers.intValue(totalUsage["reasoning_output_tokens"])

                let dInput = max(0, totalInput - prevInput)
                let dOutput = max(0, totalOutput - prevOutput)
                let dCached = max(0, totalCached - prevCached)
                let dReasoning = max(0, totalReasoning - prevReasoning)

                prevInput = max(prevInput, totalInput)
                prevOutput = max(prevOutput, totalOutput)
                prevCached = max(prevCached, totalCached)
                prevReasoning = max(prevReasoning, totalReasoning)

                if (dInput + dOutput + dCached + dReasoning) > 0 && timestamp >= cutoff {
                    events.append(TokenUsageEvent(
                        id: "codex-\(url.lastPathComponent)-\(lineIndex)",
                        provider: provider,
                        timestamp: timestamp,
                        model: sessionModel,
                        inputTokens: dInput,
                        outputTokens: dOutput,
                        cachedTokens: dCached,
                        reasoningTokens: dReasoning
                    ))
                }
            }
        }
    }

    private func formatWindowMinutes(_ minutes: Int, defaultLabel: String) -> String {
        guard minutes > 0 else { return defaultLabel }
        if minutes >= 10_080 {
            return "\(minutes / 1440)j"
        } else if minutes >= 1_440 {
            return "\(minutes / 1440)j"
        } else if minutes >= 60 {
            return "\(minutes / 60)h"
        }
        return "\(minutes)m"
    }
}
