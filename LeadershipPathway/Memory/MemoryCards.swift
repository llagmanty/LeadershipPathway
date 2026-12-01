import SwiftUI

/// The week's memory work on Today: what to recite, today's practice step, and a way in.
struct MemoryWorkCard: View {
    @EnvironmentObject private var store: ProgressStore
    @ObservedObject private var esv = ESVService.shared
    @ObservedObject private var nbla = APIBibleService.shared
    @AppStorage(MemoryVersion.storageKey) private var version = MemoryVersion.esv
    let week: CourseWeek

    @State private var practising: PracticeMode?
    @Environment(\.studySelection) private var studySelection

    private var work: MemoryWork { week.memory }
    private var todayMode: PracticeMode { PracticeMode.forDay(Date(), dueDate: week.dueDate) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading) {
                    Text("MEMORY WORK")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(M3.onSurfaceVariant)
                    Text(work.reciteTitle)
                        .font(.title2.bold())
                }
                Spacer()
                Text("Due \(week.dueDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))")
                    .font(.subheadline)
                    .foregroundStyle(M3.onSurfaceVariant)
            }

            if let newText = MemoryContent.newText(work, esv: esv) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("New this week: \(work.partLabel)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(M3.memory.color)
                    Text("“\(newText)”")
                        .font(.system(.body, design: .serif))
                        .italic()
                        .fixedSize(horizontal: false, vertical: true)
                    if work.isScripture {
                        Text("\(work.newReference ?? "") (\(version.abbreviation))")
                            .font(.caption)
                            .foregroundStyle(M3.onSurfaceVariant)
                    }
                }
            } else if let failure = MemoryContent.failure(work, esv: esv) {
                Text(failure).font(.footnote).foregroundStyle(M3.onSurfaceVariant)
            }

            let item = StudyItem.memory(week: week.week, mode: todayMode)
            PracticeTile(mode: todayMode, done: store.practisedMemoryToday,
                         selected: studySelection?.wrappedValue == item) {
                // Side by side (iPad), practice opens in Today's detail pane; otherwise as a sheet.
                if let studySelection {
                    studySelection.wrappedValue = item
                } else {
                    practising = todayMode
                }
            }

            if store.memoryStreak > 1 || store.bestMemoryScore(week: week.week) != nil {
                HStack {
                    if store.memoryStreak > 1 {
                        Label("\(store.memoryStreak)-day memory streak", systemImage: "flame.fill")
                            .foregroundStyle(M3.streak.color)
                    }
                    Spacer()
                    if let best = store.bestMemoryScore(week: week.week) {
                        Text("Best test \(best)%")
                            .foregroundStyle(M3.onSurfaceVariant)
                    }
                }
                .font(.caption)
            }
        }
        .card()
        .task(id: version) { await MemoryContent.load(work, esv: esv) }
        .sheet(item: $practising) { mode in
            MemoryPracticeView(week: week, mode: mode)
        }
    }
}

/// Today's memory practice as a large tile, matching the reading tiles on Today.
struct PracticeTile: View {
    let mode: PracticeMode
    let done: Bool
    var selected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            M3TileLabel(symbol: "brain.head.profile",
                        scheme: M3.memoryScheme,
                        title: done ? "Practised today" : "Today: \(mode.title)",
                        subtitle: done ? "Tap to practise again" : mode.tileHint,
                        done: done,
                        selected: selected)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: done) { _, new in new }
        .accessibilityLabel(done ? "Memory practice done today" : "Today's memory practice: \(mode.title)")
        .accessibilityHint("Opens memory practice")
    }
}

private extension PracticeMode {
    /// A short line under the step name on the Today tile.
    var tileHint: String {
        switch self {
        case .read: "Listen and read along"
        case .firstLetters: "Say it from first letters"
        case .gaps: "Fill in the gaps"
        case .mostlyHidden: "Recite from memory"
        case .test: "Type it from memory"
        }
    }
}

