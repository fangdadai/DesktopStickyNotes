import Foundation
import Combine

@MainActor
final class NoteStore: ObservableObject {
    @Published private(set) var library = NoteLibrary()
    @Published private(set) var errorMessage: String?
    private let storage: NoteStorage
    private var saveTask: Task<Void, Never>?
    private var loadFailed = false
    // One reversible postponement per note, kept only for this app session.
    private var previousDeadlines: [UUID: (deadline: Date, needsReview: Bool)] = [:]

    var notes: [StickyNote] { library.notes }
    var currentNotes: [StickyNote] {
        let ids = library.currentNoteIDs
        return notes.filter { ids.contains($0.id) }
    }
    var historicalNotes: [StickyNote] {
        let ids = library.currentNoteIDs
        return notes.filter { !ids.contains($0.id) }.sorted {
            ($0.occurrence?.scheduledDeadline ?? $0.deadline) > ($1.occurrence?.scheduledDeadline ?? $1.deadline)
        }
    }

    init(storage: NoteStorage? = nil, now: Date = Date()) {
        let storage = storage ?? NoteStorage()
        self.storage = storage
        do {
            if let saved = try storage.load() {
                library = saved
                refreshRecurringNotes(at: now)
            } else {
                library.notes = [StickyNote()]
                flush()
            }
        } catch {
            loadFailed = true
            errorMessage = "Could not load notes at \(storage.url.path). The file has been kept intact. Quit the app and repair or move the file before reopening. \(error.localizedDescription)"
        }
    }

    func note(_ id: UUID) -> StickyNote? { notes.first { $0.id == id } }

    func series(for id: UUID) -> RecurringSeries? {
        note(id).flatMap { library.series(for: $0) }
    }

    func refreshRecurringNotes(at now: Date = Date()) {
        guard library.series.contains(where: { $0.lastDeadline <= now && $0.nextDeadline() != nil }) else { return }
        var refreshed = library
        refreshed.generateOccurrences(at: now)
        guard refreshed.notes.count > notes.count else { return }
        library = refreshed
        flush()
    }

    @discardableResult
    func editNote(_ id: UUID, from initial: NoteDetails, to details: NoteDetails, scope: OccurrenceScope = .only,
                  deadline: Date? = nil, schedule: RecurrenceEdit? = nil, now: Date = Date(),
                  calendar: Calendar = .current) -> Bool {
        var edited = library
        guard edited.editNote(id, from: initial, to: details, scope: scope, deadline: deadline,
                              schedule: schedule, calendar: calendar) else { return false }
        if deadline != nil { previousDeadlines.removeValue(forKey: id) }
        discardChangedPostponements(in: edited)
        library = edited
        scheduleSave()
        if schedule != nil { refreshRecurringNotes(at: now) }
        return true
    }

    @discardableResult func createNote(deadline: Date? = nil) -> StickyNote {
        var note = StickyNote()
        if let deadline { note.deadline = deadline }
        library.notes.append(note)
        scheduleSave()
        return note
    }

    func setDeadline(_ id: UUID, to deadline: Date) {
        previousDeadlines.removeValue(forKey: id)
        update(id) { $0.deadline = deadline; $0.deadlineNeedsReview = false }
    }

    @discardableResult func postpone(_ id: UUID, byDays days: Int, now: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard let note = note(id), !note.isCompleted,
              let deadline = NoteCalendar.postponedDeadline(note.deadline, byDays: days, now: now, calendar: calendar) else { return nil }
        setDeadline(id, to: deadline)
        previousDeadlines[id] = (note.deadline, note.deadlineNeedsReview)
        return deadline
    }

    func canUndoPostpone(_ id: UUID) -> Bool { previousDeadlines[id] != nil }

    func undoPostpone(_ id: UUID) {
        guard let previous = previousDeadlines.removeValue(forKey: id) else { return }
        update(id) { $0.deadline = previous.deadline; $0.deadlineNeedsReview = previous.needsReview }
    }

    func adjustProgress(_ itemID: UUID, in noteID: UUID, by step: Int) {
        guard let note = note(noteID), let index = note.checklist.firstIndex(where: { $0.id == itemID }),
              step == 1 || step == -1 else { return }
        let item = note.checklist[index]
        guard step > 0 ? item.completed < item.target : item.completed > 0 else { return }
        update(noteID) { $0.checklist[index].completed += step }
    }

    func update(_ id: UUID, _ change: (inout StickyNote) -> Void) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        let oldDeadline = notes[index].deadline
        change(&library.notes[index])
        if oldDeadline != notes[index].deadline { previousDeadlines.removeValue(forKey: id) }
        scheduleSave()
    }

    func delete(_ id: UUID, scope: OccurrenceScope = .only) {
        guard let selected = note(id) else { return }
        var edited = library
        edited.delete(selected, scope: scope)
        discardChangedPostponements(in: edited)
        library = edited
        scheduleSave()
    }

    private func discardChangedPostponements(in edited: NoteLibrary) {
        for id in Array(previousDeadlines.keys) {
            let before = note(id)
            let after = edited.notes.first(where: { $0.id == id })
            if before?.deadline != after?.deadline || before?.occurrence?.scheduledDeadline != after?.occurrence?.scheduledDeadline {
                previousDeadlines.removeValue(forKey: id)
            }
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            self?.flush()
        }
    }

    func save() throws {
        guard !loadFailed else { throw CocoaError(.fileReadCorruptFile) }
        try storage.save(library)
        errorMessage = nil
    }

    func flush() {
        saveTask?.cancel()
        do { try save() } catch {
            if !loadFailed {
                errorMessage = "Could not save notes. Your changes remain in memory; check disk space and permissions, then use Notes → Retry Save. \(error.localizedDescription)"
            }
        }
    }
}
