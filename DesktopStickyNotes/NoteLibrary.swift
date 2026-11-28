import Foundation

struct NoteLibrary: Codable, Equatable {
    var version = 1
    var notes: [StickyNote] = []
    var series: [RecurringSeries] = []

    func series(for note: StickyNote) -> RecurringSeries? {
        guard let occurrence = note.occurrence else { return nil }
        return series.first { $0.id == occurrence.seriesID }
    }

    var currentNoteIDs: Set<UUID> {
        var current = Set<UUID>()
        var newest: [UUID: StickyNote] = [:]
        for note in notes {
            guard let occurrence = note.occurrence else {
                current.insert(note.id)
                continue
            }
            if (newest[occurrence.seriesID]?.occurrence?.number ?? 0) < occurrence.number {
                newest[occurrence.seriesID] = note
            }
        }
        current.formUnion(newest.values.map(\.id))
        return current
    }

    var isValid: Bool {
        guard version == 1,
              Set(notes.map(\.id)).count == notes.count,
              Set(series.map(\.id)).count == series.count else { return false }
        var seenNumbers: [UUID: Set<Int>] = [:]
        let schedules = Dictionary(uniqueKeysWithValues: series.map { ($0.id, $0) })
        for entry in series {
            guard entry.lastNumber > 0, entry.calendar.identifier == .gregorian,
                  (1...7).contains(entry.calendar.firstWeekday),
                  entry.template.hasValidChecklist, entry.template.checklist.allSatisfy({ $0.completed == 0 }),
                  entry.rule?.isValid != false else { return false }
        }
        for note in notes {
            guard note.details.hasValidChecklist else { return false }
            guard let occurrence = note.occurrence else { continue }
            guard let schedule = schedules[occurrence.seriesID],
                  occurrence.number > 0 && occurrence.number <= schedule.lastNumber,
                  seenNumbers[occurrence.seriesID, default: []].insert(occurrence.number).inserted,
                  occurrence.scheduledDeadline <= schedule.lastDeadline else { return false }
        }
        return true
    }

    mutating func generateOccurrences(at now: Date) {
        for index in series.indices {
            var entry = series[index]
            guard entry.rule != nil, entry.lastDeadline <= now else { continue }
            let frame = notes.last(where: { $0.occurrence?.seriesID == entry.id })?.frame ?? StickyNote().frame
            // Very old daily schedules catch up in batches to keep the app responsive.
            for _ in 0..<366 {
                guard entry.lastDeadline <= now, let next = entry.nextDeadline() else { break }
                notes.append(entry.makeOccurrence(deadline: next, frame: frame))
            }
            series[index] = entry
        }
    }

    mutating func editNote(_ id: UUID, from initial: NoteDetails, to details: NoteDetails,
                           scope: OccurrenceScope, deadline: Date?, schedule: RecurrenceEdit?, calendar: Calendar) -> Bool {
        guard let index = notes.firstIndex(where: { $0.id == id }),
              initial.hasValidChecklist, details.hasValidChecklist,
              deadline?.timeIntervalSinceReferenceDate.isFinite != false else { return false }

        let selected = notes[index]
        let seriesIndex = series.firstIndex { $0.id == selected.occurrence?.seriesID }
        if let schedule {
            guard schedule.anchor.timeIntervalSinceReferenceDate.isFinite,
                  schedule.rule?.isValid != false else { return false }
            if let seriesIndex, let occurrence = selected.occurrence {
                let originalAnchor = scope == .all ? series[seriesIndex].firstDeadline : occurrence.scheduledDeadline
                guard scope != .only,
                      changeSchedule(at: seriesIndex, from: scope == .all ? 1 : occurrence.number,
                                     originalAnchor: originalAnchor,
                                     originalPattern: scope == .all ? originalAnchor : occurrence.patternAnchor,
                                     to: schedule) else { return false }
            } else if let rule = schedule.rule {
                let entry = RecurringSeries(rule: rule, firstDeadline: schedule.anchor, template: notes[index].details, calendar: calendar)
                guard rule.includes(number: 1, deadline: schedule.anchor, calendar: entry.calendar) else { return false }
                series.append(entry)
                notes[index].occurrence = NoteOccurrence(
                    seriesID: entry.id, number: 1, scheduledDeadline: schedule.anchor, patternAnchor: schedule.anchor
                )
                notes[index].deadline = schedule.anchor
                notes[index].deadlineNeedsReview = false
            }
        }

        for index in notes.indices where scope.includes(notes[index], selected: selected) {
            let note = notes[index]
            notes[index].details = details.applyingEdits(from: initial, to: note.details, includeProgress: note.id == id)
        }
        if let seriesIndex, scope != .only {
            let template = series[seriesIndex].template
            series[seriesIndex].template = details.applyingEdits(from: initial, to: template, includeProgress: false)
        } else if selected.occurrence == nil, let newID = notes[index].occurrence?.seriesID,
                  let newIndex = series.firstIndex(where: { $0.id == newID }) {
            series[newIndex].template = notes[index].details.withoutProgress
        }
        if let deadline, scope == .only || selected.occurrence == nil {
            notes[index].deadline = deadline
            notes[index].deadlineNeedsReview = false
        }
        return true
    }

