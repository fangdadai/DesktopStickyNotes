import SwiftUI

enum NoteEditorTab: String, CaseIterable, Identifiable {
    case details = "Note"
    case checklist = "Checklist"
    case repeatSchedule = "Repeat"

    var id: Self { self }
}

struct NoteEditActions: View {
    let id: UUID
    let manager: WindowManager
    var surface: WindowManager.Surface = .note
    var onDeadlineChange: (Date) -> Void = { _ in }

    var body: some View {
        Button("Edit Note…") { edit(.details) }
        Button("Edit Checklist…") { edit(.checklist) }
        Button("Repeat…") { edit(.repeatSchedule) }
    }

    private func edit(_ tab: NoteEditorTab) {
        manager.editNote(id, tab: tab, from: surface, onDeadlineChange: onDeadlineChange)
    }
}

struct NoteEditor: View {
    let note: StickyNote
    let series: RecurringSeries?
    let store: NoteStore
    let finish: (Date?) -> Void
    @State private var tab: NoteEditorTab
    @State private var scope: OccurrenceScope
    @State private var details: NoteDetails
    @State private var checklist: [ChecklistDraft]
    @State private var repeatDraft: RecurrenceDraft
    @State private var deadline: Date
    @State private var followingAnchor: Date
    @State private var seriesAnchor: Date
    @State private var error: String?

    init(note: StickyNote, series: RecurringSeries?, tab: NoteEditorTab, store: NoteStore, finish: @escaping (Date?) -> Void) {
        self.note = note
        self.series = series
        self.store = store
        self.finish = finish
        _tab = State(initialValue: tab)
        _scope = State(initialValue: series != nil && tab == .repeatSchedule ? .thisAndFuture : .only)
        _details = State(initialValue: note.details)
        _checklist = State(initialValue: note.checklist.map { ChecklistDraft($0) })
        _repeatDraft = State(initialValue: RecurrenceDraft(rule: series?.rule, defaultDate: note.deadline))
        _deadline = State(initialValue: note.deadline)
        _followingAnchor = State(initialValue: note.occurrence?.scheduledDeadline ?? note.deadline)
        _seriesAnchor = State(initialValue: series?.firstDeadline ?? note.deadline)
    }

    private var editsOccurrenceDeadline: Bool { series == nil || scope == .only }
    private var editsRepeat: Bool { series == nil || scope != .only }

    private var selectedDeadline: Binding<Date> {
        if editsOccurrenceDeadline { return $deadline }
        return scope == .all ? $seriesAnchor : $followingAnchor
    }

    private var scheduleCalendar: Calendar { series?.calendar ?? .current }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Edit Note").font(.title2.weight(.semibold))
                if series != nil {
                    Picker("Apply edits to", selection: $scope) {
                        ForEach(OccurrenceScope.allCases) { scope in
                            Text(scope.rawValue).tag(scope)
                        }
                    }
                    .pickerStyle(.menu)
                }
                Picker("Edit section", selection: $tab) {
                    ForEach(NoteEditorTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented).labelsHidden()
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            Divider()

            Group {
                switch tab {
                case .details: detailsForm
                case .checklist: checklistForm
                case .repeatSchedule: repeatForm
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider()
            HStack {
                if let error {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.caption).foregroundStyle(.primary)
                        .accessibilityAddTraits(.updatesFrequently)
                }
                Spacer()
                Button("Cancel") { finish(nil) }.keyboardShortcut(.cancelAction)
                Button("Save", action: save).keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
            .padding(16)
        }
        .frame(width: 500, height: 455)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var detailsForm: some View {
        Form {
            TextField("Title", text: $details.title)
            VStack(alignment: .leading, spacing: 5) {
                Text("Note text").font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $details.content)
                    .font(.body).frame(height: 76).accessibilityLabel("Note text")
                    .border(Color(nsColor: .separatorColor))
            }
            deadlineField
            Picker("Color", selection: $details.color) {
                ForEach(NoteColor.allCases) { color in Text(color.name).tag(color) }
            }
            Picker("Priority", selection: $details.priority) {
                Text("None").tag(Optional<NotePriority>.none)
                ForEach(NotePriority.allCases) { priority in Text(priority.name).tag(Optional(priority)) }
            }
        }
        .formStyle(.grouped)
    }

    private var deadlineField: some View {
        let calendar = editsOccurrenceDeadline && series != nil ? Calendar.current : scheduleCalendar
        return DatePicker(editsOccurrenceDeadline ? "Deadline" : "First deadline in scope",
                          selection: selectedDeadline, displayedComponents: [.date, .hourAndMinute])
            .datePickerStyle(.field)
            .environment(\.timeZone, calendar.timeZone)
            .environment(\.calendar, calendar)
            .disabled(!editsOccurrenceDeadline && series?.rule == nil && repeatDraft.preset == .none)
    }

    private var checklistForm: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if checklist.isEmpty {
                        Text("Add items to track quantities and progress in this note.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    } else if !editsOccurrenceDeadline {
                        Text("Counts you enter apply to this occurrence. Checklist changes apply to the selected scope.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach($checklist) { $item in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                TextField("Task name", text: $item.name).textFieldStyle(.roundedBorder)
                                checklistAction("Move item up", icon: "arrow.up") { move(item.id, by: -1) }
                                    .disabled(checklist.first?.id == item.id)
                                checklistAction("Move item down", icon: "arrow.down") { move(item.id, by: 1) }
                                    .disabled(checklist.last?.id == item.id)
                                checklistAction("Remove item", icon: "trash") { checklist.removeAll { $0.id == item.id } }
                            }
                            HStack(spacing: 12) {
                                numberField("Target", text: $item.target)
                                numberField("Completed", text: $item.completed)
                                numberField("Weight (optional)", text: $item.weight)
                            }
                            Divider().padding(.top, 3)
                        }
                        .id(item.id)
                    }
                    Button("Add Item", systemImage: "plus") { checklist.append(ChecklistDraft()) }
                        .id("add-item")
                    if checklist.contains(where: { !$0.weight.trimmingCharacters(in: .whitespaces).isEmpty }) {
                        Text("Items without a weight count as 1 when calculating a weighted score.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(20)
            }
            .onChange(of: checklist.count) { previous, current in
                if current > previous { scroll.scrollTo("add-item", anchor: .bottom) }
            }
        }
    }

