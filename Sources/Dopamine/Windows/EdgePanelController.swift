import AppKit
import SwiftUI
import QuartzCore

final class NonActivatingEdgePanel: NSPanel {
    var allowsKeyFocus: Bool = false
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { allowsKeyFocus }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

final class EdgePanelController {
    let panel: NonActivatingEdgePanel
    private let store: DopamineStore
    private var openSearchWindow: () -> Void
    private var wasDrawerOpen = false
    private var pointerInside = false
    private var closeWorkItem: DispatchWorkItem?
    private var mouseMonitors: [Any] = []

    private let closedRailThickness: CGFloat = 28
    private let hoverRailWidth: CGFloat = 204
    private let openVerticalWidth: CGFloat = 400
    private let horizontalClosedThickness: CGFloat = 28
    private let horizontalHoverHeight: CGFloat = 60
    private let horizontalOpenWidth: CGFloat = 360
    private let openPanelHeight: CGFloat = 550

    init(store: DopamineStore, openSearchWindow: @escaping () -> Void) {
        self.store = store
        self.openSearchWindow = openSearchWindow

        self.panel = NonActivatingEdgePanel(
            contentRect: NSRect(x: 0, y: 0, width: closedRailThickness, height: 200),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        configurePanel()
        mountSwiftUIView()
        reposition(animated: false)
        observeWorkspaceChanges()
        installMouseMonitors()
        refreshHoverState()
    }

    deinit {
        mouseMonitors.forEach { NSEvent.removeMonitor($0) }
        closeWorkItem?.cancel()
    }

    private func configurePanel() {
        panel.level = .statusBar
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = false
        panel.isMovable = false
        panel.acceptsMouseMovedEvents = true
        panel.onEscape = { [weak self] in
            guard let self, self.store.isDrawerOpen else { return }
            self.store.closeDrawer()
        }
        panel.orderFrontRegardless()
    }

    private func mountSwiftUIView() {
        let rootView = EdgeOverlayContainer(
            store: store,
            onLayoutNeedUpdate: { [weak self] in
                self?.layoutDidChange()
            },
            onSnapToNearestEdge: { [weak self] in
                self?.snapToNearestEdgeFromMouse()
            },
            onOpenSearch: openSearchWindow
        )
        let hosting = NSHostingView(rootView: rootView)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hosting
    }

    private func layoutDidChange() {
        let open = store.isDrawerOpen
        let becameOpen = open && !wasDrawerOpen
        wasDrawerOpen = open
        panel.allowsKeyFocus = open
        if becameOpen {
            panel.makeKey()
        }
        reposition(animated: true)
    }

    /// Detecte le bord d'ecran le plus proche du curseur lors d'un glisser-deposer du rail.
    func snapToNearestEdgeFromMouse() {
        guard let screen = screenContainingMouse() ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let loc = NSEvent.mouseLocation
        let f = screen.visibleFrame

        let distLeft = abs(loc.x - f.minX)
        let distRight = abs(f.maxX - loc.x)
        let distTop = abs(f.maxY - loc.y)
        let distBottom = abs(loc.y - f.minY)

        let minDist = min(distLeft, distRight, distTop, distBottom)
        let newEdge: ScreenEdge
        if minDist == distLeft { newEdge = .left }
        else if minDist == distRight { newEdge = .right }
        else if minDist == distTop { newEdge = .top }
        else { newEdge = .bottom }

        if store.settings.edge != newEdge {
            store.settings.edge = newEdge
            store.persist()
            reposition(animated: true)
        }
    }

    private func screenContainingMouse() -> NSScreen? {
        let location = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(location, $0.frame, false) }
    }

