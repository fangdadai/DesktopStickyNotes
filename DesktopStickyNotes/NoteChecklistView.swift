import SwiftUI

struct NoteChecklistView: View {
    let note: StickyNote
    let store: NoteStore

    var body: some View {
        VStack(spacing: 6) {
            if let progress = note.progress {
                HStack(spacing: 10) {
                    ProgressView(value: progress.fraction)
                        .controlSize(.small)
                        .accessibilityHidden(true)
                    Text(progress.isWeighted ? "Weighted score \(progress.fraction.formatted(.percent.precision(.fractionLength(0))))"
                         : progress.fraction.formatted(.percent.precision(.fractionLength(0))))
                        .font(.caption.weight(.medium)).monospacedDigit().fixedSize()
                        .accessibilityLabel(progress.description)
                }
                .padding(.horizontal, 17)
            }
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(note.checklist) { item in
                        HStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.name).lineLimit(1).help(item.name)
                                ProgressView(value: item.fraction)
                                    .controlSize(.mini).frame(height: 6)
                                    .accessibilityHidden(true)
                            }
                            Text("\(item.completed)/\(item.target)")
                                .monospacedDigit().fixedSize()
                                .accessibilityLabel("\(item.completed) of \(item.target) completed")
                            progressButton(item, step: -1)
                            progressButton(item, step: 1)
                        }
                        .font(.caption)
                        .accessibilityElement(children: .contain)
                    }
                }
                .padding(.horizontal, 17)
                .padding(.bottom, 6)
            }
        }
        .padding(.top, 8)
    }

    private func progressButton(_ item: ChecklistItem, step: Int) -> some View {
        let action = step > 0 ? "Increase progress for \(item.name)" : "Decrease progress for \(item.name)"
        return Button {
            store.adjustProgress(item.id, in: note.id, by: step)
        } label: {
            Image(systemName: step > 0 ? "plus" : "minus")
                .frame(width: 21, height: 21).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(step > 0 ? item.completed >= item.target : item.completed == 0)
        .help(action).accessibilityLabel(action)
    }
}

struct NoteBadges: View {
    let note: StickyNote

    var body: some View {
        HStack(spacing: 6) {
            if let occurrence = note.occurrence {
                Image(systemName: "repeat")
                    .help("Originally scheduled for \(occurrence.scheduledDeadline.formatted(date: .abbreviated, time: .shortened))")
                    .accessibilityLabel("Recurring note, occurrence \(occurrence.number)")
            }
            if let progress = note.progress {
                Text(progress.fraction, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .help(progress.description)
                    .accessibilityLabel(progress.description)
            }
        }
        .font(.caption.weight(.medium)).foregroundStyle(.secondary).fixedSize()
    }
}

private extension ChecklistProgress {
    var description: String {
        "\(isWeighted ? "Weighted score" : "Progress"): \(fraction.formatted(.percent.precision(.fractionLength(0))))"
    }
}
