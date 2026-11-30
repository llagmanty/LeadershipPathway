import SwiftUI

/// Play/pause, scrubbing and speed for one passage's audio.
struct AudioControl: View {
    enum Source {
        /// ESV narration of a passage.
        case esv(reference: String)
        /// The phone reads text aloud (used for the Nicene Creed).
        case speech(id: String, text: String)

        var id: String {
            switch self {
            case .esv(let reference): reference
            case .speech(let id, _): id
            }
        }
    }

    @ObservedObject private var audio = AudioPlayer.shared
    let source: Source
    let title: String
    var showsRepeat = false

    private var isCurrent: Bool { audio.isCurrent(source.id) }
    private var isPlaying: Bool { isCurrent && audio.isPlaying }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button(action: toggle) {
                    ZStack {
                        Circle().fill(M3.primaryContainer)
                        if isCurrent && audio.isLoading {
                            ProgressView()
                        } else {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                .font(.title3)
                                .foregroundStyle(M3.onPrimaryContainer)
                        }
                    }
                    .frame(width: 44, height: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(isPlaying ? "Pause" : "Listen to \(title)")

                VStack(alignment: .leading, spacing: 1) {
                    Text(isPlaying ? "Playing" : "Listen")
                        .font(.subheadline.weight(.semibold))
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(M3.onSurfaceVariant)
                }

                Spacer()

                if showsRepeat {
                    Button {
                        audio.repeats.toggle()
                    } label: {
                        Image(systemName: "repeat")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(audio.repeats ? M3.onPrimary : M3.onSecondaryContainer)
                            .frame(width: 32, height: 32)
                            .background(audio.repeats ? M3.primary : M3.secondaryContainer, in: Circle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(audio.repeats ? "Repeat on" : "Repeat off")
                }

                Menu {
                    ForEach([0.75, 1.0, 1.25, 1.5], id: \.self) { speed in
                        Button {
                            audio.rate = Float(speed)
                        } label: {
                            if Float(speed) == audio.rate {
                                Label(speedLabel(speed), systemImage: "checkmark")
                            } else {
                                Text(speedLabel(speed))
                            }
                        }
                    }
                } label: {
                    Text(speedLabel(Double(audio.rate)))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(M3.surfaceContainerHighest, in: Capsule())
                }
                .accessibilityLabel("Playback speed")
            }

            if isCurrent, audio.duration > 0 {
                HStack(spacing: 8) {
                    Button { audio.skip(by: -10) } label: { Image(systemName: "gobackward.10") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Back 10 seconds")
                    Slider(value: Binding(get: { audio.elapsed }, set: { audio.seek(to: $0) }),
                           in: 0...max(audio.duration, 1))
                    Text(Self.time(audio.duration - audio.elapsed))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(M3.onSurfaceVariant)
                }
            }

            if isCurrent, let error = audio.errorMessage {
                Text(error).font(.caption).foregroundStyle(M3.error)
            }
        }
    }

    private var subtitle: String {
        switch source {
        case .esv: "ESV audio · \(title)"
        case .speech: "Read aloud · \(title)"
        }
    }

    private func toggle() {
        switch source {
        case .esv(let reference):
            audio.toggleESV(reference: reference, title: title)
        case .speech(let id, let text):
            audio.toggleSpeech(id: id, text: text, title: title)
        }
    }

    private func speedLabel(_ speed: Double) -> String {
        speed == 1 ? "1×" : String(format: "%g×", speed)
    }

    static func time(_ seconds: Double) -> String {
        let total = max(Int(seconds.rounded()), 0)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

extension MemoryWork {
    /// Audio for the passage the men recite this week.
    var audioSource: AudioControl.Source {
        if let reference = reciteReference { return .esv(reference: reference) }
        let text = Course.bundled.creedClauses(through: part).joined(separator: " ")
        return .speech(id: "creed-\(part)", text: text)
    }
}
