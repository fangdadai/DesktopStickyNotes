import Foundation

extension CoreTests {
    @MainActor static func testRecurringNotes(in directory: URL) async throws {
        let dates = TorontoDates()
        testRecurrenceRules(dates)
        try await testRecurringHistory(dates, in: directory)
        try testOccurrenceScopes(dates, in: directory)
        try testRecurrenceEndings(dates, in: directory)
        testEditingCadenceAfterShortMonth(dates, in: directory)
    }

    private static func testRecurrenceRules(_ dates: TorontoDates) {
        let calendar = dates.calendar
        let monday = dates.make(2024, 1, 1)
        let wednesday = dates.make(2024, 1, 3)
        let daily = RecurrenceRule(frequency: .daily, interval: 3)
        assert(daily.nextDeadline(after: monday, anchoredAt: monday, calendar: calendar) == dates.make(2024, 1, 4))
        let weekly = RecurrenceRule(frequency: .weekly, interval: 2, weekdays: [2, 4])
        assert(weekly.nextDeadline(after: monday, anchoredAt: monday, calendar: calendar) == wednesday)
        assert(weekly.nextDeadline(after: wednesday, anchoredAt: monday, calendar: calendar) == dates.make(2024, 1, 15))

        let monthly = RecurrenceRule(frequency: .monthly)
        let january = dates.make(2024, 1, 31)
        let leapDay = dates.make(2024, 2, 29)
        assert(monthly.nextDeadline(after: january, anchoredAt: january, calendar: calendar) == leapDay)
        assert(monthly.nextDeadline(after: leapDay, anchoredAt: january, calendar: calendar) == dates.make(2024, 3, 31))
        let yearly = RecurrenceRule(frequency: .yearly)
        assert(yearly.nextDeadline(after: leapDay, anchoredAt: leapDay, calendar: calendar) == dates.make(2025, 2, 28))
        assert(yearly.nextDeadline(after: dates.make(2027, 2, 28), anchoredAt: leapDay, calendar: calendar) == dates.make(2028, 2, 29))

        let everyMonday = RecurrenceRule(frequency: .weekly, weekdays: [2])
        for (before, after) in [(dates.make(2025, 3, 3), dates.make(2025, 3, 10)),
                                (dates.make(2025, 10, 27), dates.make(2025, 11, 3))] {
            assert(everyMonday.nextDeadline(after: before, anchoredAt: before, calendar: calendar) == after, "Keep 11:59 PM across both DST transitions")
        }
        let earlySunday = dates.make(2025, 3, 2, hour: 2, minute: 30)
        let gapDay = dates.make(2025, 3, 9, hour: 3, minute: 30)
        let sundayRule = RecurrenceRule(frequency: .weekly, weekdays: [1])
        assert(sundayRule.nextDeadline(after: earlySunday, anchoredAt: earlySunday, calendar: calendar) == gapDay)
        assert(sundayRule.nextDeadline(after: gapDay, anchoredAt: earlySunday, calendar: calendar) == dates.make(2025, 3, 16, hour: 2, minute: 30), "A DST gap must not permanently shift the clock time")
        let fallAnchor = dates.make(2025, 10, 26, hour: 1, minute: 30)
        let firstFold = ISO8601DateFormatter().date(from: "2025-11-02T05:30:00Z")!
        assert(sundayRule.nextDeadline(after: fallAnchor, anchoredAt: fallAnchor, calendar: calendar) == firstFold, "Use the first instance of a repeated local time")
        assert(sundayRule.nextDeadline(after: firstFold, anchoredAt: fallAnchor, calendar: calendar) == dates.make(2025, 11, 9, hour: 1, minute: 30), "The repeated clock hour must only produce one occurrence")
    }

