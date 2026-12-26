import Foundation
import Observation

/// Store central qui orchestre la collecte des quotas et tokens pour tous les abonnements IA,
/// expose les agrégations 24h / 7j / 30j / 1 an et gère le rafraîchissement périodique.
@MainActor
@Observable
public final class QuotaStore {
    public let settings: AppSettings

    public private(set) var snapshots: [AIProviderID: ProviderQuotaSnapshot] = [:]
    public private(set) var events: [TokenUsageEvent] = []
    public private(set) var isRefreshing: Bool = false
    public private(set) var isShowingDemoData: Bool = false
    public private(set) var lastRefreshDate: Date?

    private let collectors: [AIProviderID: any ProviderCollector]
    private var refreshTimerTask: Task<Void, Never>?

    public init(settings: AppSettings? = nil) {
        self.settings = settings ?? AppSettings()
        self.collectors = [
            .geminiAGY: AntigravityCollector(),
            .mistralVibe: MistralVibeCollector(),
            .codex: CodexCollector(),
            .openCode: OpenCodeCollector(),
            .claudeCode: ClaudeCodeCollector(),
            .cursor: GenericBudgetCollector(provider: .cursor),
            .copilot: GenericBudgetCollector(provider: .copilot)
        ]
    }

    public func startAutoRefresh() {
        refreshTimerTask?.cancel()
        refreshTimerTask = Task { [weak self] in
            guard let self else { return }
            await self.refreshNow()
            while !Task.isCancelled {
                let interval = max(15, self.settings.refreshIntervalSeconds)
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled else { break }
                await self.refreshNow()
            }
        }
    }

    public func stopAutoRefresh() {
        refreshTimerTask?.cancel()
        refreshTimerTask = nil
    }

    public func refreshNow() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer {
            isRefreshing = false
            lastRefreshDate = Date()
        }

        let now = Date()

        if settings.forceDemoMode {
            let demo = DemoDataGenerator.generate(now: now)
            self.snapshots = applyManualOverrides(demo.snapshots)
            self.events = demo.events
            self.isShowingDemoData = true
            return
        }

        let configs = settings.providerConfigs
        let collectorList = collectors

        let collected: [CollectorResult] = await Task.detached(priority: .utility) {
            await withTaskGroup(of: CollectorResult.self) { group in
                for provider in AIProviderID.allCases {
                    guard let collector = collectorList[provider] else { continue }
                    let config = configs[provider] ?? ProviderConfiguration(provider: provider)
                    group.addTask {
                        await collector.collect(configuration: config, now: now)
                    }
                }
                var results: [CollectorResult] = []
                for await result in group {
                    results.append(result)
                }
                return results
            }
        }.value

        var newSnapshots: [AIProviderID: ProviderQuotaSnapshot] = [:]
        var newEvents: [TokenUsageEvent] = []
        var hasAnyRealData = false

        for result in collected {
            newSnapshots[result.snapshot.provider] = result.snapshot
            newEvents.append(contentsOf: result.events)
            if result.snapshot.source != .unavailable || !result.events.isEmpty {
                hasAnyRealData = true
            }
        }

