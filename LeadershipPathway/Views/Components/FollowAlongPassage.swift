import SwiftUI

/// A passage laid out line by line with every word located, so the word being read aloud can be
/// highlighted and its line kept in view.
struct FollowAlongText {
    let source: String
    let lines: [AttributedString]
    /// Comparable form of each word, in reading order (see `WordTokens`).
    let words: [String]
    let wordLine: [Int]
    let wordRange: [Range<AttributedString.Index>]

    init(_ text: String) {
        source = text
        lines = ReadingView.formatLines(text)
        var words: [String] = []
        var wordLine: [Int] = []
        var wordRange: [Range<AttributedString.Index>] = []
        for (n, line) in lines.enumerated() {
            for span in WordTokens.spans(in: String(line.characters)) {
                let lower = line.characters.index(line.startIndex, offsetBy: span.offset)
                let upper = line.characters.index(lower, offsetBy: span.length)
                words.append(span.word)
                wordLine.append(n)
                wordRange.append(lower..<upper)
            }
        }
        self.words = words
        self.wordLine = wordLine
        self.wordRange = wordRange
    }

    static func lineID(_ line: Int) -> String { "follow-line-\(line)" }
}

/// The passage text with the word being read highlighted in the study's own colour (its scheme's
/// secondary container), the same colour family as its card and button.
struct FollowAlongPassage: View {
    let text: FollowAlongText
    let highlight: Int?
    let scheme: M3Scheme

    var body: some View {
        let word = highlight.flatMap { $0 < text.words.count ? $0 : nil }
        let highlightLine = word.map { text.wordLine[$0] }
        VStack(alignment: .leading, spacing: 6) {
            ForEach(text.lines.indices, id: \.self) { n in
                FollowAlongLine(content: content(of: n, word: n == highlightLine ? word : nil))
                    .equatable()
                    .id(FollowAlongText.lineID(n))
            }
        }
    }

    private func content(of n: Int, word: Int?) -> AttributedString {
        var line = text.lines[n]
        if line.characters.isEmpty { return AttributedString(" ") }
        if let word {
            let range = text.wordRange[word]
            line[range].backgroundColor = scheme.secondaryContainer
            line[range].foregroundColor = scheme.onSecondaryContainer
        }
        return line
    }
}

/// One line, redrawn only when its own text or highlight changes.
private struct FollowAlongLine: View, Equatable {
    let content: AttributedString

    var body: some View {
        Text(content)
            .lineSpacing(6)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
