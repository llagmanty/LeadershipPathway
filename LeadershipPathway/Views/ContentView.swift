import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: ProgressStore
    @EnvironmentObject private var group: GroupStore
    @EnvironmentObject private var sync: ProgressSync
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
        .tint(M3.primary)
        .task { await sync.sync() }
        .task {
            #if DEBUG && !targetEnvironment(simulator)
            await group.seedSchemaIfNeeded()
            #endif
            await group.refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await group.refresh() } }
            // Back from another device, or about to leave: bring progress up to date both ways.
            if phase == .active || phase == .background { Task { await sync.sync() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: ProgressSync.remoteChange)) { _ in
            Task { await sync.sync() }
        }
        // Publish this man's progress to his group whenever it changes.
        .onChange(of: store.snapshot) { _, _ in
            group.scheduleMemberSync(from: store)
            sync.scheduleSync()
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
    let store = ProgressStore.preview
    ContentView()
        .environmentObject(store)
        .environmentObject(GroupStore.shared)
        .environmentObject(ProgressSync(store: store))
}
