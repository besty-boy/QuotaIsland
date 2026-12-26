import Foundation

/// Collecteur pour Mistral Vibe CLI (`~/.vibe/logs/session/`, formats unifié & historique).
public struct MistralVibeCollector: ProviderCollector {
    public let provider: AIProviderID = .mistralVibe

    public init() {}

    public func collect(configuration: ProviderConfiguration, now: Date) async -> CollectorResult {
        let sessionDir = resolveSessionDirectory(customPath: configuration.customDataPath)
        let oneYearAgo = now.addingTimeInterval(-366 * 86400)
        let files = CollectorHelpers.enumerateFiles(
            in: sessionDir,
            extensions: ["json", "jsonl"],
            modifiedAfter: oneYearAgo,
            maxFiles: 1_500
        )

        var events: [TokenUsageEvent] = []
        var seenIDs = Set<String>()

        for file in files {
            if file.pathExtension.lowercased() == "jsonl" {
                parseJSONL(file, since: oneYearAgo, seenIDs: &seenIDs, into: &events)
            } else {
                parseJSON(file, since: oneYearAgo, seenIDs: &seenIDs, into: &events)
            }
        }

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
                    activeModel: latestModel ?? "Mistral Vibe"
                ),
                configuration: configuration
            )
            return CollectorResult(snapshot: snapshot, events: events)
        }

        let emptySnapshot = CollectorHelpers.applyManualOverrideIfNeeded(
            snapshot: ProviderQuotaSnapshot(
                provider: provider,
                remainingFraction: 1.0,
                primaryWindowLabel: "24h",
                source: .unavailable,
                lastUpdated: now,
                statusMessage: "Sessions ~/.vibe/logs/session non détectées"
            ),
            configuration: configuration
        )
        return CollectorResult(snapshot: emptySnapshot, events: [])
    }

    private func resolveSessionDirectory(customPath: String) -> URL {
        let trimmed = customPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return CollectorHelpers.expandPath(trimmed)
        }
        if let vibeHome = ProcessInfo.processInfo.environment["VIBE_HOME"], !vibeHome.isEmpty {
            return CollectorHelpers.expandPath(vibeHome).appendingPathComponent("logs/session")
        }
        return CollectorHelpers.homeDirectory.appendingPathComponent(".vibe/logs/session")
    }

    private func parseJSONL(_ url: URL, since cutoff: Date, seenIDs: inout Set<String>, into events: inout [TokenUsageEvent]) {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return }
        let fileDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()

        for (index, line) in content.split(separator: "\n", omittingEmptySubsequences: true).enumerated() {
            guard line.contains("token") || line.contains("usage") || line.contains("stats") else { continue }
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }

            if let event = extractEvent(from: obj, defaultModel: "devstral", fallbackDate: fileDate, fallbackID: "\(url.lastPathComponent)#\(index)") {
                if event.timestamp >= cutoff && seenIDs.insert(event.id).inserted {
                    events.append(event)
                }
            }
        }
    }

    private func parseJSON(_ url: URL, since cutoff: Date, seenIDs: inout Set<String>, into events: inout [TokenUsageEvent]) {
        guard let data = try? Data(contentsOf: url), data.count < 15_000_000 else { return }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let fileDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()

        let meta = root["metadata"] as? [String: Any]
        let sessionModel = (meta?["model"] as? String)
            ?? (root["model"] as? String)
            ?? "devstral"
        let sessionDate = CollectorHelpers.parseDate(meta?["start_time"] ?? meta?["updated_at"] ?? root["timestamp"]) ?? fileDate

        // Format 1: Messages avec usage individuel
        if let messages = (root["messages"] as? [[String: Any]]) ?? (root["events"] as? [[String: Any]]) {
            var foundPerMessage = false
            for (index, msg) in messages.enumerated() {
                if let event = extractEvent(from: msg, defaultModel: sessionModel, fallbackDate: sessionDate, fallbackID: "\(url.lastPathComponent)#\(index)") {
                    if event.timestamp >= cutoff && seenIDs.insert(event.id).inserted {
                        events.append(event)
                        foundPerMessage = true
                    }
                }
            }
            if foundPerMessage { return }
        }

        // Format 2: Statistiques agrégées de session (ex: metadata.stats / stats)
        if let stats = (meta?["stats"] as? [String: Any]) ?? (root["stats"] as? [String: Any]) {
            let input = CollectorHelpers.intValue(stats["session_prompt_tokens"] ?? stats["prompt_tokens"] ?? stats["input_tokens"])
            let output = CollectorHelpers.intValue(stats["session_completion_tokens"] ?? stats["completion_tokens"] ?? stats["output_tokens"])
            let cached = CollectorHelpers.intValue(stats["cached_tokens"] ?? stats["cache_read_tokens"])
            if (input + output + cached) > 0 && sessionDate >= cutoff {
                let id = "vibe-\(url.lastPathComponent)"
                if seenIDs.insert(id).inserted {
                    events.append(TokenUsageEvent(
                        id: id,
                        provider: provider,
                        timestamp: sessionDate,
                        model: sessionModel,
                        inputTokens: input,
                        outputTokens: output,
                        cachedTokens: cached
                    ))
                }
            }
        }
    }

    private func extractEvent(from dict: [String: Any], defaultModel: String, fallbackDate: Date, fallbackID: String) -> TokenUsageEvent? {
        let usage = (dict["usage"] as? [String: Any])
            ?? (dict["tokens"] as? [String: Any])
            ?? ((dict["stats"] as? [String: Any]))
        guard let usage else { return nil }

        let input = CollectorHelpers.intValue(usage["prompt_tokens"] ?? usage["input_tokens"] ?? usage["input"])
        let output = CollectorHelpers.intValue(usage["completion_tokens"] ?? usage["output_tokens"] ?? usage["output"])
        let cached = CollectorHelpers.intValue(usage["cached_tokens"] ?? usage["cache_read_input_tokens"])
        let reasoning = CollectorHelpers.intValue(usage["reasoning_tokens"])

        guard (input + output + cached + reasoning) > 0 else { return nil }

        let date = CollectorHelpers.parseDate(dict["timestamp"] ?? dict["created_at"] ?? dict["time"]) ?? fallbackDate
        let model = (dict["model"] as? String) ?? defaultModel
        let id = "vibe-\((dict["id"] as? String) ?? fallbackID)"

        return TokenUsageEvent(
            id: id,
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
