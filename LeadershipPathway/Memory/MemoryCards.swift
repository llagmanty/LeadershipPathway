import SwiftUI

/// The week's memory work on Today: what to recite, today's practice step, and a way in.
struct MemoryWorkCard: View {
    @EnvironmentObject private var store: ProgressStore
    @ObservedObject private var esv = ESVService.shared
    let week: CourseWeek

    @State private var practising: PracticeMode?

    private var work: MemoryWork { week.memory }
    private var todayMode: PracticeMode { PracticeMode.forDay(Date(), dueDate: week.dueDate) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading) {
                    Text("MEMORY WORK")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(work.reciteTitle)
                        .font(.title2.bold())
                }
                Spacer()
                Text("Due \(week.dueDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if let newText = MemoryContent.newText(work, esv: esv) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("New this week: \(work.partLabel)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.memoryWork)
                    Text("“\(newText)”")
                        .font(.system(.body, design: .serif))
                        .italic()
                        .fixedSize(horizontal: false, vertical: true)
                    if work.isScripture {
                        Text("\(work.newReference ?? "") (ESV)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } else if let failure = MemoryContent.failure(work, esv: esv) {
                Text(failure).font(.footnote).foregroundStyle(.secondary)
            }

            PracticeTile(mode: todayMode, done: store.practisedMemoryToday) {
                practising = todayMode
            }

            if store.memoryStreak > 1 || store.bestMemoryScore(week: week.week) != nil {
                HStack {
                    if store.memoryStreak > 1 {
                        Label("\(store.memoryStreak)-day memory streak", systemImage: "flame.fill")
                            .foregroundStyle(.orange)
                    }
                    Spacer()
                    if let best = store.bestMemoryScore(week: week.week) {
                        Text("Best test \(best)%")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
            }
        }
        .card()
        .task { await MemoryContent.load(work, esv: esv) }
        .sheet(item: $practising) { mode in
            MemoryPracticeView(week: week, mode: mode)
        }
    }
}

/// Today's memory practice as a large tile, matching the reading tiles on Today.
struct PracticeTile: View {
    let mode: PracticeMode
    let done: Bool
    let action: () -> Void

    private let tint = Color.memoryWork

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: "brain.head.profile")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(done ? Color.white : tint)
                    .frame(width: 48, height: 48)
                    .background(done ? tint : tint.opacity(0.18),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text(done ? "Practised today" : "Today: \(mode.title)")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(done ? Color.secondary : Color.primary)
                    Text(done ? "Tap to practise again" : mode.tileHint)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(tint)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Image(systemName: done ? "checkmark.circle.fill" : "chevron.right")
                    .font(done ? .title2 : .body.weight(.semibold))
                    .foregroundStyle(done ? AnyShapeStyle(tint) : AnyShapeStyle(HierarchicalShapeStyle.tertiary))
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.tertiarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(tint.opacity(done ? 0 : 0.35), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: done) { _, new in new }
        .accessibilityLabel(done ? "Memory practice done today" : "Today's memory practice: \(mode.title)")
        .accessibilityHint("Opens memory practice")
    }
}

extension Color {
    /// Memory work's colour on Today, alongside indigo, teal and orange for the reading tracks.
    static let memoryWork = Color.blue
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
                        .foregroundStyle(.secondary)
                    Text("Knowing God")
                        .font(.title2.bold())
                }
                Spacer()
                Text("Due \(week.dueDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if let chapter = week.knowingGod {
                KnowingGodTile(chapter: chapter, read: store.isKnowingGodRead(week: week.week)) {
                    withAnimation(.snappy) { store.toggleKnowingGod(week: week.week) }
                }
            } else {
                Label("Catch-up and reflection week", systemImage: "books.vertical")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if let meeting = week.meetingDate {
                Label("Group meeting \(meeting.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())), \(course.meetingTime.replacingOccurrences(of: "Thursday, ", with: ""))",
                      systemImage: "person.3.fill")
                    .font(.subheadline)
                    .foregroundStyle(Color.accentColor)
            }

            if let note = week.note {
                Label(note, systemImage: "gift.fill")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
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

    private let tint = Color.brown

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
            HStack(spacing: 14) {
                Image(systemName: "books.vertical.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(read ? Color.white : tint)
                    .frame(width: 48, height: 48)
                    .background(read ? tint : tint.opacity(0.18),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text(parts.title)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(read ? Color.secondary : Color.primary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    Text([parts.number.map { "Chapter \($0)" }, "J. I. Packer", read ? "Read" : nil]
                            .compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(tint)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Image(systemName: read ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(read ? AnyShapeStyle(tint) : AnyShapeStyle(HierarchicalShapeStyle.tertiary))
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.tertiarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(tint.opacity(read ? 0 : 0.35), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                        .foregroundStyle(.secondary)
                }
            }
            if !week.memory.isScripture || esv.hasKey {
                AudioControl(source: week.memory.audioSource, title: week.memory.reciteTitle, showsRepeat: true)
            }
            Button {
                practising = PracticeMode.forDay(Date(), dueDate: week.dueDate)
            } label: {
                Label(store.practisedMemoryToday ? "Practised today. Practise again" : "Practise today",
                      systemImage: store.practisedMemoryToday ? "checkmark.circle.fill" : "play.fill")
            }
            if week.memory.isScripture, let url = BibleLink.url(for: week.memory.reciteTitle) {
                Link(destination: url) { Label("Open in the Bible app (ESV)", systemImage: "book") }
            }
        } header: {
            Text("Memory work · due \(week.dueDate.formatted(.dateTime.month(.abbreviated).day()))")
        }
        .task { await MemoryContent.load(week.memory, esv: esv) }
        .sheet(item: $practising) { mode in
            MemoryPracticeView(week: week, mode: mode)
        }
    }
}
