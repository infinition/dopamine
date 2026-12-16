import SwiftUI

struct StickyDrawerView: View {
    @Bindable var store: DopamineStore
    var note: StickyNote
    var onOpenSearch: () -> Void

    @State private var showColorPicker = false
    @State private var showReminderPicker = false
    @State private var showQuickReminder = false
    @State private var showDeleteConfirm = false
    @State private var editingTaskID: UUID? = nil
    @State private var editTaskTitle = ""
    @State private var editTaskIncludeDue = false
    @State private var editTaskDue = Date()
    @State private var newTaskTitle = ""
    @State private var newTaskDue = Date().addingTimeInterval(3600)
    @State private var includeDueDate = false
    @State private var newTaskPriority: TaskPriority = .none
    @State private var editor = RichTextController()

    private var hasPresentedPopover: Bool {
        showColorPicker || showReminderPicker || showQuickReminder || showDeleteConfirm || editingTaskID != nil
    }

    private var bindingNote: Binding<StickyNote> {
        Binding(
            get: { store.notes.first(where: { $0.id == note.id }) ?? note },
            set: { store.updateNote($0) }
        )
    }

    var body: some View {
        let _ = store.dueEvaluationTick
        let current = store.notes.first(where: { $0.id == note.id }) ?? note

        VStack(spacing: 0) {
            // En-tete
            HStack(spacing: 8) {
                Button {
                    showColorPicker.toggle()
                } label: {
                    Circle()
                        .fill(current.accent.color)
                        .frame(width: 10, height: 10)
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showColorPicker) {
                    HStack(spacing: 8) {
                        ForEach(NoteAccent.allCases) { accent in
                            Circle()
                                .fill(accent.color)
                                .frame(width: 16, height: 16)
                                .onTapGesture {
                                    var updated = current
                                    updated.accent = accent
                                    store.updateNote(updated)
                                    showColorPicker = false
                                }
                        }
                    }
                    .padding(10)
                    .preferredColorScheme(.dark)
                }

                TextField(tr("note.title_placeholder"), text: bindingNote.title)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))

                Spacer()

                Button {
                    var updated = current
                    updated.isPinned.toggle()
                    store.updateNote(updated)
                } label: {
                    Image(systemName: current.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 11.5))
                        .foregroundStyle(current.isPinned ? current.accent.color : .white.opacity(0.55))
                }
                .buttonStyle(.plain)
                .help(tr("note.pin_help"))