        if !hasAnyRealData && settings.useDemoDataWhenEmpty {
            let demo = DemoDataGenerator.generate(now: now)
            self.snapshots = applyManualOverrides(demo.snapshots)
            self.events = demo.events
            self.isShowingDemoData = true
        } else {
            self.snapshots = newSnapshots
            self.events = newEvents
            self.isShowingDemoData = false
        }
    }

    private func applyManualOverrides(_ input: [AIProviderID: ProviderQuotaSnapshot]) -> [AIProviderID: ProviderQuotaSnapshot] {
        var result = input
        for (provider, snapshot) in input {
            let config = settings.configuration(for: provider)
            result[provider] = CollectorHelpers.applyManualOverrideIfNeeded(snapshot: snapshot, configuration: config)
        }
        return result
    }

    // MARK: - Accesseurs pour la Dynamic Island & la Status Bar

    public var enabledSnapshots: [ProviderQuotaSnapshot] {
        settings.enabledProviders.map { provider in
            snapshots[provider] ?? ProviderQuotaSnapshot(
                provider: provider,
                remainingFraction: 1.0,
                primaryWindowLabel: "5h",
                source: .unavailable
            )
        }
    }

    /// Plus faible quota restant parmi les abonnements actifs (affiché dans l'icône de la barre de menus).
    public var lowestRemainingFraction: Double {
        let active = enabledSnapshots
        guard !active.isEmpty else { return 1.0 }
        return active.map(\.remainingFraction).min() ?? 1.0
    }

    public func tokensUsed(for provider: AIProviderID, range: TokenTimeRange, now: Date = Date()) -> TokenBreakdown {
        let cutoff = range.startDate(from: now)
        return aggregate(events.filter { $0.provider == provider && $0.timestamp >= cutoff })
    }

    public func totalBreakdown(range: TokenTimeRange, providerFilter: AIProviderID?, onlyEnabled: Bool = false, now: Date = Date()) -> TokenBreakdown {
        let filtered = filteredEvents(range: range, providerFilter: providerFilter, onlyEnabled: onlyEnabled, now: now)
        return aggregate(filtered)
    }

    public func chartSeries(range: TokenTimeRange, providerFilter: AIProviderID?, onlyEnabled: Bool = false, now: Date = Date()) -> [TokenChartPoint] {
        let calendar = Calendar.current
        let filtered = filteredEvents(range: range, providerFilter: providerFilter, onlyEnabled: onlyEnabled, now: now)
        let bucketDates = generateBuckets(for: range, now: now, calendar: calendar)

        let activeProviders: [AIProviderID]
        if let providerFilter {
            activeProviders = [providerFilter]
        } else if onlyEnabled {
            activeProviders = settings.enabledProviders
        } else {
            activeProviders = settings.providerOrder
        }

        var sums: [String: Int] = [:]
        for event in filtered {
            let bucket = normalizeDate(event.timestamp, for: range, calendar: calendar)
            let key = "\(event.provider.rawValue)-\(Int(bucket.timeIntervalSince1970))"
            sums[key, default: 0] += event.totalTokens
        }

        var points: [TokenChartPoint] = []
        for date in bucketDates {
            for provider in activeProviders {
                let key = "\(provider.rawValue)-\(Int(date.timeIntervalSince1970))"
                let total = sums[key] ?? 0
                if total > 0 || providerFilter != nil {
                    points.append(TokenChartPoint(date: date, provider: provider, tokens: total))
                }
            }
        }
        return points
    }

    public func modelSummaries(range: TokenTimeRange, providerFilter: AIProviderID?, onlyEnabled: Bool = false, now: Date = Date()) -> [ModelUsageSummary] {
        let filtered = filteredEvents(range: range, providerFilter: providerFilter, onlyEnabled: onlyEnabled, now: now)
        var grouped: [String: (AIProviderID, String, [TokenUsageEvent])] = [:]
        for event in filtered {
            let key = "\(event.provider.rawValue):\(event.model)"
            if var existing = grouped[key] {
                existing.2.append(event)
                grouped[key] = existing
            } else {
                grouped[key] = (event.provider, event.model, [event])
            }
        }

        return grouped.values
            .map { ModelUsageSummary(provider: $0.0, model: $0.1, breakdown: aggregate($0.2)) }
            .sorted { $0.breakdown.totalTokens > $1.breakdown.totalTokens }
    }

    private func filteredEvents(range: TokenTimeRange, providerFilter: AIProviderID?, onlyEnabled: Bool, now: Date) -> [TokenUsageEvent] {
        let cutoff = range.startDate(from: now)
        let enabledSet = Set(settings.enabledProviders)
        return events.filter { event in
            guard event.timestamp >= cutoff else { return false }
            if let providerFilter {
                return event.provider == providerFilter
            }
            if onlyEnabled {
                return enabledSet.contains(event.provider)
            }
            return true
        }
    }

    private func aggregate(_ list: [TokenUsageEvent]) -> TokenBreakdown {
        var input = 0
        var output = 0
        var cached = 0
        var reasoning = 0
        for item in list {
            input += item.inputTokens
            output += item.outputTokens
            cached += item.cachedTokens
            reasoning += item.reasoningTokens
        }
        return TokenBreakdown(
            inputTokens: input,
            outputTokens: output,
            cachedTokens: cached,
            reasoningTokens: reasoning,
            eventCount: list.count
        )
    }

    private func normalizeDate(_ date: Date, for range: TokenTimeRange, calendar: Calendar) -> Date {
        switch range {
        case .day24h:
            let comps = calendar.dateComponents([.year, .month, .day, .hour], from: date)
            return calendar.date(from: comps) ?? date
        case .week7d, .month30d:
            return calendar.startOfDay(for: date)
        case .year1y:
            let comps = calendar.dateComponents([.year, .month], from: date)
            return calendar.date(from: comps) ?? date
        }
    }

    private func generateBuckets(for range: TokenTimeRange, now: Date, calendar: Calendar) -> [Date] {
        var buckets: [Date] = []
        switch range {
        case .day24h:
            let currentHour = normalizeDate(now, for: .day24h, calendar: calendar)
            for offset in stride(from: -23, through: 0, by: 1) {
                if let d = calendar.date(byAdding: .hour, value: offset, to: currentHour) {
                    buckets.append(d)
                }
            }
        case .week7d:
            let today = calendar.startOfDay(for: now)
            for offset in stride(from: -6, through: 0, by: 1) {
                if let d = calendar.date(byAdding: .day, value: offset, to: today) {
                    buckets.append(d)
                }
            }
        case .month30d:
            let today = calendar.startOfDay(for: now)
            for offset in stride(from: -29, through: 0, by: 1) {
                if let d = calendar.date(byAdding: .day, value: offset, to: today) {
                    buckets.append(d)
                }
            }
        case .year1y:
            let thisMonth = normalizeDate(now, for: .year1y, calendar: calendar)
            for offset in stride(from: -11, through: 0, by: 1) {
                if let d = calendar.date(byAdding: .month, value: offset, to: thisMonth) {
                    buckets.append(d)
                }
            }
        }
        return buckets
    }
}
