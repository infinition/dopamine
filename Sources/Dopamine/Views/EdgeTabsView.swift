import SwiftUI

struct EdgeOverlayContainer: View {
    @Bindable var store: DopamineStore
    var onLayoutNeedUpdate: () -> Void
    var onSnapToNearestEdge: () -> Void
    var onOpenSearch: () -> Void

    @State private var closeWorkItem: DispatchWorkItem?

    var body: some View {
        Group {
            if store.settings.edge.isVertical {
                HStack(spacing: 8) {
                    if store.settings.edge == .right {
                        if store.isDrawerOpen, let note = store.selectedNote {
                            StickyDrawerView(store: store, note: note, onOpenSearch: onOpenSearch)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                        Spacer(minLength: 0)
                        EdgeTabsRail(store: store, onSnapToNearestEdge: onSnapToNearestEdge)
                    } else {
                        EdgeTabsRail(store: store, onSnapToNearestEdge: onSnapToNearestEdge)
                        if store.isDrawerOpen, let note = store.selectedNote {
                            StickyDrawerView(store: store, note: note, onOpenSearch: onOpenSearch)
                                .transition(.move(edge: .leading).combined(with: .opacity))
                        }
                        Spacer(minLength: 0)
                    }
                }
            } else {
                VStack(spacing: 8) {
                    if store.settings.edge == .bottom {
                        if store.isDrawerOpen, let note = store.selectedNote {
                            StickyDrawerView(store: store, note: note, onOpenSearch: onOpenSearch)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                        EdgeTabsRail(store: store, onSnapToNearestEdge: onSnapToNearestEdge)
                    } else {
                        EdgeTabsRail(store: store, onSnapToNearestEdge: onSnapToNearestEdge)
                        if store.isDrawerOpen, let note = store.selectedNote {
                            StickyDrawerView(store: store, note: note, onOpenSearch: onOpenSearch)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                }
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity,
                    alignment: store.settings.edge == .top ? .top : .bottom
                )
            }
        }
        .padding(.vertical, 8)
        .onHover { hovering in
            closeWorkItem?.cancel()
            withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                store.isRailHovered = hovering
            }
            if !hovering {
                let item = DispatchWorkItem {
                    store.closeDrawerIfUnpinned()
                }
                closeWorkItem = item
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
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
    }
}

struct EdgeTabsRail: View {
    @Bindable var store: DopamineStore
    var onSnapToNearestEdge: () -> Void

    @State private var pulsePhase: Bool = false

    var body: some View {
        let isVertical = store.settings.edge.isVertical
        let layout = isVertical
            ? AnyLayout(VStackLayout(alignment: store.settings.edge == .right ? .trailing : .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 6))

        layout {
            // Poignee de deplacement vers un autre bord de l'ecran
            if store.isRailHovered {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.45))
                    .padding(5)
                    .background(Circle().fill(Color(white: 0.14, opacity: 0.85)))
                    .help(tr("rail.drag_help"))
                    .gesture(
                        DragGesture(minimumDistance: 12)
                            .onEnded { _ in onSnapToNearestEdge() }
                    )
                    .transition(.opacity)
            }

            ForEach(store.activeNotes) { note in
                let isSelected = store.isDrawerOpen && store.activeNoteID == note.id
                let isDue = note.hasDueReminder
                let showLabel = store.isRailHovered && !store.isDrawerOpen

                Button {
                    store.openNote(note.id)
                } label: {
                    HStack(spacing: 7) {
                        Circle()
                            .fill(note.accent.color)
                            .frame(width: 7, height: 7)
                            .shadow(color: isDue ? note.accent.color : .clear, radius: isDue ? 6 : 0)

                        if showLabel {
                            Text(note.title)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white.opacity(0.92))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(maxWidth: 130, alignment: .leading)
                                .transition(.opacity.combined(with: .scale(scale: 0.94)))
                        }
                    }
                    .padding(.horizontal, showLabel ? 11 : (isVertical ? 5 : 12))
                    .padding(.vertical, showLabel ? 7 : (isVertical ? 12 : 5))
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(
                                showLabel
                                ? Color(white: 0.11, opacity: 0.92)
                                : note.accent.color.opacity(isSelected ? 1.0 : 0.78)
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(
                                isDue
                                ? note.accent.color.opacity(pulsePhase ? 1.0 : 0.35)
                                : Color.white.opacity(showLabel ? 0.12 : 0.0),
                                lineWidth: isDue ? 1.6 : 1
                            )
                    )
                    .shadow(
                        color: isDue ? note.accent.color.opacity(pulsePhase ? 0.85 : 0.25) : .black.opacity(0.30),
                        radius: isDue ? (pulsePhase ? 12 : 5) : 3
                    )
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    if hovering && store.settings.hoverToOpen && !store.isDrawerOpen {
                        store.openNote(note.id)
                    }
                }
            }

            if store.isRailHovered || store.isDrawerOpen {
                Button {
                    store.createNote()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                        if store.isRailHovered && !store.isDrawerOpen {
                            Text(tr("rail.new_note"))
                                .font(.system(size: 11.5, weight: .medium))
                                .lineLimit(1)
                        }
                    }
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, store.isDrawerOpen ? 7 : 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color(white: 0.13, opacity: 0.90))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(Color.white.opacity(0.10), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
        }
        .padding(.trailing, store.settings.edge == .right ? 4 : 0)
        .padding(.leading, store.settings.edge == .left ? 4 : 0)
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
}
