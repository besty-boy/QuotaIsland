import Charts
import SwiftUI

/// Fenêtre dédiée d'analyse de la consommation de tokens avec filtres 24h, 7j, 30j et 1 an.
public struct TokenAnalyticsView: View {
    public let store: QuotaStore
    @State public var selectedRange: TokenTimeRange = .day24h
    @State public var selectedProvider: AIProviderID?
    @State private var onlyEnabledProviders: Bool = true

    public init(store: QuotaStore, initialProvider: AIProviderID? = nil) {
        self.store = store
        _selectedProvider = State(initialValue: initialProvider)
    }

    private var breakdown: TokenBreakdown {
        store.totalBreakdown(
            range: selectedRange,
            providerFilter: selectedProvider,
            onlyEnabled: onlyEnabledProviders
        )
    }

    private var chartPoints: [TokenChartPoint] {
        store.chartSeries(
            range: selectedRange,
            providerFilter: selectedProvider,
            onlyEnabled: onlyEnabledProviders
        )
    }

    private var modelSummaries: [ModelUsageSummary] {
        store.modelSummaries(
            range: selectedRange,
            providerFilter: selectedProvider,
            onlyEnabled: onlyEnabledProviders
        )
    }

    private var displayedProviders: [AIProviderID] {
        onlyEnabledProviders ? store.settings.enabledProviders : store.settings.providerOrder
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerBar
                providerFilterBar
                kpiGrid
                chartCard
                providerBreakdownCard
                modelBreakdownCard
            }
            .padding(20)
        }
        .frame(minWidth: 740, minHeight: 580)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - En-tête + Sélecteur 24h / 7j / 30j / 1 an

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text("Consommation de tokens")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                    if store.isShowingDemoData {
                        Text("Mode démo")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.orange.opacity(0.16), in: Capsule())
                    }
                }
                Text(selectedRange.fullDescription)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            // Champs 24h, 7j, 30j & 1 an
            Picker("Période", selection: $selectedRange) {
                ForEach(TokenTimeRange.allCases) { range in
                    Text(range.title).tag(range)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 260)

            Button {
                Task { await store.refreshNow() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .help("Actualiser les données")
        }
    }

    // MARK: - Filtre par abonnement

    private var providerFilterBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip(title: "Tous", provider: nil)
                    ForEach(displayedProviders) { provider in
                        filterChip(title: provider.displayName, provider: provider)
                    }
                }
            }

            Spacer()

            Toggle("Abos actifs", isOn: $onlyEnabledProviders)
                .toggleStyle(.checkbox)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
    }

    private func filterChip(title: String, provider: AIProviderID?) -> some View {
        let isSelected = selectedProvider == provider
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                selectedProvider = provider
            }
        } label: {
            HStack(spacing: 6) {
                if let provider {
                    ProviderLogoView(provider: provider, size: 13)
                }
                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium, design: .rounded))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(isSelected ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.06))
            )
            .overlay(
                Capsule()
                    .stroke(isSelected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Cartes KPI

    private var kpiGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
            kpiCard(
                title: "Total tokens",
                value: TokenFormatter.compact(breakdown.totalTokens),
                subtitle: "\(TokenFormatter.grouped(breakdown.totalTokens)) tokens",
                icon: "sum",
                accent: .blue
            )
            kpiCard(
                title: "Entrée (Input)",
                value: TokenFormatter.compact(breakdown.inputTokens),
                subtitle: sharePercent(breakdown.inputTokens, of: breakdown.totalTokens),
                icon: "arrow.down.circle.fill",
                accent: .cyan
            )
            kpiCard(
                title: "Sortie (Output)",
                value: TokenFormatter.compact(breakdown.outputTokens),
                subtitle: sharePercent(breakdown.outputTokens, of: breakdown.totalTokens),
                icon: "arrow.up.circle.fill",
                accent: .purple
            )
            kpiCard(
                title: "Cache & Pensée",
                value: TokenFormatter.compact(breakdown.cachedTokens + breakdown.reasoningTokens),
                subtitle: "\(breakdown.eventCount) requêtes",
                icon: "bolt.circle.fill",
                accent: .orange
            )
        }
    }

    private func kpiCard(title: String, value: String, subtitle: String, icon: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .monospacedDigit()
            Text(subtitle)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.8)
        )
    }

    // MARK: - Graphique temporel Swift Charts

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Évolution des tokens (\(selectedRange.title))")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                Spacer()
                Text(selectedRange == .day24h ? "Par heure" : (selectedRange == .year1y ? "Par mois" : "Par jour"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            if chartPoints.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "chart.bar.xaxis")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                    Text("Aucune consommation enregistrée sur cette période.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 210)
            } else {
                Chart(chartPoints) { point in
                    BarMark(
                        x: .value("Période", point.date, unit: selectedRange.bucketUnit),
                        y: .value("Tokens", point.tokens)
                    )
                    .foregroundStyle(by: .value("Abonnement", point.provider.displayName))
                    .cornerRadius(4)
                }
                .chartForegroundStyleScale(
                    domain: AIProviderID.allCases.map(\.displayName),
                    range: AIProviderID.allCases.map(\.primaryColor)
                )
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let intVal = value.as(Int.self) {
                                Text(TokenFormatter.compact(intVal))
                                    .font(.system(size: 10))
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: selectedRange == .week7d ? 7 : 6)) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let date = value.as(Date.self) {
                                Text(formatAxisDate(date))
                                    .font(.system(size: 10))
                            }
                        }
                    }
                }
                .chartLegend(position: .bottom, spacing: 12)
                .frame(height: 220)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.8)
        )
    }

    // MARK: - Répartition par abonnement

    private var providerBreakdownCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Détail par abonnement (\(selectedRange.title))")
                .font(.system(size: 14, weight: .semibold, design: .rounded))

            let rows = displayedProviders.map { provider -> (AIProviderID, ProviderQuotaSnapshot, TokenBreakdown) in
                let snap = store.snapshots[provider] ?? ProviderQuotaSnapshot(
                    provider: provider,
                    remainingFraction: 1.0,
                    primaryWindowLabel: "5h",
                    source: .unavailable
                )
                let stats = store.tokensUsed(for: provider, range: selectedRange)
                return (provider, snap, stats)
            }

            let maxTokens = max(1, rows.map(\.2.totalTokens).max() ?? 1)

            VStack(spacing: 10) {
                ForEach(rows, id: \.0) { provider, snap, stats in
                    HStack(spacing: 12) {
                        QuotaRingLogoView(
                            provider: provider,
                            remainingFraction: snap.remainingFraction,
                            diameter: 34,
                            lineWidth: 3.0
                        )

                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(provider.displayName)
                                    .font(.system(size: 12.5, weight: .semibold))
                                Text("Quota \(snap.remainingPercent)%")
                                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(TokenFormatter.compact(stats.totalTokens))
                                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                            }

                            GeometryReader { geo in
                                let widthRatio = CGFloat(stats.totalTokens) / CGFloat(maxTokens)
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(Color.primary.opacity(0.08))
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: provider.gradientColors,
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                        .frame(width: max(stats.totalTokens > 0 ? 6 : 0, geo.size.width * widthRatio))
                                }
                            }
                            .frame(height: 6)

                            HStack(spacing: 12) {
                                Text("In : \(TokenFormatter.compact(stats.inputTokens))")
                                Text("Out : \(TokenFormatter.compact(stats.outputTokens))")
                                if stats.cachedTokens > 0 {
                                    Text("Cache : \(TokenFormatter.compact(stats.cachedTokens))")
                                }
                                if stats.reasoningTokens > 0 {
                                    Text("Pensée : \(TokenFormatter.compact(stats.reasoningTokens))")
                                }
                                Spacer()
                                if let countdown = snap.resetCountdownText {
                                    Text(countdown)
                                }
                            }
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.03))
                    )
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.8)
        )
    }

    // MARK: - Répartition par modèle

    private var modelBreakdownCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Modèles les plus utilisés")
                .font(.system(size: 14, weight: .semibold, design: .rounded))

            if modelSummaries.isEmpty {
                Text("Aucun modèle enregistré sur cette période.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 6) {
                    ForEach(modelSummaries.prefix(10)) { item in
                        HStack(spacing: 10) {
                            ProviderLogoView(provider: item.provider, size: 15)
                            Text(item.model)
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                            Text("(\(item.provider.shortName))")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("In \(TokenFormatter.compact(item.breakdown.inputTokens))")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Text("Out \(TokenFormatter.compact(item.breakdown.outputTokens))")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Text(TokenFormatter.compact(item.breakdown.totalTokens))
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .frame(width: 74, alignment: .trailing)
                        }
                        .padding(.vertical, 5)
                        .padding(.horizontal, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.primary.opacity(0.025))
                        )
                    }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.8)
        )
    }

    private func sharePercent(_ part: Int, of total: Int) -> String {
        guard total > 0 else { return "0% du total" }
        let pct = Int((Double(part) / Double(total) * 100.0).rounded())
        return "\(pct)% du total"
    }

    private func formatAxisDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        switch selectedRange {
        case .day24h:
            formatter.dateFormat = "HH'h'"
        case .week7d:
            formatter.dateFormat = "EEE"
        case .month30d:
            formatter.dateFormat = "d MMM"
        case .year1y:
            formatter.dateFormat = "MMM"
        }
        return formatter.string(from: date)
    }
}
