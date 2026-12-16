import Foundation
import SwiftUI
import AppKit
import Observation
import ServiceManagement

extension Notification.Name {
    static let dopamineLanguageDidChange = Notification.Name("com.infinition.dopamine.languageDidChange")
    static let dopamineShortcutsDidChange = Notification.Name("com.infinition.dopamine.shortcutsDidChange")
}

@MainActor
@Observable
final class DopamineStore {
    struct DeletedNoteSnapshot: Equatable {
        let note: StickyNote
        let index: Int
    }

    var notes: [StickyNote] = []
    var settings: AppSettings = AppSettings()
    var activeNoteID: UUID? = nil
    var isRailHovered: Bool = false
    var isDrawerOpen: Bool = false
    var isPinnedTucked: Bool = false
    var isTuckAnimating: Bool = false
    var isTransientPopupOpen: Bool = false
    var hoveredTabID: UUID? = nil
    var pullingNoteID: UUID? = nil
    var pullProgress: Double = 0
    var dueEvaluationTick: Int = 0
    var recentlyDeletedNote: DeletedNoteSnapshot? = nil

    let voice = VoiceDictationService()
    private let vault = VaultStorage()
    private let notesSync = AppleNotesSync()
    private let remindersSync = RemindersSync()

    private var debounceTasks: [UUID: Task<Void, Never>] = [:]
    private var pendingPersistTask: Task<Void, Never>?
    private var hasPendingPersist = false
    private let persistDebounce: Duration = .milliseconds(500)
    private(set) var vaultLoadError: VaultError?
    private(set) var lastPersistError: VaultError?
    private var inFlightNotePushes: Set<UUID> = []
    private var lastNotePullDates: [UUID: Date] = [:]
    @ObservationIgnored private var liveViewports: [UUID: NoteViewportState] = [:]
    private let observerBag = NotificationObserverBag()
    private var notesSyncTask: Task<Void, Never>?
    private var nextDueTimer: Timer?
    private var isSystemAsleep: Bool = false
    private var pullDelayTask: Task<Void, Never>?
    private var pullTimer: Timer?
    private var pullStartTime: Date?
    private var tuckAnimationTask: Task<Void, Never>?
    private var pinnedHideTask: Task<Void, Never>?
    private var undoDeleteTask: Task<Void, Never>?
    private let pullDelaySeconds: TimeInterval = 0.18
    private let pullDuration: TimeInterval = 1.15

    var activeNotes: [StickyNote] { notes.filter { !$0.isArchived } }
    var archivedNotes: [StickyNote] { notes.filter { $0.isArchived } }

    var selectedNote: StickyNote? {
        guard let id = activeNoteID else { return nil }
        return notes.first { $0.id == id }
    }

    var isPinnedDrawerOpen: Bool {
        isDrawerOpen && selectedNote?.isPinned == true
    }

    var tuckedPinnedNote: StickyNote? {
        guard isPinnedTucked, let note = selectedNote, note.isPinned, !note.isArchived else {
            return nil
        }
        return note
    }

    var hasTuckedPinnedNote: Bool {
        tuckedPinnedNote != nil
    }

    var anyNoteDue: Bool {
        _ = dueEvaluationTick
        return activeNotes.contains { $0.hasDueReminder }
    }

    var vaultErrorMessage: String? {
        if let loadError = vaultLoadError {
            return Self.errorDescription(for: loadError, isLoad: true)
        }
        if let persistError = lastPersistError {
            return Self.errorDescription(for: persistError, isLoad: false)
        }
        return nil
    }

    private static func errorDescription(for error: VaultError, isLoad: Bool) -> String {
        switch error {
        case .keyUnavailable:
            return tr(isLoad ? "vault.error.key_load" : "vault.error.key_save")
        case .decryptionFailed, .invalidCiphertext:
            return tr("vault.error.decrypt")
        case .decodingFailed:
            return tr("vault.error.decode")
        case .writeBlocked:
            return tr("vault.error.write_blocked")
        case .readFailed, .writeFailed, .encodingFailed:
            return tr(isLoad ? "vault.error.read" : "vault.error.write")
        }
    }

    init() {
        do {
            let loaded = try vault.load()
            if let loaded {
                self.notes = loaded.notes
                self.settings = loaded.settings
                self.hydrateLiveViewports()
            }
            L10n.shared.setLanguage(settings.language)
            if healEquivalentConflicts() {
                persist()
            }

            if loaded == nil {
                self.notes = [
                    StickyNote(
                        title: tr("seed.quick.title"),
                        body: tr("seed.quick.body"),
                        accent: .amber
                    ),
                    StickyNote(
                        title: tr("seed.todos.title"),
                        tasks: [
                            TaskItem(title: tr("seed.todos.task1")),
                            TaskItem(title: tr("seed.todos.task2"))
                        ],
                        accent: .cobalt
                    ),
                    StickyNote(title: tr("seed.ideas.title"), body: "", accent: .emerald)
                ]
                persist()
            }
        } catch {
            vaultLoadError = error as? VaultError ?? .readFailed
            L10n.shared.setLanguage(settings.language)
        }

        observePowerState()
        configureRemindersObserver()
        scheduleNextDueTimer()
        restartNotesSyncLoopIfNeeded()
        refreshLaunchAtLoginStatus()
    }

    @discardableResult
    func retryVaultLoad() -> Bool {
        guard vaultLoadError != nil else { return true }
        do {
            let loaded = try vault.load()
            vaultLoadError = nil
            lastPersistError = nil
            if let loaded {
                self.notes = loaded.notes
                self.settings = loaded.settings
                self.hydrateLiveViewports()
            }
            L10n.shared.setLanguage(settings.language)
            if healEquivalentConflicts() {
                persist()
            }
            scheduleNextDueTimer()
            configureRemindersObserver()
            restartNotesSyncLoopIfNeeded()
            NotificationCenter.default.post(name: .dopamineLanguageDidChange, object: nil)
            return true
        } catch {
            vaultLoadError = error as? VaultError ?? .readFailed
            return false
        }
    }

