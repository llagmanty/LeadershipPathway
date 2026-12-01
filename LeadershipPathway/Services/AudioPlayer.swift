import AVFoundation
import Foundation
import MediaPlayer

/// Plays ESV audio narration for readings and memory work, and reads the Creed aloud with the
/// phone's voice. One thing plays at a time, and it keeps playing with the screen locked.
@MainActor
final class AudioPlayer: NSObject, ObservableObject {
    static let shared = AudioPlayer()

    /// What's loaded right now (a reference or "creed-<n>"), playing or paused.
    @Published private(set) var currentID: String?
    @Published private(set) var isPlaying = false
    @Published private(set) var isLoading = false
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var duration: Double = 0
    @Published var rate: Float = 1.0 {
        didSet { if isPlaying, player != nil { player?.rate = rate } }
    }
    /// Plays the same passage again when it ends. Handy for memory work.
    @Published var repeats = false
    @Published private(set) var errorMessage: String?
    /// Passages (and Creed parts) that have played through to the end at least once since the app opened.
    /// Reading and memory practice use this to count listening as finishing.
    @Published private(set) var finishedIDs: Set<String> = []

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private let synthesizer = AVSpeechSynthesizer()
    private var spokenText: String?
    private var spokenLanguage = "en-US"
    private var title = ""
    private var audioURLs: [String: URL] = [:]

    private override init() {
        super.init()
        synthesizer.delegate = self
        setUpRemoteCommands()
    }

    func isCurrent(_ id: String) -> Bool { currentID == id }

    /// Whether this passage has been heard all the way through.
    func hasFinished(_ id: String) -> Bool { finishedIDs.contains(id) }

    // MARK: - ESV narration

    /// Plays or pauses the ESV recording of a passage, e.g. "Mark 1–2" or "Colossians 3:1–7".
    func toggleESV(reference: String, title: String) {
        if currentID == reference {
            isPlaying ? pause() : resume()
            return
        }
        Task { await playESV(reference: reference, title: title) }
    }

    private func playESV(reference: String, title: String) async {
        stop()
        currentID = reference
        self.title = title
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let url = try await esvAudioURL(for: reference)
            guard currentID == reference else { return }
            activateSession()
            let item = AVPlayerItem(url: url)
            let player = AVPlayer(playerItem: item)
            self.player = player
            observe(player, item: item)
            player.playImmediately(atRate: rate)
            isPlaying = true
            updateNowPlaying()
        } catch {
            if currentID == reference {
                errorMessage = "Couldn't load the audio. Check your connection."
                currentID = nil
            }
        }
    }

    /// The ESV API answers with a redirect to the MP3. Catch the redirect instead of downloading it,
    /// then stream from that address.
    func esvAudioURL(for reference: String) async throws -> URL {
        if let cached = audioURLs[reference] { return cached }
        guard let key = ESVService.shared.apiKey else { throw URLError(.userAuthenticationRequired) }
        var components = URLComponents(string: "https://api.esv.org/v3/passage/audio/")!
        components.queryItems = [URLQueryItem(name: "q", value: reference.replacingOccurrences(of: "–", with: "-"))]
        var request = URLRequest(url: components.url!)
        request.setValue("Token \(key)", forHTTPHeaderField: "Authorization")
        let catcher = RedirectCatcher()
        let (_, response) = try await URLSession.shared.data(for: request, delegate: catcher)
        let location = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Location")
        guard let url = catcher.redirectURL ?? location.flatMap(URL.init(string:)) else {
            throw URLError(.badServerResponse)
        }
        audioURLs[reference] = url
        return url
    }

    private func observe(_ player: AVPlayer, item: AVPlayerItem) {
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
                                                      queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.elapsed = time.seconds
                let total = item.duration.seconds
                if total.isFinite, total > 0 { self.duration = total }
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item,
                                                             queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let id = self.currentID { self.finishedIDs.insert(id) }
                if self.repeats {
                    self.player?.seek(to: .zero)
                    self.player?.playImmediately(atRate: self.rate)
                } else {
                    self.isPlaying = false
                    self.player?.seek(to: .zero)
                    self.elapsed = 0
                }
            }
        }
    }

    /// The playback position right now, finer than `elapsed`, for following along word by word.
    var currentTime: Double {
        guard let seconds = player?.currentTime().seconds, seconds.isFinite else { return elapsed }
        return seconds
    }

    func seek(to seconds: Double) {
        player?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        elapsed = seconds
    }

    func skip(by seconds: Double) {
        guard player != nil else { return }
        seek(to: min(max(elapsed + seconds, 0), max(duration, 0)))
    }

    // MARK: - Spoken text (the Creed)

    func toggleSpeech(id: String, text: String, title: String, language: String = "en-US") {
        if currentID == id {
            isPlaying ? pause() : resume()
            return
        }
        stop()
        currentID = id
        self.title = title
        spokenText = text
        spokenLanguage = language
        errorMessage = nil
        activateSession()
        speak(text)
        updateNowPlaying()
    }

    private func speak(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: spokenLanguage)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.9 * rate
        utterance.postUtteranceDelay = 0.3
        synthesizer.speak(utterance)
        isPlaying = true
    }

    // MARK: - Controls

    func pause() {
        if player != nil {
            player?.pause()
        } else if synthesizer.isSpeaking {
            synthesizer.pauseSpeaking(at: .word)
        }
        isPlaying = false
        updateNowPlaying()
    }

    func resume() {
        if let player {
            player.playImmediately(atRate: rate)
            isPlaying = true
        } else if synthesizer.isPaused {
            synthesizer.continueSpeaking()
            isPlaying = true
        } else if let spokenText {
            speak(spokenText)
        }
        updateNowPlaying()
    }

    func stop() {
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        timeObserver = nil
        endObserver = nil
        player?.pause()
        player = nil
        if synthesizer.isSpeaking || synthesizer.isPaused { synthesizer.stopSpeaking(at: .immediate) }
        spokenText = nil
        currentID = nil
        isPlaying = false
        elapsed = 0
        duration = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: - Lock screen

    private func activateSession() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    private func updateNowPlaying() {
        guard currentID != nil else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: player != nil ? "ESV audio" : "Leadership Pathway",
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(rate) : 0,
        ]
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func setUpRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isPlaying ? self.pause() : self.resume()
            }
            return .success
        }
    }
}

extension AudioPlayer: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            if let id = self.currentID { self.finishedIDs.insert(id) }
            if self.repeats, let text = self.spokenText {
                self.speak(text)
            } else {
                self.isPlaying = false
            }
        }
    }
}

/// Stops URLSession from following the ESV audio redirect and remembers where it pointed.
private final class RedirectCatcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    var redirectURL: URL?

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        redirectURL = request.url
        return nil
    }
}
