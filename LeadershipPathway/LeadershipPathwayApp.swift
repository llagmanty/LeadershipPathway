import CloudKit
import SwiftUI
import UIKit

@main
struct LeadershipPathwayApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store: ProgressStore
    @StateObject private var sync: ProgressSync
    @StateObject private var group = GroupStore.shared
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.light

    init() {
        let store = ProgressStore(plan: .bundled, course: .bundled)
        _store = StateObject(wrappedValue: store)
        _sync = StateObject(wrappedValue: ProgressSync(store: store))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(group)
                .environmentObject(sync)
                .preferredColorScheme(appearance.colorScheme)
        }
    }
}

/// Accepts group invite links and refreshes the group when iCloud reports a change.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        application.registerForRemoteNotifications()
        return true
    }

    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }

    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        Task { @MainActor in
            NotificationCenter.default.post(name: ProgressSync.remoteChange, object: nil)
            await GroupStore.shared.refresh()
            completionHandler(.newData)
        }
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        // The app was launched by tapping a group invite link.
        if let metadata = connectionOptions.cloudKitShareMetadata {
            Task { @MainActor in await GroupStore.shared.accept(metadata) }
        }
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        Task { @MainActor in await GroupStore.shared.accept(metadata) }
    }
}
