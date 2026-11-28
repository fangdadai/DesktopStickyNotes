import SwiftUI

struct DeadlineButton: View {
    let id: UUID
    @ObservedObject var store: NoteStore
    var onChange: (Date) -> Void = { _ in }
    @State private var showsEditor = false

    var body: some View {
        if let note = store.note(id) {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                Button { showsEditor.toggle() } label: {
                    HStack(spacing: 6) {
                        let needsReview = note.deadlineNeedsReview && !note.isCompleted
                        Image(systemName: needsReview ? "exclamationmark.calendar" : "calendar")
                        VStack(alignment: .leading, spacing: 2) {
                            let overdue = note.isOverdue(at: context.date)
                            Text(needsReview ? "Review · \(dayLabel(note.deadline))" : overdue ? "Overdue · \(note.deadline.formatted(.dateTime.month(.abbreviated).day()))" : dayLabel(note.deadline))
                                .lineLimit(1).allowsTightening(true)
                            Text(note.deadline, format: .dateTime.hour().minute())
                                .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                .buttonStyle(.plain)
                .help("Change deadline: " + note.deadline.formatted(date: .abbreviated, time: .shortened))
                .accessibilityLabel((note.isCompleted ? "Completed. " : note.deadlineNeedsReview ? "Review deadline. " : note.isOverdue(at: context.date) ? "Overdue. " : "") + "Change deadline: " + note.deadline.formatted(date: .abbreviated, time: .shortened))
                .popover(isPresented: $showsEditor) {
                    DeadlineEditor(deadline: Binding(get: { store.note(id)?.deadline ?? note.deadline }, set: {
                        store.setDeadline(id, to: $0)
                        onChange($0)
                    }), done: {
                        store.setDeadline(id, to: store.note(id)?.deadline ?? note.deadline)
                        showsEditor = false
                    })
                }
            }
        }
    }

    private func dayLabel(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "Today" }
        if Calendar.current.isDateInTomorrow(date) { return "Tomorrow" }
        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }
}

struct PostponeMenu: View {
    let id: UUID
    @ObservedObject var store: NoteStore
    var compact = false
    var onChange: (Date) -> Void = { _ in }

    var body: some View {
        if let note = store.note(id) {
            Menu {
                let now = Date()
                Text(note.deadline < now ? "From today, keeping the time" : "From the deadline, keeping the time")
                ForEach([1, 7], id: \.self) { days in
                    if let target = NoteCalendar.postponedDeadline(note.deadline, byDays: days, now: now) {
                        Button("\(days == 1 ? "1 day later" : "1 week later") · \(target.formatted(date: .abbreviated, time: .shortened))") {
                            if let deadline = store.postpone(id, byDays: days) { onChange(deadline) }
                        }
                    }
                }
                if store.canUndoPostpone(id) {
                    Divider()
                    Button("Undo last postponement", systemImage: "arrow.uturn.backward") {
                        store.undoPostpone(id)
                        if let deadline = store.note(id)?.deadline { onChange(deadline) }
                    }
                }
            } label: {
                if compact {
                    Image(systemName: "calendar.badge.clock").frame(width: 24, height: 24)
                } else {
                    Label("Postpone", systemImage: "calendar.badge.clock")
                }
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .disabled(note.isCompleted)
            .help(note.isCompleted ? "Mark as incomplete to postpone" : "Postpone by a day or a week, keeping the time of day")
            .accessibilityLabel("Postpone \(note.displayTitle)")
        }
    }
}

struct DeadlineEditor: View {
    @Binding var deadline: Date
    let done: () -> Void
    private let calendar = Calendar.current

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Deadline").font(.headline)
                Spacer()
                Button("Done", action: done).buttonStyle(.borderedProminent)
            }
            Text(deadline, format: .dateTime.weekday(.wide).month(.wide).day().year())
                .font(.subheadline).foregroundStyle(.secondary)
            DatePicker("Time", selection: $deadline, displayedComponents: .hourAndMinute)
                .datePickerStyle(.field)
                .accessibilityLabel("Deadline time")
            Divider()
            HStack {
                quickDate("Today", offset: 0)
                quickDate("Tomorrow", offset: 1)
                quickDate("Next Week", offset: 7)
            }
            .controlSize(.small)
            DatePicker("Deadline date", selection: Binding(get: { deadline }, set: {
                deadline = NoteCalendar.settingDay($0, of: deadline)
            }), displayedComponents: .date)
                .datePickerStyle(.graphical).labelsHidden()
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Deadline date")
            Text("Changes save automatically.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(18).frame(width: 300)
    }

    private func quickDate(_ title: String, offset: Int) -> some View {
        Button(title) {
            if let day = calendar.date(byAdding: .day, value: offset, to: Date()) {
                deadline = NoteCalendar.settingDay(day, of: deadline)
            }
        }
    }
}
