import Foundation
import EventKit

final class RemindersSync {
    private let store = EKEventStore()
    private let listTitle = "Dopamine"
    private var changeObserver: NSObjectProtocol?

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
        (try? await store.requestFullAccessToReminders()) ?? false
    }

    private func getOrCreateCalendar() -> EKCalendar? {
        if let existing = store.calendars(for: .reminder).first(where: { $0.title == listTitle }) {
            return existing
        }
        let cal = EKCalendar(for: .reminder, eventStore: store)
        cal.title = listTitle
        cal.source = store.defaultCalendarForNewReminders()?.source
        try? store.saveCalendar(cal, commit: true)
        return cal
    }

    func upsert(task: TaskItem, noteTitle: String) -> String? {
        guard let calendar = getOrCreateCalendar() else { return nil }

        let reminder: EKReminder
        if let ekID = task.ekIdentifier,
           let found = store.calendarItem(withIdentifier: ekID) as? EKReminder {
            reminder = found
        } else {
            reminder = EKReminder(eventStore: store)
            reminder.calendar = calendar
        }

        reminder.title = task.title
        reminder.notes = "Dopamine: \(noteTitle)"
        reminder.isCompleted = task.isCompleted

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

        try? store.save(reminder, commit: true)
        return reminder.calendarItemIdentifier
    }

    func fetchCompletionStates() async -> [String: (title: String, completed: Bool, due: Date?)] {
        guard let calendar = getOrCreateCalendar() else { return [:] }
        let predicate = store.predicateForReminders(in: [calendar])
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { reminders in
                var map: [String: (String, Bool, Date?)] = [:]
                for r in reminders ?? [] {
                    let due = r.dueDateComponents.flatMap { Calendar.current.date(from: $0) }
                    map[r.calendarItemIdentifier] = (r.title ?? "", r.isCompleted, due)
                }
                continuation.resume(returning: map)
            }
        }
    }
}