    private func targetScreen() -> NSScreen? {
        screenContainingMouse() ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func desiredSize(open: Bool, hovered: Bool, edge: ScreenEdge, noteCount: Int) -> NSSize {
        let count = CGFloat(max(noteCount, 0))
        if edge.isVertical {
            if open {
                return NSSize(width: openVerticalWidth, height: openPanelHeight)
            }
            if hovered {
                let rows = count * 34 + max(count - 1, 0) * 6
                let height = max(96, 24 + 6 + rows + 6 + 34 + 16)
                return NSSize(width: hoverRailWidth, height: height)
            }
            let rows = count * 30 + max(count - 1, 0) * 6
            return NSSize(width: closedRailThickness, height: max(46, rows + 16))
        } else {
            if open {
                return NSSize(width: horizontalOpenWidth, height: openPanelHeight)
            }
            if hovered {
                let width = 16 + 24 + 96 + 6 * (count + 1) + 136 * count
                return NSSize(width: max(142, width), height: horizontalHoverHeight)
            }
            let width = 16 + 32 * count + max(count - 1, 0) * 6
            return NSSize(width: max(48, width), height: horizontalClosedThickness)
        }
    }

    private func clampedSize(_ size: NSSize, visible: NSRect) -> NSSize {
        var clamped = size
        clamped.width = min(clamped.width, max(120, visible.width - 40))
        clamped.height = min(clamped.height, max(120, visible.height - 40))
        return clamped
    }

    private func frame(for size: NSSize, edge: ScreenEdge, visible: NSRect) -> NSRect {
        switch edge {
        case .right:
            return NSRect(
                x: visible.maxX - size.width,
                y: visible.midY - size.height / 2,
                width: size.width,
                height: size.height
            )
        case .left:
            return NSRect(
                x: visible.minX,
                y: visible.midY - size.height / 2,
                width: size.width,
                height: size.height
            )
        case .top:
            return NSRect(
                x: visible.midX - size.width / 2,
                y: visible.maxY - size.height,
                width: size.width,
                height: size.height
            )
        case .bottom:
            return NSRect(
                x: visible.midX - size.width / 2,
                y: visible.minY,
                width: size.width,
                height: size.height
            )
        }
    }

    func reposition(animated: Bool) {
        guard let screen = targetScreen() else { return }
        let visible = screen.visibleFrame
        let edge = store.settings.edge
        let size = clampedSize(
            desiredSize(
                open: store.isDrawerOpen,
                hovered: store.isRailHovered,
                edge: edge,
                noteCount: store.activeNotes.count
            ),
            visible: visible
        )
        let frame = frame(for: size, edge: edge, visible: visible)

        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.2
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(frame, display: true)
            }
        } else {
            panel.setFrame(frame, display: true)
        }
    }

    // MARK: - Pointer tracking

    private func installMouseMonitors() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
            self?.refreshHoverState()
        }) {
            mouseMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            self?.refreshHoverState()
            return event
        }) {
            mouseMonitors.append(local)
        }
    }

    private func hoverFrame() -> NSRect? {
        guard let screen = panel.screen ?? targetScreen() else { return nil }
        let visible = screen.visibleFrame
        let edge = store.settings.edge
        let size = clampedSize(
            desiredSize(
                open: store.isDrawerOpen,
                hovered: true,
                edge: edge,
                noteCount: store.activeNotes.count
            ),
            visible: visible
        )
        return frame(for: size, edge: edge, visible: visible)
    }

    private func collapsedFrame() -> NSRect? {
        guard let screen = panel.screen ?? targetScreen() else { return nil }
        let visible = screen.visibleFrame
        let edge = store.settings.edge
        let size = clampedSize(
            desiredSize(
                open: false,
                hovered: false,
                edge: edge,
                noteCount: store.activeNotes.count
            ),
            visible: visible
        )
        return frame(for: size, edge: edge, visible: visible)
    }

    private func refreshHoverState() {
        let location = NSEvent.mouseLocation
        let inside: Bool
        if store.isDrawerOpen {
            inside = hoverFrame()?.contains(location) ?? false
        } else if pointerInside && store.isRailHovered {
            inside = hoverFrame()?.contains(location) ?? false
        } else {
            inside = collapsedFrame()?.insetBy(dx: -6, dy: -6).contains(location) ?? false
        }
        guard inside != pointerInside else { return }
        pointerInside = inside

        if inside {
            closeWorkItem?.cancel()
            closeWorkItem = nil
            if !store.isRailHovered {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
                    store.isRailHovered = true
                }
            }
        } else {
            store.cancelTabPull()
            if store.isRailHovered {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
                    store.isRailHovered = false
                }
            }
            let item = DispatchWorkItem { [weak self] in
                self?.store.closeDrawerIfUnpinned()
            }
            closeWorkItem?.cancel()
            closeWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
        }
    }

    private func observeWorkspaceChanges() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.reposition(animated: false)
            self?.refreshHoverState()
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.panel.orderFrontRegardless()
            self?.reposition(animated: false)
        }
    }
}
