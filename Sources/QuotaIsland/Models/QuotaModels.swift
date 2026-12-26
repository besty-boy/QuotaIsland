import Foundation

/// Périodes d'analyse disponibles dans la fenêtre des tokens utilisés.
public enum TokenTimeRange: String, CaseIterable, Identifiable, Codable, Sendable {
    case day24h = "24h"
    case week7d = "7j"
    case month30d = "30j"
    case year1y = "1 an"

    public var id: String { rawValue }

    public var title: String { rawValue }

    public var fullDescription: String {
        switch self {
        case .day24h: return "Dernières 24 heures"
        case .week7d: return "7 derniers jours"
        case .month30d: return "30 derniers jours"
        case .year1y: return "12 derniers mois"
        }
    }

    /// Date de début de la fenêtre relative à `now`.
    public func startDate(from now: Date = Date()) -> Date {
        let calendar = Calendar.current
        switch self {
        case .day24h:
            return now.addingTimeInterval(-24 * 3600)
        case .week7d:
            return calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(-7 * 86400)
        case .month30d:
            return calendar.date(byAdding: .day, value: -29, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(-30 * 86400)
        case .year1y:
            let startOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
            return calendar.date(byAdding: .month, value: -11, to: startOfMonth) ?? now.addingTimeInterval(-365 * 86400)
        }
    }

    public var bucketUnit: Calendar.Component {
        switch self {
        case .day24h: return .hour
        case .week7d, .month30d: return .day
        case .year1y: return .month
        }
    }
}

/// Événement individuel de consommation de tokens horodaté.
public struct TokenUsageEvent: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let provider: AIProviderID
    public let timestamp: Date
    public let model: String
    public let inputTokens: Int
    public let outputTokens: Int
    public let cachedTokens: Int
    public let reasoningTokens: Int

    public init(
        id: String = UUID().uuidString,
        provider: AIProviderID,
        timestamp: Date,
        model: String,
        inputTokens: Int,
        outputTokens: Int,
        cachedTokens: Int = 0,
        reasoningTokens: Int = 0
    ) {
        self.id = id
        self.provider = provider
        self.timestamp = timestamp
        self.model = model
        self.inputTokens = max(0, inputTokens)
        self.outputTokens = max(0, outputTokens)
        self.cachedTokens = max(0, cachedTokens)
        self.reasoningTokens = max(0, reasoningTokens)
    }

    public var totalTokens: Int {
        inputTokens + outputTokens + cachedTokens + reasoningTokens
    }
}

/// Source de la donnée de quota affichée pour un fournisseur.
public enum QuotaDataSource: String, Codable, Sendable {
    case liveCLI = "CLI / API"
    case localLogs = "Logs locaux"
    case sqliteDB = "Base SQLite"
    case manualBudget = "Budget estimé"
    case demo = "Démo"
    case unavailable = "Non détecté"
}

/// Fenêtre de quota secondaire ou détaillée (ex: fenêtre 5h et fenêtre hebdomadaire).
public struct QuotaWindow: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let label: String
    /// Fraction restante entre 0.0 (vide) et 1.0 (plein à 100%).
    public let remainingFraction: Double
    public let resetsAt: Date?

    public init(id: String = UUID().uuidString, label: String, remainingFraction: Double, resetsAt: Date? = nil) {
        self.id = id
        self.label = label
        self.remainingFraction = min(1.0, max(0.0, remainingFraction))
        self.resetsAt = resetsAt
    }

    public var remainingPercent: Int {
        Int((remainingFraction * 100.0).rounded())
    }
}

/// État instantané du quota et des statistiques d'un abonnement IA.
public struct ProviderQuotaSnapshot: Identifiable, Hashable, Sendable {
    public var id: AIProviderID { provider }
    public let provider: AIProviderID
    /// Fraction de quota restante : 1.0 = 100% plein, 0.0 = épuisé.
    public let remainingFraction: Double
    public let primaryWindowLabel: String
    public let resetsAt: Date?
    public let secondaryWindows: [QuotaWindow]
    public let source: QuotaDataSource
    public let lastUpdated: Date
    public let activeModel: String?
    public let statusMessage: String?

