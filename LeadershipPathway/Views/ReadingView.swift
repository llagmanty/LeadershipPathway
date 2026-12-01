import SwiftUI

/// Reads one passage of the day in the ESV, inside the app.
struct ReadingView: View {
    @EnvironmentObject private var store: ProgressStore
    @ObservedObject private var esv = ESVService.shared
    @ObservedObject private var audio = AudioPlayer.shared
    @ObservedObject private var follow = FollowAlong.shared
    @AppStorage(FollowAlong.enabledKey) private var followAlongOn = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    let day: ReadingDay
    let index: Int
    var presentation: StudyPresentation = .sheet

    /// Set once the end of the passage text has scrolled into view.
    @State private var reachedEnd = false
    /// Set when the text couldn't load and the passage was opened in the Bible app instead.
    @State private var readInBibleApp = false
    @State private var viewportHeight: CGFloat = 0
    @State private var endMarkerY: CGFloat?
    /// The passage laid out word by word for following along with the audio.
    @State private var followText: FollowAlongText?
    /// Following pauses while the reader scrolls by hand, and resumes a few seconds after.
    @State private var followPausedUntil = Date.distantPast

    private var passage: Passage { day.passages[index] }
    private var reference: String { passage.displayName }
    private var isComplete: Bool { store.isComplete(day, passage: index) }
    private var bibleURL: URL? { BibleLink.url(book: passage.book, reference: passage.reference) }

    /// A passage counts as read once it has been read or heard to the end.
    private var canMarkRead: Bool { reachedEnd || audio.hasFinished(reference) || readInBibleApp }

    var body: some View {
        switch presentation {
        case .sheet:
            NavigationStack {
                page
                    .navigationTitle(day.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { dismiss() }
                                .keyboardShortcut(.cancelAction)
                        }
                        if bibleURL != nil {
                            ToolbarItem(placement: .topBarTrailing) { bibleAppButton }
                        }
                    }
            }
            .pageSheetSizing()
        case .inline(let expand):
            page
                .floatingStudyHeader {
                    InlineStudyHeader(title: day.title, expand: expand) {
                        if bibleURL != nil { bibleAppButton }
                    }
                }
        }
    }

    private var bibleAppButton: some View {
        Button {
            // Only counts when the text couldn't be shown here; otherwise read it in the app.
            if esv.reading(for: reference) == nil { readInBibleApp = true }
            if let bibleURL { openURL(bibleURL) }
        } label: {
            Image(systemName: "arrow.up.forward.app")
        }
        .accessibilityLabel("Open in the Bible app")
    }

    /// The passage, its audio and the Mark as read button, shared by the sheet and the inline pane.
    private var page: some View {
            ScrollView {
                ScrollViewReader { proxy in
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
                        if let followNote {
                            Label(followNote, systemImage: "text.word.spacing")
                                .font(.footnote)
                                .foregroundStyle(M3.onSurfaceVariant)
                        }
                    }

                    if let text = esv.reading(for: reference) {
                        passageText(text, proxy: proxy)
                            .font(.system(.body, design: .serif))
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
            }
            .readableWidth()
            .tabBarEdgeBlur()
            .onUserScroll { followPausedUntil = Date().addingTimeInterval(4) }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                viewportHeight = height
                checkReachedEnd()
            }
            .bottomActionBar {
                Button {
                    let wasComplete = isComplete
                    withAnimation(.snappy) { store.setPassage(day, index: index, complete: !wasComplete) }
                    // In the sheet, finishing a reading closes it; inline it stays, showing it's read.
                    if !wasComplete, !presentation.isInline { dismiss() }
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
                .keyboardShortcut(.return, modifiers: .command)
                // On a wide sheet the action stays a comfortable size, centred under the text.
                .frame(maxWidth: 560)
                .padding()
            }
            .task { await esv.loadReading(reference) }
            .task(id: esv.reading(for: reference)) {
                if let text = esv.reading(for: reference) { followText = FollowAlongText(text) }
            }
            .onChange(of: shouldFollow, initial: true) { _, start in
                if start, let words = followText?.words { follow.prepare(reference: reference, words: words) }
            }
            .background { playPauseShortcut }
    }

    /// Space plays or pauses the reading from a hardware keyboard.
    @ViewBuilder
    private var playPauseShortcut: some View {
        if esv.hasKey {
            Button("Play or pause") { audio.toggleESV(reference: reference, title: reference) }
                .keyboardShortcut(.space, modifiers: [])
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }

    /// Follow along once this passage's audio is playing and the text is laid out.
    private var shouldFollow: Bool { followAlongOn && audio.currentID == reference && followText != nil }

    private var followNote: String? {
        guard followAlongOn, audio.currentID == reference else { return nil }
        if follow.preparing.contains(reference), follow.starts[reference]?.first?.isFinite != true {
            return "Getting the words ready to follow along…"
        }
        return follow.problems[reference]
    }

    /// The passage. While its audio plays, the word being read is highlighted and its line is
    /// kept in view.
    @ViewBuilder
    private func passageText(_ text: String, proxy: ScrollViewProxy) -> some View {
        if followAlongOn, let followText, followText.source == text {
            let following = audio.currentID == reference
            TimelineView(.animation(minimumInterval: 0.1, paused: !(following && audio.isPlaying))) { _ in
                let word = following ? follow.wordIndex(reference: reference, at: audio.currentTime) : nil
                FollowAlongPassage(text: followText, highlight: word, scheme: passage.category.scheme)
                    .onChange(of: word.flatMap { $0 < followText.wordLine.count ? followText.wordLine[$0] : nil }) { _, line in
                        guard let line, audio.isPlaying, Date() >= followPausedUntil else { return }
                        withAnimation(.easeInOut(duration: 0.4)) {
                            proxy.scrollTo(FollowAlongText.lineID(line), anchor: UnitPoint(x: 0, y: 0.3))
                        }
                    }
            }
        } else {
            Text(Self.format(text))
                .lineSpacing(6)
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
        for (i, line) in formatLines(text).enumerated() {
            if i > 0 { result += AttributedString("\n") }
            result += line
        }
        return result
    }

    /// The same formatting, one attributed string per line.
    static func formatLines(_ text: String) -> [AttributedString] {
        let lines = text.components(separatedBy: "\n")
        return lines.enumerated().map { i, line in
            let previousBlank = i == 0 || lines[i - 1].trimmingCharacters(in: .whitespaces).isEmpty
            let nextBlank = i == lines.count - 1 || lines[i + 1].trimmingCharacters(in: .whitespaces).isEmpty
            let isHeading = !line.contains("[") && !line.hasPrefix(" ") && previousBlank && nextBlank
                && !line.isEmpty && line.count < 80
            if isHeading {
                var heading = AttributedString(line)
                heading.font = .system(.headline, design: .default)
                return heading
            }
            return verseLine(line)
        }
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

private extension View {
    /// Runs while the reader drags or flings the scroll view (iOS 18 and later).
    @ViewBuilder
    func onUserScroll(_ action: @escaping () -> Void) -> some View {
        if #available(iOS 18.0, *) {
            onScrollPhaseChange { _, phase in
                if phase == .interacting || phase == .decelerating { action() }
            }
        } else {
            self
        }
    }
}
