import ServiceManagement
import SwiftUI

/// Fenêtre de réglages permettant de choisir les abonnements IA affichés, leur ordre,
/// leur budget/source de données, ainsi que le comportement de la Dynamic Island.
public struct SettingsView: View {
    public let store: QuotaStore
    public let onLayoutChanged: () -> Void

    @State private var expandedConfigProvider: AIProviderID?

    public init(store: QuotaStore, onLayoutChanged: @escaping () -> Void) {
        self.store = store
        self.onLayoutChanged = onLayoutChanged
    }

    public var body: some View {
        TabView {
            subscriptionsTab
                .tabItem {
                    Label("Abonnements IA", systemImage: "sparkles.rectangle.stack")
                }

            appearanceTab
                .tabItem {
                    Label("Dynamic Island", systemImage: "menubar.rectangle")
                }
        }
        .frame(width: 560, height: 500)
        .padding(16)
    }

    // MARK: - Onglet Abonnements IA

    private var subscriptionsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Choisissez les abonnements affichés dans votre Dynamic Island")
                    .font(.system(size: 13.5, weight: .semibold))
                Text("Activez ou masquez chaque fournisseur, réordonnez-les ou ajustez leur budget de tokens / chemin local.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            List {
                ForEach(store.settings.providerOrder) { provider in
                    providerRow(for: provider)
                }
                .onMove { source, destination in
                    store.settings.moveProvider(from: source, to: destination)
                    onLayoutChanged()
                }
            }
            .listStyle(.inset)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            HStack {
                Text("Astuce : glissez-déposez une ligne pour changer l'ordre des logos.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Actualiser maintenant") {
                    Task {
                        await store.refreshNow()
                        onLayoutChanged()
                    }
                }
                .controlSize(.small)
            }
        }
    }

    private func providerRow(for provider: AIProviderID) -> some View {
        let config = store.settings.configuration(for: provider)
        let snap = store.snapshots[provider]
        let isEditingDetails = expandedConfigProvider == provider

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Toggle("", isOn: Binding(
                    get: { store.settings.isEnabled(provider) },
                    set: { newValue in
                        store.settings.setEnabled(provider, newValue)
                        onLayoutChanged()
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)

                QuotaRingLogoView(
                    provider: provider,
                    remainingFraction: snap?.remainingFraction ?? 1.0,
                    diameter: 30,
                    lineWidth: 2.8
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(provider.displayName)
                            .font(.system(size: 12.5, weight: .semibold))
                        if let snap {
                            Text("\(snap.remainingPercent)% · \(snap.source.rawValue)")
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Color.primary.opacity(0.06), in: Capsule())
                        }
                    }
                    Text("\(provider.subtitle) · \(provider.defaultLocalPathDescription)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        expandedConfigProvider = isEditingDetails ? nil : provider
                    }
                } label: {
                    Image(systemName: isEditingDetails ? "chevron.up" : "gearshape")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Configurer le budget et le chemin local")
            }

            if isEditingDetails {
                VStack(alignment: .leading, spacing: 8) {
                    Divider()

                    HStack {
                        Text("Budget de tokens (fenêtre)")
                            .font(.system(size: 11.5))
                            .frame(width: 170, alignment: .leading)
                        TextField(
                            "Tokens",
                            value: Binding(
                                get: { config.windowTokenBudget },
                                set: { val in
                                    store.settings.updateConfiguration(for: provider) { $0.windowTokenBudget = max(10_000, val) }
                                }
                            ),
                            format: .number
                        )
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 120)

                        Text("Fenêtre (h)")
                            .font(.system(size: 11.5))
                        TextField(
                            "Heures",
                            value: Binding(
                                get: { config.resetWindowHours },
                                set: { val in
                                    store.settings.updateConfiguration(for: provider) { $0.resetWindowHours = max(1, val) }
                                }
                            ),
                            format: .number
                        )
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 60)
                    }

                    HStack {
                        Text("Chemin personnalisé")
                            .font(.system(size: 11.5))
                            .frame(width: 170, alignment: .leading)
                        TextField(
                            provider.defaultLocalPathDescription,
                            text: Binding(
                                get: { config.customDataPath },
                                set: { val in
                                    store.settings.updateConfiguration(for: provider) { $0.customDataPath = val }
                                }
                            )
                        )
                        .textFieldStyle(.roundedBorder)
                    }

                    HStack {
                        Toggle(
                            "Surcharge manuelle du quota",
                            isOn: Binding(
                                get: { config.manualRemainingPercent != nil },
                                set: { enabled in
                                    store.settings.updateConfiguration(for: provider) {
                                        $0.manualRemainingPercent = enabled ? (snap?.remainingPercent ?? 80) : nil
                                    }
                                    Task { await store.refreshNow() }
                                }
                            )
                        )
                        .font(.system(size: 11.5))

                        if let manual = config.manualRemainingPercent {
                            Slider(
                                value: Binding(
                                    get: { Double(manual) },
                                    set: { val in
                                        store.settings.updateConfiguration(for: provider) {
                                            $0.manualRemainingPercent = Int(val.rounded())
                                        }
                                        Task { await store.refreshNow() }
                                    }
                                ),
                                in: 0...100,
                                step: 1
                            )
                            Text("\(manual)%")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .frame(width: 38, alignment: .trailing)
                        }
                    }
                }
                .padding(.leading, 36)
                .padding(.bottom, 4)
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Onglet Comportement Dynamic Island

    private var appearanceTab: some View {
        Form {
            Section("Position et interaction") {
                Picker("Emplacement", selection: Binding(
                    get: { store.settings.placement },
                    set: {
                        store.settings.placement = $0
                        onLayoutChanged()
                    }
                )) {
                    ForEach(IslandPlacement.allCases) { placement in
                        Text(placement.title).tag(placement)
                    }
                }

                Toggle("Déplier automatiquement au survol", isOn: Binding(
                    get: { store.settings.hoverToExpand },
                    set: { store.settings.hoverToExpand = $0 }
                ))

                Toggle("Afficher le % à côté des logos en mode replié", isOn: Binding(
                    get: { store.settings.showPercentInCollapsed },
                    set: {
                        store.settings.showPercentInCollapsed = $0
                        onLayoutChanged()
                    }
                ))
            }

            Section("Synchronisation & Données") {
                Picker("Fréquence d'actualisation", selection: Binding(
                    get: { store.settings.refreshIntervalSeconds },
                    set: {
                        store.settings.refreshIntervalSeconds = $0
                        store.startAutoRefresh()
                    }
                )) {
                    Text("Toutes les 30 secondes").tag(30)
                    Text("Toutes les minutes").tag(60)
                    Text("Toutes les 5 minutes").tag(300)
                }

                Toggle("Afficher des données de démo si aucun log local n'est trouvé", isOn: Binding(
                    get: { store.settings.useDemoDataWhenEmpty },
                    set: {
                        store.settings.useDemoDataWhenEmpty = $0
                        Task { await store.refreshNow() }
                    }
                ))

                Toggle("Forcer le mode démonstration (prévisualisation complète)", isOn: Binding(
                    get: { store.settings.forceDemoMode },
                    set: {
                        store.settings.forceDemoMode = $0
                        Task { await store.refreshNow() }
                    }
                ))
            }

            Section("Système") {
                Toggle("Lancer QuotaIsland au démarrage de macOS", isOn: Binding(
                    get: { store.settings.launchAtLogin },
                    set: { newValue in
                        store.settings.launchAtLogin = newValue
                        updateLaunchAtLogin(enabled: newValue)
                    }
                ))
            }
        }
        .formStyle(.grouped)
    }

    private func updateLaunchAtLogin(enabled: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                // Ignore si lancé via `swift run` hors bundle `.app`
            }
        }
    }
}