    private mutating func changeSchedule(at index: Int, from number: Int, originalAnchor: Date,
                                         originalPattern: Date, to edit: RecurrenceEdit) -> Bool {
        var entry = series[index]
        if edit.anchor == originalAnchor {
            var previousCadence = entry.rule
            if let end = edit.rule?.end { previousCadence?.end = end }
            if edit.rule == nil || edit.rule == previousCadence {
                series[index].rule = edit.rule
                return true
            }
        }
        guard let rule = edit.rule ?? entry.rule else { return false }
        let keepsPattern = edit.anchor == originalAnchor && rule.frequency == entry.rule?.frequency
        let patternAnchor = keepsPattern ? originalPattern : edit.anchor

        var affected: [Int: Int] = [:]
        for (index, note) in notes.enumerated() {
            guard let occurrence = note.occurrence, occurrence.seriesID == entry.id else { continue }
            if occurrence.number < number {
                guard occurrence.scheduledDeadline < edit.anchor else { return false }
            } else {
                affected[occurrence.number] = index
            }
        }
        if number > 1 && edit.anchor <= entry.firstDeadline { return false }

        var date = edit.anchor
        for slot in number...entry.lastNumber {
            if let index = affected[slot], var occurrence = notes[index].occurrence {
                // Keep explicit date overrides (including postponed deadlines) when reflowing the series.
                if notes[index].deadline == occurrence.scheduledDeadline {
                    notes[index].deadline = date
                    notes[index].deadlineNeedsReview = false
                }
                occurrence.scheduledDeadline = date
                occurrence.patternAnchor = patternAnchor
                notes[index].occurrence = occurrence
            }
            if slot < entry.lastNumber {
                guard let next = rule.nextDeadline(after: date, anchoredAt: patternAnchor, calendar: entry.calendar) else { return false }
                date = next
            }
        }
        if number == 1 { entry.firstDeadline = edit.anchor }
        entry.anchor = patternAnchor
        entry.lastDeadline = date
        entry.rule = edit.rule
        series[index] = entry
        return true
    }

    mutating func delete(_ selected: StickyNote, scope: OccurrenceScope) {
        notes.removeAll { scope.includes($0, selected: selected) }
        guard let occurrence = selected.occurrence,
              let index = series.firstIndex(where: { $0.id == occurrence.seriesID }) else { return }
        switch scope {
        case .only: break // The cursor still accounts for this slot.
        case .thisAndFuture: series[index].rule = nil
        case .all: series.remove(at: index); return
        }
        if series[index].nextDeadline() == nil && !notes.contains(where: { $0.occurrence?.seriesID == occurrence.seriesID }) {
            series.remove(at: index)
        }
    }
}
