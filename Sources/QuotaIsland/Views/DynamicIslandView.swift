import SwiftUI

/// Vue SwiftUI de la Dynamic Island :
/// - État replié : pilule noire compacte affichant les logos + anneaux de quota des abonnements actifs.
/// - État déplié (au survol ou au clic) : cartes détaillées avec anneau, %, compte à rebours,
///   tokens 24h et raccourcis vers la fenêtre des tokens et les réglages.
public struct DynamicIslandView: View {
    public let store: QuotaStore
    public let isExpanded: Bool
    public let isTopFlush: Bool
    public let onOpenAnalytics: (AIProviderID?) -> Void
    public let onOpenSettings: () -> Void
    public let onTogglePin: () -> Void
    public let isPinned: Bool

    @State private var hoveredProvider: AIProviderID?

    public init(
        store: QuotaStore,
        isExpanded: Bool,
        isTopFlush: Bool,
        isPinned: Bool,
        onOpenAnalytics: @escaping (AIProviderID?) -> Void,
        onOpenSettings: @escaping () -> Void,
        onTogglePin: @escaping () -> Void
    ) {
        self.store = store
        self.isExpanded = isExpanded
        self.isTopFlush = isTopFlush
        self.isPinned = isPinned
        self.onOpenAnalytics = onOpenAnalytics
        self.onOpenSettings = onOpenSettings
        self.onTogglePin = onTogglePin
    }

    private var snapshots: [ProviderQuotaSnapshot] {
        store.enabledSnapshots
    }

