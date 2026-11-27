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
                Label("MEMORY WORK", systemImage: "brain.head.profile")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                Spacer()
                Text("Due \(week.dueDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Recite \(work.reciteTitle)")
                    .font(.title3.bold())
                Text("New this week: \(work.partLabel)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if let newText = MemoryContent.newText(work, esv: esv) {
                Text("“\(newText)”")
                    .font(.system(.body, design: .serif))
                    .italic()
                    .fixedSize(horizontal: false, vertical: true)
                if work.isScripture {
                    Text("\(work.newReference ?? "") (ESV)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if let failure = MemoryContent.failure(work, esv: esv) {
                Text(failure).font(.footnote).foregroundStyle(.secondary)
            }

            if !work.isScripture || esv.hasKey {
                AudioControl(source: work.audioSource, title: work.reciteTitle, showsRepeat: true)
            }

            HStack(spacing: 8) {
                Image(systemName: store.practisedMemoryToday ? "checkmark.circle.fill" : "circle.dashed")
                    .foregroundStyle(store.practisedMemoryToday ? Color.green : Color.secondary)
                Text(store.practisedMemoryToday ? "Practised today" : "Today: \(todayMode.title)")
                    .font(.subheadline.weight(.medium))
                Spacer()
                if let best = store.bestMemoryScore(week: week.week) {
                    Text("Best test \(best)%")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                Button {
                    practising = todayMode
                } label: {
                    Label(store.practisedMemoryToday ? "Practise again" : "Practise", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                if work.isScripture, let url = BibleLink.url(for: work.reciteTitle) {
                    Link(destination: url) {
                        Image(systemName: "book")
                            .font(.title3)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Open \(work.reciteTitle) in the Bible app")
                }
            }

            if store.memoryStreak > 1 {
                Label("\(store.memoryStreak)-day memory streak", systemImage: "flame.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .card()
        .task { await MemoryContent.load(work, esv: esv) }
        .sheet(item: $practising) { mode in
            MemoryPracticeView(week: week, mode: mode)
        }
    }
}

/// The course week: Knowing God chapter, meeting night, and any break notice.
struct CourseWeekCard: View {
    @EnvironmentObject private var store: ProgressStore
    let week: CourseWeek
    let course: Course

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Course week \(week.week) of \(course.weeks.count)")
                    .font(.headline)
                Spacer()
                Text("Due \(week.dueDate.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if let chapter = week.knowingGod {
                Button {
                    withAnimation(.snappy) { store.toggleKnowingGod(week: week.week) }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: store.isKnowingGodRead(week: week.week) ? "checkmark.circle.fill" : "circle")
                            .font(.title2)
                            .foregroundStyle(store.isKnowingGodRead(week: week.week) ? Color.brown : Color.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(chapter)
                                .font(.body.weight(.medium))
                                .foregroundStyle(Color.primary)
                            Label("Knowing God · J. I. Packer", systemImage: "books.vertical.fill")
                                .font(.caption)
                                .foregroundStyle(.brown)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Label("Knowing God: catch-up and reflection week", systemImage: "books.vertical")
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
