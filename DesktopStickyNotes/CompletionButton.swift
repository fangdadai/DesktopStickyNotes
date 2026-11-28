import SwiftUI

struct CompletionButton: View {
    let id: UUID
    @ObservedObject var store: NoteStore
    var compact = false

    var body: some View {
        if let note = store.note(id) {
            Button { store.update(id) { $0.isCompleted.toggle() } } label: {
                if compact {
                    Image(systemName: note.isCompleted ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color(red: 0.20, green: 0.18, blue: 0.15))
                        .frame(width: 24, height: 28)
                        .background(note.color.swiftUIColor, in: RoundedRectangle(cornerRadius: 4))
                } else {
                    Label(note.isCompleted ? "Completed" : "Complete",
                          systemImage: note.isCompleted ? "checkmark.circle.fill" : "circle")
                }
            }
            .font(.system(size: 12, weight: .medium))
            .buttonStyle(.plain)
            .help(note.isCompleted ? "Mark as incomplete" : "Mark as complete")
            .accessibilityLabel("Mark \(note.displayTitle) as \(note.isCompleted ? "incomplete" : "complete")")
            .accessibilityValue(note.isCompleted ? "Completed" : "Incomplete")
            .accessibilityHint("\(note.color.name) note")
        }
    }
}
