import SwiftUI

/// The 34-week plan. On iPad (regular width) it's a split view: the weeks on the leading side and
/// the selected week beside them, as Apple recommends for browsing a list and its details. On
/// iPhone the split view collapses into the same push navigation as before.
struct PlanView: View {
    @EnvironmentObject private var store: ProgressStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var hideCompleted = false
    @State private var selectedWeek: ReadingWeek?

    private var visibleWeeks: [ReadingWeek] {
        hideCompleted ? store.plan.weeks.filter { !store.isComplete($0) } : store.plan.weeks
    }

    private var currentWeek: ReadingWeek? {
        store.nextDay.flatMap { next in store.plan.weeks.first { $0.number == next.week } }
    }

    var body: some View {
        // Both columns stay visible side by side; there's no button to collapse the weeks.
        NavigationSplitView(columnVisibility: .constant(.all)) {
            ScrollViewReader { proxy in
                List(selection: $selectedWeek) {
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
                            .listRowBackground(rowBackground(for: week))
                        }
                    }
                }
                .listSectionSpacing(16)
                .m3ListBackground()
                // No title: the bar keeps only the Current and filter buttons.
                .navigationTitle("")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Current") {
                            guard let week = currentWeek else { return }
                            withAnimation { proxy.scrollTo(week.number, anchor: .top) }
                            if sizeClass == .regular { selectedWeek = week }
                        }
                        .disabled(currentWeek == nil)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Toggle(isOn: $hideCompleted) {
                            Label("Hide completed", systemImage: "line.3.horizontal.decrease.circle")
                        }
                        .toggleStyle(.button)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 320, ideal: 380, max: 440)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            NavigationStack {
                if let selectedWeek {
                    WeekDetailView(week: selectedWeek)
                } else {
                    ContentUnavailableView("Choose a week", systemImage: "list.bullet.rectangle",
                                           description: Text("Its days and readings appear here."))
                }
            }
            // A different week starts its own navigation, rather than keeping a day from the last one open.
            .id(selectedWeek?.number)
        }
        .navigationSplitViewStyle(.balanced)
        .onAppear {
            // Side by side, open on the current week instead of an empty detail.
            if sizeClass == .regular, selectedWeek == nil { selectedWeek = currentWeek }
        }
    }

    /// Rows sit on the surface; in the split view the selected week takes the secondary container.
    private func rowBackground(for week: ReadingWeek) -> some View {
        Group {
            if sizeClass == .regular, selectedWeek == week {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(M3.secondaryContainer)
                    .padding(.horizontal, 4)
            } else {
                Color.clear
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
                        .foregroundStyle(M3.onSurface)
                }
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    // Explicit colours keep the row readable when the split view's selection or
                    // keyboard focus would otherwise turn default text white.
                    Text("Week \(week.number)")
                        .font(.headline)
                        .foregroundStyle(M3.onSurface)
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
        .readableWidth()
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