                Button(action: onOpenSearch) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .buttonStyle(.plain)
                .help(tr("note.search_settings_help"))
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)

            // Barre d'actions rapides
            HStack(spacing: 12) {
                Button {
                    showReminderPicker = false
                    showQuickReminder.toggle()
                } label: {
                    Label(tr("note.quick_reminder"), systemImage: "bell.badge")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.75))
                .popover(isPresented: $showQuickReminder, arrowEdge: .bottom) {
                    QuickReminderPopover(noteTitle: current.title) { title, due in
                        store.addQuickReminder(to: current.id, title: title, due: due)
                        showQuickReminder = false
                    }
                }

                Button {
                    showQuickReminder = false
                    showReminderPicker.toggle()
                } label: {
                    Label(tr("note.add_task"), systemImage: "checkmark.square")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.75))

                if current.tasks.contains(where: { $0.isCompleted }) {
                    Button(tr("note.clear_done")) {
                        store.clearCompletedTasks(in: current.id)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.48))
                }

                Spacer()

                Text(tr("note.format_hint"))
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.32))
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 8)

            Divider().overlay(Color.white.opacity(0.08))

            // Bandeau erreur coffre
            if let vaultError = store.vaultErrorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "lock.trianglebadge.exclamationmark.fill")
                        .foregroundStyle(.red)
                    Text(vaultError)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if store.vaultLoadError != nil {
                        Button(tr("vault.retry")) {
                            store.retryVaultLoad()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.red.opacity(0.18))
            }

            // Bandeau conflit Apple Notes
            if let conflict = current.conflict {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(tr("note.conflict.title"))
                            .font(.system(size: 11, weight: .semibold))
                        Spacer()
                    }
                    Text(conflict.remoteBody)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(2)
                    HStack(spacing: 8) {
                        Button(tr("note.conflict.keep_mac")) {
                            store.resolveConflict(noteID: current.id, strategy: .keepMac)
                        }
                        Button(tr("note.conflict.keep_apple")) {
                            store.resolveConflict(noteID: current.id, strategy: .keepAppleNotes)
                        }
                        Button(tr("note.conflict.keep_both")) {
                            store.resolveConflict(noteID: current.id, strategy: .keepBoth)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .font(.system(size: 10.5))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.orange.opacity(0.16))
            }

            // Ajout rapide de tache avec rappel optionnel
            if showReminderPicker {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        TextField(tr("note.new_task_placeholder"), text: $newTaskTitle)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5))
                            .onSubmit { commitNewTask(to: current.id) }
                        Button(tr("note.ok")) { commitNewTask(to: current.id) }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                    }
                    HStack {
                        Toggle(tr("note.reminder"), isOn: $includeDueDate)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 11))
                        if includeDueDate {
                            DatePicker("", selection: $newTaskDue, displayedComponents: [.date, .hourAndMinute])
                                .labelsHidden()
                                .controlSize(.mini)
                        }
                    }
                    HStack(spacing: 8) {
                        Text(tr("task.priority"))
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.7))
                        Picker("", selection: $newTaskPriority) {
                            ForEach(TaskPriority.allCases) { priority in
                                Text(priority.label).tag(priority)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.mini)
                        .frame(maxWidth: 130)
                    }
                }
                .padding(10)
                .background(Color.white.opacity(0.05))
            }

            // Zone checklists (reordonnables) + editeur riche NSTextView
            VStack(alignment: .leading, spacing: 0) {
                if !current.tasks.isEmpty {
                    List {
                        ForEach(current.tasks) { task in
                            HStack(alignment: .top, spacing: 8) {
                                Button {
                                    var t = task
                                    t.isCompleted.toggle()
                                    store.syncTask(t, in: current.id)
                                } label: {
                                    Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 13))
                                        .foregroundStyle(
                                            task.isDue ? current.accent.color :
                                            (task.isCompleted ? .white.opacity(0.35) : .white.opacity(0.70))
                                        )
                                }
                                .buttonStyle(.plain)

                                if editingTaskID == task.id {
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack(spacing: 6) {
                                            TextField(tr("note.new_task_placeholder"), text: $editTaskTitle)
                                                .textFieldStyle(.plain)
                                                .font(.system(size: store.settings.fontSize))
                                                .onSubmit { saveEditedTask(task, in: current.id) }
                                            Button(tr("note.save")) {
                                                saveEditedTask(task, in: current.id)
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .controlSize(.mini)
                                            Button(tr("shortcuts.cancel")) {
                                                editingTaskID = nil
                                            }
                                            .buttonStyle(.bordered)
                                            .controlSize(.mini)
                                        }
                                        HStack(spacing: 6) {
                                            Toggle(tr("note.reminder"), isOn: $editTaskIncludeDue)
                                                .toggleStyle(.checkbox)
                                                .font(.system(size: 10.5))
                                            if editTaskIncludeDue {
                                                DatePicker("", selection: $editTaskDue, displayedComponents: [.date, .hourAndMinute])
                                                    .labelsHidden()
                                                    .controlSize(.mini)
                                            }
                                        }
                                    }
                                    .padding(6)
                                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                } else {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(task.title)
                                            .font(.system(size: store.settings.fontSize))
                                            .strikethrough(task.isCompleted)
                                            .foregroundStyle(task.isCompleted ? .white.opacity(0.4) : .white.opacity(0.92))
                                            .contentShape(Rectangle())
                                            .onTapGesture {
                                                beginEditingTask(task)
                                            }
                                        if task.dueDate != nil || task.priority != .none {
                                            HStack(spacing: 6) {
                                                if let due = task.dueDate {
                                                    Text(trDate(due))
                                                        .font(.system(size: 10.5))
                                                        .foregroundStyle(task.isDue ? current.accent.color : .white.opacity(0.45))
                                                }
                                                if task.priority != .none {
                                                    Label(task.priority.label, systemImage: "flag.fill")
                                                        .font(.system(size: 10.5))
                                                        .foregroundStyle(task.priority.tint)
                                                }
                                            }
                                        }
                                    }
                                    Spacer()
                                    Button {
                                        beginEditingTask(task)
                                    } label: {
                                        Image(systemName: "pencil")
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .foregroundStyle(.white.opacity(0.28))
                                    }
                                    .buttonStyle(.plain)
                                    .help(tr("note.task_edit"))
                                    Menu {
                                        ForEach(TaskPriority.allCases) { priority in
                                            Button {
                                                var updated = task
                                                updated.priority = priority
                                                store.syncTask(updated, in: current.id)
                                            } label: {
                                                if task.priority == priority {
                                                    Label(priority.label, systemImage: "checkmark")
                                                } else {
                                                    Text(priority.label)
                                                }
                                            }
                                        }
                                    } label: {
                                        Image(systemName: task.priority == .none ? "flag" : "flag.fill")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(task.priority == .none ? Color.white.opacity(0.28) : task.priority.tint)
                                    }
                                    .menuStyle(.borderlessButton)
                                    .menuIndicator(.hidden)
                                    .fixedSize()
                                    .help(tr("task.priority"))
                                    Button {
                                        store.deleteTask(task, in: current.id)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 9, weight: .semibold))
                                            .foregroundStyle(.white.opacity(0.28))
                                    }
                                    .buttonStyle(.plain)
                                    .help(tr("note.task_delete"))
                                }
                            }
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 3, leading: 14, bottom: 3, trailing: 12))
                        }
                        .onMove { source, destination in
                            store.moveTasks(in: current.id, from: source, to: destination)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .frame(maxHeight: min(CGFloat(current.tasks.count) * 38 + 12, 180))

                    Divider().overlay(Color.white.opacity(0.06))
                }

                formattingBar
                    .padding(.horizontal, 12)
                    .padding(.top, 6)

                RichTextEditor(
                    plainText: current.body,
                    rtfData: current.rtfData,
                    fontSize: store.settings.fontSize,
                    noteID: current.id,
                    controller: editor,
                    initialViewport: store.viewportState(for: current.id),
                    isTransitionAnimating: store.isTuckAnimating,
                    canCaptureViewport: { [weak store] in
                        guard let store else { return false }
                        return store.isDrawerOpen && !store.isTuckAnimating
                    },
                    onViewportChange: { [weak store] targetID, state in
                        store?.recordNoteViewport(id: targetID, state: state)
                    },
                    onCommit: { targetID, body, rtf in
                        store.updateNoteContent(id: targetID, body: body, rtfData: rtf)
                    }
                )
                .frame(maxWidth: .infinity, minHeight: 90, maxHeight: .infinity)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            // Bandeau erreur dictée vocale
            if let dictationError = store.voice.lastError {
                HStack(spacing: 8) {
                    Image(systemName: "mic.slash.fill")
                        .foregroundStyle(.orange)
                    Text(dictationError.localizedMessage)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button {
                        store.voice.clearError()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.orange.opacity(0.16))
            }

            // Bandeau dictée vocale en direct
            if store.voice.isRecording {
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 7, height: 7)
                    Text(store.voice.liveTranscript.isEmpty ? tr("dictation.listening") : store.voice.liveTranscript)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(store.voice.liveTranscript.isEmpty ? 0.65 : 0.95))
                        .lineLimit(2)
                        .truncationMode(.head)
                    Spacer(minLength: 4)
                    Button(tr("dictation.stop")) {
                        store.voice.toggle(language: store.settings.language) { _ in }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.red.opacity(0.14))
            }

            Divider().overlay(Color.white.opacity(0.08))

            // Pied de note : Archive, Delete, Dictee locale
            HStack {
                Button {
                    store.archiveNote(current.id)
                } label: {
                    Label(tr("note.archive"), systemImage: "minus.circle")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.50))

                Button {
                    showDeleteConfirm = true
                } label: {
                    Label(tr("note.delete"), systemImage: "trash")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.50))
                .padding(.leading, 8)
                .popover(isPresented: $showDeleteConfirm, arrowEdge: .top) {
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
                                store.deleteNote(current.id)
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

                Spacer()

                Button {
                    store.voice.toggle(language: store.settings.language) { transcript in
                        Task { @MainActor in
                            store.appendTranscript(transcript, to: current.id)
                        }
                    }
                } label: {
                    Image(systemName: store.voice.isRecording ? "waveform.circle.fill" : "mic.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(store.voice.isRecording ? .red : current.accent.color)
                }
                .buttonStyle(.plain)
                .help(tr("note.dictation_help", store.settings.shortcuts.dictation.displayLabel))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
        }
        .frame(width: store.settings.drawerSize.drawerWidth)
        .frame(maxHeight: .infinity)
        .background {
            if store.settings.appleGlassStyle {
                GlassPanelBackground(cornerRadius: 14, accent: current.accent.color)
            } else {
                ZStack {
                    VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                    Color(red: 0.09, green: 0.095, blue: 0.11, opacity: 0.72)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    current.hasDueReminder ? current.accent.color : Color.white.opacity(0.12),
                    lineWidth: current.hasDueReminder ? 1.8 : 1
                )
        )
        .shadow(
            color: current.hasDueReminder ? current.accent.color.opacity(0.45) : .black.opacity(0.42),
            radius: current.hasDueReminder ? 18 : 14
        )
        .onChange(of: note.id) { _, _ in
            showColorPicker = false
            showReminderPicker = false
            showQuickReminder = false
            showDeleteConfirm = false
            editingTaskID = nil
            newTaskTitle = ""
            includeDueDate = false
            newTaskPriority = .none
        }
        .onChange(of: hasPresentedPopover) { _, open in
            store.isTransientPopupOpen = open
        }
        .onDisappear {
            store.isTransientPopupOpen = false
        }
    }

    private var formattingBar: some View {
        HStack(spacing: 4) {
            formatButton("bold", helpKey: "format.bold") { editor.toggleBold() }
            formatButton("italic", helpKey: "format.italic") { editor.toggleItalic() }
            formatButton("underline", helpKey: "format.underline") { editor.toggleUnderline() }
            formatButton("strikethrough", helpKey: "format.strikethrough") { editor.toggleStrikethrough() }

            Divider()
                .frame(height: 14)
                .overlay(Color.white.opacity(0.12))
                .padding(.horizontal, 2)

            formatButton("list.bullet", helpKey: "format.bullet_list") { editor.toggleBulletList() }
            formatButton("list.number", helpKey: "format.numbered_list") { editor.toggleNumberedList() }
            formatButton("checklist", helpKey: "format.checklist") { editor.toggleChecklist() }

            Divider()
                .frame(height: 14)
                .overlay(Color.white.opacity(0.12))
                .padding(.horizontal, 2)

            formatButton("text.alignleft", helpKey: "format.align_left") { editor.align(.left) }
            formatButton("text.aligncenter", helpKey: "format.align_center") { editor.align(.center) }
            formatButton("text.alignright", helpKey: "format.align_right") { editor.align(.right) }

            Spacer(minLength: 0)
        }
    }

    private func formatButton(_ symbol: String, helpKey: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.72))
                .frame(width: 22, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tr(helpKey))
        .accessibilityLabel(Text(tr(helpKey)))
    }

    private func beginEditingTask(_ task: TaskItem) {
        editingTaskID = task.id
        editTaskTitle = task.title
        editTaskIncludeDue = task.dueDate != nil
        editTaskDue = task.dueDate ?? Date().addingTimeInterval(3600)
    }

    private func saveEditedTask(_ task: TaskItem, in noteID: UUID) {
        let trimmed = editTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var updated = task
        updated.title = trimmed
        updated.dueDate = editTaskIncludeDue ? editTaskDue : nil
        store.syncTask(updated, in: noteID)
        editingTaskID = nil
    }

    private func commitNewTask(to noteID: UUID) {
        let trimmed = newTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.addTask(
            to: noteID,
            title: trimmed,
            due: includeDueDate ? newTaskDue : nil,
            priority: newTaskPriority
        )
        newTaskTitle = ""
        includeDueDate = false
        newTaskPriority = .none
        showReminderPicker = false
    }
}
