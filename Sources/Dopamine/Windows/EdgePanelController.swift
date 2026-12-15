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
    private let frameAnimator = PanelFrameAnimator()
    private var lastRequestedFrame: NSRect?

    private let hiddenThickness: CGFloat = 1
    private let edgeTriggerThickness: CGFloat = 4
    private let hoverRailWidth: CGFloat = 204
    private let openVerticalWidth: CGFloat = 400
    private let horizontalHoverHeight: CGFloat = 60
    private let horizontalOpenWidth: CGFloat = 360
    private let openPanelHeight: CGFloat = 550
    private let tuckPanelWidth: CGFloat = 50
    private let tuckPanelHeight: CGFloat = 150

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
        MainActor.assumeIsolated {
            frameAnimator.cancel()
        }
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
            reposition(animated: true, spring: .tuck)
        } else if becameUntucked {
            reposition(animated: true, spring: open ? .untuck : .tuck)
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
        screenContainingMouse() ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func desiredSize(
        open: Bool,
        hovered: Bool,
        edge: ScreenEdge,
        noteCount: Int,
        tucked: Bool = false
    ) -> NSSize {
        let count = CGFloat(max(noteCount, 0))
        if tucked {
            return edge.isVertical
                ? NSSize(width: tuckPanelWidth, height: tuckPanelHeight)
                : NSSize(width: tuckPanelHeight, height: tuckPanelWidth)
        }
        if !open && !hovered {
            return NSSize(width: hiddenThickness, height: hiddenThickness)
        }
        if edge.isVertical {
            if open {
                return NSSize(width: openVerticalWidth, height: openPanelHeight)
            }
            let rows = count * 34 + max(count - 1, 0) * 6
            let height = max(96, rows + 6 + 34 + 16)
            return NSSize(width: hoverRailWidth, height: height)
        } else {
            if open {
                return NSSize(width: horizontalOpenWidth, height: openPanelHeight)
            }
            let width = 16 + 24 + 96 + 6 * (count + 1) + 136 * count
            return NSSize(width: max(142, width), height: horizontalHoverHeight)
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

    func reposition(animated: Bool, spring: PanelMotion.FrameSpring? = nil) {
        guard let screen = targetScreen() else { return }
        let visible = screen.visibleFrame
        let edge = store.settings.edge
        let tucked = store.hasTuckedPinnedNote
        let active = store.isDrawerOpen || store.isRailHovered || tucked
        panel.ignoresMouseEvents = !active
        let size = clampedSize(
            desiredSize(
                open: store.isDrawerOpen,
                hovered: store.isRailHovered,
                edge: edge,
                noteCount: store.activeNotes.count,
                tucked: tucked
            ),
            visible: visible
        )
        let frame = frame(for: size, edge: edge, visible: visible)

        if animated, frameAnimator.isRunning, let lastRequestedFrame,
           Self.framesApproximatelyEqual(lastRequestedFrame, frame) {
            return
        }

        if animated, let spring {
            frameAnimator.animate(panel: panel, to: frame, spring: spring)
            lastRequestedFrame = frame
            return
        }

        if animated {
            frameAnimator.cancel()
            lastRequestedFrame = frame
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.2
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(frame, display: true)
            }
        } else {
            frameAnimator.cancel()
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
                edge: edge,
                noteCount: store.activeNotes.count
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
                edge: edge,
                noteCount: store.activeNotes.count,
                tucked: true
            ),
            visible: visible
        )
        return frame(for: size, edge: edge, visible: visible)
    }

    private func edgeTriggerContains(_ location: NSPoint) -> Bool {
        guard let screen = screenContainingMouse() ?? panel.screen ?? targetScreen() else { return false }
        let visible = screen.visibleFrame
        let thickness = edgeTriggerThickness
        let zone: NSRect
        switch store.settings.edge {
        case .right:
            zone = NSRect(x: visible.maxX - thickness, y: visible.minY, width: thickness, height: visible.height)
        case .left:
            zone = NSRect(x: visible.minX, y: visible.minY, width: thickness, height: visible.height)
        case .top:
            zone = NSRect(x: visible.minX, y: visible.maxY - thickness, width: visible.width, height: thickness)
        case .bottom:
            zone = NSRect(x: visible.minX, y: visible.minY, width: visible.width, height: thickness)
        }
        return zone.contains(location)
    }

    static func closeDelay(drawerOpen: Bool, configured: Double) -> TimeInterval {
        let clamped = min(max(configured, 0), 5)
        return drawerOpen ? max(0.35, clamped) : clamped
    }

    private func pointerIsInside(_ location: NSPoint) -> Bool {
        if store.hasTuckedPinnedNote {
            return tuckedFrame()?.contains(location) ?? false
        }
        if store.isDrawerOpen {
            if store.isTransientPopupOpen {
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
        let inside = pointerIsInside(NSEvent.mouseLocation)
        if inside {
            cancelCloseWorkItem()
        }
        guard inside != pointerInside else { return }
        pointerInside = inside

        if inside {
            if let pinned = store.tuckedPinnedNote {
                revealWorkItem?.cancel()
                revealWorkItem = nil
                store.openNote(pinned.id)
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
                    guard !self.store.isTransientPopupOpen else { return }
                    self.store.tuckPinnedDrawer()
                } else {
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
        guard store.isPinnedDrawerOpen, !store.isTransientPopupOpen else { return }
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
        guard store.isPinnedDrawerOpen, !store.isTransientPopupOpen else { return }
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
                      !self.store.isTransientPopupOpen else { return }
                if NSApp.isActive, NSApp.keyWindow !== self.panel { return }
                self.cancelCloseWorkItem()
                self.store.tuckPinnedDrawer()
            }
        }
        focusTuckWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func observeWorkspaceChanges() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reposition(animated: false)
                self?.refreshHoverState()
            }
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.panel.orderFrontRegardless()
                self?.reposition(animated: false)
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.panelDidResignKey()
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.panelDidBecomeKey()
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: NSApp,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scheduleFocusLossTuck()
            }
        }

        NSWorkspace.shared.notificationCenter.addObserver(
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
        }
    }
}

