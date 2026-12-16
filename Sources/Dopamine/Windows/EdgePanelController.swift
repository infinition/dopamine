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

@MainActor
final class EdgePanelController {
    let panel: NonActivatingEdgePanel
    private let store: DopamineStore
    private let observerBag = NotificationObserverBag()
    private var openSearchWindow: () -> Void
    private var openNewNotePicker: () -> Void
    private var wasDrawerOpen = false
    private var wasTucked = false
    private var pointerInside = false
    private var closeWorkItem: DispatchWorkItem?
    private var closeGeneration: Int = 0
    private var focusTuckWorkItem: DispatchWorkItem?
    private var focusTuckGeneration: Int = 0
    private var revealWorkItem: DispatchWorkItem?
    private var mouseMonitors: [Any] = []
    private var lastRequestedFrame: NSRect?

    private let hiddenThickness: CGFloat = 1
    private let edgeTriggerThickness: CGFloat = 4
    private let hoverRailWidth: CGFloat = 232
    private let tuckPanelWidth: CGFloat = 50
    private let tuckPanelHeight: CGFloat = 150
    private let undoToastWidth: CGFloat = 280
    private let undoToastHeight: CGFloat = 56

    init(
        store: DopamineStore,
        openSearchWindow: @escaping () -> Void,
        openNewNotePicker: @escaping () -> Void
    ) {
        self.store = store
        self.openSearchWindow = openSearchWindow
        self.openNewNotePicker = openNewNotePicker

        self.panel = NonActivatingEdgePanel(
            contentRect: NSRect(x: 0, y: 0, width: hiddenThickness, height: hiddenThickness),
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
        focusTuckWorkItem?.cancel()
        revealWorkItem?.cancel()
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
            onPopupStateChange: { [weak self] in
                self?.popupStateDidChange()
            },
            onOpenSearch: openSearchWindow,
            onOpenNewNotePicker: openNewNotePicker
        )
        let hosting = NSHostingView(rootView: rootView)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hosting
    }

    private func cancelCloseWorkItem() {
        closeGeneration &+= 1
        closeWorkItem?.cancel()
        closeWorkItem = nil
    }

    private func layoutDidChange() {
        let open = store.isDrawerOpen
        let tucked = store.hasTuckedPinnedNote
        let becameOpen = open && !wasDrawerOpen
        let becameTucked = tucked && !wasTucked
        let becameUntucked = !tucked && wasTucked
        let closedFromOpen = !open && wasDrawerOpen
        wasDrawerOpen = open
        wasTucked = tucked
        panel.allowsKeyFocus = open
        if becameOpen {
            cancelCloseWorkItem()
            cancelFocusTuckWorkItem()
            panel.makeKey()
        } else if closedFromOpen {
            cancelFocusTuckWorkItem()
            if panel.isKeyWindow {
                panel.resignKey()
            }
        }
        if becameTucked {
            cancelFocusTuckWorkItem()
            pointerInside = pointerIsInside(NSEvent.mouseLocation)
        }
        if becameTucked {
            reposition(animated: true, motion: PanelMotion.tuck)
        } else if becameUntucked {
            reposition(animated: true, motion: open ? PanelMotion.untuck : PanelMotion.tuck)
        } else {
            reposition(animated: true)
        }
    }

    private func popupStateDidChange() {
        if store.isTransientPopupOpen {
            cancelCloseWorkItem()
            cancelFocusTuckWorkItem()
        } else {
            refreshHoverState()
        }
    }

