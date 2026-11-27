import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: ProgressStore
    @EnvironmentObject private var group: GroupStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection = Tab.today

    enum Tab { case today, plan, group, progress, settings }

    var body: some View {
        TabView(selection: $selection) {
            TodayView()
                .tabItem { Label("Today", systemImage: "sun.max.fill") }
                .tag(Tab.today)
            PlanView()
                .tabItem { Label("Plan", systemImage: "list.bullet.rectangle") }
                .tag(Tab.plan)
            GroupView()
                .tabItem { Label("Group", systemImage: "person.3.fill") }
                .tag(Tab.group)
            StatsView()
                .tabItem { Label("Progress", systemImage: "chart.bar.fill") }
                .tag(Tab.progress)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                .tag(Tab.settings)
        }
        .task { await group.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await group.refresh() } }
        }
        // Publish this man's progress to his group whenever it changes.
        .onChange(of: store.snapshot) { _, _ in group.scheduleMemberSync(from: store) }
        // The leader's start date sets everyone's on-track status.
        .onChange(of: group.group?.startDate) { _, date in
            if let date, store.startDate != date { store.setStartDate(date) }
        }
        .onChange(of: group.membership) { old, new in
            if old == nil, new != nil { selection = .group }
        }
        .sheet(isPresented: $group.needsName) {
            NameSheet()
                .interactiveDismissDisabled()
        }
        .alert("Join a new group?", isPresented: Binding(
            get: { group.pendingInvite != nil },
            set: { if !$0 { group.pendingInvite = nil } }
        )) {
            Button("Switch groups", role: .destructive) { Task { await group.switchToPendingInvite() } }
            Button("Stay", role: .cancel) { group.pendingInvite = nil }
        } message: {
            Text("You're already in \(group.group?.name ?? "a group"). Joining the new one takes you out of it.")
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(ProgressStore.preview)
        .environmentObject(GroupStore.shared)
}
