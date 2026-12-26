import Foundation
import SwiftUI

/// Identifiants des abonnements / fournisseurs IA supportés.
public enum AIProviderID: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case geminiAGY = "gemini_agy"
    case mistralVibe = "mistral_vibe"
    case codex = "codex"
    case openCode = "opencode"
    case claudeCode = "claude_code"
    case cursor = "cursor"
    case copilot = "copilot"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .geminiAGY: return "Gemini (AGY)"
        case .mistralVibe: return "Mistral Vibe"
        case .codex: return "Codex"
        case .openCode: return "OpenCode"
        case .claudeCode: return "Claude Code"
        case .cursor: return "Cursor"
        case .copilot: return "Copilot"
        }
    }

    public var shortName: String {
        switch self {
        case .geminiAGY: return "AGY"
        case .mistralVibe: return "Mistral"
        case .codex: return "Codex"
        case .openCode: return "OpenCode"
        case .claudeCode: return "Claude"
        case .cursor: return "Cursor"
        case .copilot: return "Copilot"
        }
    }

    public var subtitle: String {
        switch self {
        case .geminiAGY: return "Google Antigravity CLI"
        case .mistralVibe: return "Mistral Vibe CLI / Le Chat"
        case .codex: return "OpenAI Codex CLI"
        case .openCode: return "OpenCode SQLite & CLI"
        case .claudeCode: return "Anthropic Claude Code"
        case .cursor: return "Cursor IDE"
        case .copilot: return "GitHub Copilot"
        }
    }

    /// Indique si le fournisseur est activé par défaut au premier lancement.
    public var enabledByDefault: Bool {
        switch self {
        case .geminiAGY, .mistralVibe, .codex, .openCode:
            return true
        case .claudeCode, .cursor, .copilot:
            return false
        }
    }

    /// Budget de tokens par défaut (fenêtre de 5h) utilisé quand le fournisseur
    /// n'expose pas de pourcentage de quota serveur direct.
    public var defaultWindowTokenBudget: Int {
        switch self {
        case .geminiAGY: return 4_000_000
        case .mistralVibe: return 2_500_000
        case .codex: return 3_000_000
        case .openCode: return 3_500_000
        case .claudeCode: return 3_000_000
        case .cursor: return 2_000_000
        case .copilot: return 1_500_000
        }
    }

    /// Fenêtre de réinitialisation par défaut en heures.
    public var defaultResetWindowHours: Int {
        switch self {
        case .geminiAGY, .codex, .claudeCode:
            return 5
        case .mistralVibe, .openCode:
            return 24
        case .cursor, .copilot:
            return 24 * 30
        }
    }

    /// Couleurs principales de la marque pour les anneaux et graphiques.
    public var gradientColors: [Color] {
        switch self {
        case .geminiAGY:
            return [Color(red: 0.28, green: 0.56, blue: 1.0), Color(red: 0.62, green: 0.42, blue: 1.0)]
        case .mistralVibe:
            return [Color(red: 1.0, green: 0.72, blue: 0.14), Color(red: 0.96, green: 0.34, blue: 0.15)]
        case .codex:
            return [Color(red: 0.10, green: 0.80, blue: 0.58), Color(red: 0.08, green: 0.60, blue: 0.72)]
        case .openCode:
            return [Color(red: 0.48, green: 0.45, blue: 1.0), Color(red: 0.22, green: 0.78, blue: 0.98)]
        case .claudeCode:
            return [Color(red: 0.89, green: 0.49, blue: 0.33), Color(red: 0.96, green: 0.68, blue: 0.42)]
        case .cursor:
            return [Color(red: 0.58, green: 0.72, blue: 0.96), Color(red: 0.36, green: 0.45, blue: 0.88)]
        case .copilot:
            return [Color(red: 0.66, green: 0.42, blue: 0.98), Color(red: 0.32, green: 0.58, blue: 1.0)]
        }
    }

    public var primaryColor: Color {
        gradientColors.first ?? .accentColor
    }

    /// Chemin local par défaut surveillé sur macOS.
    public var defaultLocalPathDescription: String {
        switch self {
        case .geminiAGY: return "agy usage --json & ~/.gemini/"
        case .mistralVibe: return "~/.vibe/logs/session/"
        case .codex: return "~/.codex/sessions/"
        case .openCode: return "~/.local/share/opencode/opencode.db"
        case .claudeCode: return "~/.claude/projects/"
        case .cursor: return "~/Library/Application Support/Cursor/"
        case .copilot: return "~/.config/github-copilot/"
        }
    }
}
