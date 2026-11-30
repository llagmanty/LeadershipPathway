import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var store: ProgressStore
    @EnvironmentObject private var group: GroupStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    summaryCard
                    if let courseWeek = Course.bundled.currentWeek() {
                        MemoryWorkCard(week: courseWeek)
                    }
                    if let prompt = currentPrompt {
                        promptCard(prompt)
                    }
                    if let day = store.nextDay {
                        nextReadingCard(day)
                    } else {
                        finishedCard
                    }
                    if let week = store.nextDay.flatMap({ store.plan.week($0.week) }) {
                        weekCard(week)
                    }
                    if let courseWeek = Course.bundled.currentWeek() {
                        CourseWeekCard(week: courseWeek, course: .bundled)
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Today")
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
                .foregroundStyle(Color.accentColor)
            Text(prompt.text)
                .font(.body)
            if let name = group.group?.leaderName, !name.isEmpty {
                Text("From \(name)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private var summaryCard: some View {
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
                    .foregroundStyle(.secondary)
                Label("\(store.currentStreak)-day streak", systemImage: "flame.fill")
                    .font(.subheadline)
                    .foregroundStyle(store.currentStreak > 0 ? Color.orange : Color.secondary)
                ScheduleBadge(status: store.scheduleStatus)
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
                        .foregroundStyle(.secondary)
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
                .foregroundStyle(.yellow)
            Text("Pathway complete!")
                .font(.title2.bold())
            Text("You've finished all \(store.plan.weeks.count) weeks of the plan.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .card()
    }

    private func weekCard(_ week: ReadingWeek) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Week \(week.number)")
                    .font(.headline)
                Spacer()
                Text("\(store.completedDayCount(week))/\(week.days.count) days")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Text(week.summary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(week.days) { day in
                    NavigationLink {
                        DayDetailView(day: day)
                    } label: {
                        DayChip(day: day)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .card()
    }
}

/// A reading on Today, shown as a large tile. Tapping it opens the passage; it's checked off
/// from the reading screen once read or heard to the end.
struct PassageTile: View {
    @EnvironmentObject private var store: ProgressStore
    let day: ReadingDay
    let index: Int
    @State private var reading = false

    private var passage: Passage { day.passages[index] }
    private var isComplete: Bool { store.isComplete(day, passage: index) }

    var body: some View {
        Button {
            reading = true
        } label: {
            HStack(spacing: 14) {
                Image(systemName: passage.category.symbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(isComplete ? Color.white : passage.category.color)
                    .frame(width: 48, height: 48)
                    .background(isComplete ? passage.category.color : passage.category.color.opacity(0.18),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text(passage.displayName)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(isComplete ? Color.secondary : Color.primary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    Text(isComplete ? "\(passage.category.title) · Read" : passage.category.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(passage.category.color)
                }

                Spacer(minLength: 8)

                Image(systemName: isComplete ? "checkmark.circle.fill" : "chevron.right")
                    .font(isComplete ? .title2 : .body.weight(.semibold))
                    .foregroundStyle(isComplete ? AnyShapeStyle(passage.category.color) : AnyShapeStyle(HierarchicalShapeStyle.tertiary))
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.tertiarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(passage.category.color.opacity(isComplete ? 0 : 0.35), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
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

struct DayChip: View {
    @EnvironmentObject private var store: ProgressStore
    let day: ReadingDay

    var body: some View {
        let complete = store.isComplete(day)
        let isNext = store.nextDay?.id == day.id
        VStack(spacing: 4) {
            Text("Day")
                .font(.caption2)
            Text("\(day.number)")
                .font(.headline)
        }
        .frame(maxWidth: .infinity, minHeight: 52)
        .foregroundStyle(complete ? Color.white : Color.primary)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(complete ? Color.accentColor : Color(.tertiarySystemFill))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.accentColor, lineWidth: isNext ? 2 : 0)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Day \(day.number), \(complete ? "complete" : "not complete")")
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
                .foregroundStyle(.green)
        case .ahead(let days):
            Label("\(days) day\(days == 1 ? "" : "s") ahead", systemImage: "hare.fill")
                .font(.subheadline)
                .foregroundStyle(.green)
        case .behind(let days):
            Label("\(days) day\(days == 1 ? "" : "s") behind", systemImage: "tortoise.fill")
                .font(.subheadline)
                .foregroundStyle(.red)
        }
    }
}

#Preview {
    TodayView()
        .environmentObject(ProgressStore.preview)
        .environmentObject(GroupStore.shared)
}
