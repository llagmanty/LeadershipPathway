import SwiftUI

struct PlanView: View {
    @EnvironmentObject private var store: ProgressStore
    @State private var hideCompleted = false

    private var visibleWeeks: [ReadingWeek] {
        hideCompleted ? store.plan.weeks.filter { !store.isComplete($0) } : store.plan.weeks
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    Section {
                        PathwaySummaryCard()
                            // The ring's 12-point stroke draws half outside its frame; 6 points keeps it uncut.
                            .listRowInsets(EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 0))
                            .listRowBackground(Color.clear)
                    }
                    Section {
                        ForEach(visibleWeeks) { week in
                            NavigationLink(value: week) {
                                WeekRow(week: week)
                            }
                            .id(week.number)
                        }
                    }
                    .m3Rows()
                }
                .listSectionSpacing(16)
                .m3ListBackground()
                // No title: the bar keeps only the Current and filter buttons.
                .navigationTitle("")
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: ReadingWeek.self) { week in
                    WeekDetailView(week: week)
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Current") {
                            if let week = store.nextDay?.week {
                                withAnimation { proxy.scrollTo(week, anchor: .top) }
                            }
                        }
                        .disabled(store.nextDay == nil)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Toggle(isOn: $hideCompleted) {
                            Label("Hide completed", systemImage: "line.3.horizontal.decrease.circle")
                        }
                        .toggleStyle(.button)
                    }
                }
            }
        }
    }
}

struct WeekRow: View {
    @EnvironmentObject private var store: ProgressStore
    let week: ReadingWeek

    var body: some View {
        let complete = store.isComplete(week)
        HStack(spacing: 14) {
            ZStack {
                ProgressRing(fraction: store.weekFraction(week), lineWidth: 4)
                if complete {
                    Image(systemName: "checkmark")
                        .font(.caption.bold())
                        .foregroundStyle(M3.primary)
                } else {
                    Text("\(week.number)")
                        .font(.caption.bold())
                        .monospacedDigit()
                }
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("Week \(week.number)")
                        .font(.headline)
                    if store.nextDay?.week == week.number {
                        Text("CURRENT")
                            .font(.caption2.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(M3.secondaryContainer, in: Capsule())
                            .foregroundStyle(M3.onSecondaryContainer)
                    }
                }
                Text(week.summary)
                    .font(.subheadline)
                    .foregroundStyle(M3.onSurfaceVariant)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 4)
    }
}

struct WeekDetailView: View {
    @EnvironmentObject private var store: ProgressStore
    let week: ReadingWeek

    var body: some View {
        List {
            Group {
                Section("Weekly assignment") {
                    Text(week.summary)
                    ProgressView(value: store.weekFraction(week)) {
                        Text("\(store.completedDayCount(week)) of \(week.days.count) days complete")
                            .font(.subheadline)
                    }
                }

                Section("Days") {
                    ForEach(week.days) { day in
                        NavigationLink {
                            DayDetailView(day: day)
                        } label: {
                            DayRow(day: day)
                        }
                        .swipeActions(edge: .leading) {
                            // Days are only marked read from their passages; a swipe can only undo.
                            if store.completedPassageCount(day) > 0 {
                                Button {
                                    store.setDay(day, complete: false)
                                } label: {
                                    Label("Unread", systemImage: "arrow.uturn.backward")
                                }
                                .tint(M3.outline)
                            }
                        }
                    }
                }
            }
            .m3Rows()
        }
        .m3ListBackground()
        .navigationTitle("Week \(week.number)")
        .toolbar {
            if store.weekFraction(week) > 0 {
                Button("Mark all unread") {
                    withAnimation {
                        for day in week.days { store.setDay(day, complete: false) }
                    }
                }
            }
        }
    }
}

struct DayRow: View {
    @EnvironmentObject private var store: ProgressStore
    let day: ReadingDay

    var body: some View {
        let complete = store.isComplete(day)
        let done = store.completedPassageCount(day)
        HStack(spacing: 12) {
            Image(systemName: complete ? "checkmark.circle.fill" : done > 0 ? "circle.lefthalf.filled" : "circle")
                .font(.title3)
                .foregroundStyle(complete || done > 0 ? M3.primary : M3.onSurfaceVariant)
            VStack(alignment: .leading, spacing: 2) {
                Text("Day \(day.number)")
                    .font(.headline)
                Text(day.reading)
                    .font(.subheadline)
                    .foregroundStyle(M3.onSurfaceVariant)
                if !store.note(for: day).isEmpty {
                    Label("Has notes", systemImage: "note.text")
                        .font(.caption)
                        .foregroundStyle(M3.onSurfaceVariant)
                }
            }
        }
    }
}

#Preview {
    PlanView()
        .environmentObject(ProgressStore.preview)
        .environmentObject(GroupStore.shared)
}
