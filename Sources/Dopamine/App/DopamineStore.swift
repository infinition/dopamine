import Foundation
import SwiftUI
import AppKit
import Observation

@Observable
final class DopamineStore {
    var notes: [StickyNote] = []
    var settings: AppSettings = AppSettings()
    var activeNoteID: UUID? = nil
    var isRailHovered: Bool = false
    var isDrawerOpen: Bool = false
    var dueEvaluationTick: Int = 0

    let voice = VoiceDictationService()
    private let vault = VaultStorage()
    private let notesSync = AppleNotesSync()
    private let remindersSync = RemindersSync()

    private var debounceTasks: [UUID: Task<Void, Never>] = [:]
    private var notesSyncTask: Task<Void, Never>?
    private var nextDueTimer: Timer?
    private var isSystemAsleep: Bool = false

    var activeNotes: [StickyNote] { notes.filter { !$0.isArchived } }
    var archivedNotes: [StickyNote] { notes.filter { $0.isArchived } }

    var selectedNote: StickyNote? {
        guard let id = activeNoteID else { return nil }
        return notes.first { $0.id == id }
    }

    var anyNoteDue: Bool {
        _ = dueEvaluationTick
        return activeNotes.contains { $0.hasDueReminder }
    }

    init() {
        if let loaded = vault.load() {
            self.notes = loaded.notes
            self.settings = loaded.settings
        } else {
            self.notes = [
                StickyNote(
                    title: "Quick",
                    body: "Notes rapides accessibles sur tous tes Spaces.\nRaccourci : Option+A pour ouvrir/fermer.",
                    accent: .amber
                ),
                StickyNote(
                    title: "To-dos",
                    tasks: [
                        TaskItem(title: "Tester Option+A sur un autre bureau virtuel"),
                        TaskItem(title: "Activer la synchro Apple Rappels")
                    ],
                    accent: .cobalt
                ),
                StickyNote(title: "Ideas", body: "", accent: .emerald)
            ]
            persist()
        }

        observePowerState()
        configureRemindersObserver()
        scheduleNextDueTimer()
        restartNotesSyncLoopIfNeeded()
    }

    func persist() {
        vault.save(VaultPayload(notes: notes, settings: settings))
    }