    @MainActor private static func testRecurringHistory(_ dates: TorontoDates, in directory: URL) async throws {
        let storage = NoteStorage(url: directory.appendingPathComponent("recurring-history.json"))
        let firstDeadline = dates.make(2025, 3, 3)
        let beforeFirst = firstDeadline.addingTimeInterval(-1)
        let store = NoteStore(storage: storage, now: beforeFirst)
        let first = store.notes[0]
        assert(first.occurrence == nil && first.checklist.isEmpty && first.progress == nil)

        var details = first.details
        details.title = "Weekly career development"
        details.content = "Keep a record of each week."
        details.color = .lavender
        details.priority = .high
        let practice = ChecklistItem(name: "LeetCode", target: 4, completed: 1, weight: 3)
        let applications = ChecklistItem(name: "Applications", target: 20)
        details.checklist = [practice, applications]
        let rule = RecurrenceRule(frequency: .weekly, weekdays: [2])
        assert(store.editNote(first.id, from: first.details, to: details,
                              schedule: .init(rule: rule, anchor: firstDeadline), now: beforeFirst, calendar: dates.calendar))
        assert(store.notes.count == 1)
        assert(store.note(first.id)?.progress?.fraction == 0.1875, "Unweighted items in a weighted score count as weight one")
        store.adjustProgress(practice.id, in: first.id, by: 1)
        assert(store.note(first.id)?.progress?.fraction == 0.375)
        store.update(first.id) { $0.isCompleted = true }
        store.refreshRecurringNotes(at: beforeFirst)
        assert(store.notes.count == 1, "Completion must not start the next cycle early")
        try await Task.sleep(for: .milliseconds(650))
        let persisted = NoteStore(storage: storage, now: beforeFirst)
        assert(persisted.note(first.id)?.progress?.fraction == 0.375 && persisted.note(first.id)?.isCompleted == true)

        persisted.refreshRecurringNotes(at: firstDeadline)
        let second = persisted.notes.last!
        assert(second.deadline == dates.make(2025, 3, 10) && second.occurrence?.number == 2)
        assert(second.title == details.title && second.content == details.content && second.color == .lavender && second.priority == .high)
        assert(!second.isCompleted && second.checklist == [practice.reset, applications] && !second.isVisible)
        persisted.adjustProgress(practice.id, in: second.id, by: -1)
        assert(persisted.note(second.id)?.checklist[0].completed == 0)
        for _ in 0..<5 { persisted.adjustProgress(practice.id, in: second.id, by: 1) }
        assert(persisted.note(second.id)?.checklist[0].completed == 4 && persisted.note(first.id)?.checklist[0].completed == 2)

        let postponed = persisted.postpone(second.id, byDays: 7, now: firstDeadline, calendar: dates.calendar)
        assert(postponed == dates.make(2025, 3, 17))
        persisted.flush()
        let afterDowntime = dates.make(2025, 3, 19)
        let caughtUp = NoteStore(storage: storage, now: afterDowntime)
        assert(caughtUp.notes.map { $0.occurrence!.scheduledDeadline } == [firstDeadline, dates.make(2025, 3, 10), dates.make(2025, 3, 17), dates.make(2025, 3, 24)])
        assert(caughtUp.note(second.id)?.deadline == postponed && caughtUp.note(second.id)?.progress?.fraction == 0.75)
        assert(!caughtUp.note(second.id)!.isCompleted && caughtUp.note(second.id)!.isOverdue(at: afterDowntime))
        assert(caughtUp.currentNotes.map(\.id) == [caughtUp.notes[3].id] && caughtUp.historicalNotes.count == 3)
        assert(NoteCalendar.notes(on: dates.make(2025, 3, 17), in: caughtUp.notes, calendar: dates.calendar).count == 2, "A postponed date can share a day with its own distinct successor")
        let ids = caughtUp.notes.map(\.id)
        caughtUp.refreshRecurringNotes(at: afterDowntime)
        assert(caughtUp.notes.map(\.id) == ids)
        let relaunched = NoteStore(storage: storage, now: afterDowntime)
        assert(relaunched.notes.map(\.id) == ids, "Restart must keep existing occurrence identities and avoid duplicates")
        assert(relaunched.series(for: first.id)?.calendar.timeZone.identifier == "America/Toronto")
    }

