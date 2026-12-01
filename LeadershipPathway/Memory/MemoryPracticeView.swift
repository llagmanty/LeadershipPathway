import SwiftUI

/// Daily practice for the week's memory work: read it, then hide more of it each day, then test.
struct MemoryPracticeView: View {
    @EnvironmentObject private var store: ProgressStore
    @ObservedObject private var esv = ESVService.shared
    @ObservedObject private var audio = AudioPlayer.shared
    @ObservedObject private var nbla = APIBibleService.shared
    @AppStorage(MemoryVersion.storageKey) private var version = MemoryVersion.esv
    @Environment(\.dismiss) private var dismiss

    let week: CourseWeek
    @State var mode: PracticeMode
    var presentation: StudyPresentation = .sheet
    @Environment(\.studySelection) private var studySelection

    @State private var revealed: Set<Int> = []
    @State private var attempt = ""
    @State private var result: Set<Int>?
    @FocusState private var typing: Bool

    private let course = Course.bundled
    private var work: MemoryWork { week.memory }
    private var todayMode: PracticeMode { PracticeMode.forDay(Date(), dueDate: week.dueDate) }

    private var memoryText: MemoryText? {
        MemoryContent.fullText(work, course: course, esv: esv)
            .map { MemoryText(full: $0, newPart: MemoryContent.newText(work, esv: esv)) }
    }

    /// The same words stay hidden for the whole week, so practice builds up.
    private var hiddenSeed: Int { week.week * 10 + (mode == .gaps ? 1 : 2) }

    private var wordsToCheck: Set<Int> { memoryText?.wordsToCheck(for: mode, seed: hiddenSeed) ?? [] }

    /// Whether the step on screen has been worked through: the audio heard to the end for Read,
    /// every hidden word checked for the hiding steps, a checked answer for Test.
    private var stepFinished: Bool {
        switch mode {
        case .read:
            // Without the version's API key there is no audio or text to work through.
            guard let source = MemoryContent.audioSource(work, esv: esv) else {
                return !MemoryContent.hasSource(work, esv: esv)
            }
            return audio.hasFinished(source.id)
        case .firstLetters, .gaps, .mostlyHidden:
            return memoryText != nil && wordsToCheck.isSubset(of: revealed)
        case .test:
            return result != nil
        }
    }

    /// Easier steps than today's are fine to do, but only today's step or a harder one counts.
    private var countsToday: Bool { mode.difficulty >= todayMode.difficulty }

