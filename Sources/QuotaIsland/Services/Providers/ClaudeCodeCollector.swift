import Foundation

/// Collecteur bonus pour Claude Code (`~/.claude/projects/**/*.jsonl`).
/// Déduplique les messages streamés sur `message.id` + `requestId`.
public struct ClaudeCodeCollector: ProviderCollector {
    public let provider: AIProviderID = .claudeCode

    public init() {}

    public func collect(configuration: ProviderConfiguration, now: Date) async -> CollectorResult {
        let baseDir: URL
        let custom = configuration.customDataPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty {
            baseDir = CollectorHelpers.expandPath(custom)
        } else {
            baseDir = CollectorHelpers.homeDirectory.appendingPathComponent(".claude/projects")
        }

        let oneYearAgo = now.addingTimeInterval(-366 * 86400)
        let files = CollectorHelpers.enumerateFiles(
            in: baseDir,
            extensions: ["jsonl"],
            modifiedAfter: oneYearAgo,
            maxFiles: 1_500
        )

        var eventsByKey: [String: TokenUsageEvent] = [:]

        for file in files {
            guard let content = try? String(contentsOf: file, encoding: .utf8) else { continue }
            let fileDate = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? now

            for (index, line) in content.split(separator: "\n", omittingEmptySubsequences: true).enumerated() {
                guard line.contains("input_tokens") || line.contains("output_tokens") else { continue }
                guard let data = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }

                let message = obj["message"] as? [String: Any]
                guard let usage = (message?["usage"] as? [String: Any]) ?? (obj["usage"] as? [String: Any]) else {
                    continue
                }

                let input = CollectorHelpers.intValue(usage["input_tokens"])
                let output = CollectorHelpers.intValue(usage["output_tokens"])
                let cacheRead = CollectorHelpers.intValue(usage["cache_read_input_tokens"])
                let cacheCreate = CollectorHelpers.intValue(usage["cache_creation_input_tokens"])
                let cached = cacheRead + cacheCreate
                guard (input + output + cached) > 0 else { continue }

                let timestamp = CollectorHelpers.parseDate(obj["timestamp"]) ?? fileDate
                guard timestamp >= oneYearAgo else { continue }

                let model = (message?["model"] as? String) ?? (obj["model"] as? String) ?? "claude-code"
                let msgID = (message?["id"] as? String) ?? "\(file.lastPathComponent)#\(index)"
                let reqID = (obj["requestId"] as? String) ?? ""
                let dedupeKey = "claude-\(msgID)-\(reqID)"

                let event = TokenUsageEvent(
                    id: dedupeKey,
                    provider: provider,
                    timestamp: timestamp,
                    model: model,
                    inputTokens: input,
                    outputTokens: output,
                    cachedTokens: cached
                )

                // Garde l'événement le plus complet en cas de chunks streamés
                if let existing = eventsByKey[dedupeKey] {
                    if event.totalTokens >= existing.totalTokens {
                        eventsByKey[dedupeKey] = event
                    }
                } else {
                    eventsByKey[dedupeKey] = event
                }
            }
        }

        let events = Array(eventsByKey.values)
        if !events.isEmpty {
            let est = CollectorHelpers.estimateRemainingFromBudget(
                events: events,
                configuration: configuration,
                now: now
            )
            let latestModel = events.max(by: { $0.timestamp < $1.timestamp })?.model
            let snapshot = CollectorHelpers.applyManualOverrideIfNeeded(
                snapshot: ProviderQuotaSnapshot(
                    provider: provider,
                    remainingFraction: est.remainingFraction,
                    primaryWindowLabel: est.windowLabel,
                    resetsAt: est.resetsAt,
                    source: .localLogs,
                    lastUpdated: now,
                    activeModel: latestModel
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
                statusMessage: "Logs ~/.claude/projects non détectés"
            ),
            configuration: configuration
        )
        return CollectorResult(snapshot: emptySnapshot, events: [])
    }
}
