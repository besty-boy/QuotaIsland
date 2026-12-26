# QuotaIsland

Application **macOS native en Swift / SwiftUI + AppKit** qui vit dans la barre de menus (`LSUIElement`) et se déploie au survol façon **Dynamic Island** pour afficher en temps réel les quotas de vos abonnements IA et votre consommation de tokens.

## Fonctionnalités

- **Dynamic Island dans la barre de menus / encoche** :
  - Repliée par défaut en pilule compacte affichant les logos de vos abonnements IA sélectionnés.
  - **Déploiement fluide au survol** (avec possibilité d'ancrer sous l'icône Status Bar ou en haut au centre sur l'encoche du MacBook, et bouton épingle).
- **Logos vectoriels + anneau circulaire de quota (100% → 0%)** :
  - Chaque logo est entouré d'un anneau circulaire plein à **100%** lorsque le quota est plein et qui diminue progressivement au fil de la consommation (passage à l'orange sous 30%, rouge sous 15%).
- **Abonnements IA personnalisables** (activables / désactivables et réordonnables par glisser-déposer dans **Réglages → Abonnements IA**) :
  - **Gemini (via AGY / Google Antigravity)** : interroge `agy usage --json` + scanne les logs locaux `~/.gemini/`.
  - **Mistral Vibe** : scanne les sessions locales `~/.vibe/logs/session/`.
  - **Codex (OpenAI)** : lit `~/.codex/sessions/**/rollout-*.jsonl` (deltas exacts `total_token_usage` + fenêtres `rate_limits` 5h et 7j).
  - **OpenCode** : lit en lecture seule la base SQLite `~/.local/share/opencode/opencode.db` (et repli JSON historique).
  - **Bonus inclus** : **Claude Code** (`~/.claude/projects/`), **Cursor**, **GitHub Copilot** (avec budget de fenêtre ou quota manuel configurable).
- **Fenêtre « Consommation de tokens »** :
  - Sélecteur de période **24h**, **7j**, **30j** et **1 an**.
  - Graphique interactif natif **Swift Charts** (par heure / jour / mois), KPI Entrée / Sortie / Cache & Pensée, détail par abonnement et classement par modèle.
- **Mode Démo automatique** : si aucun log local n'est présent lors du premier test, l'app affiche automatiquement des données réalistes (désactivable dans les Réglages).

## Prérequis

- macOS 14.0 (Sonoma) ou supérieur
- Xcode 15.3+ / Swift 5.10+ (zéro dépendance externe)

## Installation en 1 ligne sur macOS

Ouvrez le **Terminal** sur votre Mac et exécutez :

```bash
curl -fsSL https://raw.githubusercontent.com/besty-boy/QuotaIsland/main/scripts/install.sh | bash
```

Le script télécharge le dépôt, compile `QuotaIsland.app` en mode Release, l'installe dans `/Applications/` et lance l'application dans votre barre de menus.

## Lancer ou compiler manuellement sur votre Mac

### 1. Lancer directement depuis le terminal
```bash
cd QuotaIsland
swift run
```

### 2. Ouvrir dans Xcode
```bash
open Package.swift
```

### 3. Générer le bundle `QuotaIsland.app` et l'installer
```bash
chmod +x scripts/build-app.sh
./scripts/build-app.sh
cp -R dist/QuotaIsland.app /Applications/
open /Applications/QuotaIsland.app
```

## Architecture du projet

```text
QuotaIsland/
├── Package.swift
├── scripts/build-app.sh
└── Sources/QuotaIsland/
    ├── App/
    │   ├── QuotaIslandApp.swift          # Point d'entrée SwiftUI
    │   └── AppDelegate.swift             # NSStatusItem, menu contextuel, fenêtres
    ├── Models/
    │   ├── AIProvider.swift              # Abonnements IA, couleurs, chemins
    │   ├── QuotaModels.swift             # Quotas, périodes 24h/7j/30j/1 an, tokens
    │   └── AppSettings.swift             # Préférences persistées (UserDefaults)
    ├── Services/
    │   ├── UsageCollector.swift          # Protocole & helpers CLI/fichiers/budgets
    │   ├── QuotaStore.swift              # Orchestration async & agrégations temporelles
    │   ├── DemoDataGenerator.swift       # Données de prévisualisation sur 12 mois
    │   └── Providers/                    # Collecteurs AGY, Mistral Vibe, Codex, OpenCode, Claude...
    ├── Windowing/
    │   ├── DynamicIslandController.swift # NSPanel flottant + détection de survol
    │   └── NotchShape.swift              # Forme concave Dynamic Island
    └── Views/
        ├── ProviderLogoView.swift        # Logos vectoriels SwiftUI
        ├── QuotaRingView.swift           # Anneau circulaire 100% → 0%
        ├── DynamicIslandView.swift       # UI repliée & dépliée
        ├── TokenAnalyticsView.swift      # Fenêtre tokens (24h, 7j, 30j, 1 an)
        └── SettingsView.swift            # Choix des abos, budgets, placement
```
