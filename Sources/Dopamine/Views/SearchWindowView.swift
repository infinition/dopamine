import SwiftUI

enum SidebarSection: String, CaseIterable, Identifiable {
    case search = "Search notes"
    case archived = "Archived"
    case general = "General"
    case sync = "Apple Sync"
    case shortcuts = "Shortcuts"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .search: return "magnifyingglass"
        case .archived: return "archivebox"
        case .general: return "gearshape"
        case .sync: return "arrow.triangle.2.circlepath"
        case .shortcuts: return "command"
        }
    }
}

struct SearchWindowView: View {
    @Bindable var store: DopamineStore
    var onEdgeChanged: () -> Void

    @State private var section: SidebarSection = .search
    @State private var query: String = ""
    @State private var previewNoteID: UUID? = nil

    private var filteredNotes: [StickyNote] {
        let source = section == .archived ? store.archivedNotes : store.notes
        guard !query.isEmpty else { return source }
        return source.filter {
            $0.title.localizedCaseInsensitiveContains(query) ||
            $0.body.localizedCaseInsensitiveContains(query) ||
            $0.tasks.contains { $0.title.localizedCaseInsensitiveContains(query) }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(SidebarSection.allCases, selection: $section) { item in
                Label(item.rawValue, systemImage: item.icon)
                    .tag(item)
            }
            .listStyle(.sidebar)
            .frame(minWidth: 180)
        } detail: {
            switch section {
            case .search, .archived:
                searchDetailView
            case .general:
                generalSettingsView
            case .sync:
                syncSettingsView
            case .shortcuts:
                shortcutsView
            }
        }
        .frame(minWidth: 760, minHeight: 480)
        .preferredColorScheme(.dark)
    }

    private var searchDetailView: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Rechercher dans tes notes actives et archivees...", text: $query)
                    .textFieldStyle(.plain)
                Spacer()
                if let id = previewNoteID {
                    Button("Open on the side") {
                        store.restoreNote(id)
                        store.openNote(id)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(14)

            Divider()

            HSplitView {
                List(filteredNotes, selection: $previewNoteID) { note in
                    HStack(spacing: 8) {
                        Circle().fill(note.accent.color).frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(note.title).font(.system(size: 13, weight: .semibold))
                            Text(note.body.isEmpty ? "\(note.tasks.count) taches" : note.body)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.vertical, 3)
                }
                .frame(minWidth: 220, maxWidth: 280)

                if let id = previewNoteID, let note = store.notes.first(where: { $0.id == id }) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(note.title).font(.title3.bold())
                            ForEach(note.tasks) { task in
                                HStack {
                                    Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                                    Text(task.title)
                                }
                                .font(.system(size: 13))
                            }
                            Text(note.body)
                                .font(.system(size: 13.5))
                                .textSelection(.enabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                    }
                } else {
                    ContentUnavailableView("Selectionne une note", systemImage: "note.text")
                }
            }
        }
    }

    private var generalSettingsView: some View {
        Form {
            Picker("Bord d'ecran", selection: $store.settings.edge) {
                ForEach(ScreenEdge.allCases) { edge in
                    Text(edge.label).tag(edge)
                }
            }
            .onChange(of: store.settings.edge) { _, _ in
                store.persist()
                onEdgeChanged()
            }

            Toggle("Ouvrir la note au survol de l'onglet", isOn: $store.settings.hoverToOpen)
                .onChange(of: store.settings.hoverToOpen) { _, _ in store.persist() }

            Slider(value: $store.settings.fontSize, in: 11...18, step: 0.5) {
                Text("Taille du texte (\(String(format: "%.1f", store.settings.fontSize)) pt)")
            }
            .onChange(of: store.settings.fontSize) { _, _ in store.persist() }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var syncSettingsView: some View {
        Form {
            Section("Synchronisation iPhone sans app iOS") {
                Toggle("Synchroniser les textes avec Apple Notes (dossier Dopamine)", isOn: $store.settings.syncAppleNotes)
                    .onChange(of: store.settings.syncAppleNotes) { _, _ in
                        store.persist()
                        store.restartNotesSyncLoopIfNeeded()
                    }

                Toggle("Synchroniser les taches et rappels avec Apple Rappels (liste Dopamine)", isOn: $store.settings.syncAppleReminders)
                    .onChange(of: store.settings.syncAppleReminders) { _, _ in
                        store.persist()
                        store.configureRemindersObserver()
                    }
            }
            Section("Confidentialite & Batterie") {
                Text("Stockage local chiffre AES-256-GCM (cle dans le Trousseau macOS). Synchro Rappels 100% evenementielle (zero polling).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var shortcutsView: some View {
        Form {
            Section("Raccourcis globaux (tous les Spaces)") {
                LabeledContent("Ouvrir / fermer la note active", value: "Option + A")
                LabeledContent("Dictee vocale locale", value: "Ctrl + Option + Espace")
                LabeledContent("Nouvelle note", value: "Option + N")
            }
            Section("Editeur de texte") {
                LabeledContent("Gras / Italique / Souligne", value: "Cmd + B / I / U")
                LabeledContent("Deplacer les onglets de bord", value: "Glisser la poignee sur le rail")
            }
        }
        .formStyle(.grouped)
        .padding()
    }
}
