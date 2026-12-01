import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: ProgressStore
    @EnvironmentObject private var group: GroupStore
    @EnvironmentObject private var sync: ProgressSync
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection = AppTab.today

    enum AppTab: Int, CaseIterable { case today = 1, plan, group, progress, settings }

    var body: some View {
        tabs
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

extension ContentView {
    /// The five sections. On iPadOS 18 and later the tab bar sits at the top and can turn into a
    /// sidebar (Apple's sidebar-adaptable style); on iPhone it stays at the bottom, as before.
    @ViewBuilder
    private var tabs: some View {
        if #available(iOS 18.0, *) {
            TabView(selection: $selection) {
                Tab("Today", systemImage: "sun.max.fill", value: AppTab.today) { TodayView() }
                Tab("Plan", systemImage: "list.bullet.rectangle", value: AppTab.plan) { PlanView() }
                Tab("Group", systemImage: "person.3.fill", value: AppTab.group) { GroupView() }
                Tab("Progress", systemImage: "chart.bar.fill", value: AppTab.progress) { StatsView() }
                Tab("Settings", systemImage: "gearshape.fill", value: AppTab.settings) { SettingsView() }
            }
            .tabViewStyle(.sidebarAdaptable)
            .background { tabShortcuts }
        } else {
            TabView(selection: $selection) {
                TodayView()
                    .tabItem { Label("Today", systemImage: "sun.max.fill") }
                    .tag(AppTab.today)
                PlanView()
                    .tabItem { Label("Plan", systemImage: "list.bullet.rectangle") }
                    .tag(AppTab.plan)
                GroupView()
                    .tabItem { Label("Group", systemImage: "person.3.fill") }
                    .tag(AppTab.group)
                StatsView()
                    .tabItem { Label("Progress", systemImage: "chart.bar.fill") }
                    .tag(AppTab.progress)
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                    .tag(AppTab.settings)
            }
            .background { tabShortcuts }
        }
    }

    /// ⌘1 to ⌘5 switch sections from a hardware keyboard, and appear in the ⌘ shortcut overlay.
    private var tabShortcuts: some View {
        ZStack {
            ForEach(AppTab.allCases, id: \.self) { tab in
                Button(tab.title) { selection = tab }
                    .keyboardShortcut(KeyEquivalent(Character("\(tab.rawValue)")), modifiers: .command)
            }
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }
}

extension ContentView.AppTab {
    var title: String {
        switch self {
        case .today: "Today"
        case .plan: "Plan"
        case .group: "Group"
        case .progress: "Progress"
        case .settings: "Settings"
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
