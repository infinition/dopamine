import SwiftUI

struct QuickReminderPopover: View {
    let noteTitle: String
    let onCreate: (String, Date) -> Void

    @State private var title: String
    @State private var date: Date

    init(noteTitle: String, onCreate: @escaping (String, Date) -> Void) {
        self.noteTitle = noteTitle
        self.onCreate = onCreate
        let defaultTitle = noteTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        _title = State(initialValue: defaultTitle.isEmpty ? tr("note.untitled") : defaultTitle)
        let calendar = Calendar.current
        let base = Date().addingTimeInterval(3600)
        var components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: base)
        components.second = 0
        _date = State(initialValue: calendar.date(from: components) ?? base)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("reminder.quick_title"))
                .font(.system(size: 13, weight: .semibold))

            TextField(tr("reminder.title_placeholder"), text: $title)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12.5))

            HStack(spacing: 6) {
                quickButton(tr("reminder.in_one_hour")) {
                    create(at: Date().addingTimeInterval(3600))
                }
                quickButton(tr("reminder.tonight")) {
                    create(at: Self.tonight())
                }
                quickButton(tr("reminder.tomorrow_morning")) {
                    create(at: Self.tomorrowMorning())
                }
            }

            Divider()

            DatePicker(tr("reminder.date"), selection: $date, displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.graphical)

            HStack {
                Text(tr("reminder.time"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
                DatePicker("", selection: $date, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .datePickerStyle(.stepperField)
            }

            Button {
                create(at: date)
            } label: {
                Label(tr("reminder.create"), systemImage: "bell.badge")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)

            Text(tr("reminder.linked_hint"))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(width: 310)
        .preferredColorScheme(.dark)
    }

    private func quickButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .font(.system(size: 10.5))
    }

    private func create(at date: Date) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNoteTitle = noteTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = trimmed.isEmpty
            ? (cleanNoteTitle.isEmpty ? tr("note.untitled") : cleanNoteTitle)
            : trimmed
        onCreate(resolved, date)
    }

    static func tonight(from now: Date = Date()) -> Date {
        let calendar = Calendar.current
        var components = calendar.dateComponents([.year, .month, .day], from: now)
        components.hour = 18
        components.minute = 0
        components.second = 0
        let evening = calendar.date(from: components) ?? now.addingTimeInterval(3600)
        if evening <= now {
            return calendar.date(byAdding: .day, value: 1, to: evening) ?? evening
        }
        return evening
    }

    static func tomorrowMorning(from now: Date = Date()) -> Date {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        var components = calendar.dateComponents([.year, .month, .day], from: tomorrow)
        components.hour = 9
        components.minute = 0
        components.second = 0
        return calendar.date(from: components) ?? tomorrow
    }
}
