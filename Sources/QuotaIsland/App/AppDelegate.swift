import AppKit
import SwiftUI

/// Délégué principal de l'application macOS (LSUIElement) :
/// - Crée l'icône dynamique dans la barre de menus (`NSStatusItem`)
/// - Lance et synchronise la Dynamic Island flottante (`DynamicIslandController`)
/// - Gère l'ouverture des fenêtres « Consommation de tokens » et « Réglages »
@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    public let store = QuotaStore()

    private var statusItem: NSStatusItem?
    private var islandController: DynamicIslandController?
    private var analyticsWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var statusIconObservationTask: Task<Void, Never>?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        // Application résidant dans la barre de menus sans icône dans le Dock
        NSApp.setActivationPolicy(.accessory)

        setupStatusBarItem()
        setupDynamicIsland()

        store.startAutoRefresh()
        startStatusBarSyncLoop()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        statusIconObservationTask?.cancel()
        store.stopAutoRefresh()
        islandController?.hide()
    }

    // MARK: - Barre de menus (Status Bar)

    private func setupStatusBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.target = self
            button.action = #selector(handleStatusBarClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "QuotaIsland — Quotas IA & Tokens (clic gauche : Dynamic Island · clic droit : menu)"
        }
        statusItem = item
        updateStatusBarAppearance()
    }

    @objc private func handleStatusBarClick(_ sender: Any?) {
        guard let event = NSApp.currentEvent else {
            islandController?.toggleExpandedFromStatusBar()
            return
        }

        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showContextMenu()
        } else {
            islandController?.toggleExpandedFromStatusBar()
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()

        let header = NSMenuItem(title: "QuotaIsland — Abonnements IA", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        for snap in store.enabledSnapshots {
            let line = NSMenuItem(
                title: "\(snap.provider.displayName) : \(snap.remainingPercent)% (\(snap.primaryWindowLabel))",
                action: #selector(openAnalyticsFromMenu),
                keyEquivalent: ""
            )
            line.target = self
            menu.addItem(line)
        }

        menu.addItem(.separator())

        let toggleIsland = NSMenuItem(
            title: "Déplier / Replier la Dynamic Island",
            action: #selector(toggleIslandFromMenu),
            keyEquivalent: "i"
        )
        toggleIsland.target = self
        menu.addItem(toggleIsland)

        let analyticsItem = NSMenuItem(
            title: "Voir les tokens utilisés (24h · 7j · 30j · 1 an)…",
            action: #selector(openAnalyticsFromMenu),
            keyEquivalent: "t"
        )
        analyticsItem.target = self
        menu.addItem(analyticsItem)

        let settingsItem = NSMenuItem(
            title: "Gérer mes abonnements & réglages…",
            action: #selector(openSettingsFromMenu),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        let refreshItem = NSMenuItem(
            title: "Actualiser maintenant",
            action: #selector(refreshFromMenu),
            keyEquivalent: "r"
        )
        refreshItem.target = self
        menu.addItem(refreshItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quitter QuotaIsland",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        menu.addItem(quitItem)

        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        statusItem?.menu = nil
    }

    @objc private func toggleIslandFromMenu() {
        islandController?.toggleExpandedFromStatusBar()
    }

    @objc private func openAnalyticsFromMenu() {
        openAnalyticsWindow(provider: nil)
    }

    @objc private func openSettingsFromMenu() {
        openSettingsWindow()
    }

    @objc private func refreshFromMenu() {
        Task {
            await store.refreshNow()
            updateStatusBarAppearance()
            islandController?.refreshView()
        }
    }

    /// Dessine une icône vectorielle nette dans la barre de menus : anneau circulaire du plus faible quota actif + %.
    private func updateStatusBarAppearance() {
        guard let button = statusItem?.button else { return }
        let fraction = store.lowestRemainingFraction
        let pct = Int((fraction * 100.0).rounded())

        button.image = renderStatusRingImage(fraction: fraction)
        button.imagePosition = .imageLeading
        button.title = " \(pct)%"
        button.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
    }

    private func renderStatusRingImage(fraction: Double) -> NSImage {
        let size = NSSize(width: 16, height: 16)
        let image = NSImage(size: size, flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let radius: CGFloat = 5.8
            let lineWidth: CGFloat = 2.0

            // Piste de fond
            let track = NSBezierPath()
            track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
            track.lineWidth = lineWidth
            NSColor.labelColor.withAlphaComponent(0.24).setStroke()
            track.stroke()

            // Arc actif (100% plein en haut à 90°, diminue dans le sens horaire)
            let clamped = min(1.0, max(0.0, fraction))
            if clamped > 0.005 {
                let startAngle: CGFloat = 90
                let endAngle: CGFloat = 90 - CGFloat(clamped) * 360
                let arc = NSBezierPath()
                arc.appendArc(withCenter: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: true)
                arc.lineWidth = lineWidth
                arc.lineCapStyle = .round

                let strokeColor: NSColor
                if clamped <= 0.15 {
                    strokeColor = NSColor.systemRed
                } else if clamped <= 0.30 {
                    strokeColor = NSColor.systemOrange
                } else {
                    strokeColor = NSColor.labelColor
                }
                strokeColor.setStroke()
                arc.stroke()
            }

            // Point central discret
            let dotRect = NSRect(x: center.x - 1.5, y: center.y - 1.5, width: 3, height: 3)
            NSColor.labelColor.withAlphaComponent(0.85).setFill()
            NSBezierPath(ovalIn: dotRect).fill()

            return true
        }
        image.isTemplate = fraction > 0.30
        return image
    }

    private func startStatusBarSyncLoop() {
        statusIconObservationTask?.cancel()
        statusIconObservationTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, let self else { break }
                self.updateStatusBarAppearance()
                self.islandController?.refreshView()
            }
        }
    }

    // MARK: - Dynamic Island

    private func setupDynamicIsland() {
        let controller = DynamicIslandController(
            store: store,
            statusButton: statusItem?.button,
            onOpenAnalytics: { [weak self] provider in
                self?.openAnalyticsWindow(provider: provider)
            },
            onOpenSettings: { [weak self] in
                self?.openSettingsWindow()
            }
        )
        islandController = controller
        controller.show()
    }

    // MARK: - Fenêtre Consommation de tokens

    public func openAnalyticsWindow(provider: AIProviderID?) {
        let contentView = TokenAnalyticsView(store: store, initialProvider: provider)

        if let window = analyticsWindow {
            window.contentView = NSHostingView(rootView: contentView)
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "QuotaIsland — Tokens utilisés"
        window.center()
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = false
        window.contentView = NSHostingView(rootView: contentView)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        analyticsWindow = window
    }

    // MARK: - Fenêtre Réglages & Abonnements

    public func openSettingsWindow() {
        let contentView = SettingsView(store: store) { [weak self] in
            self?.updateStatusBarAppearance()
            self?.islandController?.refreshView()
        }

        if let window = settingsWindow {
            window.contentView = NSHostingView(rootView: contentView)
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 520),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "QuotaIsland — Abonnements & Réglages"
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: contentView)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow = window
    }

    public func refreshAllUI() {
        updateStatusBarAppearance()
        islandController?.refreshView()
    }
}
