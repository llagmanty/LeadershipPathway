import Foundation
import SwiftUI

/// Where the text for a week's memory work comes from: the ESV API for Colossians, the bundled
/// course file for the Creed.
@MainActor
enum MemoryContent {
    /// Everything learned so far, which is what the men recite.
    static func fullText(_ work: MemoryWork, course: Course, esv: ESVService) -> String? {
        if let reference = work.reciteReference { return esv.text(for: reference) }
        let clauses = course.creedClauses(through: work.part)
        return clauses.isEmpty ? nil : clauses.joined(separator: " ")
    }

    /// The part added this week.
    static func newText(_ work: MemoryWork, esv: ESVService) -> String? {
        if let reference = work.newReference { return esv.text(for: reference) }
        return work.clause
    }

    static func load(_ work: MemoryWork, esv: ESVService) async {
        if let reference = work.reciteReference { await esv.load(reference) }
        if let reference = work.newReference { await esv.load(reference) }
    }

    static func failure(_ work: MemoryWork, esv: ESVService) -> String? {
        guard let reference = work.reciteReference else { return nil }
        if !esv.hasKey { return "Add your ESV API key to show the verse text here." }
        return esv.failures[reference]
    }

    static func isLoading(_ work: MemoryWork, esv: ESVService) -> Bool {
        guard let reference = work.reciteReference else { return false }
        return esv.loading.contains(reference)
    }
}

/// Splits memory text into words and works out which ones to hide for each practice step.
struct MemoryText {
    let words: [String]
    /// Index of the first word of this week's new part.
    let newPartStart: Int

    init(full: String, newPart: String?) {
        words = full.split(whereSeparator: \.isWhitespace).map(String.init)
        let newCount = newPart?.split(whereSeparator: \.isWhitespace).count ?? 0
        newPartStart = max(0, words.count - newCount)
    }

    /// Words hidden in a step. The same words stay hidden for the whole week so practice builds up.
    func hiddenIndices(for mode: PracticeMode, seed: Int) -> Set<Int> {
        let share: Double
        switch mode {
        case .gaps: share = 0.5
        case .mostlyHidden: share = 0.8
        default: return []
        }
        var generator = SeededGenerator(seed: UInt64(seed))
        var hidden = Set<Int>()
        for index in words.indices where Double(generator.next() % 1000) / 1000 < share {
            hidden.insert(index)
        }
        return hidden
    }

    /// Words that have to be tapped to check them before a step counts as worked through:
    /// every word for first letters, the hidden ones for gaps and mostly hidden.
    func wordsToCheck(for mode: PracticeMode, seed: Int) -> Set<Int> {
        switch mode {
        case .firstLetters: Set(words.indices)
        case .gaps, .mostlyHidden: hiddenIndices(for: mode, seed: seed)
        case .read, .test: []
        }
    }

    /// "Christ," becomes "C," and "“If" becomes "“I".
    static func firstLetter(of word: String) -> String {
        var result = ""
        var foundLetter = false
        for character in word {
            if character.isLetter || character.isNumber {
                if !foundLetter { result.append(character); foundLetter = true }
            } else {
                result.append(character)
            }
        }
        return result
    }

    /// Keeps punctuation and replaces letters with a blank of the same length.
    static func blank(_ word: String) -> String {
        String(word.map { $0.isLetter || $0.isNumber ? "_" : $0 })
    }

    static func normalize(_ word: String) -> String {
        word.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "'" }.replacingOccurrences(of: "’", with: "'")
    }

    /// Compares a typed attempt with the passage. Returns the indices of passage words that were
    /// recalled in order, using the longest common subsequence of words.
    func matchedIndices(in attempt: String) -> Set<Int> {
        let target = words.map(Self.normalize)
        let typed = attempt.split(whereSeparator: \.isWhitespace).map { Self.normalize(String($0)) }.filter { !$0.isEmpty }
        guard !target.isEmpty, !typed.isEmpty else { return [] }
        let rows = target.count, columns = typed.count
        var table = Array(repeating: Array(repeating: 0, count: columns + 1), count: rows + 1)
        for i in stride(from: rows - 1, through: 0, by: -1) {
            for j in stride(from: columns - 1, through: 0, by: -1) {
                table[i][j] = target[i] == typed[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var matched = Set<Int>()
        var i = 0, j = 0
        while i < rows, j < columns {
            if target[i] == typed[j] {
                matched.insert(i); i += 1; j += 1
            } else if table[i + 1][j] >= table[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return matched
    }
}

/// A small repeatable random generator so hidden words don't change between launches.
struct SeededGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }

    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state >> 33
    }
}

/// Lays words out left to right, wrapping onto new lines like a paragraph.
struct FlowLayout: Layout {
    var spacing: CGFloat = 5
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                y += lineHeight + lineSpacing
                x = 0
                lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > bounds.width {
                y += lineHeight + lineSpacing
                x = 0
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}
