import AVFoundation
import Foundation
import Speech

/// Follow-along for the ESV recordings: finds when each word of a passage is spoken, so the
/// reading screen can light up the words as they're read.
///
/// The recordings come with no timing, so the app works it out on the iPhone: it transcribes the
/// recording with Apple's on-device speech recognition (SpeechAnalyzer on iOS 26 and later, the
/// older on-device recogniser before that), then lines the recognised words up with the words on
/// screen. Audio never leaves the device. Only the timings are kept afterwards, never ESV text,
/// so a passage that's been worked out once follows along straight away next time.
@MainActor
final class FollowAlong: ObservableObject {
    static let shared = FollowAlong()

    /// The Settings switch. Off by default: nothing is analysed and no permission is asked for
    /// until the reader turns it on.
    static let enabledKey = "followAlongEnabled"

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    /// Reference → when each word on screen starts, in seconds, in reading order. Words the
    /// recognition hasn't reached yet are `.infinity`.
    @Published private(set) var starts: [String: [Double]] = [:]
    @Published private(set) var preparing: Set<String> = []
    /// Reference → why follow-along isn't available for it.
    @Published private(set) var problems: [String: String] = [:]

    private var heard: [String: [TimedWord]] = [:]
    private var tasks: [String: Task<Void, Never>] = [:]

    private init() {}