    @MainActor private static func testOccurrenceScopes(_ dates: TorontoDates, in directory: URL) throws {
        let storage = NoteStorage(url: directory.appendingPathComponent("recurring-scopes.json"))
        let start = dates.make(2024, 1, 1)
        let now = dates.make(2024, 1, 15, hour: 0, minute: 0)
        let store = NoteStore(storage: storage, now: now)
        let first = store.notes[0]
        var initial = first.details
        let item = ChecklistItem(name: "Practice", target: 4, completed: 1)
        let otherItem = ChecklistItem(name: "Review", target: 2, completed: 1)
        initial.title = "Original"
        initial.checklist = [item, otherItem]
        assert(store.editNote(first.id, from: first.details, to: initial,
                              schedule: .init(rule: .init(frequency: .weekly), anchor: start), now: now, calendar: dates.calendar))
        assert(store.notes.count == 3 && store.note(first.id)?.progress?.fraction == 2.0 / 6)
        let second = store.notes[1]
        let third = store.notes[2]
        store.adjustProgress(item.id, in: third.id, by: 1)
        let personal = ChecklistItem(name: "One-off task", target: 2, completed: 1)
        store.update(third.id) {
            $0.isCompleted = true
            $0.checklist[0].name = "Personal practice"
            $0.checklist.append(personal)
        }
        var individual = second.details
        individual.title = "Only this week"
        individual.checklist[0].completed = 2
        let individualDay = dates.make(2024, 1, 9)
        assert(store.editNote(second.id, from: second.details, to: individual, deadline: individualDay, now: now))
        assert(store.note(first.id)?.title == "Original" && store.note(third.id)?.title == "Original")
        assert(store.note(second.id)?.occurrence?.scheduledDeadline == second.deadline)

        var following = individual
        following.title = "From this week"
        following.checklist[0].target = 6
        following.checklist.remove(at: 1)
        let added = ChecklistItem(name: "Explore", target: 1, completed: 1)
        following.checklist.insert(added, at: 0)
        let changedSchedule = RecurrenceRule(frequency: .weekly, interval: 2, weekdays: [2])
        assert(store.editNote(second.id, from: individual, to: following, scope: .thisAndFuture,
                              schedule: .init(rule: changedSchedule, anchor: second.deadline), now: now))
        assert(store.note(first.id)?.details == initial, "From this occurrence must preserve earlier history")
        assert(store.note(second.id)?.deadline == individualDay && store.note(second.id)?.checklist.map(\.completed) == [1, 2])
        assert(store.note(third.id)?.title == following.title && store.note(third.id)?.isCompleted == true)
        let thirdChecklist = store.note(third.id)!.checklist
        assert(thirdChecklist.contains(personal), "A scoped definition edit must preserve occurrence-only tasks and progress")
        assert(thirdChecklist.filter { $0.id != personal.id }.map(\.name) == ["Explore", "Personal practice"], "Preserve occurrence-specific fields that were not edited")
        assert(thirdChecklist.first { $0.id == item.id }?.completed == 1)
        assert(thirdChecklist.first { $0.id == item.id }?.target == 6)
        assert(thirdChecklist.first { $0.id == added.id }?.completed == 0)
        assert(store.note(third.id)?.deadline == dates.make(2024, 1, 22))

        var all = store.note(third.id)!.details
        all.color = .green
        assert(store.editNote(third.id, from: store.note(third.id)!.details, to: all, scope: .all, now: now))
        assert(store.notes.allSatisfy { $0.color == .green })
        assert(store.note(first.id)?.title == "Original" && store.note(first.id)?.checklist == initial.checklist, "Unedited fields must keep occurrence-specific values")
        store.refreshRecurringNotes(at: dates.make(2024, 1, 22))
        let fourth = store.notes[3]
        assert(fourth.deadline == dates.make(2024, 2, 5) && fourth.title == following.title && fourth.color == .green)
        assert(fourth.checklist.map(\.completed) == [0, 0] && !fourth.isCompleted)
        let firstBefore = store.note(first.id)!
        let overlapping = dates.make(2024, 1, 1, hour: 8)
        assert(!store.editNote(second.id, from: following, to: following, scope: .thisAndFuture,
                               schedule: .init(rule: changedSchedule, anchor: overlapping), now: now))
        assert(store.note(first.id) == firstBefore && store.notes.count == 4)

        store.delete(third.id)
        store.flush()
        let restarted = NoteStore(storage: storage, now: dates.make(2024, 1, 22))
        assert(restarted.notes.map(\.id) == [first.id, second.id, fourth.id], "A deleted occurrence must not regenerate on restart")
        restarted.delete(second.id, scope: .thisAndFuture)
        restarted.flush()
        let stopped = NoteStore(storage: storage, now: dates.make(2025, 1, 1))
        assert(stopped.notes.map(\.id) == [first.id] && stopped.series(for: first.id)?.rule == nil)
        stopped.delete(first.id, scope: .all)
        stopped.flush()
        assert(NoteStore(storage: storage, now: now).notes.isEmpty)
    }

