import Foundation

/// Collecteur générique pour les abonnements complémentaires (Cursor, GitHub Copilot, etc.)
/// qui lit d'éventuels exports JSON/JSONL configurés par l'utilisateur ou le quota manuel.
public struct GenericBudgetCollector: ProviderCollector {
    public let provider: AIProviderID

    public init(provider: AIProviderID) {
        self.provider = provider
    }

    public func collect(configuration: ProviderConfiguration, now: Date) async -> CollectorResult {
        let custom = configuration.customDataPath.trimmingCharacters(in: .whitespacesAndNewlines)
        var events: [TokenUsageEvent] = []

        if !custom.isEmpty {
            let dir = CollectorHelpers.expandPath(custom)
            let oneYearAgo = now.addingTimeInterval(-366 * 86400)
            let files = CollectorHelpers.enumerateFiles(
                in: dir,
                extensions: ["json", "jsonl"],
                modifiedAfter: oneYearAgo,
                maxFiles: 300
            )
            for file in files {
                parseGenericFile(file, since: oneYearAgo, into: &events)
            }
        }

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
                    activeModel: events.max(by: { $0.timestamp < $1.timestamp })?.model
                ),
                configuration: configuration
            )
            return CollectorResult(snapshot: snapshot, events: events)
        }

        let snapshot = CollectorHelpers.applyManualOverrideIfNeeded(
            snapshot: ProviderQuotaSnapshot(
                provider: provider,
                remainingFraction: 1.0,
                primaryWindowLabel: "Mensuel",
                source: .unavailable,
                lastUpdated: now,
                statusMessage: "Définissez un chemin ou un quota manuel"
            ),
            configuration: configuration
        )
        return CollectorResult(snapshot: snapshot, events: [])
    }

    private func parseGenericFile(_ url: URL, since cutoff: Date, into events: inout [TokenUsageEvent]) {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return }
        let fileDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()

        for (index, line) in content.split(separator: "\n", omittingEmptySubsequences: true).enumerated() {
            guard line.contains("token") else { continue }
            guard let data = line.data(using: .utf8),
                  let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }

            let usage = (dict["usage"] as? [String: Any]) ?? (dict["tokens"] as? [String: Any]) ?? dict
            let input = CollectorHelpers.intValue(usage["input_tokens"] ?? usage["prompt_tokens"] ?? usage["input"])
            let output = CollectorHelpers.intValue(usage["output_tokens"] ?? usage["completion_tokens"] ?? usage["output"])
            guard (input + output) > 0 else { continue }

            let date = CollectorHelpers.parseDate(dict["timestamp"] ?? dict["date"]) ?? fileDate
            guard date >= cutoff else { continue }

            events.append(TokenUsageEvent(
                id: "\(provider.rawValue)-\(url.lastPathComponent)#\(index)",
                provider: provider,
                timestamp: date,
                model: (dict["model"] as? String) ?? provider.shortName.lowercased(),
                inputTokens: input,
                outputTokens: output
            ))
        }
    }
}