    public var body: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                if isExpanded {
                    expandedContent
                        .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .top)))
                } else {
                    collapsedContent
                        .transition(.opacity)
                }
            }
            .background(
                DynamicIslandShape(
                    topCornerRadius: isTopFlush ? (isExpanded ? 16 : 11) : 18,
                    bottomCornerRadius: isExpanded ? 24 : 16,
                    topFlush: isTopFlush
                )
                .fill(Color.black.opacity(0.95))
            )
            .overlay(
                DynamicIslandShape(
                    topCornerRadius: isTopFlush ? (isExpanded ? 16 : 11) : 18,
                    bottomCornerRadius: isExpanded ? 24 : 16,
                    topFlush: isTopFlush
                )
                .stroke(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isExpanded ? 0.20 : 0.12),
                            Color.white.opacity(0.05)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.8
                )
            )
            .shadow(color: Color.black.opacity(isExpanded ? 0.55 : 0.35), radius: isExpanded ? 22 : 10, x: 0, y: isExpanded ? 10 : 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.34, dampingFraction: 0.80), value: isExpanded)
        .preferredColorScheme(.dark)
    }

    // MARK: - État replié (compact)

    private var collapsedContent: some View {
        HStack(spacing: 8) {
            if snapshots.isEmpty {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                Text("QuotaIsland")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
            } else {
                ForEach(snapshots) { snap in
                    HStack(spacing: 4) {
                        QuotaRingLogoView(
                            provider: snap.provider,
                            remainingFraction: snap.remainingFraction,
                            diameter: 22,
                            lineWidth: 2.3
                        )
                        if store.settings.showPercentInCollapsed {
                            Text("\(snap.remainingPercent)%")
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white.opacity(0.86))
                        }
                    }
                }
            }
        }
        .padding(.horizontal, isTopFlush ? 20 : 12)
        .padding(.vertical, 6)
        .frame(height: 34)
    }

    // MARK: - État déplié (au survol)

    private var expandedContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            // En-tête
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 7, height: 7)
                    Text("Quotas IA")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                }

                if store.isShowingDemoData {
                    Text("DÉMO")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.amberBadge)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.18), in: Capsule())
                }

                Spacer()

                let total24h = store.totalBreakdown(range: .day24h, providerFilter: nil, onlyEnabled: true).totalTokens
                Text("24h : \(TokenFormatter.compact(total24h)) tok")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.68))

                Button(action: onTogglePin) {
                    Image(systemName: isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isPinned ? Color.cyan : Color.white.opacity(0.55))
                        .frame(width: 22, height: 22)
                        .background(Color.white.opacity(isPinned ? 0.14 : 0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .help(isPinned ? "Détacher la Dynamic Island" : "Garder ouverte")
            }

            // Grille des abonnements actifs avec leurs logos + anneaux de quota
            if snapshots.isEmpty {
                VStack(spacing: 8) {
                    Text("Aucun abonnement sélectionné")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                    Button("Choisir mes abonnements IA") {
                        onOpenSettings()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            } else {
                let columns = Array(
                    repeating: GridItem(.flexible(minimum: 110, maximum: 170), spacing: 10),
                    count: min(max(snapshots.count, 1), 4)
                )

                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(snapshots) { snap in
                        providerCard(for: snap)
                    }
                }
            }

            Divider()
                .overlay(Color.white.opacity(0.10))

            // Barre d'actions inférieure
            HStack(spacing: 8) {
                Button {
                    onOpenAnalytics(nil)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chart.bar.xaxis")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Tokens (24h · 7j · 30j · 1 an)")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        LinearGradient(
                            colors: [Color(red: 0.25, green: 0.52, blue: 1.0), Color(red: 0.54, green: 0.36, blue: 0.96)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    Task { await store.refreshNow() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                            .rotationEffect(.degrees(store.isRefreshing ? 360 : 0))
                            .animation(
                                store.isRefreshing
                                    ? .linear(duration: 0.8).repeatForever(autoreverses: false)
                                    : .default,
                                value: store.isRefreshing
                            )
                        Text("Actualiser")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                    }
                    .foregroundStyle(.white.opacity(0.82))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.09), in: Capsule())
                }
                .buttonStyle(.plain)

                Button(action: onOpenSettings) {
                    HStack(spacing: 4) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Abos")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                    }
                    .foregroundStyle(.white.opacity(0.82))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.09), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, isTopFlush ? 14 : 12)
        .padding(.horizontal, isTopFlush ? 24 : 16)
        .padding(.bottom, 14)
    }

    private func providerCard(for snap: ProviderQuotaSnapshot) -> some View {
        let isHovered = hoveredProvider == snap.provider
        let tokens24h = store.tokensUsed(for: snap.provider, range: .day24h).totalTokens

        return Button {
            onOpenAnalytics(snap.provider)
        } label: {
            VStack(spacing: 7) {
                ZStack(alignment: .bottomTrailing) {
                    QuotaRingLogoView(
                        provider: snap.provider,
                        remainingFraction: snap.remainingFraction,
                        diameter: 46,
                        lineWidth: 4.0
                    )

                    // Badge pourcentage restant
                    Text("\(snap.remainingPercent)%")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(badgeColor(for: snap.remainingFraction), in: Capsule())
                        .overlay(Capsule().stroke(Color.black, lineWidth: 1.2))
                        .offset(x: 6, y: 4)
                }
                .padding(.top, 2)

                VStack(spacing: 2) {
                    Text(snap.provider.displayName)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    if let countdown = snap.resetCountdownText {
                        Text("\(snap.primaryWindowLabel) · \(countdown)")
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.58))
                            .lineLimit(1)
                    } else {
                        Text("\(snap.primaryWindowLabel) · \(snap.source.rawValue)")
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1)
                    }

                    Text("\(TokenFormatter.compact(tokens24h)) tok / 24h")
                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(snap.provider.primaryColor.opacity(0.95))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .padding(.horizontal, 6)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(isHovered ? 0.11 : 0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.white.opacity(isHovered ? 0.22 : 0.07), lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
        .onHover { inside in
            hoveredProvider = inside ? snap.provider : (hoveredProvider == snap.provider ? nil : hoveredProvider)
        }
        .help("Cliquer pour voir le détail des tokens \(snap.provider.displayName)")
    }

    private var statusDotColor: Color {
        let lowest = store.lowestRemainingFraction
        if lowest <= 0.15 { return .red }
        if lowest <= 0.30 { return .orange }
        return .green
    }

    private func badgeColor(for fraction: Double) -> Color {
        if fraction <= 0.15 { return Color(red: 0.90, green: 0.22, blue: 0.24) }
        if fraction <= 0.30 { return Color(red: 0.88, green: 0.52, blue: 0.10) }
        return Color(white: 0.20)
    }
}

private extension Color {
    static let amberBadge = Color(red: 1.0, green: 0.78, blue: 0.28)
}