    @MainActor private static func testRecurrenceEndings(_ dates: TorontoDates, in directory: URL) throws {
        for (end, expectedCount) in [(RecurrenceRule.End.onDate(dates.make(2024, 5, 2, hour: 0, minute: 0)), 2), (.after(3), 3)] {
            let storage = NoteStorage(url: directory.appendingPathComponent(UUID().uuidString))
            let start = dates.make(2024, 5, 1)
            let now = dates.make(2024, 6, 1)
            let store = NoteStore(storage: storage, now: now)
            let first = store.notes[0]
            assert(store.editNote(first.id, from: first.details, to: first.details,
                                  schedule: .init(rule: .init(frequency: .daily, end: end), anchor: start), now: now, calendar: dates.calendar))
            assert(store.notes.count == expectedCount, "An end date is inclusive and the count includes the first occurrence")
            let existing = store.notes
            let earlierEnd = RecurrenceRule(frequency: .daily, end: .after(1))
            assert(store.editNote(first.id, from: first.details, to: first.details, scope: .all,
                                  schedule: .init(rule: earlierEnd, anchor: start), now: now))
            assert(store.notes == existing, "An earlier ending must stop generation and keep already activated records")
            store.delete(store.notes.last!.id)
            store.flush()
            assert(NoteStore(storage: storage, now: now).notes.count == expectedCount - 1, "Deleted slots still count toward the end limit")
        }
    }

    @MainActor private static func testEditingCadenceAfterShortMonth(_ dates: TorontoDates, in directory: URL) {
        let storage = NoteStorage(url: directory.appendingPathComponent("month-end.json"))
        let january = dates.make(2024, 1, 31)
        let february = dates.make(2024, 2, 29)
        let store = NoteStore(storage: storage, now: january)
        let first = store.notes[0]
        assert(store.editNote(first.id, from: first.details, to: first.details,
                              schedule: .init(rule: .init(frequency: .monthly), anchor: january), now: january, calendar: dates.calendar))
        let second = store.notes.last!
        assert(second.deadline == february)
        assert(store.editNote(second.id, from: second.details, to: second.details, scope: .thisAndFuture,
                              schedule: .init(rule: .init(frequency: .monthly, interval: 2), anchor: february), now: february))
        assert(store.notes.last!.deadline == dates.make(2024, 4, 30), "Changing the interval from a clamped occurrence must keep the series' preferred day")
        let third = store.notes.last!
        let postponed = store.postpone(third.id, byDays: 1, now: february, calendar: dates.calendar)
        assert(store.canUndoPostpone(third.id))
        assert(store.editNote(third.id, from: third.details, to: third.details, scope: .all,
                              schedule: .init(rule: .init(frequency: .monthly), anchor: dates.make(2024, 1, 31, hour: 18)),
                              now: february))
        assert(store.note(third.id)?.deadline == postponed && !store.canUndoPostpone(third.id), "A new series deadline must invalidate undo for an older schedule")
        assert(store.note(first.id)?.deadline == dates.make(2024, 1, 31, hour: 18))
    }
}

private struct TorontoDates {
    var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        calendar.firstWeekday = 2
        return calendar
    }()

    func make(_ year: Int, _ month: Int, _ day: Int, hour: Int = 23, minute: Int = 59) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }
}
