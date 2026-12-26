import Foundation

/// Génère un jeu de données réaliste et déterministe sur 12 mois
/// afin de prévisualiser la Dynamic Island, les anneaux de quota et les graphiques 24h / 7j / 30j / 1 an
/// même avant d'avoir des logs locaux pour chaque abonnement.
public enum DemoDataGenerator {
    public static func generate(now: Date = Date()) -> (snapshots: [AIProviderID: ProviderQuotaSnapshot], events: [TokenUsageEvent]) {
        let snapshots: [AIProviderID: ProviderQuotaSnapshot] = [
            .geminiAGY: ProviderQuotaSnapshot(
                provider: .geminiAGY,
                remainingFraction: 0.78,
                primaryWindowLabel: "5h",
                resetsAt: now.addingTimeInterval(2 * 3600 + 34 * 60),
                secondaryWindows: [
                    QuotaWindow(label: "7j Gemini", remainingFraction: 0.86, resetsAt: now.addingTimeInterval(4 * 86400)),
                    QuotaWindow(label: "Neon / Pro", remainingFraction: 0.74, resetsAt: now.addingTimeInterval(2 * 3600 + 34 * 60))
                ],
                source: .demo,
                lastUpdated: now,
                activeModel: "gemini-neon"
            ),
            .mistralVibe: ProviderQuotaSnapshot(
                provider: .mistralVibe,
                remainingFraction: 0.62,
                primaryWindowLabel: "24h",
                resetsAt: now.addingTimeInterval(9 * 3600 + 12 * 60),
                secondaryWindows: [
                    QuotaWindow(label: "Mensuel", remainingFraction: 0.79, resetsAt: now.addingTimeInterval(14 * 86400))
                ],
                source: .demo,
                lastUpdated: now,
                activeModel: "devstral-2"
            ),
            .codex: ProviderQuotaSnapshot(
                provider: .codex,
                remainingFraction: 0.41,
                primaryWindowLabel: "5h",
                resetsAt: now.addingTimeInterval(1 * 3600 + 48 * 60),
                secondaryWindows: [
                    QuotaWindow(label: "7j", remainingFraction: 0.68, resetsAt: now.addingTimeInterval(3 * 86400))
                ],
                source: .demo,
                lastUpdated: now,
                activeModel: "gpt-5.4-codex"
            ),
            .openCode: ProviderQuotaSnapshot(
                provider: .openCode,
                remainingFraction: 0.91,
                primaryWindowLabel: "24h",
                resetsAt: now.addingTimeInterval(18 * 3600),
                secondaryWindows: [],
                source: .demo,
                lastUpdated: now,
                activeModel: "qwen3-coder"
            ),
            .claudeCode: ProviderQuotaSnapshot(
                provider: .claudeCode,
                remainingFraction: 0.23,
                primaryWindowLabel: "5h",
                resetsAt: now.addingTimeInterval(52 * 60),
                secondaryWindows: [
                    QuotaWindow(label: "7j", remainingFraction: 0.54, resetsAt: now.addingTimeInterval(2 * 86400))
                ],
                source: .demo,
                lastUpdated: now,
                activeModel: "claude-sonnet-4.5"
            ),
            .cursor: ProviderQuotaSnapshot(
                provider: .cursor,
                remainingFraction: 0.55,
                primaryWindowLabel: "Mensuel",
                resetsAt: now.addingTimeInterval(12 * 86400),
                source: .demo,
                lastUpdated: now,
                activeModel: "cursor-auto"
            ),
            .copilot: ProviderQuotaSnapshot(
                provider: .copilot,
                remainingFraction: 0.88,
                primaryWindowLabel: "Mensuel",
                resetsAt: now.addingTimeInterval(19 * 86400),
                source: .demo,
                lastUpdated: now,
                activeModel: "copilot-chat"
            )
        ]

        var events: [TokenUsageEvent] = []
        let modelsByProvider: [AIProviderID: [String]] = [
            .geminiAGY: ["gemini-neon", "gemini-helium"],
            .mistralVibe: ["devstral-2", "mistral-large-3"],
            .codex: ["gpt-5.4-codex", "o4-mini"],
            .openCode: ["qwen3-coder", "deepseek-r1"],
            .claudeCode: ["claude-sonnet-4.5", "claude-opus-4.5"],
            .cursor: ["cursor-fast", "cursor-tab"],
            .copilot: ["copilot-chat", "copilot-agent"]
        ]

        let intensityByProvider: [AIProviderID: Double] = [
            .geminiAGY: 1.35,
            .mistralVibe: 0.95,
            .codex: 1.15,
            .openCode: 0.80,
            .claudeCode: 1.05,
            .cursor: 0.65,
            .copilot: 0.45
        ]

        // 1. Points horaires détaillés sur les dernières 24h
        for hourOffset in 0..<24 {
            let date = now.addingTimeInterval(-Double(hourOffset) * 3600 - 600)
            let hourOfDay = Calendar.current.component(.hour, from: date)
            // Activité plus forte en journée de travail
            let diurnalFactor = (9...22).contains(hourOfDay) ? 1.0 : 0.2

            for (pIdx, provider) in AIProviderID.allCases.enumerated() {
                let wave = abs(sin(Double(hourOffset * 3 + pIdx * 5) * 0.7))
                guard wave > 0.22 else { continue }
                let scale = (intensityByProvider[provider] ?? 0.8) * diurnalFactor * (0.5 + wave)
                let models = modelsByProvider[provider] ?? [provider.shortName]
                let model = models[(hourOffset + pIdx) % models.count]

                let input = Int(38_000 * scale)
                let output = Int(14_000 * scale)
                let cached = Int(42_000 * scale)
                let reasoning = (provider == .geminiAGY || provider == .codex) ? Int(9_000 * scale) : 0

                events.append(TokenUsageEvent(
                    id: "demo-h-\(provider.rawValue)-\(hourOffset)",
                    provider: provider,
                    timestamp: date,
                    model: model,
                    inputTokens: input,
                    outputTokens: output,
                    cachedTokens: cached,
                    reasoningTokens: reasoning
                ))
            }
        }

        // 2. Points quotidiens sur les 29 jours précédents (pour 7j et 30j)
        for dayOffset in 1..<30 {
            let date = now.addingTimeInterval(-Double(dayOffset) * 86400)
            for (pIdx, provider) in AIProviderID.allCases.enumerated() {
                let wave = 0.55 + 0.45 * abs(cos(Double(dayOffset + pIdx * 2) * 0.65))
                let scale = (intensityByProvider[provider] ?? 0.8) * wave
                let models = modelsByProvider[provider] ?? [provider.shortName]
                let model = models[(dayOffset + pIdx) % models.count]

                events.append(TokenUsageEvent(
                    id: "demo-d-\(provider.rawValue)-\(dayOffset)",
                    provider: provider,
                    timestamp: date,
                    model: model,
                    inputTokens: Int(340_000 * scale),
                    outputTokens: Int(115_000 * scale),
                    cachedTokens: Int(410_000 * scale),
                    reasoningTokens: Int(65_000 * scale)
                ))
            }
        }

        // 3. Points mensuels sur les 11 mois précédents (pour 1 an)
        let calendar = Calendar.current
        for monthOffset in 1..<12 {
            guard let monthDate = calendar.date(byAdding: .month, value: -monthOffset, to: now) else { continue }
            for (pIdx, provider) in AIProviderID.allCases.enumerated() {
                let growth = max(0.35, 1.0 - Double(monthOffset) * 0.045)
                let wave = 0.75 + 0.25 * abs(sin(Double(monthOffset * 2 + pIdx)))
                let scale = (intensityByProvider[provider] ?? 0.8) * growth * wave
                let models = modelsByProvider[provider] ?? [provider.shortName]
                let model = models[(monthOffset + pIdx) % models.count]

                events.append(TokenUsageEvent(
                    id: "demo-m-\(provider.rawValue)-\(monthOffset)",
                    provider: provider,
                    timestamp: monthDate,
                    model: model,
                    inputTokens: Int(8_200_000 * scale),
                    outputTokens: Int(2_900_000 * scale),
                    cachedTokens: Int(9_600_000 * scale),
                    reasoningTokens: Int(1_400_000 * scale)
                ))
            }
        }

        return (snapshots, events)
    }
}