/// Anime le cadre du panneau avec la meme reponse de ressort que son contenu.
@MainActor
private final class PanelFrameAnimator {
    private weak var panel: NSPanel?
    private var timer: Timer?
    private var startTime: CFTimeInterval = 0
    private var fromFrame: NSRect = .zero
    private var toFrame: NSRect = .zero
    private var response: Double = 0.38
    private var damping: Double = 0.88

    var isRunning: Bool { timer != nil }

    func cancel() {
        timer?.invalidate()
        timer = nil
        panel = nil
    }

    func animate(panel: NSPanel, to target: NSRect, spring: PanelMotion.FrameSpring) {
        cancel()
        let from = panel.frame
        let delta = abs(from.origin.x - target.origin.x)
            + abs(from.origin.y - target.origin.y)
            + abs(from.width - target.width)
            + abs(from.height - target.height)
        guard delta > 0.5 else {
            panel.setFrame(target, display: true)
            return
        }
        self.panel = panel
        fromFrame = from
        toFrame = target
        response = spring.response
        damping = spring.damping
        startTime = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tick()
            }
        }
        timer.tolerance = 0.002
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        guard let panel else {
            cancel()
            return
        }
        let elapsed = CACurrentMediaTime() - startTime
        if elapsed >= response * 1.55 {
            panel.setFrame(toFrame, display: true)
            cancel()
            return
        }
        let progress = Self.springProgress(elapsed: elapsed, response: response, damping: damping)
        let frame = NSRect(
            x: fromFrame.origin.x + (toFrame.origin.x - fromFrame.origin.x) * progress,
            y: fromFrame.origin.y + (toFrame.origin.y - fromFrame.origin.y) * progress,
            width: fromFrame.width + (toFrame.width - fromFrame.width) * progress,
            height: fromFrame.height + (toFrame.height - fromFrame.height) * progress
        )
        panel.setFrame(frame, display: true)
    }

    private static func springProgress(elapsed: CFTimeInterval, response: Double, damping: Double) -> CGFloat {
        let omega = 2 * Double.pi / response
        if damping < 1 {
            let omegaD = omega * sqrt(1 - damping * damping)
            let envelope = exp(-damping * omega * elapsed)
            let value = 1 - envelope * (
                cos(omegaD * elapsed)
                    + (damping / sqrt(1 - damping * damping)) * sin(omegaD * elapsed)
            )
            return CGFloat(value)
        }
        let value = 1 - exp(-omega * elapsed) * (1 + omega * elapsed)
        return CGFloat(value)
    }
}
