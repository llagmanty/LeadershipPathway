import SwiftUI

/// Reads one passage of the day in the ESV, inside the app.
struct ReadingView: View {
    @EnvironmentObject private var store: ProgressStore
    @ObservedObject private var esv = ESVService.shared
    @ObservedObject private var audio = AudioPlayer.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    let day: ReadingDay
    let index: Int

    /// Set once the end of the passage text has scrolled into view.
    @State private var reachedEnd = false
    /// Set when the text couldn't load and the passage was opened in the Bible app instead.
    @State private var readInBibleApp = false
    @State private var viewportHeight: CGFloat = 0
    @State private var endMarkerY: CGFloat?

    private var passage: Passage { day.passages[index] }
    private var reference: String { passage.displayName }
    private var isComplete: Bool { store.isComplete(day, passage: index) }
    private var bibleURL: URL? { BibleLink.url(book: passage.book, reference: passage.reference) }

    /// A passage counts as read once it has been read or heard to the end.
    private var canMarkRead: Bool { reachedEnd || audio.hasFinished(reference) || readInBibleApp }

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
                            .background(M3.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    if let text = esv.reading(for: reference) {
                        Text(Self.format(text))
                            .font(.system(.body, design: .serif))
                            .lineSpacing(6)
                            .textSelection(.enabled)
                        Text("ESV · " + ESVService.copyrightNotice)
                            .font(.caption2)
                            .foregroundStyle(M3.onSurfaceVariant)
                            .padding(.top, 8)
                        endMarker
                    } else if esv.loading.contains(reference) {
                        ProgressView("Loading the ESV text…")
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            Label(esv.hasKey ? (esv.failures[reference] ?? "The passage isn't available.")
                                             : "The ESV text isn't set up in this build.",
                                  systemImage: "exclamationmark.triangle")
                                .foregroundStyle(M3.onSurfaceVariant)
                            Button("Try again") { Task { await esv.loadReading(reference) } }
                            if let url = bibleURL {
                                Button {
                                    readInBibleApp = true
                                    openURL(url)
                                } label: {
                                    Label("Read it in the Bible app (ESV)", systemImage: "arrow.up.forward.app")
                                }
                            }
                        }
                    }
                }
                .padding()
                .padding(.bottom, 80)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                viewportHeight = height
                checkReachedEnd()
            }
            .navigationTitle(day.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                if let url = bibleURL {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            // Only counts when the text couldn't be shown here; otherwise read it in the app.
                            if esv.reading(for: reference) == nil { readInBibleApp = true }
                            openURL(url)
                        } label: {
                            Image(systemName: "arrow.up.forward.app")
                        }
                        .accessibilityLabel("Open in the Bible app")
                    }
                }
            }
            .bottomActionBar {
                Button {
                    let wasComplete = isComplete
                    withAnimation(.snappy) { store.setPassage(day, index: index, complete: !wasComplete) }
                    if !wasComplete { dismiss() }
                } label: {
                    Label(buttonTitle, systemImage: buttonSymbol)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(isComplete
                             ? M3FilledButtonStyle(container: passage.category.scheme.surfaceContainerHighest,
                                                   content: passage.category.scheme.primary)
                             : .m3Filled(passage.category.scheme))
                .controlSize(.large)
                .disabled(!isComplete && !canMarkRead)
                .sensoryFeedback(.success, trigger: canMarkRead) { old, new in !old && new && !isComplete }
                .padding()
            }
            .task { await esv.loadReading(reference) }
        }
    }

    private var buttonTitle: String {
        if isComplete { return "Read. Mark as unread" }
        return canMarkRead ? "Mark as read" : "Read or listen to the end"
    }

    private var buttonSymbol: String {
        if isComplete { return "arrow.uturn.backward" }
        return canMarkRead ? "checkmark" : "arrow.down"
    }

    /// Sits under the last verse. Once it scrolls into view, the whole passage has been on screen.
    private var endMarker: some View {
        Color.clear
            .frame(height: 1)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .scrollView).minY } action: { minY in
                endMarkerY = minY
                checkReachedEnd()
            }
    }

    /// Latches once the end marker has scrolled up into view, clear of the bottom edge. The extra
    /// bottom padding on the text means it can always be scrolled this far, whatever the screen size.
    private func checkReachedEnd() {
        guard !reachedEnd, viewportHeight > 0, let y = endMarkerY else { return }
        if y < viewportHeight - 40 { reachedEnd = true }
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
            number.foregroundColor = M3.onSurfaceVariant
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
