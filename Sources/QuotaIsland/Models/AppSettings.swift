import Foundation
import Observation

/// Position d'ancrage de la Dynamic Island sur l'écran macOS.
public enum IslandPlacement: String, CaseIterable, Identifiable, Codable, Sendable {
    case topCenterNotch = "notch"
    case underStatusItem = "status_item"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .topCenterNotch: return "Encoche / Centre haut (Dynamic Island)"
        case .underStatusItem: return "Sous l'icône de la barre de menus"
        }
    }
}

/// Configuration personnalisée d'un abonnement IA.
public struct ProviderConfiguration: Codable, Hashable, Sendable {
    public var isEnabled: Bool
    /// Budget de tokens par fenêtre utilisé en fallback si aucun % serveur n'est fourni.
    public var windowTokenBudget: Int
    /// Durée de la fenêtre de réinitialisation en heures.
    public var resetWindowHours: Int
    /// Chemin personnalisé optionnel vers les logs / la base de données.
    public var customDataPath: String
    /// Surcharge manuelle optionnelle du quota restant (0...100), nil = automatique.
    public var manualRemainingPercent: Int?

    public init(provider: AIProviderID) {
        self.isEnabled = provider.enabledByDefault
        self.windowTokenBudget = provider.defaultWindowTokenBudget
        self.resetWindowHours = provider.defaultResetWindowHours
        self.customDataPath = ""
        self.manualRemainingPercent = nil
    }
}

/// Préférences persistées dans `UserDefaults`.
@MainActor
@Observable
public final class AppSettings {
    private enum Keys {
        static let providerOrder = "quotaIsland.providerOrder"
        static let providerConfigs = "quotaIsland.providerConfigs"
        static let placement = "quotaIsland.placement"
        static let hoverToExpand = "quotaIsland.hoverToExpand"
        static let showPercentInCollapsed = "quotaIsland.showPercentInCollapsed"
        static let refreshIntervalSeconds = "quotaIsland.refreshIntervalSeconds"
        static let useDemoDataWhenEmpty = "quotaIsland.useDemoDataWhenEmpty"
        static let forceDemoMode = "quotaIsland.forceDemoMode"
        static let launchAtLogin = "quotaIsland.launchAtLogin"
    }

    private let defaults: UserDefaults

    public var providerOrder: [AIProviderID] {
        didSet { saveProviderOrder() }
    }

    public var providerConfigs: [AIProviderID: ProviderConfiguration] {
        didSet { saveProviderConfigs() }
    }

    public var placement: IslandPlacement {
        didSet { defaults.set(placement.rawValue, forKey: Keys.placement) }
    }

    public var hoverToExpand: Bool {
        didSet { defaults.set(hoverToExpand, forKey: Keys.hoverToExpand) }
    }

    public var showPercentInCollapsed: Bool {
        didSet { defaults.set(showPercentInCollapsed, forKey: Keys.showPercentInCollapsed) }
    }

    public var refreshIntervalSeconds: Int {
        didSet { defaults.set(refreshIntervalSeconds, forKey: Keys.refreshIntervalSeconds) }
    }

    /// Affiche automatiquement des données de démonstration réalistes si aucun log local n'est détecté.
    public var useDemoDataWhenEmpty: Bool {
        didSet { defaults.set(useDemoDataWhenEmpty, forKey: Keys.useDemoDataWhenEmpty) }
    }

    /// Force le mode démonstration pour prévisualiser l'interface avec tous les fournisseurs.
    public var forceDemoMode: Bool {
        didSet { defaults.set(forceDemoMode, forKey: Keys.forceDemoMode) }
    }

    public var launchAtLogin: Bool {
        didSet { defaults.set(launchAtLogin, forKey: Keys.launchAtLogin) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let data = defaults.data(forKey: Keys.providerOrder),
           let decoded = try? JSONDecoder().decode([AIProviderID].self, from: data) {
            var merged = decoded
            for provider in AIProviderID.allCases where !merged.contains(provider) {
                merged.append(provider)
            }
            self.providerOrder = merged
        } else {
            self.providerOrder = AIProviderID.allCases
        }

        if let data = defaults.data(forKey: Keys.providerConfigs),
           let decoded = try? JSONDecoder().decode([String: ProviderConfiguration].self, from: data) {
            var mapped: [AIProviderID: ProviderConfiguration] = [:]
            for provider in AIProviderID.allCases {
                mapped[provider] = decoded[provider.rawValue] ?? ProviderConfiguration(provider: provider)
            }
            self.providerConfigs = mapped
        } else {
            var initial: [AIProviderID: ProviderConfiguration] = [:]
            for provider in AIProviderID.allCases {
                initial[provider] = ProviderConfiguration(provider: provider)
            }
            self.providerConfigs = initial
        }

        if let rawPlacement = defaults.string(forKey: Keys.placement),
           let decodedPlacement = IslandPlacement(rawValue: rawPlacement) {
            self.placement = decodedPlacement
        } else {
            self.placement = .topCenterNotch
        }

        self.hoverToExpand = defaults.object(forKey: Keys.hoverToExpand) as? Bool ?? true
        self.showPercentInCollapsed = defaults.object(forKey: Keys.showPercentInCollapsed) as? Bool ?? false
        self.refreshIntervalSeconds = defaults.object(forKey: Keys.refreshIntervalSeconds) as? Int ?? 60
        self.useDemoDataWhenEmpty = defaults.object(forKey: Keys.useDemoDataWhenEmpty) as? Bool ?? true
        self.forceDemoMode = defaults.object(forKey: Keys.forceDemoMode) as? Bool ?? false
        self.launchAtLogin = defaults.object(forKey: Keys.launchAtLogin) as? Bool ?? false
    }

    public var enabledProviders: [AIProviderID] {
        providerOrder.filter { isEnabled($0) }
    }

    public func isEnabled(_ provider: AIProviderID) -> Bool {
        providerConfigs[provider]?.isEnabled ?? provider.enabledByDefault
    }

    public func setEnabled(_ provider: AIProviderID, _ enabled: Bool) {
        var config = providerConfigs[provider] ?? ProviderConfiguration(provider: provider)
        config.isEnabled = enabled
        providerConfigs[provider] = config
    }

    public func configuration(for provider: AIProviderID) -> ProviderConfiguration {
        providerConfigs[provider] ?? ProviderConfiguration(provider: provider)
    }

    public func updateConfiguration(for provider: AIProviderID, _ mutate: (inout ProviderConfiguration) -> Void) {
        var config = configuration(for: provider)
        mutate(&config)
        providerConfigs[provider] = config
    }

    public func moveProvider(from source: IndexSet, to destination: Int) {
        var updated = providerOrder
        updated.move(fromOffsets: source, toOffset: destination)
        providerOrder = updated
    }

    private func saveProviderOrder() {
        if let data = try? JSONEncoder().encode(providerOrder) {
            defaults.set(data, forKey: Keys.providerOrder)
        }
    }

    private func saveProviderConfigs() {
        let keyed = Dictionary(uniqueKeysWithValues: providerConfigs.map { ($0.key.rawValue, $0.value) })
        if let data = try? JSONEncoder().encode(keyed) {
            defaults.set(data, forKey: Keys.providerConfigs)
        }
    }
}
