import SwiftUI

/// Daily practice for the week's memory work: read it, then hide more of it each day, then test.
struct MemoryPracticeView: View {
    @EnvironmentObject private var store: ProgressStore
    @ObservedObject private var esv = ESVService.shared
    @Environment(\.dismiss) private var dismiss

    let week: CourseWeek
    @State var mode: PracticeMode

    @State private var revealed: Set<Int> = []
    @State private var attempt = ""
    @State private var result: Set<Int>?
    @FocusState private var typing: Bool

    private let course = Course.bundled
    private var work: MemoryWork { week.memory }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Picker("Step", selection: $mode) {
                        ForEach(PracticeMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    Text(mode.instruction)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    if mode != .test, !work.isScripture || esv.hasKey {
                        AudioControl(source: work.audioSource, title: work.reciteTitle, showsRepeat: true)
                            .padding(12)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    if let full = MemoryContent.fullText(work, course: course, esv: esv) {
                        let text = MemoryText(full: full, newPart: MemoryContent.newText(work, esv: esv))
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
            .background(Color(.systemGroupedBackground))
            .navigationTitle(work.reciteTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                if mode != .test {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            store.markMemoryPractised(week: week.week)
                            dismiss()
                        }
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Hide keyboard") { typing = false }
                }
            }
            .task { await MemoryContent.load(work, esv: esv) }
            .onChange(of: mode) { _, _ in
                revealed = []
                result = nil
            }
        }
    }

    // MARK: - Reading steps

    private func passage(_ text: MemoryText) -> some View {
        let hidden = text.hiddenIndices(for: mode, seed: week.week * 10 + (mode == .gaps ? 1 : 2))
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
                    .foregroundStyle(isNew ? Color.accentColor : Color.primary)
                    .fontWeight(isNew && mode == .read ? .semibold : .regular)
                    .onTapGesture { revealed.insert(index) }
                    .accessibilityLabel(word)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                        .foregroundStyle(score >= 90 ? .green : score >= 70 ? .orange : .red)
                    VStack(alignment: .leading) {
                        Text(score >= 95 ? "Word perfect, or close to it." : score >= 70 ? "Nearly there." : "Keep practising.")
                            .font(.headline)
                        Text("\(matched.count) of \(text.words.count) words in order")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Text("Words you missed are in red.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                FlowLayout {
                    ForEach(text.words.indices, id: \.self) { index in
                        Text(text.words[index])
                            .font(.system(.body, design: .serif))
                            .foregroundStyle(matched.contains(index) ? Color.primary : Color.red)
                            .underline(!matched.contains(index), color: .red)
                    }
                }
                HStack {
                    Button("Try again") {
                        attempt = ""
                        result = nil
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                    Button("Done") { dismiss() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding()
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        } else {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Type \(work.reciteTitle) from memory…", text: $attempt, axis: .vertical)
                    .lineLimit(6...20)
                    .font(.system(.body, design: .serif))
                    .focused($typing)
                    .textInputAutocapitalization(.sentences)
                    .padding(12)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text("Punctuation and capitals don't count. Dictation works too: tap the microphone on the keyboard and recite it.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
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
                .buttonStyle(.borderedProminent)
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
                if let url = BibleLink.url(for: work.reciteTitle) {
                    Link(destination: url) {
                        Label("Open in the Bible app (ESV)", systemImage: "book")
                    }
                    .font(.subheadline)
                }
                Text("ESV · " + ESVService.copyrightNotice)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var missingText: some View {
        VStack(alignment: .leading, spacing: 10) {
            if MemoryContent.isLoading(work, esv: esv) {
                ProgressView("Loading the ESV text…")
            } else {
                Label(MemoryContent.failure(work, esv: esv) ?? "The verse text isn't available.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
                if let url = BibleLink.url(for: work.reciteTitle) {
                    Link(destination: url) {
                        Label("Read \(work.reciteTitle) in the Bible app (ESV)", systemImage: "book")
                    }
                }
            }
        }
        .card()
    }
}
