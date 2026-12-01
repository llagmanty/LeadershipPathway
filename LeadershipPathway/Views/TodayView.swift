import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var store: ProgressStore
    @EnvironmentObject private var group: GroupStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.floatingTabBarInset) private var tabBarInset

    /// Side by side (iPad): the study open in the detail pane, and the one expanded into a sheet.
    @State private var study: StudyItem?
    @State private var expandedStudy: StudyItem?

    var body: some View {
        NavigationStack {
            Group {
                if sizeClass == .regular {
                    splitLayout
                } else {
                    stackedLayout
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    /// iPhone and narrow windows: one column, and studies open as sheets.
    private var stackedLayout: some View {
        ScrollView {
            VStack(spacing: 28) {
                memorySection
                promptSection
                readingSection
                courseSection
            }
            .padding()
        }
        .background(M3.surface)
        .tabBarEdgeBlur()
        .readableWidth()
    }

    /// iPad and wide windows: the study cards in a column on the leading side, and the selected
    /// study open beside them (Apple's list–detail pattern for large screens). The detail pane has
    /// a button that opens the same study as a large sheet.
    private var splitLayout: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 28) {
                    memorySection
                    promptSection
                    readingSection
                    courseSection
                }
                .padding()
            }
            .frame(width: 380)
            .background(M3.surface)
            .tabBarEdgeBlur()

            Divider()

            studyPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // The study's own bottom bar (Mark as read, practice progress) ends above the tab bar.
                .padding(.bottom, tabBarInset)
                .background(M3.surface)
        }
        .environment(\.studySelection, $study)
        .sheet(item: $expandedStudy) { item in
            studyView(item, presentation: .sheet)
        }
    }

    @ViewBuilder private var studyPane: some View {
        if let study {
            studyView(study, presentation: .inline(expand: { expandedStudy = study }))
                .id(study)
        } else {
            ContentUnavailableView("Choose a study", systemImage: "book.pages",
                                   description: Text("Select today's memory practice or a reading to open it here."))
        }
    }

    @ViewBuilder
    private func studyView(_ item: StudyItem, presentation: StudyPresentation) -> some View {
        switch item {
        case let .passage(dayID, index):
            if let day = store.plan.allDays.first(where: { $0.id == dayID }) {
                ReadingView(day: day, index: index, presentation: presentation)
            }
        case let .memory(weekNumber, mode):
            if let week = Course.bundled.weeks.first(where: { $0.week == weekNumber }) {
                MemoryPracticeView(week: week, mode: mode, presentation: presentation)
            }
        }
    }

    @ViewBuilder private var memorySection: some View {
        if let courseWeek = Course.bundled.currentWeek() {
            MemoryWorkCard(week: courseWeek)
        }
    }

    @ViewBuilder private var promptSection: some View {
        if let prompt = currentPrompt {
            promptCard(prompt)
        }
    }

    @ViewBuilder private var readingSection: some View {
        if let day = store.nextDay {
            nextReadingCard(day)
        } else {
            finishedCard
        }
    }

    @ViewBuilder private var courseSection: some View {
        if let courseWeek = Course.bundled.currentWeek() {
            CourseWeekCard(week: courseWeek, course: .bundled)
        }
    }

    private var currentPrompt: WeeklyPrompt? {
        guard group.isInGroup else { return nil }
        let week = group.courseWeek ?? store.nextDay?.week ?? 1
        return group.prompts[week]
    }

    private func promptCard(_ prompt: WeeklyPrompt) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("WEEK \(prompt.week) DISCUSSION", systemImage: "bubble.left.and.bubble.right.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(M3.primary)
            Text(prompt.text)
                .font(.body)
            if let name = group.group?.leaderName, !name.isEmpty {
                Text("From \(name)")
                    .font(.caption)
                    .foregroundStyle(M3.onSurfaceVariant)
            }
        }
        .card()
    }

    private func nextReadingCard(_ day: ReadingDay) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading) {
                    Text("UP NEXT")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(M3.onSurfaceVariant)
                    Text(day.title)
                        .font(.title2.bold())
                }
                Spacer()
                NavigationLink {
                    DayDetailView(day: day)
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.title3)
                }
                .accessibilityLabel("Open day details and notes")
            }

            VStack(spacing: 10) {
                ForEach(day.passages.indices, id: \.self) { index in
                    PassageTile(day: day, index: index)
                        // New tiles when Today moves on to the next day, so an open passage never swaps.
                        .id(day.passageKey(index))
                }
            }
        }
        .card()
    }

    private var finishedCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "rosette")
                .font(.system(size: 56))
                .foregroundStyle(M3.tertiary)
            Text("Pathway complete!")
                .font(.title2.bold())
            Text("You've finished all \(store.plan.weeks.count) weeks of the plan.")
                .multilineTextAlignment(.center)
                .foregroundStyle(M3.onSurfaceVariant)
        }
        .frame(maxWidth: .infinity)
        .card()
    }
}

