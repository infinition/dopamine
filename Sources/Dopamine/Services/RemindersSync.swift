import Foundation
import EventKit

final class RemindersSync {
    private let store = EKEventStore()
    private let listTitle = "Dopamine"
    private var changeObserver: NSObjectProtocol?

    var hasAccess: Bool {
        EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
    }

    func startObservingChanges(onChange: @escaping () -> Void) {
        stopObservingChanges()
        changeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: store,
            queue: .main
        ) { _ in
            onChange()
        }
    }

    func stopObservingChanges() {
        if let obs = changeObserver {
            NotificationCenter.default.removeObserver(obs)
            changeObserver = nil
        }
    }

    func requestAccess() async -> Bool {
        if hasAccess { return true }
        return (try? await store.requestFullAccessToReminders()) ?? false
    }

    private func getOrCreateCalendar() -> EKCalendar? {
        if let existing = store.calendars(for: .reminder).first(where: { $0.title == listTitle }) {
            return existing
        }
        let cal = EKCalendar(for: .reminder, eventStore: store)
        cal.title = listTitle
        let source = store.defaultCalendarForNewReminders()?.source
            ?? store.sources.first(where: { $0.sourceType == .local })
            ?? store.sources.first
        guard let source else { return nil }
        cal.source = source
        do {
            try store.saveCalendar(cal, commit: true)
            return cal
        } catch {
            return nil
        }
    }

    func upsert(task: TaskItem, noteTitle: String) -> String? {
        guard hasAccess, let calendar = getOrCreateCalendar() else { return nil }

        let reminder: EKReminder
        if let ekID = task.ekIdentifier,
           let found = store.calendarItem(withIdentifier: ekID) as? EKReminder {
            reminder = found
        } else {
            reminder = EKReminder(eventStore: store)
            reminder.calendar = calendar
        }

        reminder.title = task.title
        reminder.notes = tr("reminders.note_prefix", noteTitle)
        reminder.isCompleted = task.isCompleted
        reminder.priority = task.priority.eventKitValue

        if let due = task.dueDate {
            reminder.dueDateComponents = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute],
                from: due
            )
            reminder.alarms = [EKAlarm(absoluteDate: due)]
        } else {
            reminder.dueDateComponents = nil
            reminder.alarms = nil
        }

        do {
            try store.save(reminder, commit: true)
            return reminder.calendarItemIdentifier
        } catch {
            return nil
        }
    }

    func delete(identifiers: [String]) {
        guard hasAccess, !identifiers.isEmpty else { return }
        var didChange = false
        for identifier in identifiers {
            guard let reminder = store.calendarItem(withIdentifier: identifier) as? EKReminder else { continue }
            do {
                try store.remove(reminder, commit: false)
                didChange = true
            } catch {
                continue
            }
        }
        if didChange {
            try? store.commit()
        }
    }

    func fetchCompletionStates() async -> [String: (title: String, completed: Bool, due: Date?, priority: TaskPriority)] {
        guard hasAccess, let calendar = getOrCreateCalendar() else { return [:] }
        let predicate = store.predicateForReminders(in: [calendar])
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { reminders in
                var map: [String: (String, Bool, Date?, TaskPriority)] = [:]
                for r in reminders ?? [] {
                    let due = r.dueDateComponents.flatMap { Calendar.current.date(from: $0) }
                    map[r.calendarItemIdentifier] = (r.title ?? "", r.isCompleted, due, TaskPriority(eventKitPriority: r.priority))
                }
                continuation.resume(returning: map)
            }
        }
    }
}
