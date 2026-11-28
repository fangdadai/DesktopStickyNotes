import Foundation

struct RecurrenceRule: Codable, Equatable {
    enum Frequency: String, CaseIterable, Codable {
        case daily, weekly, monthly, yearly
    }

    enum End: Codable, Equatable {
        case never
        case onDate(Date)
        case after(Int)
    }

    static let intervalRange = 1...999
    static let occurrenceRange = 1...100_000

    var frequency: Frequency
    var interval = 1
    var weekdays: Set<Int> = []
    var end: End = .never

    var isValid: Bool {
        guard Self.intervalRange.contains(interval), weekdays.allSatisfy({ (1...7).contains($0) }) else {
            return false
        }
        switch end {
        case .never: return true
        case .onDate(let date): return date.timeIntervalSinceReferenceDate.isFinite
        case .after(let count): return Self.occurrenceRange.contains(count)
        }
    }

    func includes(number: Int, deadline: Date, calendar: Calendar) -> Bool {
        switch end {
        case .never: return true
        case .onDate(let date): return calendar.compare(deadline, to: date, toGranularity: .day) != .orderedDescending
        case .after(let count): return number <= count
        }
    }

    // The anchor supplies the clock time and preferred day of month. The
    // previous slot supplies the cadence, even if its note was moved or deleted.
    func nextDeadline(after previous: Date, anchoredAt anchor: Date, calendar: Calendar) -> Date? {
        guard isValid else { return nil }
        let time = calendar.dateComponents([.hour, .minute, .second], from: anchor)
        func deadline(on day: Date) -> Date? {
            let midnight = calendar.startOfDay(for: day)
            guard let date = calendar.nextDate(
                after: midnight.addingTimeInterval(-1), matching: time,
                matchingPolicy: .nextTimePreservingSmallerComponents, repeatedTimePolicy: .first
            ), calendar.isDate(date, inSameDayAs: day), date > previous else { return nil }
            return date
        }

        switch frequency {
        case .daily:
            guard let day = calendar.date(byAdding: .day, value: interval, to: calendar.startOfDay(for: previous)) else { return nil }
            return deadline(on: day)
        case .weekly:
            guard let week = calendar.dateInterval(of: .weekOfYear, for: previous)?.start else { return nil }
            let days = weekdays.isEmpty ? [calendar.component(.weekday, from: anchor)] : Array(weekdays)
            let offsets = days.map { ($0 - calendar.firstWeekday + 7) % 7 }.sorted()
            for weeksAhead in [0, interval] {
                for offset in offsets {
                    if let day = calendar.date(byAdding: .day, value: weeksAhead * 7 + offset, to: week),
                       let next = deadline(on: day) {
                        return next
                    }
                }
            }
            return nil
        case .monthly, .yearly:
            let unit: Calendar.Component = frequency == .monthly ? .month : .year
            guard let previousMonth = calendar.dateInterval(of: .month, for: previous)?.start,
                  let month = calendar.date(byAdding: unit, value: interval, to: previousMonth),
                  let days = calendar.range(of: .day, in: .month, for: month),
                  let day = calendar.date(byAdding: .day, value: min(calendar.component(.day, from: anchor), days.count) - 1, to: month) else {
                return nil
            }
            return deadline(on: day)
        }
    }
}

struct NoteOccurrence: Codable, Equatable {
    let seriesID: UUID
    let number: Int
    var scheduledDeadline: Date
    var patternAnchor: Date
}

enum OccurrenceScope: String, CaseIterable, Identifiable {
    case only = "This occurrence only"
    case thisAndFuture = "This and future occurrences"
    case all = "All occurrences"

    var id: Self { self }

    func includes(_ note: StickyNote, selected: StickyNote) -> Bool {
        if note.id == selected.id { return true }
        guard self != .only, let anchor = selected.occurrence, let occurrence = note.occurrence,
              occurrence.seriesID == anchor.seriesID else { return false }
        return self == .all || occurrence.number >= anchor.number
    }
}

struct RecurrenceEdit {
    let rule: RecurrenceRule?
    let anchor: Date
}

struct RecurringSeries: Codable, Equatable, Identifiable {
    var id = UUID()
    // Capture the local zone and week start at setup so travel and DST do not
    // change slot identities or the chosen hour in the schedule's time zone.
    let calendar: Calendar
    var template: NoteDetails
    var rule: RecurrenceRule?
    var firstDeadline: Date
    var anchor: Date
    var lastDeadline: Date
    var lastNumber = 1

    init(rule: RecurrenceRule, firstDeadline: Date, template: NoteDetails, calendar: Calendar) {
        var scheduleCalendar = Calendar(identifier: .gregorian)
        scheduleCalendar.timeZone = calendar.timeZone
        scheduleCalendar.firstWeekday = calendar.firstWeekday
        self.calendar = scheduleCalendar
        self.template = template.withoutProgress
        self.rule = rule
        self.firstDeadline = firstDeadline
        anchor = firstDeadline
        lastDeadline = firstDeadline
    }

    func nextDeadline() -> Date? {
        guard let rule, lastNumber < Int.max,
              let next = rule.nextDeadline(after: lastDeadline, anchoredAt: anchor, calendar: calendar),
              rule.includes(number: lastNumber + 1, deadline: next, calendar: calendar) else { return nil }
        return next
    }

    mutating func makeOccurrence(deadline: Date, frame: CGRect) -> StickyNote {
        lastNumber += 1
        lastDeadline = deadline
        var note = StickyNote()
        note.details = template
        note.frame = frame
        note.deadline = deadline
        note.isVisible = false
        note.occurrence = NoteOccurrence(seriesID: id, number: lastNumber, scheduledDeadline: deadline, patternAnchor: anchor)
        return note
    }
}