/// The course week: Knowing God chapter as a tile, meeting night, and any break notice.
struct CourseWeekCard: View {
    @EnvironmentObject private var store: ProgressStore
    let week: CourseWeek
    let course: Course

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading) {
                    Text("COURSE WEEK \(week.week) OF \(course.weeks.count)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(M3.onSurfaceVariant)
                    Text("Knowing God")
                        .font(.title2.bold())
                }
                Spacer()
                Text("Due \(week.dueDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))")
                    .font(.subheadline)
                    .foregroundStyle(M3.onSurfaceVariant)
            }

            if let chapter = week.knowingGod {
                KnowingGodTile(chapter: chapter, read: store.isKnowingGodRead(week: week.week)) {
                    withAnimation(.snappy) { store.toggleKnowingGod(week: week.week) }
                }
            } else {
                Label("Catch-up and reflection week", systemImage: "books.vertical")
                    .font(.subheadline)
                    .foregroundStyle(M3.onSurfaceVariant)
            }

            if let meeting = week.meetingDate {
                Label("Group meeting \(meeting.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())), \(course.meetingTime.replacingOccurrences(of: "Thursday, ", with: ""))",
                      systemImage: "person.3.fill")
                    .font(.subheadline)
                    .foregroundStyle(M3.primary)
            }

            if let note = week.note {
                Label(note, systemImage: "gift.fill")
                    .font(.footnote)
                    .foregroundStyle(M3.onSurfaceVariant)
            }
        }
        .card()
    }
}

/// This week's Knowing God chapter as a large tile, matching the reading tiles. The book is read
/// outside the app, so tapping the tile ticks the chapter off (and tapping again unticks it).
struct KnowingGodTile: View {
    let chapter: String
    let read: Bool
    let action: () -> Void

    /// "Ch. 5. God Incarnate" → ("5", "God Incarnate"). Anything else is shown as it is.
    private var parts: (number: String?, title: String) {
        guard chapter.hasPrefix("Ch. ") else { return (nil, chapter) }
        let rest = chapter.dropFirst(4)
        guard let dot = rest.firstIndex(of: "."), !rest[..<dot].isEmpty,
              rest[..<dot].allSatisfy(\.isNumber) else { return (nil, chapter) }
        let title = rest[rest.index(after: dot)...].trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? (nil, chapter) : (String(rest[..<dot]), title)
    }

    var body: some View {
        Button(action: action) {
            M3TileLabel(symbol: "books.vertical.fill",
                        scheme: M3.knowingGodScheme,
                        title: parts.title,
                        subtitle: [parts.number.map { "Chapter \($0)" }, "J. I. Packer", read ? "Read" : nil]
                            .compactMap { $0 }.joined(separator: " · "),
                        done: read,
                        trailing: .checkbox)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: read) { _, new in new }
        .accessibilityLabel("\(chapter), Knowing God by J. I. Packer")
        .accessibilityValue(read ? "Read" : "Not read")
        .accessibilityHint(read ? "Marks the chapter as unread" : "Marks the chapter as read")
    }
}

/// A short memory-work section for the day screens.
struct MemoryWorkSection: View {
    @EnvironmentObject private var store: ProgressStore
    @ObservedObject private var esv = ESVService.shared
    @ObservedObject private var nbla = APIBibleService.shared
    @AppStorage(MemoryVersion.storageKey) private var version = MemoryVersion.esv
    let week: CourseWeek
    @State private var practising: PracticeMode?

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text("Recite \(week.memory.reciteTitle)")
                    .font(.body.weight(.semibold))
                if let newText = MemoryContent.newText(week.memory, esv: esv) {
                    Text("New: “\(newText)”")
                        .font(.system(.subheadline, design: .serif))
                        .foregroundStyle(M3.onSurfaceVariant)
                }
            }
            if let source = MemoryContent.audioSource(week.memory, esv: esv) {
                AudioControl(source: source, title: week.memory.reciteTitle, showsRepeat: true)
            }
            Button {
                practising = PracticeMode.forDay(Date(), dueDate: week.dueDate)
            } label: {
                Label(store.practisedMemoryToday ? "Practised today. Practise again" : "Practise today",
                      systemImage: store.practisedMemoryToday ? "checkmark.circle.fill" : "play.fill")
            }
            if week.memory.isScripture, let url = MemoryContent.bibleURL(week.memory) {
                Link(destination: url) { Label("Open in the Bible app (\(version.abbreviation))", systemImage: "book") }
            }
        } header: {
            Text("Memory work · due \(week.dueDate.formatted(.dateTime.month(.abbreviated).day()))")
        }
        .task(id: version) { await MemoryContent.load(week.memory, esv: esv) }
        .sheet(item: $practising) { mode in
            MemoryPracticeView(week: week, mode: mode)
        }
    }
}