    func toggleDrawer() {
        if isDrawerOpen {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.88)) {
                isDrawerOpen = false
            }
        } else {
            let target = activeNoteID ?? activeNotes.first?.id
            if let target {
                openNote(target)
            } else {
                createNote()
            }
        }
    }

    func triggerGlobalDictation() {
        if !isDrawerOpen {
            let target = activeNoteID ?? activeNotes.first?.id
            if let target { openNote(target) } else { createNote() }
        }
        guard let targetID = activeNoteID else { return }
        voice.toggle { [weak self] transcript in
            guard let self, let idx = self.notes.firstIndex(where: { $0.id == targetID }) else { return }
            var updated = self.notes[idx]
            updated.body += (updated.body.isEmpty ? "" : "\n") + transcript
            updated.rtfData = nil // Force la regeneration RTF avec le texte dicte
            self.updateNote(updated)
        }
    }

    func createNote() {
        let nextColor = NoteAccent.allCases[notes.count % NoteAccent.allCases.count]
        let note = StickyNote(title: "Nouvelle note", accent: nextColor)
        notes.append(note)
        openNote(note.id)
        persist()
    }

    func openNote(_ id: UUID) {
        activeNoteID = id
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            isDrawerOpen = true
        }
        if settings.syncAppleNotes {
            Task { await pullSingleAppleNote(id: id) }
        }
    }

    func closeDrawerIfUnpinned() {
        if let selected = selectedNote, selected.isPinned { return }
        withAnimation(.spring(response: 0.25, dampingFraction: 0.88)) {
            isDrawerOpen = false
        }
    }

    func updateNote(_ updated: StickyNote) {
        guard let idx = notes.firstIndex(where: { $0.id == updated.id }) else { return }
        var copy = updated
        copy.updatedAt = Date()
        notes[idx] = copy
        persist()
        scheduleNextDueTimer()
        scheduleNotesPush(for: copy.id)
    }

    func addTask(to noteID: UUID, title: String = "", due: Date? = nil) {
        guard let idx = notes.firstIndex(where: { $0.id == noteID }) else { return }
        var item = TaskItem(title: title, dueDate: due)
        if settings.syncAppleReminders {
            item.ekIdentifier = remindersSync.upsert(task: item, noteTitle: notes[idx].title)
        }
        notes[idx].tasks.append(item)
        persist()
        scheduleNextDueTimer()
    }

    func syncTask(_ task: TaskItem, in noteID: UUID) {
        guard let nIdx = notes.firstIndex(where: { $0.id == noteID }),
              let tIdx = notes[nIdx].tasks.firstIndex(where: { $0.id == task.id }) else { return }
        var updated = task
        if settings.syncAppleReminders {
            updated.ekIdentifier = remindersSync.upsert(task: updated, noteTitle: notes[nIdx].title)
        }
        notes[nIdx].tasks[tIdx] = updated
        persist()
        scheduleNextDueTimer()
    }

    func moveTasks(in noteID: UUID, from source: IndexSet, to destination: Int) {
        guard let idx = notes.firstIndex(where: { $0.id == noteID }) else { return }
        notes[idx].tasks.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    func clearCompletedTasks(in noteID: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == noteID }) else { return }
        notes[idx].tasks.removeAll { $0.isCompleted }
        persist()
        scheduleNextDueTimer()
    }

    func archiveNote(_ id: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[idx].isArchived = true
        notes[idx].isPinned = false
        if activeNoteID == id { isDrawerOpen = false }
        persist()
        scheduleNextDueTimer()
    }

    func restoreNote(_ id: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[idx].isArchived = false
        persist()
        scheduleNextDueTimer()
    }

    func deleteNote(_ id: UUID) {
        notes.removeAll { $0.id == id }
        if activeNoteID == id {
            activeNoteID = nil
            isDrawerOpen = false
        }
        persist()
        scheduleNextDueTimer()
    }

    enum ConflictResolution { case keepMac, keepAppleNotes, keepBoth }

    func resolveConflict(noteID: UUID, strategy: ConflictResolution) {
        guard let idx = notes.firstIndex(where: { $0.id == noteID }),
              let conflict = notes[idx].conflict else { return }
        switch strategy {
        case .keepMac:
            notes[idx].conflict = nil
            scheduleNotesPush(for: noteID)
        case .keepAppleNotes:
            notes[idx].body = conflict.remoteBody
            notes[idx].rtfData = nil
            notes[idx].lastSyncedBodyHash = AppleNotesSync.sha256(conflict.remoteBody)
            notes[idx].conflict = nil
        case .keepBoth:
            let duplicate = StickyNote(
                title: "\(notes[idx].title) (Notes)",
                body: conflict.remoteBody,
                accent: notes[idx].accent
            )
            notes[idx].conflict = nil
            notes.append(duplicate)
            scheduleNotesPush(for: noteID)
        }
        persist()
    }

    // MARK: - Zero-Polling Due Timer (App Nap / Timer Coalescing friendly)

    func scheduleNextDueTimer() {
        nextDueTimer?.invalidate()
        nextDueTimer = nil

        let now = Date()
        let upcomingDates = activeNotes
            .flatMap { $0.tasks }
            .filter { !$0.isCompleted }
            .compactMap { $0.dueDate }
            .filter { $0 > now }

        guard let earliest = upcomingDates.min() else { return }
        let interval = max(1.0, earliest.timeIntervalSince(now))

        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.dueEvaluationTick += 1
            self.scheduleNextDueTimer()
        }
        timer.tolerance = min(5.0, interval * 0.1)
        RunLoop.main.add(timer, forMode: .common)
        nextDueTimer = timer
    }

    // MARK: - Event-Driven Reminders Sync

    func configureRemindersObserver() {
        if settings.syncAppleReminders {
            remindersSync.startObservingChanges { [weak self] in
                Task { await self?.pullRemindersFromEventKit() }
            }
            Task {
                if await remindersSync.requestAccess() {
                    await pullRemindersFromEventKit()
                }
            }
        } else {
            remindersSync.stopObservingChanges()
        }
    }

    @MainActor
    private func pullRemindersFromEventKit() async {
        guard settings.syncAppleReminders else { return }
        let states = await remindersSync.fetchCompletionStates()
        var changed = false
        for nIdx in notes.indices {
            for tIdx in notes[nIdx].tasks.indices {
                if let ekID = notes[nIdx].tasks[tIdx].ekIdentifier,
                   let remote = states[ekID] {
                    if notes[nIdx].tasks[tIdx].isCompleted != remote.completed ||
                       notes[nIdx].tasks[tIdx].title != remote.title ||
                       notes[nIdx].tasks[tIdx].dueDate != remote.due {
                        notes[nIdx].tasks[tIdx].isCompleted = remote.completed
                        notes[nIdx].tasks[tIdx].title = remote.title
                        notes[nIdx].tasks[tIdx].dueDate = remote.due
                        changed = true
                    }
                }
            }
        }
        if changed {
            persist()
            scheduleNextDueTimer()
        }
    }

    // MARK: - Adaptive Apple Notes Sync

    func restartNotesSyncLoopIfNeeded() {
        notesSyncTask?.cancel()
        notesSyncTask = nil
        guard settings.syncAppleNotes else { return }

        notesSyncTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                if self.isSystemAsleep {
                    try? await Task.sleep(for: .seconds(30))
                    continue
                }
                let notesRunning = await self.notesSync.isNotesAppRunning()
                let interval: Double = notesRunning ? 25 : 300
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled, !self.isSystemAsleep, self.settings.syncAppleNotes else { continue }
                for n in self.activeNotes {
                    await self.pullSingleAppleNote(id: n.id)
                }
            }
        }
    }

    private func scheduleNotesPush(for id: UUID) {
        guard settings.syncAppleNotes else { return }
        debounceTasks[id]?.cancel()
        debounceTasks[id] = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await pushNoteToAppleNotes(id: id)
        }
    }

    @MainActor
    private func pushNoteToAppleNotes(id: UUID) async {
        guard let idx = notes.firstIndex(where: { $0.id == id }),
              notes[idx].conflict == nil else { return }
        let note = notes[idx]
        if let newID = await notesSync.pushNote(title: note.title, body: note.body, existingID: note.appleNoteID) {
            notes[idx].appleNoteID = newID
            notes[idx].lastSyncedBodyHash = AppleNotesSync.sha256(note.body)
            persist()
        }
    }

    @MainActor
    private func pullSingleAppleNote(id: UUID) async {
        guard let idx = notes.firstIndex(where: { $0.id == id }),
              let appleID = notes[idx].appleNoteID,
              let remoteText = await notesSync.fetchPlainText(noteID: appleID) else { return }

        let remoteHash = AppleNotesSync.sha256(remoteText)
        let localHash = AppleNotesSync.sha256(notes[idx].body)
        let baseHash = notes[idx].lastSyncedBodyHash

        if remoteHash == localHash { return }
        if baseHash == localHash {
            notes[idx].body = remoteText
            notes[idx].rtfData = nil
            notes[idx].lastSyncedBodyHash = remoteHash
            persist()
        } else if baseHash != remoteHash {
            notes[idx].conflict = SyncConflict(remoteBody: remoteText)
            persist()
        }
    }

    // MARK: - Power Management

    private func observePowerState() {
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.isSystemAsleep = true
        }
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.isSystemAsleep = false
            self?.dueEvaluationTick += 1
            self?.scheduleNextDueTimer()
        }
    }
}
