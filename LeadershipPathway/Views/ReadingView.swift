import SwiftUI

/// Reads one passage of the day in the ESV, inside the app.
struct ReadingView: View {
    @EnvironmentObject private var store: ProgressStore
    @ObservedObject private var esv = ESVService.shared
    @Environment(\.dismiss) private var dismiss

    let day: ReadingDay
    let index: Int

    private var passage: Passage { day.passages[index] }
    private var reference: String { passage.displayName }
    private var isComplete: Bool { store.isComplete(day, passage: index) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(reference)
                            .font(.largeTitle.bold())
                        Label(passage.category.title, systemImage: passage.category.symbol)
                            .font(.subheadline)
                            .foregroundStyle(passage.category.color)
                    }

                    if esv.hasKey {
                        AudioControl(source: .esv(reference: reference), title: reference)
                            .padding(12)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    if let text = esv.reading(for: reference) {
                        Text(Self.format(text))
                            .font(.system(.body, design: .serif))
                            .lineSpacing(6)
                            .textSelection(.enabled)
                        Text("ESV · " + ESVService.copyrightNotice)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.top, 8)
                    } else if esv.loading.contains(reference) {
                        ProgressView("Loading the ESV text…")
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            Label(esv.hasKey ? (esv.failures[reference] ?? "The passage isn't available.")
                                             : "The ESV text isn't set up in this build.",
                                  systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.secondary)
                            Button("Try again") { Task { await esv.loadReading(reference) } }
                        }
                    }
                }
                .padding()
                .padding(.bottom, 80)
            }
            .navigationTitle(day.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                if let url = BibleLink.url(book: passage.book, reference: passage.reference) {
                    ToolbarItem(placement: .topBarTrailing) {
                        Link(destination: url) { Image(systemName: "arrow.up.forward.app") }
                            .accessibilityLabel("Open in the Bible app")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    let wasComplete = isComplete
                    withAnimation(.snappy) { store.setPassage(day, index: index, complete: !wasComplete) }
                    if !wasComplete { dismiss() }
                } label: {
                    Label(isComplete ? "Read. Mark as unread" : "Mark as read",
                          systemImage: isComplete ? "arrow.uturn.backward" : "checkmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(isComplete ? .secondary : passage.category.color)
                .controlSize(.large)
                .padding()
                .background(.bar)
            }
            .task { await esv.loadReading(reference) }
        }
    }

    /// Turns the API's plain text into something easy to read: small verse numbers and bold headings.
    static func format(_ text: String) -> AttributedString {
        var result = AttributedString()
        let lines = text.components(separatedBy: "\n")
        for (i, line) in lines.enumerated() {
            let previousBlank = i == 0 || lines[i - 1].trimmingCharacters(in: .whitespaces).isEmpty
            let nextBlank = i == lines.count - 1 || lines[i + 1].trimmingCharacters(in: .whitespaces).isEmpty
            let isHeading = !line.contains("[") && !line.hasPrefix(" ") && previousBlank && nextBlank
                && !line.isEmpty && line.count < 80
            if isHeading {
                var heading = AttributedString(line)
                heading.font = .system(.headline, design: .default)
                result += heading
            } else {
                result += verseLine(line)
            }
            if i < lines.count - 1 { result += AttributedString("\n") }
        }
        return result
    }

    private static func verseLine(_ line: String) -> AttributedString {
        var result = AttributedString()
        var remainder = Substring(line)
        while let open = remainder.firstIndex(of: "["),
              let close = remainder[open...].firstIndex(of: "]"),
              Int(remainder[remainder.index(after: open)..<close]) != nil {
            result += AttributedString(String(remainder[..<open]))
            var number = AttributedString(String(remainder[remainder.index(after: open)..<close]))
            number.font = .system(.caption2, design: .default).weight(.semibold)
            number.foregroundColor = .secondary
            number.baselineOffset = 5
            result += number
            remainder = remainder[remainder.index(after: close)...]
            if remainder.first == " " {
                result += AttributedString("\u{2009}")
                remainder = remainder.dropFirst()
            }
        }
        result += AttributedString(String(remainder))
        return result
    }
}
