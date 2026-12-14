import SwiftUI

struct EdgeTabShape: Shape {
    let edge: ScreenEdge

    func path(in rect: CGRect) -> Path {
        let radius = min(10, min(rect.width, rect.height) / 2)
        let shape: UnevenRoundedRectangle
        switch edge {
        case .right:
            shape = UnevenRoundedRectangle(
                topLeadingRadius: radius,
                bottomLeadingRadius: radius,
                bottomTrailingRadius: 0,
                topTrailingRadius: 0,
                style: .continuous
            )
        case .left:
            shape = UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: radius,
                topTrailingRadius: radius,
                style: .continuous
            )
        case .top:
            shape = UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: radius,
                bottomTrailingRadius: radius,
                topTrailingRadius: 0,
                style: .continuous
            )
        case .bottom:
            shape = UnevenRoundedRectangle(
                topLeadingRadius: radius,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: radius,
                style: .continuous
            )
        }
        return shape.path(in: rect)
    }
}

struct EdgeOverlayContainer: View {
    @Bindable var store: DopamineStore
    var onLayoutNeedUpdate: () -> Void
    var onPopupStateChange: () -> Void
    var onOpenSearch: () -> Void
    var onOpenSettings: () -> Void
    var onOpenNewNotePicker: () -> Void

    private var showsDrawer: Bool {
        store.isDrawerOpen && store.selectedNote != nil
    }

    var body: some View {
        Group {
            if store.settings.edge.isVertical {
                verticalLayout
            } else {
                horizontalLayout
            }
        }
        .onChange(of: store.isDrawerOpen) { _, _ in
            onLayoutNeedUpdate()
        }
        .onChange(of: store.isRailHovered) { _, _ in
            onLayoutNeedUpdate()
        }
        .onChange(of: store.settings.edge) { _, _ in
            onLayoutNeedUpdate()
        }
        .onChange(of: store.activeNotes.count) { _, _ in
            onLayoutNeedUpdate()
        }
        .onChange(of: store.isTransientPopupOpen) { _, _ in
            onPopupStateChange()
        }
    }

