import SwiftUI

struct RecurrenceDraft {
    enum Preset: String, CaseIterable {
        case none = "Does not repeat"
        case daily = "Daily"
        case weekly = "Weekly"
        case monthly = "Monthly"
        case yearly = "Yearly"
        case custom = "Custom"

        init(_ frequency: RecurrenceRule.Frequency) {
            switch frequency {
            case .daily: self = .daily
            case .weekly: self = .weekly
            case .monthly: self = .monthly
            case .yearly: self = .yearly
            }
        }
    }

    enum Ending: String, CaseIterable {
        case never = "Never"
        case date = "On a date"
        case count = "After a number of occurrences"
    }

    var preset: Preset = .none
    var unit: RecurrenceRule.Frequency = .weekly
    var interval = "1"
    var weekdays: Set<Int> = []
    var ending: Ending = .never
    var endDate: Date
    var count = "10"

    init(rule: RecurrenceRule?, defaultDate: Date) {
        endDate = defaultDate
        guard let rule else { return }
        preset = rule.interval == 1 ? Preset(rule.frequency) : .custom
        unit = rule.frequency
        interval = String(rule.interval)
        weekdays = rule.weekdays
        switch rule.end {
        case .never: break
        case .onDate(let date): ending = .date; endDate = date
        case .after(let count): ending = .count; self.count = String(count)
        }
    }

    var frequency: RecurrenceRule.Frequency? {
        switch preset {
        case .none: return nil
        case .daily: return .daily
        case .weekly: return .weekly
        case .monthly: return .monthly
        case .yearly: return .yearly
        case .custom: return unit
        }
    }

    var rule: RecurrenceRule? {
        guard let frequency,
              let interval = preset == .custom ? Int(interval.trimmingCharacters(in: .whitespaces)) : 1 else { return nil }
        let end: RecurrenceRule.End
        switch ending {
        case .never: end = .never
        case .date: end = .onDate(endDate)
        case .count:
            guard let count = Int(count.trimmingCharacters(in: .whitespaces)) else { return nil }
            end = .after(count)
        }
        let rule = RecurrenceRule(frequency: frequency, interval: interval, weekdays: weekdays, end: end)
        return rule.isValid ? rule : nil
    }
}

struct RecurrenceFields: View {
    @Binding var draft: RecurrenceDraft
    let anchor: Date
    let calendar: Calendar

    private var dueWeekday: Int { calendar.component(.weekday, from: anchor) }
    private var selectedDays: Set<Int> { draft.weekdays.isEmpty ? [dueWeekday] : draft.weekdays }

    var body: some View {
        Picker("Repeats", selection: $draft.preset) {
            ForEach(RecurrenceDraft.Preset.allCases, id: \.self) { preset in Text(preset.rawValue).tag(preset) }
        }
        if draft.preset == .custom {
            LabeledContent("Every") {
                TextField("Interval", text: $draft.interval).labelsHidden().frame(width: 60)
                Picker("Unit", selection: $draft.unit) {
                    Text("Days").tag(RecurrenceRule.Frequency.daily)
                    Text("Weeks").tag(RecurrenceRule.Frequency.weekly)
                    Text("Months").tag(RecurrenceRule.Frequency.monthly)
                    Text("Years").tag(RecurrenceRule.Frequency.yearly)
                }
                .labelsHidden()
            }
        }
        if draft.frequency == .weekly {
            VStack(alignment: .leading, spacing: 8) {
                Text("Repeat on").font(.caption).foregroundStyle(.secondary)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 4), spacing: 8) {
                    ForEach(0..<7) { index in
                        let day = (calendar.firstWeekday - 1 + index) % 7 + 1
                        weekdayToggle(day)
                    }
                }
                if !selectedDays.contains(dueWeekday) {
                    Text("The first occurrence keeps its deadline. Later ones follow the selected weekdays.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        if draft.preset != .none {
            Picker("End recurrence", selection: $draft.ending) {
                ForEach(RecurrenceDraft.Ending.allCases, id: \.self) { ending in Text(ending.rawValue).tag(ending) }
            }
            switch draft.ending {
            case .never: EmptyView()
            case .date:
                DatePicker("End date", selection: $draft.endDate, displayedComponents: .date).datePickerStyle(.field)
                    .environment(\.timeZone, calendar.timeZone).environment(\.calendar, calendar)
            case .count:
                TextField("Total occurrences", text: $draft.count)
                    .help("Counts from the first occurrence in the series")
            }
            if draft.ending != .never {
                Text("The end applies to new occurrences. Existing notes are kept.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("The next occurrence appears when the previous scheduled deadline passes.")
                .font(.caption).foregroundStyle(.secondary)
            Text("Time zone: \(calendar.timeZone.identifier.replacingOccurrences(of: "_", with: " "))")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func weekdayToggle(_ day: Int) -> some View {
        let selection = Binding(get: { selectedDays.contains(day) }, set: { enabled in
            var days = selectedDays
            if enabled { days.insert(day) } else if days.count > 1 { days.remove(day) }
            draft.weekdays = days
        })
        return Toggle(calendar.shortStandaloneWeekdaySymbols[day - 1], isOn: selection)
            .toggleStyle(.checkbox)
            .accessibilityLabel(calendar.standaloneWeekdaySymbols[day - 1])
    }
}