    var body: some View {
        switch presentation {
        case .sheet:
            NavigationStack {
                page
                    .navigationTitle(work.reciteTitle)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { dismiss() }
                                .keyboardShortcut(.cancelAction)
                        }
                    }
            }
            .pageSheetSizing()
        case .inline(let expand):
            page
                .floatingStudyHeader {
                    InlineStudyHeader(title: work.reciteTitle, expand: expand) {}
                }
        }
    }

    /// Closes the sheet, or clears Today's detail pane when shown inline.
    private func close() {
        if presentation.isInline {
            studySelection?.wrappedValue = nil
        } else {
            dismiss()
        }
    }

    /// The practice steps, shared by the sheet and the inline pane.
    private var page: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Picker("Step", selection: $mode) {
                        ForEach(PracticeMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    Text(mode.instruction)
                        .font(.subheadline)
                        .foregroundStyle(M3.onSurfaceVariant)

                    if mode != .test, let source = MemoryContent.audioSource(work, esv: esv) {
                        AudioControl(source: source, title: work.reciteTitle, showsRepeat: true)
                            .padding(12)
                            .background(M3.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    if let text = memoryText {
                        if mode == .test {
                            testArea(text)
                        } else {
                            passage(text)
                        }
                        attribution
                    } else {
                        missingText
                    }
                }
                .padding()
            }
            .background(M3.surface)
            .tabBarEdgeBlur()
            .readableWidth()
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Hide keyboard") { typing = false }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if mode != .test { practiceStatusBar }
            }
            .task(id: version) { await MemoryContent.load(work, esv: esv) }
            .onChange(of: mode) { _, _ in
                revealed = []
                result = nil
            }
            .onChange(of: stepFinished, initial: true) { _, finished in
                if finished, countsToday { store.markMemoryPractised(week: week.week) }
            }
    }

    // MARK: - Progress through the step

    private var practiceStatusBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            if stepFinished, countsToday || store.practisedMemoryToday {
                Label("Today's practice is done", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(M3.success.color)
                Button {
                    close()
                } label: {
                    Text("Done").frame(maxWidth: .infinity)
                }
                .buttonStyle(.m3Filled)
                .controlSize(.large)
            } else if stepFinished {
                Label("Step finished. Today's step is \(todayMode.title), or any harder one.",
                      systemImage: "info.circle")
                    .font(.subheadline)
                    .foregroundStyle(M3.onSurfaceVariant)
            } else {
                switch mode {
                case .read:
                    Label("Listen to the whole passage to finish this step", systemImage: "headphones")
                        .font(.subheadline)
                        .foregroundStyle(M3.onSurfaceVariant)
                default:
                    let total = wordsToCheck.count
                    let done = wordsToCheck.intersection(revealed).count
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(done) of \(total) words checked")
                            .font(.subheadline.weight(.medium))
                            .monospacedDigit()
                        ProgressView(value: Double(done), total: Double(max(total, 1)))
                    }
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(M3.surfaceContainer)
    }

    // MARK: - Reading steps

    private func passage(_ text: MemoryText) -> some View {
        let hidden = text.hiddenIndices(for: mode, seed: hiddenSeed)
        return FlowLayout {
            ForEach(text.words.indices, id: \.self) { index in
                let word = text.words[index]
                let isNew = index >= text.newPartStart
                let shown: String = {
                    if revealed.contains(index) || mode == .read { return word }
                    if mode == .firstLetters { return MemoryText.firstLetter(of: word) }
                    return hidden.contains(index) ? MemoryText.blank(word) : word
                }()
                Text(shown)
                    .font(.system(.title3, design: .serif))
                    .foregroundStyle(isNew ? M3.memory.color : M3.onSurface)
                    .fontWeight(isNew && mode == .read ? .semibold : .regular)
                    .onTapGesture { withAnimation(.snappy) { _ = revealed.insert(index) } }
                    .accessibilityLabel(word)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(M3.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Test

    @ViewBuilder
    private func testArea(_ text: MemoryText) -> some View {
        if let matched = result {
            let score = Int((Double(matched.count) / Double(max(text.words.count, 1)) * 100).rounded())
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("\(score)%")
                        .font(.largeTitle.bold())
                        .foregroundStyle(score >= 90 ? M3.success.color : score >= 70 ? M3.streak.color : M3.error)
                    VStack(alignment: .leading) {
                        Text(score >= 95 ? "Word perfect, or close to it." : score >= 70 ? "Nearly there." : "Keep practising.")
                            .font(.headline)
                        Text("\(matched.count) of \(text.words.count) words in order")
                            .font(.subheadline)
                            .foregroundStyle(M3.onSurfaceVariant)
                    }
                }
                Text("Words you missed are in red.")
                    .font(.footnote)
                    .foregroundStyle(M3.onSurfaceVariant)
                FlowLayout {
                    ForEach(text.words.indices, id: \.self) { index in
                        Text(text.words[index])
                            .font(.system(.body, design: .serif))
                            .foregroundStyle(matched.contains(index) ? M3.onSurface : M3.error)
                            .underline(!matched.contains(index), color: M3.error)
                    }
                }
                HStack {
                    Button("Try again") {
                        attempt = ""
                        result = nil
                    }
                    .buttonStyle(.m3Tonal)
                    Spacer()
                    Button("Done") { close() }
                        .buttonStyle(.m3Filled)
                }
            }
            .padding()
            .background(M3.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        } else {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Type \(work.reciteTitle) from memory…", text: $attempt, axis: .vertical)
                    .lineLimit(6...20)
                    .font(.system(.body, design: .serif))
                    .focused($typing)
                    .textInputAutocapitalization(.sentences)
                    .padding(12)
                    .background(M3.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text("Punctuation and capitals don't count. Dictation works too: tap the microphone on the keyboard and recite it.")
                    .font(.footnote)
                    .foregroundStyle(M3.onSurfaceVariant)
                Button {
                    typing = false
                    let matched = text.matchedIndices(in: attempt)
                    let score = Int((Double(matched.count) / Double(max(text.words.count, 1)) * 100).rounded())
                    store.recordMemoryScore(score, week: week.week)
                    store.markMemoryPractised(week: week.week)
                    withAnimation { result = matched }
                } label: {
                    Label("Check", systemImage: "checkmark.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.m3Filled)
                .controlSize(.large)
                .disabled(attempt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    // MARK: - Text source

    @ViewBuilder
    private var attribution: some View {
        if work.isScripture {
            VStack(alignment: .leading, spacing: 6) {
                if let url = MemoryContent.bibleURL(work) {
                    Link(destination: url) {
                        Label("Open in the Bible app (\(version.abbreviation))", systemImage: "book")
                    }
                    .font(.subheadline)
                }
                Text(MemoryContent.copyright)
                    .font(.caption2)
                    .foregroundStyle(M3.onSurfaceVariant)
            }
        }
    }

    @ViewBuilder
    private var missingText: some View {
        VStack(alignment: .leading, spacing: 10) {
            if MemoryContent.isLoading(work, esv: esv) {
                ProgressView("Loading the \(version.abbreviation) text…")
            } else {
                Label(MemoryContent.failure(work, esv: esv) ?? "The verse text isn't available.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(M3.onSurfaceVariant)
                if let url = MemoryContent.bibleURL(work) {
                    Link(destination: url) {
                        Label("Read \(work.reciteTitle) in the Bible app (\(version.abbreviation))", systemImage: "book")
                    }
                }
            }
        }
        .card()
    }
}
