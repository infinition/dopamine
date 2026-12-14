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

    private let closedRailThickness: CGFloat = 40
    private let hoverRailWidth: CGFloat = 176
    private let drawerWidth: CGFloat = 400
    private let horizontalHoverWidth: CGFloat = 460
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
        let count = max(noteCount, 0)
        if edge.isVertical {
            if open {
                return NSSize(width: drawerWidth, height: openPanelHeight)
            }
            let rows = CGFloat(count) * 31 + CGFloat(max(count - 1, 0)) * 6
            let extra: CGFloat = hovered ? 60 : 0
            return NSSize(
                width: hovered ? hoverRailWidth : closedRailThickness,
                height: max(96, rows + extra + 16)
            )
        } else {
            if open {
                return NSSize(width: drawerWidth, height: openPanelHeight)
            }
            let columns = CGFloat(count) * 31 + CGFloat(max(count - 1, 0)) * 6
            return NSSize(
                width: hovered ? horizontalHoverWidth : max(72, columns + 20),
                height: closedRailThickness
            )
        }
    }

    func reposition(animated: Bool) {
        guard let screen = targetScreen() else { return }
        let visible = screen.visibleFrame
        let edge = store.settings.edge
        var size = desiredSize(
            open: store.isDrawerOpen,
            hovered: store.isRailHovered,
            edge: edge,
            noteCount: store.activeNotes.count
        )
        size.width = min(size.width, max(120, visible.width - 40))
        size.height = min(size.height, max(120, visible.height - 40))

        let frame: NSRect
        switch edge {
        case .right:
            frame = NSRect(
                x: visible.maxX - size.width,
                y: visible.midY - size.height / 2,
                width: size.width,
                height: size.height
            )
        case .left:
            frame = NSRect(
                x: visible.minX,
                y: visible.midY - size.height / 2,
                width: size.width,
                height: size.height
            )
        case .top:
            frame = NSRect(
                x: visible.midX - size.width / 2,
                y: visible.maxY - size.height,
                width: size.width,
                height: size.height
            )
        case .bottom:
            frame = NSRect(
                x: visible.midX - size.width / 2,
                y: visible.minY,
                width: size.width,
                height: size.height
            )
        }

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

    private func observeWorkspaceChanges() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.reposition(animated: false)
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
