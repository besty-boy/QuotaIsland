import AppKit
import QuartzCore
import SwiftUI

/// Panneau flottant non-activant qui reste au-dessus de la barre de menus (style Dynamic Island).
final class DynamicIslandPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        ignoresMouseEvents = false
        collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Contrôleur qui gère la fenêtre Dynamic Island, son placement (encoche/centre haut ou sous la Status Bar),
/// et le déploiement fluide au survol de la souris (avec hystérésis anti-clignotement).
@MainActor
public final class DynamicIslandController {
    private let store: QuotaStore
    private let onOpenAnalytics: (AIProviderID?) -> Void
    private let onOpenSettings: () -> Void
    private weak var statusButton: NSStatusBarButton?

    private var panel: DynamicIslandPanel?
    private var hostingView: NSHostingView<DynamicIslandView>?

    private var isExpanded = false
    private var isPinned = false
    private var collapseWorkItem: DispatchWorkItem?
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var screenObserver: NSObjectProtocol?

    public init(
        store: QuotaStore,
        statusButton: NSStatusBarButton?,
        onOpenAnalytics: @escaping (AIProviderID?) -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.store = store
        self.statusButton = statusButton
        self.onOpenAnalytics = onOpenAnalytics
        self.onOpenSettings = onOpenSettings
    }

    public func show() {
        if panel == nil {
            createPanel()
        }
        updateLayout(animated: false)
        panel?.orderFrontRegardless()
        installMouseMonitors()
        installScreenObserver()
    }

    public func hide() {
        removeMouseMonitors()
        panel?.orderOut(nil)
    }

    public func updateStatusButton(_ button: NSStatusBarButton?) {
        self.statusButton = button
        updateLayout(animated: false)
    }

    public func toggleExpandedFromStatusBar() {
        if isExpanded && isPinned {
            isPinned = false
            setExpanded(false)
        } else {
            isPinned = true
            setExpanded(true)
        }
    }

    public func refreshView() {
        updateHostingRootView()
        updateLayout(animated: true)
    }

    // MARK: - Création du panneau

    private func createPanel() {
        let initialFrame = computeFrame(expanded: false)
        let panel = DynamicIslandPanel(contentRect: initialFrame)
        let rootView = makeRootView()
        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = NSRect(origin: .zero, size: initialFrame.size)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting

        self.panel = panel
        self.hostingView = hosting
    }

    private func makeRootView() -> DynamicIslandView {
        let isTopFlush = store.settings.placement == .topCenterNotch
        return DynamicIslandView(
            store: store,
            isExpanded: isExpanded,
            isTopFlush: isTopFlush,
            isPinned: isPinned,
            onOpenAnalytics: { [weak self] provider in
                self?.isPinned = false
                self?.setExpanded(false)
                self?.onOpenAnalytics(provider)
            },
            onOpenSettings: { [weak self] in
                self?.isPinned = false
                self?.setExpanded(false)
                self?.onOpenSettings()
            },
            onTogglePin: { [weak self] in
                guard let self else { return }
                self.isPinned.toggle()
                if !self.isPinned {
                    self.scheduleCollapseIfOutside()
                } else {
                    self.updateHostingRootView()
                }
            }
        )
    }

    private func updateHostingRootView() {
        hostingView?.rootView = makeRootView()
    }

    // MARK: - Géométrie & Animation

    private func computeFrame(expanded: Bool) -> NSRect {
        guard let screen = targetScreen() else {
            return NSRect(x: 400, y: 800, width: 320, height: 36)
        }
        let screenFrame = screen.frame
        let enabledCount = max(1, store.settings.enabledProviders.count)

        let collapsedItemWidth: CGFloat = store.settings.showPercentInCollapsed ? 56 : 30
        let collapsedWidth = max(124, CGFloat(enabledCount) * collapsedItemWidth + 46)
        let collapsedHeight: CGFloat = 36

        let cols = min(enabledCount, 4)
        let rows = Int(ceil(Double(enabledCount) / 4.0))
        let expandedWidth = max(360, min(620, CGFloat(cols) * 142 + 64))
        let expandedHeight = CGFloat(rows) * 134 + 106

        let width = expanded ? expandedWidth : collapsedWidth
        let height = expanded ? expandedHeight : collapsedHeight

        switch store.settings.placement {
        case .topCenterNotch:
            let x = screenFrame.midX - width / 2.0
            let y = screenFrame.maxY - height
            return NSRect(x: round(x), y: round(y), width: round(width), height: round(height))

        case .underStatusItem:
            let menuBarBottom = screen.visibleFrame.maxY
            var centerX = screenFrame.maxX - width / 2.0 - 16
            if let statusWindow = statusButton?.window {
                centerX = statusWindow.frame.midX
            }
            let minX = screenFrame.minX + 12
            let maxX = screenFrame.maxX - width - 12
            let clampedX = min(max(centerX - width / 2.0, minX), maxX)
            let y = menuBarBottom - height - 4
            return NSRect(x: round(clampedX), y: round(y), width: round(width), height: round(height))
        }
    }

    private func targetScreen() -> NSScreen? {
        if let statusScreen = statusButton?.window?.screen {
            return statusScreen
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    private func setExpanded(_ expanded: Bool) {
        guard isExpanded != expanded else { return }
        collapseWorkItem?.cancel()
        collapseWorkItem = nil
        isExpanded = expanded
        updateHostingRootView()
        updateLayout(animated: true)
    }

    private func updateLayout(animated: Bool) {
        guard let panel else { return }
        let targetFrame = computeFrame(expanded: isExpanded)
        guard panel.frame != targetFrame else { return }
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.28
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(targetFrame, display: true)
            }
        } else {
            panel.setFrame(targetFrame, display: true)
        }
    }

    // MARK: - Détection de survol (Hover-to-Expand)

    private func installMouseMonitors() {
        removeMouseMonitors()

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            Task { @MainActor in
                self?.handleMouseLocation(NSEvent.mouseLocation)
            }
        }

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            Task { @MainActor in
                self?.handleMouseLocation(NSEvent.mouseLocation)
            }
            return event
        }
    }

    private func removeMouseMonitors() {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }
    }

    private func installScreenObserver() {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.updateLayout(animated: false)
            }
        }
    }

    private func handleMouseLocation(_ point: NSPoint) {
        guard store.settings.hoverToExpand else { return }
        guard let panel else { return }

        let panelHitbox = panel.frame.insetBy(dx: -10, dy: -8)
        let statusHitbox: NSRect = statusButton?.window?.frame.insetBy(dx: -6, dy: -6) ?? .zero

        let isInsideTrigger = panelHitbox.contains(point) || statusHitbox.contains(point)

        if isInsideTrigger {
            collapseWorkItem?.cancel()
            collapseWorkItem = nil
            if !isExpanded {
                setExpanded(true)
            }
        } else if isExpanded && !isPinned {
            scheduleCollapseIfOutside()
        }
    }

    private func scheduleCollapseIfOutside() {
        guard collapseWorkItem == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.collapseWorkItem = nil
            guard !self.isPinned else { return }
            let point = NSEvent.mouseLocation
            let panelHitbox = self.panel?.frame.insetBy(dx: -10, dy: -8) ?? .zero
            let statusHitbox = self.statusButton?.window?.frame.insetBy(dx: -6, dy: -6) ?? .zero
            if !panelHitbox.contains(point) && !statusHitbox.contains(point) {
                self.setExpanded(false)
            }
        }
        collapseWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24, execute: work)
    }

    deinit {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
    }
}