    /// The word being spoken at `time`, or nil before the first word or past what's worked out.
    func wordIndex(reference: String, at time: Double) -> Int? {
        guard let starts = starts[reference], let first = starts.first, first.isFinite,
              time + 0.05 >= first else { return nil }
        var low = 0
        var high = starts.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if starts[mid] <= time + 0.05 { low = mid } else { high = mid - 1 }
        }
        return low
    }

    /// Starts working out the timings for a passage, given its words as shown on screen.
    func prepare(reference: String, words: [String]) {
        guard Self.isEnabled, !words.isEmpty, tasks[reference] == nil, problems[reference] == nil else { return }
        if let existing = starts[reference], existing.count == words.count, existing.last?.isFinite == true { return }
        if let cached = Self.loadCache(reference: reference, count: words.count) {
            starts[reference] = cached
            return
        }
        preparing.insert(reference)
        tasks[reference] = Task { [weak self] in
            await self?.run(reference: reference, words: words)
        }
    }

    private func run(reference: String, words: [String]) async {
        defer {
            preparing.remove(reference)
            tasks[reference] = nil
            heard[reference] = nil
        }
        heard[reference] = []
        do {
            guard await Self.requestPermission() else {
                problems[reference] = "To follow along, allow Speech Recognition for Leadership Pathway in the Settings app."
                return
            }
            let file = try await Self.download(reference: reference)
            defer { try? FileManager.default.removeItem(at: file) }
            #if targetEnvironment(simulator)
            // The simulator has no on-device speech model. Spread the words over the recording so
            // the highlighting can still be checked here; iPhones use the recognised timings.
            if !Self.canTranscribe {
                starts[reference] = try Self.estimate(words, file: file)
                return
            }
            #endif
            try await Self.transcribe(file: file) { [weak self] chunk in
                guard let self else { return }
                self.heard[reference, default: []] += chunk
                self.starts[reference] = Self.align(words, self.heard[reference] ?? [])
            }
            var final = Self.align(words, heard[reference] ?? [])
            guard let lastKnown = final.last(where: { $0.isFinite }) else {
                problems[reference] = "Follow-along isn't available for this recording."
                starts[reference] = nil
                return
            }
            for index in final.indices where !final[index].isFinite { final[index] = lastKnown }
            starts[reference] = final
            Self.saveCache(final, reference: reference)
        } catch {
            print("Follow-along failed for \(reference): \(error)")
            // Keep whatever was worked out; without anything, the text simply isn't highlighted.
            if starts[reference]?.first?.isFinite != true {
                starts[reference] = nil
                problems[reference] = "Follow-along isn't available on this device right now."
            }
        }
    }

    // MARK: - Transcription

    /// Asks for speech recognition the first time; afterwards answers with the reader's choice.
    static func requestPermission() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
            }
        default:
            return false
        }
    }

    /// Downloads the passage's ESV recording to a temporary file for analysis.
    private static func download(reference: String) async throws -> URL {
        let remote = try await AudioPlayer.shared.esvAudioURL(for: reference)
        let (temporary, _) = try await URLSession.shared.download(from: remote)
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mp3")
        try FileManager.default.moveItem(at: temporary, to: destination)
        return destination
    }

    private static func transcribe(file: URL, onWords: @escaping @MainActor ([TimedWord]) -> Void) async throws {
        if #available(iOS 26.0, *), SpeechTranscriber.isAvailable {
            try await transcribeWithAnalyzer(file: file, onWords: onWords)
        } else {
            onWords(try await transcribeWithRecognizer(file: file))
        }
    }

    @available(iOS 26.0, *)
    nonisolated private static func transcribeWithAnalyzer(
        file: URL, onWords: @escaping @MainActor ([TimedWord]) -> Void
    ) async throws {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) else {
            throw FollowAlongError.unsupported
        }
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [],
                                            attributeOptions: [.audioTimeRange])
        if let installation = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await installation.downloadAndInstall()
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let audioFile = try AVAudioFile(forReading: file)
        async let collected: Void = collect(transcriber, onWords: onWords)
        if let lastSample = try await analyzer.analyzeSequence(from: audioFile) {
            try await analyzer.finalizeAndFinish(through: lastSample)
        } else {
            await analyzer.cancelAndFinishNow()
        }
        try await collected
    }

    @available(iOS 26.0, *)
    nonisolated private static func collect(_ transcriber: SpeechTranscriber,
                                            onWords: @escaping @MainActor ([TimedWord]) -> Void) async throws {
        for try await result in transcriber.results {
            var words: [TimedWord] = []
            for run in result.text.runs {
                guard let range = run.audioTimeRange else { continue }
                let tokens = WordTokens.words(in: String(result.text[run.range].characters))
                guard !tokens.isEmpty else { continue }
                let step = range.duration.seconds / Double(tokens.count)
                for (k, token) in tokens.enumerated() {
                    words.append(TimedWord(word: token, start: range.start.seconds + step * Double(k)))
                }
            }
            await onWords(words)
        }
    }

    /// iOS 17–25: the on-device recogniser. Off-device recognition stops after a minute, so it's
    /// only used when the iPhone can do it on device.
    nonisolated private static func transcribeWithRecognizer(file: URL) async throws -> [TimedWord] {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            throw FollowAlongError.unsupported
        }
        let request = SFSpeechURLRecognitionRequest(url: file)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        return try await withCheckedThrowingContinuation { continuation in
            let once = Once()
            recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    let words = result.bestTranscription.segments.flatMap { segment in
                        WordTokens.words(in: segment.substring).map { TimedWord(word: $0, start: segment.timestamp) }
                    }
                    once.run { continuation.resume(returning: words) }
                } else if let error {
                    once.run { continuation.resume(throwing: error) }
                }
            }
        }
    }

    #if targetEnvironment(simulator)
    private static var canTranscribe: Bool {
        if #available(iOS 26.0, *), SpeechTranscriber.isAvailable { return true }
        return SFSpeechRecognizer(locale: Locale(identifier: "en-US"))?.supportsOnDeviceRecognition == true
    }

    private static func estimate(_ words: [String], file: URL) throws -> [Double] {
        let audio = try AVAudioFile(forReading: file)
        let duration = Double(audio.length) / audio.fileFormat.sampleRate
        let weights = words.map { Double($0.count + 2) }
        let total = weights.reduce(0, +)
        var elapsed = 0.0
        return weights.map { weight in
            defer { elapsed += weight }
            return duration * elapsed / total
        }
    }
    #endif

    // MARK: - Lining up

    /// Lines the recognised words up with the words on screen and gives each on-screen word a start
    /// time. Recognition differs a little from the text (a heading that isn't read, a number written
    /// as digits), so on a mismatch it looks a few words ahead on both sides for the next pair that
    /// agrees. Words in between get times spread evenly between their matched neighbours.
    nonisolated static func align(_ words: [String], _ heard: [TimedWord]) -> [Double] {
        var matched = [Double?](repeating: nil, count: words.count)
        let window = 12
        func same(_ a: Int, _ b: Int) -> Bool {
            a < words.count && b < heard.count && words[a] == heard[b].word
        }
        var i = 0
        var j = 0
        while i < words.count, j < heard.count {
            if same(i, j) {
                matched[i] = heard[j].start
                i += 1
                j += 1
                continue
            }
            var skip: (Int, Int)?
            search: for total in 1..<(2 * window) {
                for a in 0...total {
                    let b = total - a
                    guard a < window, b < window else { continue }
                    let confirmed = same(i + a + 1, j + b + 1) || i + a + 1 >= words.count || j + b + 1 >= heard.count
                    if same(i + a, j + b), confirmed {
                        skip = (a, b)
                        break search
                    }
                }
            }
            if let skip {
                i += skip.0
                j += skip.1
            } else {
                i += 1
                j += 1
            }
        }

        var result = [Double](repeating: .infinity, count: words.count)
        let anchors = matched.indices.filter { matched[$0] != nil }
        guard let first = anchors.first, let firstTime = matched[first] else { return result }
        for index in 0..<first { result[index] = firstTime }
        for (n, anchor) in anchors.enumerated() {
            let time = matched[anchor]!
            result[anchor] = time
            guard n + 1 < anchors.count else { continue }
            let next = anchors[n + 1]
            let nextTime = matched[next]!
            for gap in (anchor + 1)..<next {
                result[gap] = time + (nextTime - time) * Double(gap - anchor) / Double(next - anchor)
            }
        }
        var latest = -Double.infinity
        for index in result.indices where result[index].isFinite {
            latest = max(latest, result[index])
            result[index] = latest
        }
        return result
    }

    // MARK: - Cache (timings only, no text)

    private struct Cached: Codable {
        let count: Int
        let starts: [Double]
    }

    private static func cacheURL(for reference: String) -> URL {
        let name = reference.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }.joined()
        let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FollowAlong", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent(name).appendingPathExtension("json")
    }

    private static func loadCache(reference: String, count: Int) -> [Double]? {
        guard let data = try? Data(contentsOf: cacheURL(for: reference)),
              let cached = try? JSONDecoder().decode(Cached.self, from: data),
              cached.count == count, cached.starts.count == count else { return nil }
        return cached.starts
    }

    private static func saveCache(_ starts: [Double], reference: String) {
        guard let data = try? JSONEncoder().encode(Cached(count: starts.count, starts: starts)) else { return }
        try? data.write(to: cacheURL(for: reference), options: .atomic)
    }
}

