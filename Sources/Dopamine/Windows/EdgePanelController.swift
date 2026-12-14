import AppKit
import SwiftUI

final class NonActivatingEdgePanel: NSPanel {
    var allowsKeyFocus: Bool = false
    override var canBecomeKey: Bool { allowsKeyFocus }
    override var canBecomeMain: Bool { false }
}

final class EdgePanelController {
    let panel: NonActivatingEdgePanel
    private let store: DopamineStore
    private var openSearchWindow: () -> Void

    private let railWidth: CGFloat = 152
    private let drawerWidth: CGFloat = 408
    private let panelHeight: CGFloat = 550

    init(store: DopamineStore, openSearchWindow: @escaping () -> Void) {
        self.store = store
        self.openSearchWindow = openSearchWindow

        self.panel = NonActivatingEdgePanel(
            contentRect: NSRect(x: 0, y: 0, width: 152, height: 550),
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
        panel.orderFrontRegardless()
    }

    private func mountSwiftUIView() {
        let rootView = EdgeOverlayContainer(
            store: store,
            onLayoutNeedUpdate: { [weak self] isOpen in
                self?.panel.allowsKeyFocus = isOpen
                if isOpen { self?.panel.makeKey() }
                self?.reposition(animated: true)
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

    /// Detecte le bord d'ecran le plus proche du curseur lors d'un glisser-deposer du rail.
    func snapToNearestEdgeFromMouse() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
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

    func reposition(animated: Bool) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let isOpen = store.isDrawerOpen
        let width: CGFloat = isOpen ? drawerWidth : railWidth
        let height: CGFloat = min(panelHeight, visible.height - 40)

        let frame: NSRect
        switch store.settings.edge {
        case .right:
            frame = NSRect(
                x: visible.maxX - width,
                y: visible.midY - height / 2,
                width: width,
                height: height
            )
        case .left:
            frame = NSRect(
                x: visible.minX,
                y: visible.midY - height / 2,
                width: width,
                height: height
            )
        case .top:
            let w: CGFloat = isOpen ? drawerWidth : 380
            let h: CGFloat = isOpen ? height : 68
            frame = NSRect(
                x: visible.midX - w / 2,
                y: visible.maxY - h,
                width: w,
                height: h
            )
        case .bottom:
            let w: CGFloat = isOpen ? drawerWidth : 380
            let h: CGFloat = isOpen ? height : 68
            frame = NSRect(
                x: visible.midX - w / 2,
                y: visible.minY,
                width: w,
                height: h
            )
        }

        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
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
        }
    }
}