    private var repeatForm: some View {
        Group {
            if editsRepeat {
                Form {
                    deadlineField
                    RecurrenceFields(draft: $repeatDraft, anchor: selectedDeadline.wrappedValue, calendar: scheduleCalendar)
                }
                .formStyle(.grouped)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Repeat settings apply to a series. Choose this and future occurrences or all occurrences to change the schedule.")
                        .foregroundStyle(.secondary)
                    Button("Edit This and Future") { scope = .thisAndFuture }
                }
                .padding(20)
            }
        }
    }

    private func numberField(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            TextField(label, text: text).labelsHidden().textFieldStyle(.roundedBorder)
        }
    }

    private func checklistAction(_ label: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon) }
            .buttonStyle(.borderless).help(label).accessibilityLabel(label)
    }

    private func move(_ id: UUID, by step: Int) {
        guard let index = checklist.firstIndex(where: { $0.id == id }), checklist.indices.contains(index + step) else { return }
        checklist.swapAt(index, index + step)
    }

    private func save() {
        let items = checklist.compactMap { $0.item }
        guard items.count == checklist.count else {
            tab = .checklist
            error = "Enter a name, a target of 1–999,999, and a completed count of 0–999,999. Optional weights can range from 0.001 to 1,000,000."
            return
        }

        let newAnchor = selectedDeadline.wrappedValue
        let rule = editsRepeat ? repeatDraft.rule : nil
        if editsRepeat && repeatDraft.preset != .none {
            guard rule != nil else {
                tab = .repeatSchedule
                error = "Enter a repeat interval from 1 to 999 and, if selected, an occurrence count from 1 to 100,000."
                return
            }
        }
        var schedule: RecurrenceEdit?
        if let series, editsRepeat {
            let originalAnchor = scope == .all ? series.firstDeadline : note.occurrence?.scheduledDeadline
            if rule != series.rule || newAnchor != originalAnchor {
                schedule = RecurrenceEdit(rule: rule, anchor: newAnchor)
            }
        } else if let rule {
            schedule = RecurrenceEdit(rule: rule, anchor: newAnchor)
        }
        if let schedule, case .onDate(let end)? = schedule.rule?.end,
           scheduleCalendar.compare(end, to: schedule.anchor, toGranularity: .day) == .orderedAscending {
            tab = .repeatSchedule
            error = "The end date must be on or after the first deadline."
            return
        }

        guard let before = store.note(note.id) else {
            error = "This note was deleted while the editor was open."
            return
        }
        var edited = details
        edited.checklist = items
        let changedDeadline = editsOccurrenceDeadline && deadline != note.deadline ? deadline : nil
        guard store.editNote(note.id, from: note.details, to: edited, scope: scope, deadline: changedDeadline, schedule: schedule) else {
            tab = .repeatSchedule
            error = "Choose a first deadline after the earlier occurrences."
            return
        }
        let updatedDeadline = store.note(note.id)?.deadline
        finish(updatedDeadline == before.deadline ? nil : updatedDeadline)
    }
}

private struct ChecklistDraft: Identifiable {
    var id = UUID()
    var name = ""
    var target = "1"
    var completed = "0"
    var weight = ""

    init() {}

    init(_ item: ChecklistItem) {
        id = item.id
        name = item.name
        target = String(item.target)
        completed = String(item.completed)
        weight = item.weight.map { String($0) } ?? ""
    }

    var item: ChecklistItem? {
        let spaces = CharacterSet.whitespacesAndNewlines
        guard let target = Int(target.trimmingCharacters(in: spaces)),
              let completed = Int(completed.trimmingCharacters(in: spaces)) else { return nil }
        let text = weight.trimmingCharacters(in: spaces)
        let weight = Double(text.replacingOccurrences(of: Locale.current.decimalSeparator ?? ".", with: "."))
        guard text.isEmpty || weight != nil else { return nil }
        let item = ChecklistItem(id: id, name: name.trimmingCharacters(in: spaces), target: target, completed: completed, weight: weight)
        return item.isValid ? item : nil
    }
}