struct TimedWord: Sendable {
    let word: String
    let start: Double
}

enum FollowAlongError: Error {
    case unsupported
}

/// Splits text into comparable words: lower case, accents and punctuation removed, so "LORD’s"
/// and "Lord's" both become "lords". Numbers on their own (verse numbers) are left out.
enum WordTokens {
    struct Span {
        let word: String
        let offset: Int
        let length: Int
    }

    nonisolated static func spans(in text: String) -> [Span] {
        var spans: [Span] = []
        var current = ""
        var start = 0
        var offset = 0
        func flush() {
            defer { current = "" }
            guard !current.isEmpty else { return }
            let word = current.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US"))
                .filter { $0.isLetter || $0.isNumber }
                .lowercased()
            guard !word.isEmpty, !word.allSatisfy(\.isNumber) else { return }
            spans.append(Span(word: word, offset: start, length: current.count))
        }
        for character in text {
            if character.isLetter || character.isNumber || character == "'" || character == "’" {
                if current.isEmpty { start = offset }
                current.append(character)
            } else {
                flush()
            }
            offset += 1
        }
        flush()
        return spans
    }

    nonisolated static func words(in text: String) -> [String] {
        spans(in: text).map(\.word)
    }
}

/// Lets a callback resume a continuation only once.
private final class Once: @unchecked Sendable {
    private var done = false
    private let lock = NSLock()

    func run(_ action: () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard !done else { return }
        done = true
        action()
    }
}