    public init(
        provider: AIProviderID,
        remainingFraction: Double,
        primaryWindowLabel: String,
        resetsAt: Date? = nil,
        secondaryWindows: [QuotaWindow] = [],
        source: QuotaDataSource,
        lastUpdated: Date = Date(),
        activeModel: String? = nil,
        statusMessage: String? = nil
    ) {
        self.provider = provider
        self.remainingFraction = min(1.0, max(0.0, remainingFraction))
        self.primaryWindowLabel = primaryWindowLabel
        self.resetsAt = resetsAt
        self.secondaryWindows = secondaryWindows
        self.source = source
        self.lastUpdated = lastUpdated
        self.activeModel = activeModel
        self.statusMessage = statusMessage
    }

    public var remainingPercent: Int {
        Int((remainingFraction * 100.0).rounded())
    }

    public var resetCountdownText: String? {
        guard let resetsAt else { return nil }
        let interval = resetsAt.timeIntervalSinceNow
        if interval <= 60 { return "Réinit. imminente" }
        let hours = Int(interval) / 3600
        let minutes = (Int(interval) % 3600) / 60
        if hours >= 24 {
            let days = hours / 24
            let remHours = hours % 24
            return "Réinit. \(days)j \(remHours)h"
        } else if hours > 0 {
            return "Réinit. \(hours)h \(minutes)m"
        } else {
            return "Réinit. \(minutes)m"
        }
    }
}

/// Agrégat de tokens sur une période donnée.
public struct TokenBreakdown: Hashable, Sendable {
    public let inputTokens: Int
    public let outputTokens: Int
    public let cachedTokens: Int
    public let reasoningTokens: Int
    public let eventCount: Int

    public init(
        inputTokens: Int = 0,
        outputTokens: Int = 0,
        cachedTokens: Int = 0,
        reasoningTokens: Int = 0,
        eventCount: Int = 0
    ) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cachedTokens = cachedTokens
        self.reasoningTokens = reasoningTokens
        self.eventCount = eventCount
    }

    public var totalTokens: Int {
        inputTokens + outputTokens + cachedTokens + reasoningTokens
    }

    public static let zero = TokenBreakdown()
}

/// Point de données pour les graphiques Swift Charts.
public struct TokenChartPoint: Identifiable, Hashable, Sendable {
    public let id: String
    public let date: Date
    public let provider: AIProviderID
    public let tokens: Int

    public init(date: Date, provider: AIProviderID, tokens: Int) {
        self.id = "\(provider.rawValue)-\(Int(date.timeIntervalSince1970))"
        self.date = date
        self.provider = provider
        self.tokens = tokens
    }
}

/// Résumé d'utilisation par modèle dans la fenêtre d'analyse.
public struct ModelUsageSummary: Identifiable, Hashable, Sendable {
    public var id: String { "\(provider.rawValue):\(model)" }
    public let provider: AIProviderID
    public let model: String
    public let breakdown: TokenBreakdown
}

/// Formatage compact et lisible des nombres de tokens (français).
public enum TokenFormatter {
    public static func compact(_ count: Int) -> String {
        let absCount = Double(abs(count))
        let sign = count < 0 ? "-" : ""
        switch absCount {
        case 1_000_000_000...:
            return String(format: "%@%.2f Md", sign, absCount / 1_000_000_000)
        case 1_000_000...:
            return String(format: "%@%.2f M", sign, absCount / 1_000_000)
        case 1_000...:
            return String(format: "%@%.1f k", sign, absCount / 1_000)
        default:
            return "\(count)"
        }
    }

    public static func grouped(_ count: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: count)) ?? "\(count)"
    }
}