/// A reading on Today, shown as a large tile. Tapping it opens the passage; it's checked off
/// from the reading screen once read or heard to the end.
struct PassageTile: View {
    @EnvironmentObject private var store: ProgressStore
    @Environment(\.studySelection) private var studySelection
    let day: ReadingDay
    let index: Int
    @State private var reading = false

    private var passage: Passage { day.passages[index] }
    private var isComplete: Bool { store.isComplete(day, passage: index) }

    var body: some View {
        let item = StudyItem.passage(day: day.id, index: index)
        Button {
            // Side by side (iPad), the reading opens in Today's detail pane; otherwise as a sheet.
            if let studySelection {
                studySelection.wrappedValue = item
            } else {
                reading = true
            }
        } label: {
            M3TileLabel(symbol: passage.category.symbol,
                        scheme: passage.category.scheme,
                        title: passage.displayName,
                        subtitle: isComplete ? "\(passage.category.title) · Read" : passage.category.title,
                        done: isComplete,
                        selected: studySelection?.wrappedValue == item)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $reading) {
            ReadingView(day: day, index: index)
        }
        .sensoryFeedback(.success, trigger: isComplete) { _, new in new }
        .accessibilityLabel("\(passage.displayName), \(passage.category.title)")
        .accessibilityValue(isComplete ? "Read" : "Not read")
        .accessibilityHint("Opens the passage")
    }
}

/// Overall progress through the pathway: ring, days read, streak and schedule status.
struct PathwaySummaryCard: View {
    @EnvironmentObject private var store: ProgressStore

    var body: some View {
        HStack(spacing: 20) {
            ZStack {
                ProgressRing(fraction: store.overallFraction)
                Text(store.overallFraction, format: .percent.precision(.fractionLength(0)))
                    .font(.title3.bold())
                    .monospacedDigit()
            }
            .frame(width: 96, height: 96)

            VStack(alignment: .leading, spacing: 6) {
                Text(store.plan.title)
                    .font(.headline)
                Text("\(store.completedDays) of \(store.totalDays) days read")
                    .font(.subheadline)
                    .foregroundStyle(M3.onSurfaceVariant)
                Label("\(store.currentStreak)-day streak", systemImage: "flame.fill")
                    .font(.subheadline)
                    .foregroundStyle(store.currentStreak > 0 ? M3.streak.color : M3.onSurfaceVariant)
                ScheduleBadge(status: store.scheduleStatus)
            }
        }
        .card()
    }
}

struct ScheduleBadge: View {
    let status: ScheduleStatus

    var body: some View {
        switch status {
        case .notStarted:
            EmptyView()
        case .onTrack:
            Label("On track", systemImage: "checkmark.seal.fill")
                .font(.subheadline)
                .foregroundStyle(M3.success.color)
        case .ahead(let days):
            Label("\(days) day\(days == 1 ? "" : "s") ahead", systemImage: "hare.fill")
                .font(.subheadline)
                .foregroundStyle(M3.success.color)
        case .behind(let days):
            Label("\(days) day\(days == 1 ? "" : "s") behind", systemImage: "tortoise.fill")
                .font(.subheadline)
                .foregroundStyle(M3.error)
        }
    }
}

#Preview {
    TodayView()
        .environmentObject(ProgressStore.preview)
        .environmentObject(GroupStore.shared)
}
