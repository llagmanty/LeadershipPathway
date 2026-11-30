import SwiftUI

/// One passage of a reading day. Tapping it opens the passage; it's checked off from there,
/// once it has been read or heard to the end.
struct PassageRow: View {
    @EnvironmentObject private var store: ProgressStore
    let day: ReadingDay
    let index: Int
    @State private var reading = false

    private var passage: Passage { day.passages[index] }
    private var isComplete: Bool { store.isComplete(day, passage: index) }

    var body: some View {
        Button {
            reading = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isComplete ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isComplete ? passage.category.color : M3.onSurfaceVariant)
                VStack(alignment: .leading, spacing: 2) {
                    Text(passage.displayName)
                        .font(.body.weight(.medium))
                        .strikethrough(isComplete, color: M3.onSurfaceVariant)
                        .foregroundStyle(isComplete ? M3.onSurfaceVariant : M3.onSurface)
                    Label(passage.category.title, systemImage: passage.category.symbol)
                        .font(.caption)
                        .foregroundStyle(passage.category.color)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(M3.outline)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $reading) {
            ReadingView(day: day, index: index)
        }
        .sensoryFeedback(.success, trigger: isComplete) { _, new in new }
        .accessibilityLabel("\(passage.displayName), \(passage.category.title)")
        .accessibilityValue(isComplete ? "Read" : "Not read")
        .accessibilityHint("Opens the passage")
    }
}
