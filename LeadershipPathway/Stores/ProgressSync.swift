import CloudKit
import Foundation

/// Keeps readings, notes and memory work the same on every iPhone and iPad signed in to the same
/// iCloud account, so nothing is lost when someone changes or switches devices.
///
/// Progress is a single record in its own zone of the user's private iCloud database, which only
/// they can see. Each device remembers the version it last synced, so a sync can tell what changed
/// here from what changed elsewhere and merge the two instead of overwriting either.
@MainActor
final class ProgressSync: ObservableObject {
    enum Status: Equatable {
        case idle
        case syncing
        case synced(Date)
        case noAccount
        case failed(String)
        case off
    }

    /// The Settings switch. On by default; when off, progress stays on this device only and the
    /// copy already in iCloud is left as it is.
    static let enabledKey = "iCloudSyncEnabled"

    var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    /// Posted when iCloud reports that another device changed something.
    static let remoteChange = Notification.Name("ProgressSyncRemoteChange")

    @Published private(set) var status: Status = .idle

    private let store: ProgressStore
    private let container: CKContainer
    private let baseURL: URL
    /// The version this device and iCloud last agreed on.
    private var base: ProgressSnapshot?
    private var isSyncing = false
    private var syncAgain = false
    private var scheduled: Task<Void, Never>?

    private static let zoneID = CKRecordZone.ID(zoneName: "Progress", ownerName: CKCurrentUserDefaultName)
    private static let recordID = CKRecord.ID(recordName: "progress", zoneID: zoneID)
    private static let recordType = "Progress"
    private static let snapshotField = "snapshot"

    private enum Keys {
        static let zoneReady = "progressZoneReady"
        static let subscribed = "progressSubscribed"
    }

    init(store: ProgressStore,
         container: CKContainer = CKContainer(identifier: GroupStore.containerID),
         baseURL: URL = ProgressSync.defaultBaseURL) {
        self.store = store
        self.container = container
        self.baseURL = baseURL
        if let data = try? Data(contentsOf: baseURL) {
            base = try? JSONDecoder().decode(ProgressSnapshot.self, from: data)
        }
    }

    nonisolated static var defaultBaseURL: URL {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return directory.appendingPathComponent("progress-synced.json")
    }

    // MARK: - Syncing

    /// Syncs shortly after the last change here, so a burst of taps goes up as one save.
    func scheduleSync() {
        guard isEnabled, store.snapshot != base else { return }
        scheduled?.cancel()
        scheduled = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await self?.sync()
        }
    }

    func sync() async {
        scheduled?.cancel()
        guard isEnabled else {
            status = .off
            return
        }
        if isSyncing {
            syncAgain = true
            return
        }
        isSyncing = true
        defer { isSyncing = false }
        repeat {
            syncAgain = false
            await syncOnce()
        } while syncAgain
    }

    private func syncOnce() async {
        status = .syncing
        do {
            guard try await container.accountStatus() == .available else {
                status = .noAccount
                return
            }
            let database = container.privateCloudDatabase
            try await prepare(database)
            // Another device can save between our fetch and our save; then fetch and merge again.
            for _ in 0..<3 {
                let record = try await fetchRecord(from: database)
                let remote = record.flatMap(Self.snapshot(in:))
                let local = store.snapshot
                let merged = remote.map {
                    store.normalized(.merge(base: base ?? ProgressSnapshot(), local: local, remote: $0))
                } ?? local
                store.replaceSnapshot(merged)

                if merged != remote {
                    let toSave = record ?? CKRecord(recordType: Self.recordType, recordID: Self.recordID)
                    toSave[Self.snapshotField] = try JSONEncoder().encode(merged)
                    do {
                        let results = try await database.modifyRecords(saving: [toSave], deleting: [],
                                                                       savePolicy: .ifServerRecordUnchanged)
                        _ = try results.saveResults[Self.recordID]?.get()
                    } catch let error as CKError where error.code == .serverRecordChanged {
                        continue
                    }
                }
                saveBase(merged)
                status = .synced(Date())
                return
            }
            status = .failed("Another device is saving at the same moment. It will try again shortly.")
        } catch {
            status = .failed(Self.describe(error))
        }
    }

    private func fetchRecord(from database: CKDatabase) async throws -> CKRecord? {
        do {
            return try await database.record(for: Self.recordID)
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
            // A different iCloud account, or the user cleared the app's iCloud data.
            UserDefaults.standard.set(false, forKey: Keys.zoneReady)
            try await prepare(database)
            return nil
        }
    }

    /// Creates the progress zone, and asks iCloud to wake the app when another device changes it.
    private func prepare(_ database: CKDatabase) async throws {
        if !UserDefaults.standard.bool(forKey: Keys.zoneReady) {
            _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: Self.zoneID)], deleting: [])
            UserDefaults.standard.set(true, forKey: Keys.zoneReady)
        }
        if !UserDefaults.standard.bool(forKey: Keys.subscribed) {
            let subscription = CKDatabaseSubscription(subscriptionID: "progress-private")
            let info = CKSubscription.NotificationInfo()
            info.shouldSendContentAvailable = true
            subscription.notificationInfo = info
            do {
                _ = try await database.save(subscription)
                UserDefaults.standard.set(true, forKey: Keys.subscribed)
            } catch {
                // Not fatal: progress still syncs whenever the app opens.
            }
        }
    }

    private static func snapshot(in record: CKRecord) -> ProgressSnapshot? {
        guard let data = record[snapshotField] as? Data else { return nil }
        return try? JSONDecoder().decode(ProgressSnapshot.self, from: data)
    }

    private func saveBase(_ snapshot: ProgressSnapshot) {
        base = snapshot
        do {
            try FileManager.default.createDirectory(at: baseURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(snapshot).write(to: baseURL, options: .atomic)
        } catch {
            print("Failed to save sync base: \(error)")
        }
    }

    // MARK: - Status

    var statusText: String {
        switch status {
        case .idle: "Waiting to sync"
        case .syncing: "Syncing…"
        case .synced: "Up to date"
        case .noAccount: "Not signed in to iCloud"
        case .failed: "Not synced"
        case .off: "Off"
        }
    }

    var statusDetail: String? {
        switch status {
        case .noAccount: "Sign in to iCloud in the Settings app to keep your progress on all your devices."
        case .failed(let message): message
        case .off: "Your progress stays on this device only. Turn on iCloud sync to keep it when you change or add a device."
        default: nil
        }
    }

    private static func describe(_ error: Error) -> String {
        if let ckError = error as? CKError {
            switch ckError.code {
            case .quotaExceeded:
                return "Your iCloud storage is full. Free up some space in Settings › your name › iCloud."
            case .notAuthenticated:
                return "Sign in to iCloud in the Settings app to keep your progress on all your devices."
            case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited:
                return "You're offline. Your progress is safe here and will sync when you're back online."
            default:
                break
            }
        }
        return "Your progress is safe on this device and will sync later. (\(error.localizedDescription))"
    }
}
