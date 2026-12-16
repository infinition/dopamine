import SwiftUI
import AppKit

struct EdgeTabShape: Shape {
    let edge: ScreenEdge

    func path(in rect: CGRect) -> Path {
        let radius = min(10, min(rect.width, rect.height) / 2)
        let shape: UnevenRoundedRectangle
        if edge == .left {
            shape = UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: radius,
                topTrailingRadius: radius,
                style: .continuous
            )
        } else {
            shape = UnevenRoundedRectangle(
                topLeadingRadius: radius,
                bottomLeadingRadius: radius,
                bottomTrailingRadius: 0,
                topTrailingRadius: 0,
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
    var onOpenNewNotePicker: () -> Void

    private var showsDrawer: Bool {
        store.isDrawerOpen && store.selectedNote != nil
    }

    var body: some View {
        ZStack {
            if let tuckedNote = store.tuckedPinnedNote {
                tuckedLayout(note: tuckedNote)
                    .transition(tuckHandleTransition)
            } else if store.isDrawerOpen || store.isRailHovered {
                verticalLayout
                    .transition(.opacity)
            } else if let deleted = store.recentlyDeletedNote {
                undoDeleteToast(snapshot: deleted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edgeAlignment)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: store.isDrawerOpen) { _, _ in
            onLayoutNeedUpdate()
        }
        .onChange(of: store.isPinnedTucked) { _, _ in
            onLayoutNeedUpdate()
        }
        .onChange(of: store.isRailHovered) { _, _ in
            onLayoutNeedUpdate()
        }
        .onChange(of: store.settings.edge) { _, _ in
            onLayoutNeedUpdate()
        }
        .onChange(of: store.settings.drawerSize) { _, _ in
            onLayoutNeedUpdate()
        }
        .onChange(of: store.activeNotes.count) { _, _ in
            onLayoutNeedUpdate()
        }
        .onChange(of: store.recentlyDeletedNote != nil) { _, _ in
            onLayoutNeedUpdate()
        }
        .onChange(of: store.isTransientPopupOpen) { _, _ in
            onPopupStateChange()
        }
    }

    @ViewBuilder private func undoDeleteToast(snapshot: DopamineStore.DeletedNoteSnapshot) -> some View {
        let title = snapshot.note.title.isEmpty ? tr("note.untitled") : snapshot.note.title
        HStack(spacing: 8) {
            Image(systemName: "trash")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
            Text(tr("note.deleted_toast", title))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            Button(tr("note.undo_delete")) {
                store.undoLastDelete()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.mini)
            Button {
                store.dismissUndoDelete()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(red: 0.11, green: 0.115, blue: 0.13).opacity(0.96))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.white.opacity(0.16), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.4), radius: 10, x: 0, y: 3)
        .padding(.horizontal, 8)
    }

    @ViewBuilder private func tuckedLayout(note: StickyNote) -> some View {
        PinnedTuckHandle(store: store, note: note)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edgeAlignment)
    }

    private var edgeAlignment: Alignment {
        store.settings.edge == .left ? .leading : .trailing
    }

    private var edgeAnchor: UnitPoint {
        store.settings.edge == .left ? .leading : .trailing
    }

    private var drawerTransition: AnyTransition {
        let dx: CGFloat = store.settings.edge == .left ? -22 : 22
        return .opacity.combined(with: .offset(x: dx, y: 0))
    }

    private var tuckHandleTransition: AnyTransition {
        let dx: CGFloat = store.settings.edge == .left ? -18 : 18
        return .opacity
            .combined(with: .scale(scale: 0.78, anchor: edgeAnchor))
            .combined(with: .offset(x: dx, y: 0))
    }

    @ViewBuilder private var verticalLayout: some View {
        let edge = store.settings.edge
        HStack(spacing: 8) {
            if edge == .right {
                if showsDrawer, let note = store.selectedNote {
                    StickyDrawerView(store: store, note: note, onOpenSearch: onOpenSearch)
                        .transition(drawerTransition)
                }
                if showsDrawer {
                    Spacer(minLength: 0)
                }
                EdgeTabsRail(store: store, onOpenNewNotePicker: onOpenNewNotePicker)
            } else {
                EdgeTabsRail(store: store, onOpenNewNotePicker: onOpenNewNotePicker)
                if showsDrawer, let note = store.selectedNote {
                    StickyDrawerView(store: store, note: note, onOpenSearch: onOpenSearch)
                        .transition(drawerTransition)
                }
                if showsDrawer {
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge == .right ? .trailing : .leading)
        .padding(.vertical, 8)
    }
}

struct EdgeTabsRail: View {
    @Bindable var store: DopamineStore
    var onOpenNewNotePicker: () -> Void

    @State private var pulsePhase: Bool = false
    @State private var hoveringNewNote: Bool = false

    private var edge: ScreenEdge { store.settings.edge }
    private var showsLabels: Bool { store.isRailHovered && !store.isDrawerOpen }

    private var floatingAlignment: Alignment {
        edge == .left ? .leading : .trailing
    }

    private var floatingLabelSize: CGSize {
        CGSize(width: 144, height: 30)
    }

    private var floatingLabelOffset: CGSize {
        edge == .left
            ? CGSize(width: floatingLabelSize.width + 6, height: 0)
            : CGSize(width: -(floatingLabelSize.width + 6), height: 0)
    }

    @ViewBuilder private func floatingLabel(
        title: String,
        icon: String,
        accent: Color,
        isPinned: Bool,
        isDue: Bool
    ) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.96))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 2)
            if isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
            }
            if isDue {
                Image(systemName: "clock.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .padding(.horizontal, 10)
        .frame(width: floatingLabelSize.width, height: floatingLabelSize.height)
        .background {
            if store.settings.appleGlassStyle {
                GlassShapeFill(
                    shape: RoundedRectangle(cornerRadius: 9, style: .continuous),
                    tint: accent,
                    fallback: Color(red: 0.10, green: 0.105, blue: 0.12).opacity(0.97),
                    glassFillOpacity: 0.10,
                    glassTintOpacity: 0.28
                )
            } else {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color(red: 0.10, green: 0.105, blue: 0.12).opacity(0.97))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(accent.opacity(0.75), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.42), radius: 10, x: 0, y: 3)
        .allowsHitTesting(false)
    }

    private var inwardChevron: String {
        edge == .left ? "chevron.right" : "chevron.left"
    }

    var body: some View {
        Group {
            if store.isDrawerOpen || store.isRailHovered {
                verticalRail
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

    private var needsScroll: Bool {
        let requiredHeight = CGFloat(store.activeNotes.count) * 40 + 76
        if store.isDrawerOpen {
            return requiredHeight > store.settings.drawerSize.openPanelHeight
        }
        let maxScreenHeight = (NSScreen.main?.visibleFrame.height ?? 900) - 40
        return requiredHeight > maxScreenHeight
    }

    private var verticalRail: some View {
        VStack(alignment: edge == .right ? .trailing : .leading, spacing: 6) {
            if needsScroll {
                ScrollView(.vertical, showsIndicators: false) {
                    tabsStack
                        .padding(.vertical, 8)
                        .padding(edge == .right ? .leading : .trailing, 14)
                }
                .scrollBounceBehavior(.basedOnSize)
            } else {
                tabsStack
            }
            if store.isRailHovered || store.isDrawerOpen {
                newNoteTab
                    .transition(.opacity)
            }
        }
    }

    private var tabsStack: some View {
        VStack(alignment: edge == .right ? .trailing : .leading, spacing: 6) {
            ForEach(store.activeNotes) { note in
                noteTab(note)
                    .draggable(note.id.uuidString)
                    .dropDestination(for: String.self) { items, _ in
                        guard let dropped = items.first,
                              let draggedID = UUID(uuidString: dropped) else { return false }
                        store.reorderActiveNote(draggedID: draggedID, to: note.id)
                        return true
                    }
            }
        }
    }

    private func noteTabSize(showLabel: Bool, eased: CGFloat) -> CGSize {
        let baseWidth: CGFloat = store.isDrawerOpen ? 40 : (showLabel ? 144 : 28)
        let width = showLabel ? baseWidth + eased * 52 : baseWidth
        let height: CGFloat = (showLabel || store.isDrawerOpen) ? 34 : 30
        return CGSize(width: width, height: height)
    }

    private func newNoteSize(showLabel: Bool) -> CGSize {
        let width: CGFloat = showLabel ? 144 : 40
        let height: CGFloat = (showLabel || store.isDrawerOpen) ? 34 : 30
        return CGSize(width: width, height: height)
    }

    @ViewBuilder private func noteTab(_ note: StickyNote) -> some View {
        let isSelected = store.isDrawerOpen && store.activeNoteID == note.id
        let isHovered = store.hoveredTabID == note.id
        let isTargeted = isHovered && !store.isDrawerOpen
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
        let scaleAnchor: UnitPoint = edge == .left ? .leading : .trailing
        let hoverOffset: CGSize = edge == .left ? CGSize(width: 4, height: 0) : CGSize(width: -4, height: 0)

        Button {
            store.openNote(note.id)
        } label: {
            ZStack {
                if store.settings.appleGlassStyle {
                    GlassShapeFill(
                        shape: shape,
                        tint: note.accent.color,
                        fallback: note.accent.color.opacity(fillOpacity),
                        glassFillOpacity: isSelected ? 0.26 : (isHovered ? 0.22 : 0.14),
                        glassTintOpacity: isSelected ? 0.78 : (isHovered ? 0.72 : 0.54),
                        interactive: true
                    )
                } else {
                    shape.fill(note.accent.color.opacity(fillOpacity))
                }

                if eased > 0 {
                    shape.fill(Color.white.opacity(0.24))
                        .frame(width: max(1, width * eased), height: height)
                        .frame(width: width, height: height, alignment: edge == .right ? .trailing : .leading)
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
        .overlay(alignment: floatingAlignment) {
            Group {
                if store.isDrawerOpen && isHovered && !store.isTuckAnimating && !needsScroll {
                    let title = note.title.isEmpty ? tr("note.untitled") : note.title
                    floatingLabel(
                        title: title,
                        icon: "note.text",
                        accent: note.accent.color,
                        isPinned: note.isPinned,
                        isDue: isDue
                    )
                    .offset(floatingLabelOffset)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            .transaction { transaction in
                if store.isTuckAnimating {
                    transaction.animation = nil
                }
            }
        }
        .animation(.spring(response: 0.2, dampingFraction: 0.84), value: isHovered)
        .onHover { hovering in
            if hovering {
                store.tabHoverBegan(note.id)
            } else {
                store.tabHoverEnded(note.id)
            }
        }
        .help(
            store.isTuckAnimating
                ? ""
                : (store.isDrawerOpen
                    ? (needsScroll ? (note.title.isEmpty ? tr("note.untitled") : note.title) : "")
                    : tr("rail.pull_help"))
        )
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
                if store.settings.appleGlassStyle {
                    GlassShapeFill(
                        shape: shape,
                        tint: Color(white: 0.65),
                        fallback: Color(white: 0.15, opacity: 0.94),
                        glassFillOpacity: 0.08,
                        glassTintOpacity: 0.18,
                        interactive: true
                    )
                } else {
                    shape.fill(Color(white: 0.15, opacity: 0.94))
                }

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
        .overlay(alignment: floatingAlignment) {
            Group {
                if store.isDrawerOpen && hoveringNewNote && !store.isTuckAnimating {
                    floatingLabel(
                        title: tr("rail.new_note"),
                        icon: "plus",
                        accent: Color.white.opacity(0.35),
                        isPinned: false,
                        isDue: false
                    )
                    .offset(floatingLabelOffset)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            .transaction { transaction in
                if store.isTuckAnimating {
                    transaction.animation = nil
                }
            }
        }
        .animation(.spring(response: 0.2, dampingFraction: 0.84), value: hoveringNewNote)
        .help((store.isTuckAnimating || store.isDrawerOpen) ? "" : tr("rail.new_note"))
        .brightness(hoveringNewNote ? 0.08 : 0)
        .scaleEffect(hoveringNewNote ? 1.06 : 1.0, anchor: edge == .left ? .leading : .trailing)
        .animation(.spring(response: 0.26, dampingFraction: 0.72), value: hoveringNewNote)
        .onHover { hoveringNewNote = $0 }
        .transition(.opacity)
    }
}

struct PinnedTuckHandle: View {
    @Bindable var store: DopamineStore
    let note: StickyNote

    @State private var isHovered = false

    private var edge: ScreenEdge { store.settings.edge }
    private var title: String { note.title.isEmpty ? tr("note.untitled") : note.title }
    private var shape: EdgeTabShape { EdgeTabShape(edge: edge) }

    private var handleSize: CGSize {
        CGSize(width: 42, height: 144)
    }

    private var scaleAnchor: UnitPoint {
        edge == .left ? .leading : .trailing
    }

    private var hoverOffset: CGSize {
        edge == .left ? CGSize(width: 3, height: 0) : CGSize(width: -3, height: 0)
    }

    var body: some View {
        Button {
            store.openNote(note.id)
        } label: {
            ZStack {
                if store.settings.appleGlassStyle {
                    GlassShapeFill(
                        shape: shape,
                        tint: note.accent.color,
                        fallback: note.accent.color.opacity(isHovered ? 1.0 : 0.94),
                        glassFillOpacity: isHovered ? 0.26 : 0.16,
                        glassTintOpacity: isHovered ? 0.78 : 0.58,
                        interactive: true
                    )
                } else {
                    shape.fill(note.accent.color.opacity(isHovered ? 1.0 : 0.94))
                    shape.fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.12), Color.black.opacity(0.18)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
                handleContent
            }
            .frame(width: handleSize.width, height: handleSize.height)
            .clipShape(shape)
            .overlay(
                shape.stroke(
                    Color.white.opacity(isHovered ? 0.62 : 0.16),
                    lineWidth: isHovered ? 1.5 : 1
                )
            )
            .shadow(color: .black.opacity(0.36), radius: isHovered ? 12 : 8, x: 0, y: 3)
            .scaleEffect(isHovered ? 1.05 : 1.0, anchor: scaleAnchor)
            .offset(isHovered ? hoverOffset : .zero)
            .animation(.spring(response: 0.32, dampingFraction: 0.72), value: isHovered)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .help(store.isTuckAnimating ? "" : tr("note.tucked_help"))
        .accessibilityLabel(Text(tr("note.tucked_help")))
        .onHover { isHovered = $0 }
    }

    @ViewBuilder private var handleContent: some View {
        VStack(spacing: 7) {
            pinIcon
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.97))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: 94, alignment: .leading)
                .rotationEffect(.degrees(-90))
                .frame(width: 22, height: 94)
        }
    }

    private var pinIcon: some View {
        Image(systemName: "pin.fill")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white.opacity(0.95))
            .shadow(color: .black.opacity(0.25), radius: 1, x: 0, y: 1)
    }
}
