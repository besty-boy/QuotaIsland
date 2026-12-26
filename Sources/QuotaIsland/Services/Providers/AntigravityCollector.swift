import Foundation

/// Collecteur pour Gemini via Google Antigravity (AGY).
///
/// 1. Interroge officiellement `agy usage --json` (si la CLI `agy` est installée) pour obtenir
///    le quota restant réel (fenêtres 5h & hebdomadaire par groupe de modèles).
/// 2. Scanne les historiques locaux sous `~/.gemini/antigravity-cli/`, `~/.gemini/tmp/` et `~/.antigravity/`
///    pour reconstruire l'historique des tokens sur 24h, 7j, 30j et 1 an.
public struct AntigravityCollector: ProviderCollector {
    public let provider: AIProviderID = .geminiAGY

    public init() {}

    public func collect(configuration: ProviderConfiguration, now: Date) async -> CollectorResult {
        let oneYearAgo = now.addingTimeInterval(-366 * 86400)
        let events = scanLocalSessionLogs(customPath: configuration.customDataPath, since: oneYearAgo)

        // 1. Tentative de lecture directe via `agy usage --json`
        if let cliQuota = fetchQuotaFromAGYCLI(now: now) {
            let snapshot = CollectorHelpers.applyManualOverrideIfNeeded(
                snapshot: cliQuota,
                configuration: configuration
            )
            return CollectorResult(snapshot: snapshot, events: events)
        }

        // 2. Fallback sur le calcul de budget glissant à partir des logs locaux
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
                    activeModel: events.max(by: { $0.timestamp < $1.timestamp })?.model,
                    statusMessage: "Estimé depuis les logs locaux AGY"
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
                statusMessage: "CLI `agy` ou logs locaux non détectés"
            ),
            configuration: configuration
        )
        return CollectorResult(snapshot: emptySnapshot, events: [])
    }

    // MARK: - `agy usage --json`

    private func fetchQuotaFromAGYCLI(now: Date) -> ProviderQuotaSnapshot? {
        guard let agyURL = CollectorHelpers.findExecutable(named: "agy") else {
            return nil
        }
        guard let data = CollectorHelpers.runProcess(
            executable: agyURL,
            arguments: ["usage", "--json"],
            timeoutSeconds: 6.0
        ), !data.isEmpty else {
            return nil
        }

        // Parse résilient du JSON renvoyé par `agy usage --json`
        guard let json = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }

        var windows: [QuotaWindow] = []
        var activeModel: String?

        func extractWindows(from object: Any, inheritedLabel: String? = nil) {
            if let dict = object as? [String: Any] {
                let label = (dict["group"] as? String)
                    ?? (dict["model_group"] as? String)
                    ?? (dict["modelGroup"] as? String)
                    ?? (dict["name"] as? String)
                    ?? (dict["label"] as? String)
                    ?? (dict["window"] as? String)
                    ?? inheritedLabel

                if activeModel == nil, let m = (dict["model"] as? String) ?? (dict["active_model"] as? String) {
                    activeModel = m
                }

                // Formats possibles: remaining_fraction (0..1), remaining_percent / remaining (0..100), used_percent (0..100)
                var remainingFraction: Double?
                if let frac = CollectorHelpers.doubleValue(dict["remaining_fraction"] ?? dict["remainingFraction"]) {
                    remainingFraction = frac > 1.0 ? frac / 100.0 : frac
                } else if let pct = CollectorHelpers.doubleValue(dict["remaining_percent"] ?? dict["remainingPercent"] ?? dict["remaining"]) {
                    remainingFraction = pct > 1.0 ? pct / 100.0 : pct
                } else if let usedPct = CollectorHelpers.doubleValue(dict["used_percent"] ?? dict["usedPercent"] ?? dict["used_fraction"]) {
                    let usedNorm = usedPct > 1.0 ? usedPct / 100.0 : usedPct
                    remainingFraction = max(0.0, 1.0 - usedNorm)
                }

                let resetsAt = CollectorHelpers.parseDate(
                    dict["resets_at"] ?? dict["reset_at"] ?? dict["resetTime"] ?? dict["resetsAt"]
                )

                if let remainingFraction {
                    windows.append(QuotaWindow(
                        label: label ?? "Gemini",
                        remainingFraction: remainingFraction,
                        resetsAt: resetsAt
                    ))
                }

                for (key, value) in dict {
                    if value is [String: Any] || value is [Any] {
                        let nextLabel = ["quotas", "limits", "windows", "buckets", "models", "data"].contains(key.lowercased())
                            ? label
                            : key
                        extractWindows(from: value, inheritedLabel: nextLabel)
                    }
                }
            } else if let array = object as? [Any] {
                for item in array {
                    extractWindows(from: item, inheritedLabel: inheritedLabel)
                }
            }
        }

        extractWindows(from: json)
        guard !windows.isEmpty else { return nil }

        // Privilégie la fenêtre Gemini la plus basse (ou la plus contraignante) pour l'anneau principal
        let geminiWindows = windows.filter {
            let l = $0.label.lowercased()
            return l.contains("gemini") || l.contains("neon") || l.contains("helium") || l.contains("pro") || l.contains("5h")
        }
        let primary = (geminiWindows.isEmpty ? windows : geminiWindows)
            .min(by: { $0.remainingFraction < $1.remainingFraction }) ?? windows[0]

        let secondary = windows.filter { $0.id != primary.id }.prefix(3)
        return ProviderQuotaSnapshot(
            provider: provider,
            remainingFraction: primary.remainingFraction,
            primaryWindowLabel: primary.label,
            resetsAt: primary.resetsAt,
            secondaryWindows: Array(secondary),
            source: .liveCLI,
            lastUpdated: now,
            activeModel: activeModel ?? "Gemini (AGY)"
        )
    }

    // MARK: - Logs locaux Antigravity / Gemini CLI

    private func scanLocalSessionLogs(customPath: String, since cutoff: Date) -> [TokenUsageEvent] {
        var searchDirs: [URL] = []
        if !customPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            searchDirs.append(CollectorHelpers.expandPath(customPath))
        } else {
            let home = CollectorHelpers.homeDirectory
            searchDirs = [
                home.appendingPathComponent(".gemini/antigravity-cli"),
                home.appendingPathComponent(".gemini/tmp"),
                home.appendingPathComponent(".antigravity/sessions"),
                home.appendingPathComponent(".gemini/jetski")
            ]
        }

        var events: [TokenUsageEvent] = []
        var seenIDs = Set<String>()

        for dir in searchDirs {
            let files = CollectorHelpers.enumerateFiles(
                in: dir,
                extensions: ["jsonl", "json"],
                modifiedAfter: cutoff,
                maxFiles: 800
            )
            for file in files {
                if file.pathExtension.lowercased() == "jsonl" {
                    parseJSONLFile(file, since: cutoff, seenIDs: &seenIDs, into: &events)
                } else {
                    parseJSONFile(file, since: cutoff, seenIDs: &seenIDs, into: &events)
                }
            }
        }
        return events
    }

    private func parseJSONLFile(_ url: URL, since cutoff: Date, seenIDs: inout Set<String>, into events: inout [TokenUsageEvent]) {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return }
        let fileDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()

        for (lineIndex, line) in content.split(separator: "\n", omittingEmptySubsequences: true).enumerated() {
            guard line.contains("token") || line.contains("usage") else { continue }
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }

            if let event = extractEvent(from: obj, fallbackDate: fileDate, fallbackID: "\(url.lastPathComponent)#\(lineIndex)") {
                if event.timestamp >= cutoff && seenIDs.insert(event.id).inserted {
                    events.append(event)
                }
            }
        }
    }

    private func parseJSONFile(_ url: URL, since cutoff: Date, seenIDs: inout Set<String>, into events: inout [TokenUsageEvent]) {
        guard let data = try? Data(contentsOf: url), data.count < 15_000_000 else { return }
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return }
        let fileDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()

        if let dict = root as? [String: Any] {
            if let messages = (dict["messages"] as? [[String: Any]]) ?? (dict["turns"] as? [[String: Any]]) ?? (dict["events"] as? [[String: Any]]) {
                for (idx, msg) in messages.enumerated() {
                    if let event = extractEvent(from: msg, fallbackDate: fileDate, fallbackID: "\(url.lastPathComponent)#\(idx)") {
                        if event.timestamp >= cutoff && seenIDs.insert(event.id).inserted {
                            events.append(event)
                        }
                    }
                }
            } else if let event = extractEvent(from: dict, fallbackDate: fileDate, fallbackID: url.lastPathComponent) {
                if event.timestamp >= cutoff && seenIDs.insert(event.id).inserted {
                    events.append(event)
                }
            }
        }
    }

    private func extractEvent(from dict: [String: Any], fallbackDate: Date, fallbackID: String) -> TokenUsageEvent? {
        let usage = (dict["usage"] as? [String: Any])
            ?? (dict["usageMetadata"] as? [String: Any])
            ?? (dict["tokens"] as? [String: Any])
            ?? ((dict["payload"] as? [String: Any])?["usage"] as? [String: Any])

        guard let usage else { return nil }

        let input = CollectorHelpers.intValue(
            usage["input_tokens"] ?? usage["promptTokenCount"] ?? usage["prompt_tokens"] ?? usage["input"]
        )
        let output = CollectorHelpers.intValue(
            usage["output_tokens"] ?? usage["candidatesTokenCount"] ?? usage["completion_tokens"] ?? usage["output"]
        )
        let cached = CollectorHelpers.intValue(
            usage["cached_tokens"] ?? usage["cachedContentTokenCount"] ?? usage["cache_read_input_tokens"] ?? usage["cached"]
        )
        let reasoning = CollectorHelpers.intValue(
            usage["thoughtsTokenCount"] ?? usage["reasoning_tokens"] ?? usage["thoughts"]
        )

        guard (input + output + cached + reasoning) > 0 else { return nil }

        let date = CollectorHelpers.parseDate(
            dict["timestamp"] ?? dict["created_at"] ?? dict["createdAt"] ?? dict["time"]
        ) ?? fallbackDate

        let model = (dict["model"] as? String)
            ?? (dict["modelVersion"] as? String)
            ?? (dict["model_id"] as? String)
            ?? "gemini-agy"

        let id = (dict["id"] as? String) ?? (dict["request_id"] as? String) ?? fallbackID

        return TokenUsageEvent(
            id: "agy-\(id)",
            provider: provider,
            timestamp: date,
            model: model,
            inputTokens: input,
            outputTokens: output,
            cachedTokens: cached,
            reasoningTokens: reasoning
        )
    }
}
