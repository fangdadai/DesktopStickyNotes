import Foundation

struct ChecklistItem: Codable, Equatable, Identifiable {
    static let quantityRange = 1...999_999
    static let weightRange = 0.001...1_000_000.0

    var id = UUID()
    var name: String
    var target: Int
    var completed = 0
    var weight: Double?

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && Self.quantityRange.contains(target)
            && (0...Self.quantityRange.upperBound).contains(completed)
            && (weight.map { Self.weightRange.contains($0) } ?? true)
    }

    var fraction: Double { min(1, Double(completed) / Double(target)) }

    var reset: Self {
        var item = self
        item.completed = 0
        return item
    }
}

struct ChecklistProgress {
    let fraction: Double
    let isWeighted: Bool

    init?(_ items: [ChecklistItem]) {
        guard !items.isEmpty else { return nil }
        isWeighted = items.contains { $0.weight != nil }
        if isWeighted {
            let totalWeight = items.reduce(0.0) { $0 + ($1.weight ?? 1) }
            let earnedWeight = items.reduce(0.0) { $0 + $1.fraction * ($1.weight ?? 1) }
            fraction = earnedWeight / totalWeight
        } else {
            let totalTarget = items.reduce(0.0) { $0 + Double($1.target) }
            let completed = items.reduce(0.0) { $0 + Double(min($1.completed, $1.target)) }
            fraction = completed / totalTarget
        }
    }
}

// Fields a recurring series passes on to new occurrences.
struct NoteDetails: Codable, Equatable {
    var title: String
    var content: String
    var color: NoteColor
    var priority: NotePriority?
    var checklist: [ChecklistItem]

    var hasValidChecklist: Bool {
        checklist.allSatisfy(\.isValid) && Set(checklist.map(\.id)).count == checklist.count
    }

    var withoutProgress: Self {
        var details = self
        details.checklist = checklist.map(\.reset)
        return details
    }

    func applyingEdits(from initial: Self, to existing: Self, includeProgress: Bool) -> Self {
        var result = existing
        if title != initial.title { result.title = title }
        if content != initial.content { result.content = content }
        if color != initial.color { result.color = color }
        if priority != initial.priority { result.priority = priority }

        guard checklist != initial.checklist else { return result }
        let before = Dictionary(uniqueKeysWithValues: initial.checklist.map { ($0.id, $0) })
        let editedIDs = Set(checklist.map(\.id))
        var items = existing.checklist.filter { before[$0.id] == nil || editedIDs.contains($0.id) }
        for edited in checklist {
            if let original = before[edited.id] {
                guard let index = items.firstIndex(where: { $0.id == edited.id }) else { continue }
                // A scoped change is a patch, so unrelated occurrence-only fields and counts survive.
                if edited.name != original.name { items[index].name = edited.name }
                if edited.target != original.target { items[index].target = edited.target }
                if edited.weight != original.weight { items[index].weight = edited.weight }
                if includeProgress && edited.completed != original.completed {
                    items[index].completed = edited.completed
                }
            } else if !items.contains(where: { $0.id == edited.id }) {
                items.append(includeProgress ? edited : edited.reset)
            }
        }
        if checklist.map(\.id) != initial.checklist.map(\.id) {
            let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
            var reordered = checklist.compactMap { byID[$0.id] }.makeIterator()
            items = items.map { item in editedIDs.contains(item.id) ? (reordered.next() ?? item) : item }
        }
        result.checklist = items
        return result
    }
}
