import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: ProgressStore
    @EnvironmentObject private var group: GroupStore
    @EnvironmentObject private var sync: ProgressSync
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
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
            // A new device: find the group in iCloud before refreshing it.
            await group.restoreMembershipIfNeeded()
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
    /// The five sections. On iPhone the system tab bar sits at the bottom. iPadOS puts its tab bar
    /// at the top, so on wide screens the system bar is hidden and the same five tabs float in a
    /// bar at the bottom instead, within easy reach of the thumbs, as on iPhone.
    @ViewBuilder
    private var tabs: some View {
        let wide = sizeClass == .regular
        if #available(iOS 18.0, *) {
            TabView(selection: $selection) {
                Tab("Today", systemImage: AppTab.today.symbol, value: AppTab.today) {
                    TodayView()
                        .toolbar(wide ? .hidden : .automatic, for: .tabBar)
                        .bottomTabBar(selection: $selection, visible: wide)
                }
                Tab("Plan", systemImage: AppTab.plan.symbol, value: AppTab.plan) {
                    PlanView()
                        .toolbar(wide ? .hidden : .automatic, for: .tabBar)
                        .bottomTabBar(selection: $selection, visible: wide)
                }
                Tab("Group", systemImage: AppTab.group.symbol, value: AppTab.group) {
                    GroupView()
                        .toolbar(wide ? .hidden : .automatic, for: .tabBar)
                        .bottomTabBar(selection: $selection, visible: wide)
                }
                Tab("Progress", systemImage: AppTab.progress.symbol, value: AppTab.progress) {
                    StatsView()
                        .toolbar(wide ? .hidden : .automatic, for: .tabBar)
                        .bottomTabBar(selection: $selection, visible: wide)
                }
                Tab("Settings", systemImage: AppTab.settings.symbol, value: AppTab.settings) {
                    SettingsView()
                        .toolbar(wide ? .hidden : .automatic, for: .tabBar)
                        .bottomTabBar(selection: $selection, visible: wide)
                }
            }
            .tabViewStyle(.tabBarOnly)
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
    var symbol: String {
        switch self {
        case .today: "sun.max.fill"
        case .plan: "list.bullet.rectangle"
        case .group: "person.3.fill"
        case .progress: "chart.bar.fill"
        case .settings: "gearshape.fill"
        }
    }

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

// MARK: - Bottom tab bar on wide screens

private extension View {
    /// Pins the floating tab bar to the bottom of a tab. On iOS 26 and later it's a safe-area bar:
    /// content is inset so nothing ends behind it, and scrolling content fades into Apple's soft
    /// scroll edge blur beneath it, as under the iPhone tab bar. Earlier systems reserve the space
    /// and float the bar over it. Always applied, with the bar shown or not, so resizing doesn't
    /// reset the tabs.
    @ViewBuilder
    func bottomTabBar(selection: Binding<ContentView.AppTab>, visible: Bool) -> some View {
        let inset = visible ? FloatingTabBar.reservedHeight : 0
        if #available(iOS 26.0, *) {
            safeAreaBar(edge: .bottom, spacing: 0) {
                if visible { FloatingTabBar(selection: selection) }
            }
            .environment(\.floatingTabBarInset, inset)
        } else {
            safeAreaPadding(.bottom, inset)
                .environment(\.floatingTabBarInset, inset)
                .overlay(alignment: .bottom) {
                    if visible { FloatingTabBar(selection: selection) }
                }
        }
    }
}

/// The five tabs in a floating Liquid Glass capsule, like the iPhone tab bar. On wide screens Apple
/// shows tab icons and labels side by side, so they sit in a row here too.
private struct FloatingTabBar: View {
    @Binding var selection: ContentView.AppTab

    /// Item height (50) + capsule padding (2 × 6) + gap below (8) + room above content (8).
    static let reservedHeight: CGFloat = 78

    var body: some View {
        HStack(spacing: 2) {
            ForEach(ContentView.AppTab.allCases, id: \.self) { tab in
                let selected = selection == tab
                Button {
                    selection = tab
                } label: {
                    Label(tab.title, systemImage: tab.symbol)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(selected ? M3.primary : M3.onSurface)
                        .padding(.horizontal, 20)
                        .frame(minHeight: 50)
                        .background {
                            if selected { Capsule().fill(M3.onSurface.opacity(0.08)) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .contentShape(.hoverEffect, Capsule())
                .hoverEffect(.highlight)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }
        .padding(6)
        .floatingBarBackground()
        .padding(.bottom, 8)
    }
}

private extension View {
    @ViewBuilder
    func floatingBarBackground() -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular.interactive(), in: .capsule)
        } else {
            background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        }
    }
}
