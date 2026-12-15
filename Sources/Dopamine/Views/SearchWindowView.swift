import SwiftUI
import AppKit
import Carbon.HIToolbox

enum SidebarSection: String, CaseIterable, Identifiable {
    case search = "sidebar.search"
    case archived = "sidebar.archived"
    case general = "sidebar.general"
    case sync = "sidebar.sync"
    case shortcuts = "sidebar.shortcuts"

    var id: String { rawValue }
    var title: String { tr(rawValue) }

    var icon: String {
        switch self {
        case .search: return "magnifyingglass"
        case .archived: return "minus.circle"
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
    @State private var showDeleteConfirm = false
    @State private var backupStatusMessage: String? = nil
    @State private var backupStatusIsError = false
    @State private var showBackupPassphraseSheet = false
    @State private var backupSheetIsRestore = false
    @State private var pendingRestoreData: Data? = nil
    @State private var backupPassphrase = ""

    private var filteredNotes: [StickyNote] {
        let source = section == .archived ? store.archivedNotes : store.notes
        guard !query.isEmpty else { return source }
        return source.filter {
            $0.title.localizedCaseInsensitiveContains(query) ||
            $0.body.localizedCaseInsensitiveContains(query) ||
            $0.tasks.contains { $0.title.localizedCaseInsensitiveContains(query) }
        }
    }

    private var selectedPreviewNote: StickyNote? {
        guard let id = previewNoteID else { return nil }
        return filteredNotes.first { $0.id == id }
    }

    var body: some View {
        NavigationSplitView {
            List(SidebarSection.allCases, selection: $section) { item in
                Label(item.title, systemImage: item.icon)
                    .tag(item)
            }
            .listStyle(.sidebar)
            .frame(minWidth: 180)
        } detail: {
            VStack(spacing: 0) {
                if let vaultError = store.vaultErrorMessage {
                    HStack(spacing: 10) {
                        Image(systemName: "lock.trianglebadge.exclamationmark.fill")
                            .foregroundStyle(.red)
                        Text(vaultError)
                            .font(.system(size: 12))
                        Spacer()
                        if store.vaultLoadError != nil {
                            Button(tr("vault.retry")) {
                                store.retryVaultLoad()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.red.opacity(0.18))
                    Divider()
                }
                if let deleted = store.recentlyDeletedNote {
                    let title = deleted.note.title.isEmpty ? tr("note.untitled") : deleted.note.title
                    HStack(spacing: 10) {
                        Image(systemName: "trash")
                            .foregroundStyle(.secondary)
                        Text(tr("note.deleted_toast", title))
                            .font(.system(size: 12))
                        Spacer()
                        Button(tr("note.undo_delete")) {
                            store.undoLastDelete()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        Button {
                            store.dismissUndoDelete()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.06))
                    Divider()
                }
                Group {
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
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 760, minHeight: 480)
        .preferredColorScheme(.dark)
        .onChange(of: section) { _, _ in
            previewNoteID = nil
            showDeleteConfirm = false
        }
        .onChange(of: filteredNotes.map(\.id)) { _, validIDs in
            if let current = previewNoteID, !validIDs.contains(current) {
                previewNoteID = nil
                showDeleteConfirm = false
            }
        }
        .sheet(isPresented: $showBackupPassphraseSheet) {
            backupPassphraseSheet
        }
    }

    private var searchDetailView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(tr("search.placeholder"), text: $query)
                    .textFieldStyle(.plain)
                Spacer()
                if let note = selectedPreviewNote {
                    if note.isArchived {
                        Button(tr("search.restore")) {
                            store.restoreNote(note.id)
                            store.openNote(note.id)
                        }
                        .buttonStyle(.bordered)
                    } else {
                        Button(tr("search.open_side")) {
                            store.openNote(note.id)
                        }
                        .buttonStyle(.bordered)
                    }

                    Button {
                        exportSingleNoteMarkdown(note)
                    } label: {
                        Label(tr("export.markdown_note"), systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.bordered)

                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .help(tr("note.delete"))
                    .popover(isPresented: $showDeleteConfirm, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(tr("note.delete_confirm_title"))
                                .font(.system(size: 12.5, weight: .semibold))
                            Text(tr("note.delete_confirm_message"))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 8) {
                                Spacer()
                                Button(tr("shortcuts.cancel")) {
                                    showDeleteConfirm = false
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                Button(tr("note.delete"), role: .destructive) {
                                    showDeleteConfirm = false
                                    store.deleteNote(note.id)
                                    previewNoteID = nil
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.red)
                                .controlSize(.small)
                            }
                        }
                        .padding(12)
                        .frame(width: 240)
                        .preferredColorScheme(.dark)
                    }
                }
            }
            .padding(14)

            Divider()

            HSplitView {
                List(filteredNotes, selection: $previewNoteID) { note in
                    HStack(spacing: 8) {
                        Circle().fill(note.accent.color).frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(note.title.isEmpty ? tr("note.untitled") : note.title)
                                    .font(.system(size: 13, weight: .semibold))
                                    .lineLimit(1)
                                if section == .search && note.isArchived {
                                    Text(tr("search.badge.removed"))
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.white.opacity(0.08), in: Capsule())
                                }
                            }
                            Text(note.body.isEmpty ? trPlural("note.task_count", count: note.tasks.count) : note.body)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.vertical, 3)
                }
                .frame(minWidth: 220, maxWidth: 280)

                if let note = selectedPreviewNote {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Text(note.title.isEmpty ? tr("note.untitled") : note.title)
                                    .font(.title3.bold())
                                if note.isArchived {
                                    Text(tr("search.badge.removed"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.white.opacity(0.08), in: Capsule())
                                }
                            }
                            ForEach(note.tasks) { task in
                                HStack(spacing: 6) {
                                    Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(task.isCompleted ? .secondary : .primary)
                                    Text(task.title)
                                        .strikethrough(task.isCompleted)
                                        .foregroundStyle(task.isCompleted ? .secondary : .primary)
                                    if let due = task.dueDate {
                                        Text(trDate(due))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    if task.priority != .none {
                                        Label(task.priority.label, systemImage: "flag.fill")
                                            .font(.caption)
                                            .foregroundStyle(task.priority.tint)
                                    }
                                }
                                .font(.system(size: 13))
                            }
                            previewBodyView(for: note)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                    }
                } else {
                    ContentUnavailableView(tr("search.empty_selection"), systemImage: "note.text")
                }
            }
        }
    }

    @ViewBuilder
    private func previewBodyView(for note: StickyNote) -> some View {
        if let rtfData = note.rtfData,
           let nsAttr = NSAttributedString(rtf: rtfData, documentAttributes: nil),
           let attributed = try? AttributedString(nsAttr, including: \.appKit) {
            Text(attributed)
                .textSelection(.enabled)
        } else {
            Text(note.body)
                .font(.system(size: 13.5))
                .textSelection(.enabled)
        }
    }

    private var generalSettingsView: some View {
        Form {
            Picker(
                tr("settings.general.edge"),
                selection: Binding(
                    get: { store.settings.edge },
                    set: { store.setEdge($0) }
                )
            ) {
                ForEach(ScreenEdge.sideEdges) { edge in
                    Text(edge.label).tag(edge)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: store.settings.edge) { _, _ in
                onEdgeChanged()
            }

            Picker(
                tr("settings.general.drawer_size"),
                selection: $store.settings.drawerSize
            ) {
                ForEach(DrawerSize.allCases) { size in
                    Text(size.label).tag(size)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: store.settings.drawerSize) { _, _ in
                store.persist()
                onEdgeChanged()
            }

            Picker(
                tr("settings.general.monitor_mode"),
                selection: $store.settings.multiMonitorMode
            ) {
                ForEach(MultiMonitorMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .help(tr("settings.general.monitor_mode_help"))
            .onChange(of: store.settings.multiMonitorMode) { _, _ in
                store.persist()
                onEdgeChanged()
            }

            Slider(value: $store.settings.edgeRevealDelay, in: 0...5, step: 0.25) {
                Text(tr("settings.general.edge_reveal_delay", trDecimal(store.settings.edgeRevealDelay, fractionDigits: 2)))
            }
            .onChange(of: store.settings.edgeRevealDelay) { _, _ in store.persist() }

            Slider(value: $store.settings.edgeHideDelay, in: 0...5, step: 0.25) {
                Text(tr("settings.general.edge_hide_delay", trDecimal(store.settings.edgeHideDelay, fractionDigits: 2)))
            }
            .onChange(of: store.settings.edgeHideDelay) { _, _ in store.persist() }

            Slider(value: $store.settings.pinnedAutoHideDelay, in: 5...300, step: 5) {
                Text(tr("settings.general.pinned_auto_hide_delay", trDecimal(store.settings.pinnedAutoHideDelay, fractionDigits: 0)))
            }
            .help(tr("settings.general.pinned_auto_hide_delay_help"))
            .onChange(of: store.settings.pinnedAutoHideDelay) { _, _ in
                store.persist()
                store.reschedulePinnedHideIfNeeded()
            }

            Toggle(tr("settings.general.hover"), isOn: $store.settings.hoverToOpen)
                .onChange(of: store.settings.hoverToOpen) { _, newValue in
                    store.persist()
                    if !newValue { store.cancelTabPull() }
                }

            Toggle(tr("settings.general.apple_glass"), isOn: $store.settings.appleGlassStyle)
                .help(tr("settings.general.apple_glass_help"))
                .onChange(of: store.settings.appleGlassStyle) { _, _ in store.persist() }

            Toggle(
                tr("settings.general.launch_at_login"),
                isOn: Binding(
                    get: { store.settings.launchAtLogin },
                    set: { store.setLaunchAtLogin($0) }
                )
            )

            Slider(value: $store.settings.fontSize, in: 11...18, step: 0.5) {
                Text(tr("settings.general.font_size", trDecimal(store.settings.fontSize)))
            }
            .onChange(of: store.settings.fontSize) { _, _ in store.persist() }

            Picker(
                tr("settings.general.language"),
                selection: Binding(
                    get: { store.settings.language },
                    set: { store.setLanguage($0) }
                )
            ) {
                Text(tr("settings.general.language.system")).tag(AppLanguage.system)
                Text(tr("settings.general.language.english")).tag(AppLanguage.english)
                Text(tr("settings.general.language.french")).tag(AppLanguage.french)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var syncSettingsView: some View {
        Form {
            Section(tr("settings.sync.section")) {
                Toggle(tr("settings.sync.notes"), isOn: $store.settings.syncAppleNotes)
                    .onChange(of: store.settings.syncAppleNotes) { _, _ in
                        store.persist()
                        store.restartNotesSyncLoopIfNeeded()
                    }

                Toggle(tr("settings.sync.reminders"), isOn: $store.settings.syncAppleReminders)
                    .onChange(of: store.settings.syncAppleReminders) { _, _ in
                        store.persist()
                        store.configureRemindersObserver()
                    }
            }
            Section(tr("settings.sync.privacy_section")) {
                Text(tr("settings.sync.privacy_text"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section(tr("export.section")) {
                HStack(spacing: 10) {
                    Button(tr("export.markdown_all")) {
                        exportAllNotesMarkdown()
                    }
                    .buttonStyle(.bordered)

                    Button(tr("export.backup_create")) {
                        backupSheetIsRestore = false
                        backupPassphrase = ""
                        showBackupPassphraseSheet = true
                    }
                    .buttonStyle(.bordered)

                    Button(tr("export.backup_restore")) {
                        beginRestoreBackup()
                    }
                    .buttonStyle(.bordered)
                }

                if let status = backupStatusMessage {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(backupStatusIsError ? .orange : .green)
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var backupPassphraseSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr(backupSheetIsRestore ? "export.restore_title" : "export.backup_title"))
                .font(.headline)
            Text(tr(backupSheetIsRestore ? "export.restore_subtitle" : "export.backup_subtitle"))
                .font(.caption)
                .foregroundStyle(.secondary)
            SecureField(tr("export.passphrase_placeholder"), text: $backupPassphrase)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button(tr("shortcuts.cancel")) {
                    showBackupPassphraseSheet = false
                    pendingRestoreData = nil
                    backupPassphrase = ""
                }
                .buttonStyle(.bordered)
                Button(tr(backupSheetIsRestore ? "export.backup_restore" : "export.backup_create")) {
                    let pass = backupPassphrase
                    showBackupPassphraseSheet = false
                    backupPassphrase = ""
                    if backupSheetIsRestore {
                        finishRestoreBackup(passphrase: pass)
                    } else {
                        finishCreateBackup(passphrase: pass)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(backupPassphrase.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 360)
        .preferredColorScheme(.dark)
    }

    private func exportSingleNoteMarkdown(_ note: StickyNote) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(NoteExporter.sanitizedFilename(for: note.title)).md"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try NoteExporter.markdown(for: note).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            backupStatusIsError = true
            backupStatusMessage = tr("export.error.generic")
        }
    }

    private func exportAllNotesMarkdown() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = tr("export.choose_folder")
        guard panel.runModal() == .OK, let folderURL = panel.url else { return }
        do {
            let count = try NoteExporter.exportNotesToFolder(store.notes, at: folderURL)
            backupStatusIsError = false
            backupStatusMessage = trPlural("export.markdown_done", count: count)
        } catch {
            backupStatusIsError = true
            backupStatusMessage = tr("export.error.generic")
        }
    }

    private func finishCreateBackup(passphrase: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "dopamine-backup.dopamine"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try NoteExporter.exportEncryptedBackup(payload: store.exportPayload(), passphrase: passphrase)
            try data.write(to: url, options: [.atomic])
            backupStatusIsError = false
            backupStatusMessage = tr("export.backup_done")
        } catch {
            backupStatusIsError = true
            backupStatusMessage = tr("export.error.generic")
        }
    }

    private func beginRestoreBackup() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            pendingRestoreData = try Data(contentsOf: url)
            backupSheetIsRestore = true
            backupPassphrase = ""
            showBackupPassphraseSheet = true
        } catch {
            backupStatusIsError = true
            backupStatusMessage = tr("export.error.generic")
        }
    }

    private func finishRestoreBackup(passphrase: String) {
        guard let data = pendingRestoreData else { return }
        pendingRestoreData = nil
        do {
            let payload = try NoteExporter.importEncryptedBackup(data: data, passphrase: passphrase)
            let importedCount = store.importBackupNotes(payload.notes)
            backupStatusIsError = false
            backupStatusMessage = trPlural("export.restore_done", count: importedCount)
        } catch NoteExportError.decryptionFailed {
            backupStatusIsError = true
            backupStatusMessage = tr("export.error.wrong_passphrase")
        } catch {
            backupStatusIsError = true
            backupStatusMessage = tr("export.error.invalid_backup")
        }
    }

    private var shortcutsView: some View {
        Form {
            Section(tr("shortcuts.global.section")) {
                ShortcutRecorderRow(
                    title: tr("shortcuts.toggle"),
                    binding: store.settings.shortcuts.toggleDrawer
                ) { updated in
                    var shortcuts = store.settings.shortcuts
                    shortcuts.toggleDrawer = updated
                    store.updateShortcuts(shortcuts)
                }

                ShortcutRecorderRow(
                    title: tr("shortcuts.dictation"),
                    binding: store.settings.shortcuts.dictation
                ) { updated in
                    var shortcuts = store.settings.shortcuts
                    shortcuts.dictation = updated
                    store.updateShortcuts(shortcuts)
                }

                ShortcutRecorderRow(
                    title: tr("shortcuts.new_note"),
                    binding: store.settings.shortcuts.newNote
                ) { updated in
                    var shortcuts = store.settings.shortcuts
                    shortcuts.newNote = updated
                    store.updateShortcuts(shortcuts)
                }

                if store.settings.shortcuts.toggleDrawer.isOptionLetterOnly ||
                    store.settings.shortcuts.dictation.isOptionLetterOnly ||
                    store.settings.shortcuts.newNote.isOptionLetterOnly {
                    Text(tr("shortcuts.option_warning"))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                HStack {
                    Spacer()
                    Button(tr("shortcuts.reset")) {
                        store.resetShortcuts()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            Section(tr("shortcuts.editor.section")) {
                LabeledContent(tr("shortcuts.formatting"), value: tr("shortcut.format"))
                LabeledContent(tr("shortcuts.strikethrough"), value: tr("shortcut.strikethrough"))
                LabeledContent(tr("shortcuts.close_drawer"), value: tr("shortcut.escape"))
            }
        }
        .formStyle(.grouped)
        .padding()
    }
}

private struct ShortcutRecorderRow: View {
    let title: String
    let binding: HotKeyBinding
    let onChange: (HotKeyBinding) -> Void

    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            if isRecording {
                Text(tr("shortcuts.press_keys"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                Button(tr("shortcuts.cancel")) {
                    stopRecording()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else {
                Text(binding.displayLabel)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                Button(tr("shortcuts.record")) {
                    startRecording()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func startRecording() {
        stopRecording()
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                stopRecording()
                return nil
            }
            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let carbonMods = GlobalHotKeyManager.carbonModifiers(from: modifiers)
            let hasPrimaryModifier = modifiers.contains(.command) || modifiers.contains(.option) || modifiers.contains(.control)
            guard hasPrimaryModifier else { return nil }

            let keyName: String
            if event.keyCode == UInt16(kVK_Space) {
                keyName = "space"
            } else if event.keyCode == UInt16(kVK_Return) {
                keyName = "return"
            } else if event.keyCode == UInt16(kVK_Tab) {
                keyName = "tab"
            } else if let chars = event.charactersIgnoringModifiers?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !chars.isEmpty {
                keyName = chars.lowercased()
            } else {
                return nil
            }

            let updated = HotKeyBinding(
                key: keyName,
                keyCode: UInt32(event.keyCode),
                carbonModifiers: carbonMods
            )
            stopRecording()
            onChange(updated)
            return nil
        }
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        isRecording = false
    }
}