    @ViewBuilder private var verticalLayout: some View {
        let edge = store.settings.edge
        HStack(spacing: 8) {
            if edge == .right {
                if showsDrawer, let note = store.selectedNote {
                    StickyDrawerView(store: store, note: note, onOpenSettings: onOpenSettings)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
                if showsDrawer {
                    Spacer(minLength: 0)
                }
                EdgeTabsRail(store: store, onOpenSettings: onOpenSettings, onOpenNewNotePicker: onOpenNewNotePicker)
            } else {
                EdgeTabsRail(store: store, onOpenSettings: onOpenSettings, onOpenNewNotePicker: onOpenNewNotePicker)
                if showsDrawer, let note = store.selectedNote {
                    StickyDrawerView(store: store, note: note, onOpenSettings: onOpenSettings)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                if showsDrawer {
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge == .right ? .trailing : .leading)
        .padding(.vertical, 8)
    }

    @ViewBuilder private var horizontalLayout: some View {
        let edge = store.settings.edge
        VStack(spacing: 8) {
            if edge == .bottom {
                if showsDrawer, let note = store.selectedNote {
                    StickyDrawerView(store: store, note: note, onOpenSettings: onOpenSettings)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                EdgeTabsRail(store: store, onOpenSettings: onOpenSettings, onOpenNewNotePicker: onOpenNewNotePicker)
            } else {
                EdgeTabsRail(store: store, onOpenSettings: onOpenSettings, onOpenNewNotePicker: onOpenNewNotePicker)
                if showsDrawer, let note = store.selectedNote {
                    StickyDrawerView(store: store, note: note, onOpenSettings: onOpenSettings)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge == .top ? .top : .bottom)
        .padding(.horizontal, 8)
    }
}

struct EdgeTabsRail: View {
    @Bindable var store: DopamineStore
    var onOpenSettings: () -> Void
    var onOpenNewNotePicker: () -> Void

    @State private var pulsePhase: Bool = false
    @State private var hoveringNewNote: Bool = false
    @State private var hoveringSettings: Bool = false

    private var edge: ScreenEdge { store.settings.edge }
    private var showsLabels: Bool { store.isRailHovered && !store.isDrawerOpen }

    private var inwardChevron: String {
        switch edge {
        case .right: return "chevron.left"
        case .left: return "chevron.right"
        case .top: return "chevron.down"
        case .bottom: return "chevron.up"
        }
    }

    var body: some View {
        Group {
            if store.isDrawerOpen || store.isRailHovered {
                if edge.isVertical {
                    verticalRail
                } else {
                    horizontalRail
                }
            } else {
                Color.clear
            }
        }
        // Economie batterie/GPU : l'animation de pulsation ne tourne que si au moins un rappel est echu
        .onChange(of: store.anyNoteDue, initial: true) { _, hasDue in
            if hasDue {
                withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) {
                    pulsePhase = true
                }
            } else {
                withAnimation(.default) {
                    pulsePhase = false
                }
            }
        }
    }

    private var verticalRail: some View {
        VStack(alignment: edge == .right ? .trailing : .leading, spacing: 6) {
            ForEach(store.activeNotes) { note in
                noteTab(note)
            }
            if store.isRailHovered || store.isDrawerOpen {
                newNoteTab
                    .transition(.opacity)
                settingsTab
                    .transition(.opacity)
            }
        }
    }

    private var horizontalRail: some View {
        HStack(alignment: edge == .top ? .top : .bottom, spacing: 6) {
            ForEach(store.activeNotes) { note in
                noteTab(note)
            }
            if store.isRailHovered || store.isDrawerOpen {
                newNoteTab
                    .transition(.opacity)
                settingsTab
                    .transition(.opacity)
            }
        }
    }

    private func noteTabSize(showLabel: Bool, eased: CGFloat) -> CGSize {
        if edge.isVertical {
            let baseWidth: CGFloat = store.isDrawerOpen ? 40 : (showLabel ? 144 : 28)
            let width = showLabel ? baseWidth + eased * 52 : baseWidth
            let height: CGFloat = (showLabel || store.isDrawerOpen) ? 34 : 30
            return CGSize(width: width, height: height)
        } else {
            let width: CGFloat = store.isDrawerOpen ? 40 : (showLabel ? 136 : 32)
            let baseHeight: CGFloat = store.isDrawerOpen ? 36 : (showLabel ? 32 : 28)
            let height = showLabel ? baseHeight + eased * 22 : baseHeight
            return CGSize(width: width, height: height)
        }
    }

    private func newNoteSize(showLabel: Bool) -> CGSize {
        if edge.isVertical {
            let width: CGFloat = showLabel ? 144 : 40
            let height: CGFloat = (showLabel || store.isDrawerOpen) ? 34 : 30
            return CGSize(width: width, height: height)
        } else {
            let width: CGFloat = showLabel ? 96 : 40
            let height: CGFloat = store.isDrawerOpen ? 36 : (showLabel ? 32 : 28)
            return CGSize(width: width, height: height)
        }
    }

    @ViewBuilder private func noteTab(_ note: StickyNote) -> some View {
        let isSelected = store.isDrawerOpen && store.activeNoteID == note.id
        let isHovered = store.hoveredTabID == note.id && !store.isDrawerOpen
        let isTargeted = isHovered
        let isPulling = store.pullingNoteID == note.id
        let rawProgress = isPulling ? min(1.0, max(0.0, store.pullProgress)) : 0.0
        let eased = CGFloat(1.0 - pow(1.0 - rawProgress, 2.0))
        let showLabel = showsLabels
        let isDue = note.hasDueReminder
        let shape = EdgeTabShape(edge: edge)
        let size = noteTabSize(showLabel: showLabel, eased: eased)
        let width = size.width
        let height = size.height

        let fillOpacity: Double = isSelected ? 1.0 : (isHovered ? 1.0 : 0.86)
        let scaleAnchor: UnitPoint = edge == .right ? .trailing : (edge == .left ? .leading : (edge == .top ? .top : .bottom))
        let hoverOffset: CGSize = edge == .right ? CGSize(width: -4, height: 0) : (edge == .left ? CGSize(width: 4, height: 0) : (edge == .top ? CGSize(width: 0, height: 3) : CGSize(width: 0, height: -3)))

        Button {
            store.openNote(note.id)
        } label: {
            ZStack {
                shape.fill(note.accent.color.opacity(fillOpacity))

                if eased > 0 {
                    if edge.isVertical {
                        shape.fill(Color.white.opacity(0.24))
                            .frame(width: max(1, width * eased), height: height)
                            .frame(width: width, height: height, alignment: edge == .right ? .trailing : .leading)
                    } else {
                        shape.fill(Color.white.opacity(0.24))
                            .frame(width: width, height: max(1, height * eased))
                            .frame(width: width, height: height, alignment: edge == .top ? .top : .bottom)
                    }
                }

                tabContent(note: note, showsLabel: showLabel, isTargeted: isTargeted, isDue: isDue)
            }
            .frame(width: width, height: height)
            .clipShape(shape)
            .overlay(
                shape.stroke(
                    isSelected
                    ? Color.white.opacity(0.85)
                    : Color.white.opacity(isHovered ? 0.62 : 0.12),
                    lineWidth: isHovered || isSelected ? 1.5 : 1
                )
            )
            .shadow(
                color: isHovered
                    ? note.accent.color.opacity(0.55)
                    : (isDue ? note.accent.color.opacity(pulsePhase ? 0.9 : 0.3) : Color.black.opacity(0.28)),
                radius: isHovered ? 12 : (isDue ? (pulsePhase ? 10 : 4) : 4),
                x: 0,
                y: isHovered ? 4 : 2
            )
            .brightness(isHovered ? 0.07 : 0)
            .scaleEffect(isHovered ? 1.07 : 1.0, anchor: scaleAnchor)
            .offset(isHovered ? hoverOffset : .zero)
            .animation(.spring(response: 0.26, dampingFraction: 0.72), value: isHovered)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                store.tabHoverBegan(note.id)
            } else {
                store.tabHoverEnded(note.id)
            }
        }
        .help(tr("rail.pull_help"))
    }

    @ViewBuilder private func tabContent(note: StickyNote, showsLabel: Bool, isTargeted: Bool, isDue: Bool) -> some View {
        let title = note.title.isEmpty ? tr("note.untitled") : note.title
        if showsLabel {
            HStack(spacing: 6) {
                Image(systemName: "note.text")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.96))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 2)
                if note.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                }
                if isDue {
                    Image(systemName: "clock.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                }
                if isTargeted && store.settings.hoverToOpen {
                    Image(systemName: inwardChevron)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.6 + 0.4 * min(1, store.pullProgress)))
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Image(systemName: "note.text")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var newNoteTab: some View {
        let showLabel = showsLabels
        let shape = EdgeTabShape(edge: edge)
        let size = newNoteSize(showLabel: showLabel)
        let width = size.width
        let height = size.height

        Button {
            onOpenNewNotePicker()
        } label: {
            ZStack {
                shape.fill(Color(white: 0.15, opacity: 0.94))

                if showLabel {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                        Text(tr("rail.new_note"))
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(width: width, height: height)
            .clipShape(shape)
            .overlay(shape.stroke(Color.white.opacity(0.12), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(tr("rail.new_note"))
        .brightness(hoveringNewNote ? 0.08 : 0)
        .scaleEffect(hoveringNewNote ? 1.06 : 1.0, anchor: edge == .right ? .trailing : (edge == .left ? .leading : (edge == .top ? .top : .bottom)))
        .animation(.spring(response: 0.26, dampingFraction: 0.72), value: hoveringNewNote)
        .onHover { hoveringNewNote = $0 }
        .transition(.opacity)
    }
    @ViewBuilder private var settingsTab: some View {
        let showLabel = showsLabels
        let shape = EdgeTabShape(edge: edge)
        let size = newNoteSize(showLabel: showLabel)
        let width = size.width
        let height = size.height

        Button {
            onOpenSettings()
        } label: {
            ZStack {
                shape.fill(Color(white: 0.15, opacity: 0.94))

                if showLabel {
                    HStack(spacing: 6) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 11, weight: .semibold))
                        Text(tr("rail.settings"))
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Image(systemName: "gearshape")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(width: width, height: height)
            .clipShape(shape)
            .overlay(shape.stroke(Color.white.opacity(0.12), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(tr("rail.settings"))
        .brightness(hoveringSettings ? 0.08 : 0)
        .scaleEffect(hoveringSettings ? 1.06 : 1.0, anchor: edge == .right ? .trailing : (edge == .left ? .leading : (edge == .top ? .top : .bottom)))
        .animation(.spring(response: 0.26, dampingFraction: 0.72), value: hoveringSettings)
        .onHover { hoveringSettings = $0 }
        .transition(.opacity)
    }

}