    /// Reinitialise le survol et replace le panneau apres un changement de bord.
    func edgeDidChange() {
        cancelCloseWorkItem()
        cancelFocusTuckWorkItem()
        revealWorkItem?.cancel()
        revealWorkItem = nil
        store.cancelTabPull()
        pointerInside = false
        if store.isRailHovered {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
                store.isRailHovered = false
            }
        }
        reposition(animated: false)
        refreshHoverState()
    }

    private func screenContainingMouse() -> NSScreen? {
        let location = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(location, $0.frame, false) }
    }

    private func targetScreen() -> NSScreen? {
        if store.settings.multiMonitorMode == .primaryOnly {
            return NSScreen.screens.first ?? NSScreen.main
        }
        if (store.isDrawerOpen || store.hasTuckedPinnedNote), let current = panel.screen {
            return current
        }
        return screenContainingMouse() ?? NSScreen.main ?? NSScreen.screens.first
    }

    static func isSharedInnerEdge(of screenFrame: NSRect, edge: ScreenEdge, allFrames: [NSRect]) -> Bool {
        guard allFrames.count > 1 else { return false }
        let tolerance: CGFloat = 4
        for other in allFrames {
            if other == screenFrame { continue }
            let verticalOverlap = min(other.maxY, screenFrame.maxY) > max(other.minY, screenFrame.minY)
            guard verticalOverlap else { continue }
            switch edge {
            case .right:
                if abs(other.minX - screenFrame.maxX) <= tolerance {
                    return true
                }
            case .left:
                if abs(other.maxX - screenFrame.minX) <= tolerance {
                    return true
                }
            case .top, .bottom:
                break
            }
        }
        return false
    }

    private func desiredSize(
        open: Bool,
        hovered: Bool,
        noteCount: Int,
        tucked: Bool = false,
        showingUndoToast: Bool = false
    ) -> NSSize {
        let count = CGFloat(max(noteCount, 0))
        if tucked {
            return NSSize(width: tuckPanelWidth, height: tuckPanelHeight)
        }
        if !open && !hovered {
            if showingUndoToast {
                return NSSize(width: undoToastWidth, height: undoToastHeight)
            }
            return NSSize(width: hiddenThickness, height: hiddenThickness)
        }
        if open {
            let drawerSize = store.settings.drawerSize
            return NSSize(width: drawerSize.openPanelWidth, height: drawerSize.openPanelHeight)
        }
        let rows = count * 34 + max(count - 1, 0) * 6
        let height = max(108, rows + 6 + 34 + 32 + (showingUndoToast ? 56 : 0))
        return NSSize(width: max(hoverRailWidth, showingUndoToast ? undoToastWidth : hoverRailWidth), height: height)
    }

    private func clampedSize(_ size: NSSize, visible: NSRect) -> NSSize {
        var clamped = size
        clamped.width = min(clamped.width, max(120, visible.width - 40))
        clamped.height = min(clamped.height, max(120, visible.height - 40))
        return clamped
    }

    private func frame(for size: NSSize, edge: ScreenEdge, visible: NSRect) -> NSRect {
        let x: CGFloat = edge == .left ? visible.minX : visible.maxX - size.width
        return NSRect(
            x: x,
            y: visible.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    func reposition(animated: Bool, motion: PanelMotion.Transition? = nil) {
        guard let screen = targetScreen() else { return }
        let visible = screen.visibleFrame
        let edge = store.settings.edge
        let tucked = store.hasTuckedPinnedNote
        let showingUndo = store.recentlyDeletedNote != nil
        let active = store.isDrawerOpen || store.isRailHovered || tucked || showingUndo
        panel.ignoresMouseEvents = !active
        let size = clampedSize(
            desiredSize(
                open: store.isDrawerOpen,
                hovered: store.isRailHovered,
                noteCount: store.activeNotes.count,
                tucked: tucked,
                showingUndoToast: showingUndo
            ),
            visible: visible
        )
        let frame = frame(for: size, edge: edge, visible: visible)

        if animated, let lastRequestedFrame,
           Self.framesApproximatelyEqual(lastRequestedFrame, frame) {
            return
        }

        if animated {
            lastRequestedFrame = frame
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = motion?.duration ?? 0.2
                ctx.timingFunction = motion?.timingFunction ?? CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(frame, display: true)
            }
        } else {
            panel.setFrame(frame, display: true)
            lastRequestedFrame = frame
        }
    }

    private static func framesApproximatelyEqual(_ lhs: NSRect, _ rhs: NSRect) -> Bool {
        abs(lhs.origin.x - rhs.origin.x) < 0.5
            && abs(lhs.origin.y - rhs.origin.y) < 0.5
            && abs(lhs.width - rhs.width) < 0.5
            && abs(lhs.height - rhs.height) < 0.5
    }

    // MARK: - Pointer tracking

    private func installMouseMonitors() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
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
                noteCount: store.activeNotes.count,
                showingUndoToast: store.recentlyDeletedNote != nil
            ),
            visible: visible
        )
        return frame(for: size, edge: edge, visible: visible)
    }

    private func tuckedFrame() -> NSRect? {
        guard let screen = panel.screen ?? targetScreen() else { return nil }
        let visible = screen.visibleFrame
        let edge = store.settings.edge
        let size = clampedSize(
            desiredSize(
                open: false,
                hovered: false,
                noteCount: store.activeNotes.count,
                tucked: true
            ),
            visible: visible
        )
        return frame(for: size, edge: edge, visible: visible)
    }

    private func edgeTriggerContains(_ location: NSPoint) -> Bool {
        let mode = store.settings.multiMonitorMode
        let candidateScreen: NSScreen?
        if mode == .primaryOnly {
            candidateScreen = NSScreen.screens.first ?? NSScreen.main
        } else {
            candidateScreen = screenContainingMouse() ?? panel.screen ?? targetScreen()
        }
        guard let screen = candidateScreen else { return false }

        let edge = store.settings.edge
        if mode == .outerEdges {
            let allFrames = NSScreen.screens.map { $0.frame }
            if Self.isSharedInnerEdge(of: screen.frame, edge: edge, allFrames: allFrames) {
                return false
            }
        }

        let visible = screen.visibleFrame
        let thickness = edgeTriggerThickness
        let zone: NSRect = edge == .left
            ? NSRect(x: visible.minX, y: visible.minY, width: thickness, height: visible.height)
            : NSRect(x: visible.maxX - thickness, y: visible.minY, width: thickness, height: visible.height)
        return zone.contains(location)
    }

    static func closeDelay(drawerOpen: Bool, configured: Double) -> TimeInterval {
        let clamped = min(max(configured, 0), 5)
        return drawerOpen ? max(0.35, clamped) : clamped
    }

    private func pointerIsInside(_ location: NSPoint) -> Bool {
        if store.hasTuckedPinnedNote {
            return (tuckedFrame()?.contains(location) ?? false) || edgeTriggerContains(location)
        }
        if store.isDrawerOpen {
            if store.isTransientPopupOpen || store.voice.isRecording {
                return true
            }
            return (hoverFrame()?.contains(location) ?? false) || edgeTriggerContains(location)
        }
        if store.isRailHovered {
            return (hoverFrame()?.contains(location) ?? false) || edgeTriggerContains(location)
        }
        return edgeTriggerContains(location)
    }

    private func refreshHoverState() {
        let location = NSEvent.mouseLocation
        let inside = pointerIsInside(location)
        if inside {
            cancelCloseWorkItem()
        }
        guard inside != pointerInside else { return }
        pointerInside = inside

        if inside {
            if let pinned = store.tuckedPinnedNote {
                revealWorkItem?.cancel()
                revealWorkItem = nil
                if tuckedFrame()?.contains(location) == true {
                    store.openNote(pinned.id)
                } else {
                    store.revealRailFromTuck()
                }
                return
            }
            if !store.isRailHovered {
                let delay = store.settings.edgeRevealDelay
                if delay <= 0.001 {
                    revealWorkItem?.cancel()
                    revealWorkItem = nil
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
                        store.isRailHovered = true
                    }
                } else if revealWorkItem == nil {
                    let item = DispatchWorkItem { [weak self] in
                        MainActor.assumeIsolated {
                            guard let self, self.pointerInside, !self.store.isDrawerOpen, !self.store.isRailHovered else { return }
                            self.revealWorkItem = nil
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
                                self.store.isRailHovered = true
                            }
                        }
                    }
                    revealWorkItem = item
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
                }
            }
        } else {
            revealWorkItem?.cancel()
            revealWorkItem = nil
            store.cancelTabPull()
            scheduleClose()
        }
    }

    private func scheduleClose() {
        cancelCloseWorkItem()
        guard store.isDrawerOpen || store.isRailHovered else { return }
        let delay = Self.closeDelay(
            drawerOpen: store.isDrawerOpen,
            configured: store.settings.edgeHideDelay
        )
        closeGeneration &+= 1
        let generation = closeGeneration
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.closeGeneration == generation else { return }
                guard !self.pointerIsInside(NSEvent.mouseLocation) else {
                    self.pointerInside = true
                    self.closeWorkItem = nil
                    return
                }
                self.closeWorkItem = nil
                if self.store.isRailHovered {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
                        self.store.isRailHovered = false
                    }
                }
                self.cancelFocusTuckWorkItem()
                if self.store.isPinnedDrawerOpen {
                    guard !self.store.isTransientPopupOpen, !self.store.voice.isRecording else { return }
                    self.store.tuckPinnedDrawer()
                } else if !self.store.voice.isRecording {
                    self.store.closeDrawerIfUnpinned()
                }
            }
        }
        closeWorkItem = item
        if delay <= 0.001 {
            item.perform()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        }
    }

    private func panelDidResignKey() {
        guard store.isPinnedDrawerOpen, !store.isTransientPopupOpen, !store.voice.isRecording else { return }
        if NSApp.isActive, NSApp.keyWindow !== panel { return }
        scheduleFocusLossTuck()
    }

    private func panelDidBecomeKey() {
        cancelFocusTuckWorkItem()
        cancelCloseWorkItem()
    }

    private func cancelFocusTuckWorkItem() {
        focusTuckGeneration &+= 1
        focusTuckWorkItem?.cancel()
        focusTuckWorkItem = nil
    }

    private func scheduleFocusLossTuck() {
        cancelFocusTuckWorkItem()
        guard store.isPinnedDrawerOpen, !store.isTransientPopupOpen, !store.voice.isRecording else { return }
        // Laisse aux fenetres internes et aux popovers le temps de prendre le focus.
        let delay: TimeInterval = 0.18
        focusTuckGeneration &+= 1
        let generation = focusTuckGeneration
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.focusTuckGeneration == generation else { return }
                self.focusTuckWorkItem = nil
                guard self.store.isPinnedDrawerOpen,
                      !self.panel.isKeyWindow,
                      !self.store.isTransientPopupOpen,
                      !self.store.voice.isRecording else { return }
                if NSApp.isActive, NSApp.keyWindow !== self.panel { return }
                self.cancelCloseWorkItem()
                self.store.tuckPinnedDrawer()
            }
        }
        focusTuckWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func observeWorkspaceChanges() {
        let nc = NotificationCenter.default
        let ws = NSWorkspace.shared.notificationCenter

        observerBag.add(
            nc.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.reposition(animated: false)
                    self?.refreshHoverState()
                }
            },
            to: nc
        )

        observerBag.add(
            ws.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.panel.orderFrontRegardless()
                    self?.reposition(animated: false)
                }
            },
            to: ws
        )

        observerBag.add(
            nc.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: panel,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.panelDidResignKey()
                }
            },
            to: nc
        )

        observerBag.add(
            nc.addObserver(
                forName: NSWindow.didBecomeKeyNotification,
                object: panel,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.panelDidBecomeKey()
                }
            },
            to: nc
        )

        observerBag.add(
            nc.addObserver(
                forName: NSApplication.didResignActiveNotification,
                object: NSApp,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.scheduleFocusLossTuck()
                }
            },
            to: nc
        )

        observerBag.add(
            ws.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                       app.processIdentifier == ProcessInfo.processInfo.processIdentifier {
                        return
                    }
                    self.scheduleFocusLossTuck()
                }
            },
            to: ws
        )
    }
}
