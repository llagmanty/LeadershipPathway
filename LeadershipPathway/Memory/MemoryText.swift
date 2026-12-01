import Foundation
import SwiftUI

/// Where the text and audio for a week's memory work come from. Scripture weeks use the version
/// chosen in Settings: the ESV from Crossway's API (with its recording), or the NBLA from API.Bible
/// (read aloud by the phone's Spanish voice). Creed weeks use the bundled course file.
@MainActor
enum MemoryContent {
    static var version: MemoryVersion { .current }

    private static func scripture(_ reference: String, esv: ESVService) -> String? {
        switch version {
        case .esv: esv.text(for: reference)
        case .nbla: APIBibleService.shared.text(for: reference)
        }
    }

    /// Everything learned so far, which is what the men recite.
    static func fullText(_ work: MemoryWork, course: Course, esv: ESVService) -> String? {
        if let reference = work.reciteReference { return scripture(reference, esv: esv) }
        let clauses = course.creedClauses(through: work.part)
        return clauses.isEmpty ? nil : clauses.joined(separator: " ")
    }

    /// The part added this week.
    static func newText(_ work: MemoryWork, esv: ESVService) -> String? {
        if let reference = work.newReference { return scripture(reference, esv: esv) }
        return work.clause
    }

    static func load(_ work: MemoryWork, esv: ESVService) async {
        let references = [work.reciteReference, work.newReference].compactMap { $0 }
        for reference in references {
            switch version {
            case .esv: await esv.load(reference)
            case .nbla: await APIBibleService.shared.load(reference)
            }
        }
    }

    /// Whether this week's text can be fetched at all (the version's API key is in the build).
    static func hasSource(_ work: MemoryWork, esv: ESVService) -> Bool {
        guard work.isScripture else { return true }
        switch version {
        case .esv: return esv.hasKey
        case .nbla: return APIBibleService.shared.hasKey
        }
    }

    static func failure(_ work: MemoryWork, esv: ESVService) -> String? {
        guard let reference = work.reciteReference else { return nil }
        switch version {
        case .esv:
            if !esv.hasKey { return "Add your ESV API key to show the verse text here." }
            return esv.failures[reference]
        case .nbla:
            if !APIBibleService.shared.hasKey { return "Add your API.Bible key to show the NBLA text here." }
            return APIBibleService.shared.failures[reference]
        }
    }

    static func isLoading(_ work: MemoryWork, esv: ESVService) -> Bool {
        guard let reference = work.reciteReference else { return false }
        switch version {
        case .esv: return esv.loading.contains(reference)
        case .nbla: return APIBibleService.shared.loading.contains(reference)
        }
    }

    /// Audio for the passage the men recite: the ESV recording, the NBLA read by the Spanish voice
    /// once its text has loaded, or the Creed read by the English voice. Nil when there's nothing to play.
    static func audioSource(_ work: MemoryWork, course: Course = .bundled, esv: ESVService) -> AudioControl.Source? {
        if let reference = work.reciteReference {
            switch version {
            case .esv:
                return esv.hasKey ? .esv(reference: reference) : nil
            case .nbla:
                guard let text = APIBibleService.shared.text(for: reference) else { return nil }
                return .speech(id: "nbla-\(reference)", text: text, language: MemoryVersion.nbla.speechLanguage)
            }
        }
        let text = course.creedClauses(through: work.part).joined(separator: " ")
        return .speech(id: "creed-\(work.part)", text: text, language: "en-US")
    }

    /// The copyright line to show under the verse text.
    static var copyright: String {
        switch version {
        case .esv: "ESV · " + ESVService.copyrightNotice
        case .nbla: "NBLA · " + APIBibleService.shared.copyright
        }
    }

    /// The passage in the Bible app, in the chosen version.
    static func bibleURL(_ work: MemoryWork) -> URL? {
        BibleLink.url(for: work.reciteTitle, version: version)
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
        // Accents don't count, so "estan" matches "están" when typing Spanish.
        word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber || $0 == "'" }
            .replacingOccurrences(of: "’", with: "'")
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