    func persist() {
        guard vaultLoadError == nil else { return }
        hasPendingPersist = true
        pendingPersistTask?.cancel()
        pendingPersistTask = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: self.persistDebounce)
            guard !Task.isCancelled else { return }
            self.writeVaultNow()
        }
    }

    func exportPayload() -> VaultPayload {
        VaultPayload(notes: notes, settings: settings)
    }

    @discardableResult
    func importBackupNotes(_ imported: [StickyNote]) -> Int {
        let existingIDs = Set(notes.map(\.id))
        let newNotes = imported.filter { !existingIDs.contains($0.id) }
        guard !newNotes.isEmpty else { return 0 }
        notes.append(contentsOf: newNotes)
        persist()
        scheduleNextDueTimer()
        return newNotes.count
    }

    func flushPersist() {
        commitPendingDeletion()
        pendingPersistTask?.cancel()
        pendingPersistTask = nil
        guard hasPendingPersist else { return }
        writeVaultNow()
    }

    private func writeVaultNow() {
        pendingPersistTask?.cancel()
        pendingPersistTask = nil
        guard vaultLoadError == nil, hasPendingPersist else { return }
        _ = commitLiveViewportsToNotes()
        hasPendingPersist = false
        do {
            try vault.save(VaultPayload(notes: notes, settings: settings))
            lastPersistError = nil
        } catch {
            lastPersistError = error as? VaultError
            hasPendingPersist = true
        }
    }

    // MARK: - Note Viewport Persistence (Scroll & Cursor Position)

    private func hydrateLiveViewports() {
        liveViewports.removeAll()
        for note in notes {
            if let saved = note.savedViewport {
                liveViewports[note.id] = saved
            }
        }
    }

    func viewportState(for noteID: UUID) -> NoteViewportState? {
        if let live = liveViewports[noteID] {
            return live
        }
        return notes.first(where: { $0.id == noteID })?.savedViewport
    }

    func recordNoteViewport(id: UUID, state: NoteViewportState) {
        liveViewports[id] = state
    }

    @discardableResult
    private func commitLiveViewportsToNotes() -> Bool {
        var changed = false
        for idx in notes.indices {
            let id = notes[idx].id
            if let live = liveViewports[id], notes[idx].savedViewport != live {
                notes[idx].savedViewport = live
                changed = true
            }
        }
        return changed
    }

    private func persistLiveViewportsIfChanged() {
        if commitLiveViewportsToNotes() {
            persist()
        }
    }

    func setLanguage(_ language: AppLanguage) {
        settings.language = language
        L10n.shared.setLanguage(language)
        persist()
        NotificationCenter.default.post(name: .dopamineLanguageDidChange, object: nil)
    }

    func setEdge(_ edge: ScreenEdge) {
        guard edge.isVertical, settings.edge != edge else { return }
        settings.edge = edge
        persist()
    }

    func updateShortcuts(_ shortcuts: ShortcutSettings) {
        guard settings.shortcuts != shortcuts else { return }
        settings.shortcuts = shortcuts
        persist()
        NotificationCenter.default.post(name: .dopamineShortcutsDidChange, object: nil)
    }

    func resetShortcuts() {
        updateShortcuts(.default)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            settings.launchAtLogin = false
            persist()
            return
        }
        let service = SMAppService.mainApp
        do {
            if enabled {
                if service.status != .enabled {
                    try service.register()
                }
                settings.launchAtLogin = true
            } else {
                if service.status != .notRegistered {
                    try service.unregister()
                }
                settings.launchAtLogin = false
            }
        } catch {
            let status = service.status
            settings.launchAtLogin = status == .enabled || status == .requiresApproval
        }
        persist()
    }

    func refreshLaunchAtLoginStatus() {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let status = SMAppService.mainApp.status
        let active = status == .enabled || status == .requiresApproval
        if settings.launchAtLogin != active {
            settings.launchAtLogin = active
            persist()
        }
    }

    func toggleDrawer() {
        if isDrawerOpen {
            persistLiveViewportsIfChanged()
            flushPendingNotesPushes()
            resetPullState(animated: false)
            cancelPinnedHideTask()
            clearTuckAnimationState()
            withAnimation(.spring(response: 0.26, dampingFraction: 0.88)) {
                isPinnedTucked = false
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

    // MARK: - Progressive tab pull

    func tabHoverBegan(_ id: UUID) {
        if isDrawerOpen {
            if hoveredTabID != id {
                hoveredTabID = id
            }
            return
        }
        guard settings.hoverToOpen else {
            if hoveredTabID != id {
                resetPullState(animated: true)
                hoveredTabID = id
            }
            return
        }
        if hoveredTabID == id, pullingNoteID == id || pullDelayTask != nil { return }
        resetPullState(animated: true)
        hoveredTabID = id
        let delay = UInt64(pullDelaySeconds * 1_000_000_000)
        let task = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled, let self else { return }
            guard self.hoveredTabID == id, !self.isDrawerOpen, self.settings.hoverToOpen else { return }
            self.pullDelayTask = nil
            self.startPull(id)
        }
        pullDelayTask = task
    }

    func tabHoverEnded(_ id: UUID) {
        if hoveredTabID == id {
            resetPullState(animated: true)
        }
    }

    func cancelTabPull() {
        resetPullState(animated: true)
    }

    private func resetPullState(animated: Bool) {
        pullDelayTask?.cancel()
        pullDelayTask = nil
        pullTimer?.invalidate()
        pullTimer = nil
        pullStartTime = nil
        hoveredTabID = nil
        pullingNoteID = nil
        if pullProgress > 0 {
            if animated {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                    pullProgress = 0
                }
            } else {
                pullProgress = 0
            }
        }
    }

    private func startPull(_ id: UUID) {
        pullTimer?.invalidate()
        pullingNoteID = id
        pullProgress = 0
        pullStartTime = Date()
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.advancePull(id)
            }
        }
        timer.tolerance = 0.008
        RunLoop.main.add(timer, forMode: .common)
        pullTimer = timer
    }

    private func advancePull(_ id: UUID) {
        guard pullingNoteID == id, hoveredTabID == id, !isDrawerOpen else {
            resetPullState(animated: true)
            return
        }
        guard let start = pullStartTime else { return }
        let progress = min(1.0, Date().timeIntervalSince(start) / pullDuration)
        pullProgress = progress
        if progress >= 1.0 {
            pullTimer?.invalidate()
            pullTimer = nil
            pullStartTime = nil
            pullingNoteID = nil
            pullProgress = 0
            hoveredTabID = nil
            openNote(id)
        }
    }

    func triggerGlobalDictation() {
        if voice.isRecording {
            voice.toggle(language: settings.language) { _ in }
            return
        }
        if !isDrawerOpen {
            let target = activeNoteID ?? activeNotes.first?.id
            if let target { openNote(target) } else { createNote() }
        }
        guard let targetID = activeNoteID else { return }
        voice.toggle(language: settings.language) { [weak self] transcript in
            Task { @MainActor in
                self?.appendTranscript(transcript, to: targetID)
            }
        }
    }

    func appendTranscript(_ transcript: String, to noteID: UUID) {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = notes.firstIndex(where: { $0.id == noteID }) else { return }
        var updated = notes[idx]
        let prefix = updated.body.isEmpty ? "" : "\n"
        updated.body += prefix + trimmed
        if let existingRTF = updated.rtfData {
            updated.rtfData = Self.appendPlainText(trimmed, toRTF: existingRTF, fontSize: settings.fontSize)
        }
        updateNote(updated)
    }

    static func appendPlainText(_ text: String, toRTF rtfData: Data?, fontSize: Double) -> Data? {
        guard let rtfData,
              let existing = NSAttributedString(rtf: rtfData, documentAttributes: nil) else {
            return nil
        }
        let mutable = NSMutableAttributedString(attributedString: existing)
        let prefix = mutable.length == 0 ? "" : "\n"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize),
            .foregroundColor: NSColor.white.withAlphaComponent(0.90)
        ]
        mutable.append(NSAttributedString(string: prefix + text, attributes: attrs))
        return mutable.rtf(from: NSRange(location: 0, length: mutable.length), documentAttributes: [:])
    }

    func createNote() {
        let nextColor = NoteAccent.allCases[notes.count % NoteAccent.allCases.count]
        let note = StickyNote(title: tr("note.untitled"), accent: nextColor)
        notes.append(note)
        openNote(note.id)
        persist()
    }

    func isAppleNotesRunning() async -> Bool {
        await notesSync.isNotesAppRunning()
    }

    func listAppleNotesForPicker() async -> [AppleNoteSummary]? {
        await notesSync.listNotes()
    }

    func previewAppleNote(id: String) async -> String? {
        await notesSync.fetchAnyNoteText(noteID: id)
    }

    func importAppleNote(_ summary: AppleNoteSummary) async -> Bool {
        if let existingIdx = notes.firstIndex(where: { $0.appleNoteID == summary.id }) {
            if notes[existingIdx].isArchived {
                notes[existingIdx].isArchived = false
                persist()
            }
            openNote(notes[existingIdx].id)
            return true
        }
        guard let plainText = await notesSync.fetchAnyNoteText(noteID: summary.id) else { return false }
        let split = AppleNotesSync.splitTitleAndBody(title: summary.title, plainText: plainText)
        let title = split.title.isEmpty ? tr("note.untitled") : split.title
        let nextColor = NoteAccent.allCases[notes.count % NoteAccent.allCases.count]
        var note = StickyNote(title: title, body: split.body, accent: nextColor, isPinned: true)
        note.appleNoteID = summary.id
        note.lastSyncedBodyHash = Self.hash(split.body)
        note.lastSyncedRemoteBodyHash = Self.hash(split.body)
        note.lastSyncedTitleHash = Self.hash(title)
        notes.append(note)
        openNote(note.id)
        persist()
        return true
    }

    func openNote(_ id: UUID) {
        guard notes.contains(where: { $0.id == id }) else { return }
        let returningFromTuck = isPinnedTucked
        if isDrawerOpen, activeNoteID != id {
            persistLiveViewportsIfChanged()
        }
        cancelPinnedHideTask()
        resetPullState(animated: false)
        if activeNoteID != id {
            var unpinned = false
            for idx in notes.indices where notes[idx].id != id && notes[idx].isPinned {
                notes[idx].isPinned = false
                unpinned = true
            }
            if unpinned {
                persist()
            }
        }
        activeNoteID = id
        withAnimation(returningFromTuck ? PanelMotion.untuck.animation : .spring(response: 0.28, dampingFraction: 0.84)) {
            if returningFromTuck {
                isTuckAnimating = true
            }
            isPinnedTucked = false
            isDrawerOpen = true
        }
        if returningFromTuck {
            scheduleTuckAnimationEnd(after: PanelMotion.untuck.duration)
        }
        if settings.syncAppleNotes,
           debounceTasks[id] == nil,
           !inFlightNotePushes.contains(id),
           notes.first(where: { $0.id == id })?.appleNoteID != nil {
            let now = Date()
            let recentlyPulled = lastNotePullDates[id].map { now.timeIntervalSince($0) < 20 } ?? false
            if !recentlyPulled {
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    guard await self.notesSync.isNotesAppRunning() else { return }
                    await self.pullSingleAppleNote(id: id)
                }
            }
        }
    }

    func closeDrawerIfUnpinned() {
        if let selected = selectedNote, selected.isPinned { return }
        persistLiveViewportsIfChanged()
        flushPendingNotesPushes()
        resetPullState(animated: false)
        cancelPinnedHideTask()
        clearTuckAnimationState()
        withAnimation(.spring(response: 0.25, dampingFraction: 0.88)) {
            isPinnedTucked = false
            isDrawerOpen = false
        }
    }

    func tuckPinnedDrawer() {
        guard isPinnedDrawerOpen else { return }
        persistLiveViewportsIfChanged()
        flushPendingNotesPushes()
        resetPullState(animated: false)
        withAnimation(PanelMotion.tuck.animation) {
            isTuckAnimating = true
            isPinnedTucked = true
            isDrawerOpen = false
        }
        scheduleTuckAnimationEnd(after: PanelMotion.tuck.duration)
        schedulePinnedHide()
    }

    func reschedulePinnedHideIfNeeded() {
        guard isPinnedTucked else { return }
        schedulePinnedHide()
    }

    private func schedulePinnedHide() {
        cancelPinnedHideTask()
        guard isPinnedTucked else { return }
        let milliseconds = max(0, Int((settings.pinnedAutoHideDelay * 1000).rounded()))
        pinnedHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(milliseconds))
            guard !Task.isCancelled else { return }
            guard let self, self.isPinnedTucked, self.tuckedPinnedNote != nil else { return }
            self.pinnedHideTask = nil
            self.hideTuckedPinnedNote()
        }
    }

    private func cancelPinnedHideTask() {
        pinnedHideTask?.cancel()
        pinnedHideTask = nil
    }

    private func hideTuckedPinnedNote() {
        guard isPinnedTucked else { return }
        clearTuckAnimationState()
        withAnimation(PanelMotion.tuck.animation) {
            isPinnedTucked = false
        }
    }

    private func scheduleTuckAnimationEnd(after duration: TimeInterval) {
        tuckAnimationTask?.cancel()
        let milliseconds = max(0, Int((duration + 0.04) * 1000))
        tuckAnimationTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(milliseconds))
            guard !Task.isCancelled else { return }
            self?.isTuckAnimating = false
        }
    }

    private func clearTuckAnimationState() {
        tuckAnimationTask?.cancel()
        tuckAnimationTask = nil
        if isTuckAnimating {
            isTuckAnimating = false
        }
    }

    func revealRailFromTuck() {
        guard isPinnedTucked else { return }
        cancelPinnedHideTask()
        clearTuckAnimationState()
        withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
            isPinnedTucked = false
            isRailHovered = true
        }
    }

    func reorderActiveNote(draggedID: UUID, to targetID: UUID) {
        guard draggedID != targetID,
              let fromIdx = notes.firstIndex(where: { $0.id == draggedID && !$0.isArchived }),
              let toIdx = notes.firstIndex(where: { $0.id == targetID && !$0.isArchived }) else { return }
        let moved = notes.remove(at: fromIdx)
        notes.insert(moved, at: toIdx)
        persist()
    }

    func closeDrawer() {
        persistLiveViewportsIfChanged()
        flushPendingNotesPushes()
        resetPullState(animated: false)
        cancelPinnedHideTask()
        clearTuckAnimationState()
        withAnimation(.spring(response: 0.25, dampingFraction: 0.88)) {
            isPinnedTucked = false
            isDrawerOpen = false
        }
    }

    func updateNote(_ updated: StickyNote) {
        guard let idx = notes.firstIndex(where: { $0.id == updated.id }) else { return }
        let previous = notes[idx]
        var copy = updated
        if let live = liveViewports[copy.id] {
            copy.savedViewport = live
        } else if copy.savedViewport == nil {
            copy.savedViewport = previous.savedViewport
        }
        copy.updatedAt = Date()
        notes[idx] = copy
        if copy.id == activeNoteID, !copy.isPinned, isPinnedTucked {
            cancelPinnedHideTask()
            isPinnedTucked = false
            clearTuckAnimationState()
        }
        persist()
        scheduleNextDueTimer()
        let textChanged = Self.hash(previous.body) != Self.hash(copy.body)
            || Self.hash(previous.title) != Self.hash(copy.title)
        if textChanged {
            scheduleNotesPush(for: copy.id)
        }
    }

    func updateNoteContent(id: UUID, body: String, rtfData: Data?) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        if notes[idx].body == body && notes[idx].rtfData == rtfData { return }
        var copy = notes[idx]
        copy.body = body
        copy.rtfData = rtfData
        updateNote(copy)
    }

    func addQuickReminder(to noteID: UUID, title: String, due: Date) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = notes.firstIndex(where: { $0.id == noteID }) else { return }
        let taskID = UUID()
        let item = TaskItem(id: taskID, title: trimmed, dueDate: due, priority: .none)
        notes[idx].tasks.append(item)
        persist()
        scheduleNextDueTimer()

        Task { @MainActor [weak self] in
            guard let self else { return }
            let granted = await self.remindersSync.requestAccess()
            guard granted else { return }
            guard let nIdx = self.notes.firstIndex(where: { $0.id == noteID }),
                  let tIdx = self.notes[nIdx].tasks.firstIndex(where: { $0.id == taskID }) else { return }
            let task = self.notes[nIdx].tasks[tIdx]
            guard task.ekIdentifier == nil else { return }
            if let ekID = self.remindersSync.upsert(task: task, noteTitle: self.notes[nIdx].title) {
                self.notes[nIdx].tasks[tIdx].ekIdentifier = ekID
                self.persist()
            }
        }
    }

    func addTask(to noteID: UUID, title: String = "", due: Date? = nil, priority: TaskPriority = .none) {
        guard let idx = notes.firstIndex(where: { $0.id == noteID }) else { return }
        var item = TaskItem(title: title, dueDate: due, priority: priority)
        if settings.syncAppleReminders && remindersSync.hasAccess {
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
        let shouldSyncExisting = updated.ekIdentifier != nil && remindersSync.hasAccess
        if (settings.syncAppleReminders && remindersSync.hasAccess) || shouldSyncExisting {
            if let existing = updated.ekIdentifier {
                updated.ekIdentifier = remindersSync.upsert(task: updated, noteTitle: notes[nIdx].title) ?? existing
            } else {
                updated.ekIdentifier = remindersSync.upsert(task: updated, noteTitle: notes[nIdx].title)
            }
        }
        notes[nIdx].tasks[tIdx] = updated
        persist()
        scheduleNextDueTimer()
    }

    func deleteTask(_ task: TaskItem, in noteID: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == noteID }) else { return }
        notes[idx].tasks.removeAll { $0.id == task.id }
        if let ekID = task.ekIdentifier, (settings.syncAppleReminders || remindersSync.hasAccess) {
            remindersSync.delete(identifiers: [ekID])
        }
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
        let removed = notes[idx].tasks.filter { $0.isCompleted }
        notes[idx].tasks.removeAll { $0.isCompleted }
        if settings.syncAppleReminders || remindersSync.hasAccess {
            let identifiers = removed.compactMap { $0.ekIdentifier }
            if !identifiers.isEmpty {
                remindersSync.delete(identifiers: identifiers)
            }
        }
        persist()
        scheduleNextDueTimer()
    }

    func archiveNote(_ id: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[idx].isArchived = true
        notes[idx].isPinned = false
        if activeNoteID == id {
            cancelPinnedHideTask()
            isPinnedTucked = false
            isDrawerOpen = false
            clearTuckAnimationState()
        }
        persist()
        scheduleNextDueTimer()
    }

    func restoreNote(_ id: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[idx].isArchived = false
        persist()
        scheduleNextDueTimer()
    }

    func deleteNote(_ id: UUID, allowUndo: Bool = true) {
        commitPendingDeletion()
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        let removed = notes[idx]

        debounceTasks[id]?.cancel()
        debounceTasks[id] = nil
        liveViewports[id] = nil
        notes.remove(at: idx)
        if activeNoteID == id {
            cancelPinnedHideTask()
            activeNoteID = nil
            isPinnedTucked = false
            isDrawerOpen = false
            clearTuckAnimationState()
        }

        if allowUndo {
            recentlyDeletedNote = DeletedNoteSnapshot(note: removed, index: idx)
            undoDeleteTask?.cancel()
            undoDeleteTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(6))
                guard !Task.isCancelled else { return }
                self?.commitPendingDeletion()
            }
        } else {
            deleteLinkedReminders(for: removed)
        }

        persist()
        scheduleNextDueTimer()
    }

    func undoLastDelete() {
        undoDeleteTask?.cancel()
        undoDeleteTask = nil
        guard let snapshot = recentlyDeletedNote else { return }
        recentlyDeletedNote = nil
        let insertIndex = min(snapshot.index, notes.count)
        notes.insert(snapshot.note, at: insertIndex)
        if !snapshot.note.isArchived {
            openNote(snapshot.note.id)
        }
        persist()
        scheduleNextDueTimer()
    }

    func dismissUndoDelete() {
        commitPendingDeletion()
    }

    private func commitPendingDeletion() {
        undoDeleteTask?.cancel()
        undoDeleteTask = nil
        guard let snapshot = recentlyDeletedNote else { return }
        recentlyDeletedNote = nil
        deleteLinkedReminders(for: snapshot.note)
    }

    private func deleteLinkedReminders(for note: StickyNote) {
        guard settings.syncAppleReminders || remindersSync.hasAccess else { return }
        let identifiers = note.tasks.compactMap { $0.ekIdentifier }
        if !identifiers.isEmpty {
            remindersSync.delete(identifiers: identifiers)
        }
    }

    enum ConflictResolution { case keepMac, keepAppleNotes, keepBoth }

    func resolveConflict(noteID: UUID, strategy: ConflictResolution) {
        guard let idx = notes.firstIndex(where: { $0.id == noteID }),
              let conflict = notes[idx].conflict else { return }
        switch strategy {
        case .keepMac:
            notes[idx].conflict = nil
            persist()
            if settings.syncAppleNotes {
                debounceTasks[noteID]?.cancel()
                Task { @MainActor [weak self] in
                    await self?.pushNoteToAppleNotes(id: noteID, force: true)
                }
            }
        case .keepAppleNotes:
            notes[idx].body = conflict.remoteBody
            notes[idx].rtfData = nil
            let resolvedHash = Self.hash(conflict.remoteBody)
            notes[idx].lastSyncedBodyHash = resolvedHash
            notes[idx].lastSyncedRemoteBodyHash = resolvedHash
            notes[idx].conflict = nil
            persist()
        case .keepBoth:
            let duplicate = StickyNote(
                title: tr("note.duplicate_suffix", notes[idx].title),
                body: conflict.remoteBody,
                accent: notes[idx].accent
            )
            notes[idx].conflict = nil
            notes.append(duplicate)
            persist()
            if settings.syncAppleNotes {
                debounceTasks[noteID]?.cancel()
                Task { @MainActor [weak self] in
                    await self?.pushNoteToAppleNotes(id: noteID, force: true)
                }
                scheduleNotesPush(for: duplicate.id)
            }
        }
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
            MainActor.assumeIsolated {
                guard let self else { return }
                self.dueEvaluationTick += 1
                self.scheduleNextDueTimer()
            }
        }
        timer.tolerance = min(5.0, interval * 0.1)
        RunLoop.main.add(timer, forMode: .common)
        nextDueTimer = timer
    }

    // MARK: - Event-Driven Reminders Sync

    func configureRemindersObserver() {
        remindersSync.startObservingChanges { [weak self] in
            Task { @MainActor in
                await self?.pullRemindersFromEventKit()
            }
        }
        if settings.syncAppleReminders {
            Task { @MainActor [weak self] in
                guard let self else { return }
                let granted = await self.remindersSync.requestAccess()
                guard granted, self.settings.syncAppleReminders else { return }
                await self.pullRemindersFromEventKit()
                self.syncAllTasksToReminders()
            }
        } else if remindersSync.hasAccess {
            Task { @MainActor [weak self] in
                await self?.pullRemindersFromEventKit()
            }
        }
    }

    @MainActor
    private func syncAllTasksToReminders() {
        guard settings.syncAppleReminders, remindersSync.hasAccess else { return }
        var changed = false
        for nIdx in notes.indices {
            for tIdx in notes[nIdx].tasks.indices where notes[nIdx].tasks[tIdx].ekIdentifier == nil {
                let task = notes[nIdx].tasks[tIdx]
                if let ekID = remindersSync.upsert(task: task, noteTitle: notes[nIdx].title) {
                    notes[nIdx].tasks[tIdx].ekIdentifier = ekID
                    changed = true
                }
            }
        }
        if changed {
            persist()
        }
    }

    @MainActor
    private func pullRemindersFromEventKit() async {
        guard remindersSync.hasAccess else { return }
        let knownIDs = Set(notes.flatMap { $0.tasks }.compactMap { $0.ekIdentifier })
        guard let states = await remindersSync.fetchRemoteStates(knownIdentifiers: knownIDs) else { return }
        let changed = Self.reconcileLinkedTasks(in: &notes, with: states)
        if changed {
            persist()
            scheduleNextDueTimer()
        }
    }

    @discardableResult
    static func reconcileLinkedTasks(
        in notes: inout [StickyNote],
        with states: [String: RemindersSync.RemoteState]
    ) -> Bool {
        var changed = false
        for nIdx in notes.indices {
            var tasks = notes[nIdx].tasks
            for tIdx in tasks.indices.reversed() {
                guard let ekID = tasks[tIdx].ekIdentifier else { continue }
                guard let remote = states[ekID] else {
                    tasks.remove(at: tIdx)
                    changed = true
                    continue
                }
                if tasks[tIdx].isCompleted != remote.completed ||
                   tasks[tIdx].title != remote.title ||
                   tasks[tIdx].dueDate != remote.due ||
                   tasks[tIdx].priority != remote.priority {
                    tasks[tIdx].isCompleted = remote.completed
                    tasks[tIdx].title = remote.title
                    tasks[tIdx].dueDate = remote.due
                    tasks[tIdx].priority = remote.priority
                    changed = true
                }
            }
            if tasks != notes[nIdx].tasks {
                notes[nIdx].tasks = tasks
            }
        }
        return changed
    }

    // MARK: - Adaptive Apple Notes Sync

    enum RemoteSyncDecision: Equatable {
        case inSync(updatedTitle: String?)
        case pushLocal
        case acceptRemote(title: String?, body: String)
        case conflict(remoteBody: String)
    }

    private static func normalized(_ text: String) -> String {
        AppleNotesSync.normalizedForSync(text)
    }

    static func hash(_ text: String) -> String {
        AppleNotesSync.sha256(normalized(text))
    }

    static func evaluateRemoteNoteSync(
        note: StickyNote,
        remoteTitle: String,
        remoteBody: String,
        remoteStamp: String
    ) -> RemoteSyncDecision {
        let localBodyHash = hash(note.body)
        let remoteBodyHash = hash(remoteBody)
        let baseBodyHash = note.lastSyncedBodyHash
        let baseRemoteBodyHash = note.lastSyncedRemoteBodyHash

        let localTitleHash = hash(note.title)
        let remoteTitleHash = hash(remoteTitle)
        let baseTitleHash = note.lastSyncedTitleHash

        let remoteUnchangedByStamp = !remoteStamp.isEmpty
            && note.lastSyncedRemoteStamp != nil
            && remoteStamp == note.lastSyncedRemoteStamp

        let titleChangedRemotely = !remoteTitle.isEmpty
            && !remoteUnchangedByStamp
            && remoteTitleHash != localTitleHash
            && (baseTitleHash == nil || baseTitleHash == localTitleHash)
            && remoteTitleHash != baseTitleHash

        let updatedRemoteTitle: String? = titleChangedRemotely ? remoteTitle : nil

        if remoteBodyHash == localBodyHash {
            if baseTitleHash != nil && localTitleHash != baseTitleHash && remoteTitleHash != localTitleHash {
                return .pushLocal
            }
            return .inSync(updatedTitle: updatedRemoteTitle)
        }

        let remoteMatchesBase = remoteUnchangedByStamp
            || (baseBodyHash != nil && remoteBodyHash == baseBodyHash)
            || (baseRemoteBodyHash != nil && remoteBodyHash == baseRemoteBodyHash)

        let localMatchesBase = (baseBodyHash == nil) || (localBodyHash == baseBodyHash)

        if remoteMatchesBase {
            return localMatchesBase ? .inSync(updatedTitle: nil) : .pushLocal
        }

        if localMatchesBase {
            return .acceptRemote(title: updatedRemoteTitle, body: remoteBody)
        }

        return .conflict(remoteBody: remoteBody)
    }

    private func healEquivalentConflicts() -> Bool {
        var healed = false
        for idx in notes.indices {
            if let conflict = notes[idx].conflict,
               Self.hash(conflict.remoteBody) == Self.hash(notes[idx].body) {
                let canonicalHash = Self.hash(notes[idx].body)
                notes[idx].conflict = nil
                notes[idx].lastSyncedBodyHash = canonicalHash
                notes[idx].lastSyncedRemoteBodyHash = canonicalHash
                healed = true
            }
        }
        return healed
    }

    private var hasUnsyncedLocalNotes: Bool {
        activeNotes.contains { note in
            guard note.conflict == nil else { return false }
            if note.appleNoteID == nil || note.lastSyncedBodyHash == nil { return true }
            return Self.hash(note.body) != note.lastSyncedBodyHash
                || Self.hash(note.title) != note.lastSyncedTitleHash
        }
    }

    func restartNotesSyncLoopIfNeeded() {
        notesSyncTask?.cancel()
        notesSyncTask = nil
        guard settings.syncAppleNotes else { return }

        notesSyncTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let initiallyRunning = await self.notesSync.isNotesAppRunning()
            if initiallyRunning || self.hasUnsyncedLocalNotes {
                await self.syncAllAppleNotes()
            }
            while !Task.isCancelled {
                if self.isSystemAsleep {
                    try? await Task.sleep(for: .seconds(30))
                    continue
                }
                let notesRunning = await self.notesSync.isNotesAppRunning()
                let interval: Double = notesRunning ? 30 : 60
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled, !self.isSystemAsleep, self.settings.syncAppleNotes else { continue }
                // Do not launch Notes.app in the background merely to poll when nothing changed locally.
                if self.hasUnsyncedLocalNotes {
                    await self.syncAllAppleNotes()
                } else if await self.notesSync.isNotesAppRunning() {
                    for note in self.activeNotes where note.appleNoteID != nil {
                        await self.pullSingleAppleNote(id: note.id)
                    }
                }
            }
        }
    }

    @MainActor
    private func syncAllAppleNotes() async {
        guard settings.syncAppleNotes else { return }
        let notesRunning = await notesSync.isNotesAppRunning()
        let ids = activeNotes.map { $0.id }
        for id in ids {
            guard let note = notes.first(where: { $0.id == id }) else { continue }
            let bodyChanged = Self.hash(note.body) != note.lastSyncedBodyHash
            let titleChanged = Self.hash(note.title) != note.lastSyncedTitleHash
            if note.appleNoteID == nil || bodyChanged || titleChanged || note.lastSyncedBodyHash == nil {
                await pushNoteToAppleNotes(id: id)
            } else if notesRunning {
                await pullSingleAppleNote(id: id)
            }
        }
    }

    private func scheduleNotesPush(for id: UUID) {
        guard settings.syncAppleNotes else { return }
        debounceTasks[id]?.cancel()
        debounceTasks[id] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return }
            guard let self else { return }
            self.debounceTasks[id] = nil
            await self.pushNoteToAppleNotes(id: id)
        }
    }

    private func flushPendingNotesPushes() {
        guard settings.syncAppleNotes, !debounceTasks.isEmpty else { return }
        let pendingIDs = Array(debounceTasks.keys)
        for id in pendingIDs {
            debounceTasks[id]?.cancel()
            debounceTasks[id] = nil
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            for id in pendingIDs {
                await self.pushNoteToAppleNotes(id: id)
            }
        }
    }

    @MainActor
    private func pushNoteToAppleNotes(id: UUID, force: Bool = false) async {
        guard !inFlightNotePushes.contains(id) else { return }
        guard let idx = notes.firstIndex(where: { $0.id == id }),
              notes[idx].conflict == nil else { return }
        inFlightNotePushes.insert(id)
        defer { inFlightNotePushes.remove(id) }

        let note = notes[idx]

        if let appleID = note.appleNoteID {
            switch await notesSync.fetchPlainTextStatus(noteID: appleID, allowLaunchingNotes: true) {
            case .notFound:
                archiveMissingAppleNote(id: id)
                return
            case .failed:
                return
            case .found(let remoteTitle, let remoteText, let remoteStamp):
                lastNotePullDates[id] = Date()
                if !force, let currentIdx = notes.firstIndex(where: { $0.id == id }) {
                    let currentNote = notes[currentIdx]
                    switch Self.evaluateRemoteNoteSync(
                        note: currentNote,
                        remoteTitle: remoteTitle,
                        remoteBody: remoteText,
                        remoteStamp: remoteStamp
                    ) {
                    case .inSync(let updatedTitle):
                        var didUpdate = false
                        let localHash = Self.hash(currentNote.body)
                        let remoteHash = Self.hash(remoteText)
                        if notes[currentIdx].lastSyncedBodyHash != localHash {
                            notes[currentIdx].lastSyncedBodyHash = localHash
                            didUpdate = true
                        }
                        if notes[currentIdx].lastSyncedRemoteBodyHash != remoteHash {
                            notes[currentIdx].lastSyncedRemoteBodyHash = remoteHash
                            didUpdate = true
                        }
                        if !remoteStamp.isEmpty, notes[currentIdx].lastSyncedRemoteStamp != remoteStamp {
                            notes[currentIdx].lastSyncedRemoteStamp = remoteStamp
                            didUpdate = true
                        }
                        if let updatedTitle {
                            notes[currentIdx].title = updatedTitle
                            notes[currentIdx].lastSyncedTitleHash = Self.hash(updatedTitle)
                            didUpdate = true
                        }
                        if didUpdate { persist() }
                        return
                    case .acceptRemote(let updatedTitle, let body):
                        notes[currentIdx].body = body
                        notes[currentIdx].rtfData = nil
                        let remoteHash = Self.hash(body)
                        notes[currentIdx].lastSyncedBodyHash = remoteHash
                        notes[currentIdx].lastSyncedRemoteBodyHash = remoteHash
                        if !remoteStamp.isEmpty {
                            notes[currentIdx].lastSyncedRemoteStamp = remoteStamp
                        }
                        if let updatedTitle {
                            notes[currentIdx].title = updatedTitle
                            notes[currentIdx].lastSyncedTitleHash = Self.hash(updatedTitle)
                        }
                        persist()
                        return
                    case .conflict(let remoteBody):
                        notes[currentIdx].conflict = SyncConflict(remoteBody: remoteBody)
                        persist()
                        return
                    case .pushLocal:
                        break
                    }
                }
            }
        }

        guard let latestBeforePushIdx = notes.firstIndex(where: { $0.id == id }) else { return }
        let pushedTitle = notes[latestBeforePushIdx].title
        let pushedBody = notes[latestBeforePushIdx].body
        let existingID = notes[latestBeforePushIdx].appleNoteID

        if let result = await notesSync.pushNoteResult(title: pushedTitle, body: pushedBody, existingID: existingID) {
            guard let currentIdx = notes.firstIndex(where: { $0.id == id }) else { return }
            let pushedBodyHash = Self.hash(pushedBody)
            let pushedTitleHash = Self.hash(pushedTitle)
            notes[currentIdx].appleNoteID = result.id
            notes[currentIdx].lastSyncedBodyHash = pushedBodyHash
            notes[currentIdx].lastSyncedRemoteBodyHash = Self.hash(result.canonicalBody)
            if !result.modificationStamp.isEmpty {
                notes[currentIdx].lastSyncedRemoteStamp = result.modificationStamp
            }
            notes[currentIdx].lastSyncedTitleHash = pushedTitleHash
            lastNotePullDates[id] = Date()
            persist()

            // If the user kept typing while osascript was pushing, queue a follow-up push.
            if Self.hash(notes[currentIdx].body) != pushedBodyHash ||
               Self.hash(notes[currentIdx].title) != pushedTitleHash {
                scheduleNotesPush(for: id)
            }
        }
    }

    @MainActor
    private func archiveMissingAppleNote(id: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        debounceTasks[id]?.cancel()
        debounceTasks[id] = nil
        notes[idx].appleNoteID = nil
        notes[idx].lastSyncedBodyHash = nil
        notes[idx].lastSyncedRemoteBodyHash = nil
        notes[idx].lastSyncedRemoteStamp = nil
        notes[idx].lastSyncedTitleHash = nil
        notes[idx].conflict = nil
        archiveNote(id)
    }

    @MainActor
    private func pullSingleAppleNote(id: UUID) async {
        guard debounceTasks[id] == nil, !inFlightNotePushes.contains(id) else { return }
        guard let idx = notes.firstIndex(where: { $0.id == id }),
              notes[idx].conflict == nil,
              let appleID = notes[idx].appleNoteID else { return }

        let status = await notesSync.fetchPlainTextStatus(noteID: appleID, allowLaunchingNotes: false)
        switch status {
        case .notFound:
            archiveMissingAppleNote(id: id)
            return
        case .failed:
            return
        case .found(let remoteTitle, let remoteText, let remoteStamp):
            lastNotePullDates[id] = Date()
            guard debounceTasks[id] == nil, !inFlightNotePushes.contains(id) else { return }
            guard let currentIdx = notes.firstIndex(where: { $0.id == id }),
                  notes[currentIdx].appleNoteID == appleID else { return }

            switch Self.evaluateRemoteNoteSync(
                note: notes[currentIdx],
                remoteTitle: remoteTitle,
                remoteBody: remoteText,
                remoteStamp: remoteStamp
            ) {
            case .inSync(let updatedTitle):
                var didMutate = false
                let localHash = Self.hash(notes[currentIdx].body)
                let remoteHash = Self.hash(remoteText)
                if notes[currentIdx].lastSyncedBodyHash != localHash {
                    notes[currentIdx].lastSyncedBodyHash = localHash
                    didMutate = true
                }
                if notes[currentIdx].lastSyncedRemoteBodyHash != remoteHash {
                    notes[currentIdx].lastSyncedRemoteBodyHash = remoteHash
                    didMutate = true
                }
                if !remoteStamp.isEmpty, notes[currentIdx].lastSyncedRemoteStamp != remoteStamp {
                    notes[currentIdx].lastSyncedRemoteStamp = remoteStamp
                    didMutate = true
                }
                if let updatedTitle {
                    notes[currentIdx].title = updatedTitle
                    notes[currentIdx].lastSyncedTitleHash = Self.hash(updatedTitle)
                    didMutate = true
                }
                if didMutate { persist() }
            case .pushLocal:
                scheduleNotesPush(for: id)
            case .acceptRemote(let updatedTitle, let body):
                notes[currentIdx].body = body
                notes[currentIdx].rtfData = nil
                let remoteHash = Self.hash(body)
                notes[currentIdx].lastSyncedBodyHash = remoteHash
                notes[currentIdx].lastSyncedRemoteBodyHash = remoteHash
                if !remoteStamp.isEmpty {
                    notes[currentIdx].lastSyncedRemoteStamp = remoteStamp
                }
                if let updatedTitle {
                    notes[currentIdx].title = updatedTitle
                    notes[currentIdx].lastSyncedTitleHash = Self.hash(updatedTitle)
                }
                persist()
            case .conflict(let remoteBody):
                notes[currentIdx].conflict = SyncConflict(remoteBody: remoteBody)
                persist()
            }
        }
    }

    // MARK: - Power Management

    private func observePowerState() {
        let ws = NSWorkspace.shared.notificationCenter
        let sleepToken = ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isSystemAsleep = true
            }
        }
        let wakeToken = ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isSystemAsleep = false
                self?.dueEvaluationTick += 1
                self?.scheduleNextDueTimer()
            }
        }
        observerBag.add(sleepToken, to: ws)
        observerBag.add(wakeToken, to: ws)
    }
}
