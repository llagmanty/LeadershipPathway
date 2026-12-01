import CloudKit
import Foundation
import UserNotifications

/// Keeps this phone's reading group in sync through iCloud.
///
/// The leader's group lives in its own record zone in his private iCloud database, shared as a
/// whole zone through a link that anyone can open to join with read and write access. Members
/// reach the same zone through their shared database. Every member writes his own progress record,
/// so the whole group can see who has read and how far each man has got.
@MainActor
final class GroupStore: ObservableObject {
    static let shared = GroupStore()
    nonisolated static let containerID = "iCloud.com.miguelserna.leadershippathway"

    let container = CKContainer(identifier: GroupStore.containerID)

    @Published private(set) var membership: GroupMembership? {
        didSet { saveMembership() }
    }
    @Published private(set) var group: StudyGroupInfo?
    @Published private(set) var members: [GroupMember] = []
    @Published private(set) var reflections: [SharedReflection] = []
    @Published private(set) var prompts: [Int: WeeklyPrompt] = [:]
    @Published private(set) var nudgesForMe: [Nudge] = []
    @Published private(set) var isRefreshing = false
    @Published var errorMessage: String?
    /// Set after joining when this phone doesn't know the man's name yet.
    @Published var needsName = false
    /// An invite that arrived while this phone is already in another group.
    @Published var pendingInvite: CKShare.Metadata?
    @Published private(set) var myID: String?

    @Published var myName: String {
        didSet { UserDefaults.standard.set(myName, forKey: Keys.name) }
    }

    private var memberSyncTask: Task<Void, Never>?
    private var lastSyncedMember: GroupMember?

    private enum Keys {
        static let membership = "groupMembership"
        static let name = "memberName"
        static let seenNudges = "seenNudgeIDs"
        static let subscribedZone = "subscribedGroupZone"
    }

    private init() {
        myName = UserDefaults.standard.string(forKey: Keys.name) ?? ""
        if let data = UserDefaults.standard.data(forKey: Keys.membership) {
            membership = try? JSONDecoder().decode(GroupMembership.self, from: data)
        }
    }

    // MARK: - State

    var isInGroup: Bool { membership != nil }
    var isLeader: Bool { membership?.isOwner == true || (group != nil && group?.leaderID == myID) }
    var shareURL: URL? { membership?.shareURL }

    private var database: CKDatabase {
        membership?.isOwner == true ? container.privateCloudDatabase : container.sharedCloudDatabase
    }

    func isShared(_ dayKey: String) -> Bool {
        guard let myID else { return false }
        return reflections.contains { $0.authorID == myID && $0.dayKey == dayKey }
    }

    func reflections(for dayKey: String) -> [SharedReflection] {
        reflections.filter { $0.dayKey == dayKey }.sorted { $0.updatedAt < $1.updatedAt }
    }

    /// The course week the group is on: the week whose homework is due next.
    var courseWeek: Int? { Course.bundled.currentWeek()?.week }

    /// On track, ahead or behind against the church's Wednesday due dates.
    func status(of member: GroupMember, plan: ReadingPlan) -> ScheduleStatus {
        ProgressStore.courseStatus(completedDays: member.completedDays, course: .bundled, plan: plan,
                                   now: Date(), calendar: .current)
    }

    // MARK: - Creating and joining

    func createGroup(name: String, yourName: String, progress: ProgressStore) async throws {
        try await requireAccount()
        let me = try await currentUserID()
        myName = yourName

        let zoneID = CKRecordZone.ID(zoneName: "Group-\(UUID().uuidString)", ownerName: CKCurrentUserDefaultName)
        _ = try await container.privateCloudDatabase.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])

        let share = CKShare(recordZoneID: zoneID)
        share[CKShare.SystemFieldKey.title] = name
        share.publicPermission = .readWrite

        let info = StudyGroupInfo(name: name, startDate: nil, leaderID: me, leaderName: yourName)
        let member = makeMember(from: progress, id: me)
        let saved = try await save([share, info.record(in: zoneID), member.record(in: zoneID)],
                                   in: container.privateCloudDatabase, policy: .ifServerRecordUnchanged)
        let url = saved.compactMap { $0 as? CKShare }.first?.url

        membership = GroupMembership(zoneName: zoneID.zoneName, ownerName: zoneID.ownerName, isOwner: true, shareURL: url)
        group = info
        lastSyncedMember = member
        await requestNotificationPermission()
        await subscribeIfNeeded()
        await refresh()
    }

    /// Called when the man taps a group invite link.
    func accept(_ metadata: CKShare.Metadata) async {
        if metadata.participantRole == .owner { return }
        let zoneID = metadata.share.recordID.zoneID
        if let membership, membership.zoneID != zoneID {
            pendingInvite = metadata
            return
        }
        do {
            _ = try await container.accept(metadata)
            membership = GroupMembership(zoneName: zoneID.zoneName, ownerName: zoneID.ownerName,
                                         isOwner: false, shareURL: metadata.share.url)
            needsName = myName.trimmingCharacters(in: .whitespaces).isEmpty
            await requestNotificationPermission()
            await subscribeIfNeeded()
            await refresh()
        } catch {
            errorMessage = "Couldn't join the group: " + describe(error)
        }
    }

    /// Leaves the current group and joins the one from a pending invite.
    func switchToPendingInvite() async {
        guard let invite = pendingInvite else { return }
        pendingInvite = nil
        await leaveGroup()
        await accept(invite)
    }

    // MARK: - New device

    /// On a new device, or after reinstalling, the group this man belongs to isn't saved locally
    /// yet. Find it in iCloud instead: a leader's group is a zone in his private database, and a
    /// member's is a zone shared with him. Also brings back his name from his member record.
    func restoreMembershipIfNeeded() async {
        guard membership == nil, (try? await container.accountStatus()) == .available else { return }
        do {
            let ownZones = try await container.privateCloudDatabase.allRecordZones()
                .filter { $0.zoneID.zoneName.hasPrefix("Group-") }
            if let zone = ownZones.first {
                let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zone.zoneID)
                let share = try? await container.privateCloudDatabase.record(for: shareID) as? CKShare
                membership = GroupMembership(zoneName: zone.zoneID.zoneName, ownerName: zone.zoneID.ownerName,
                                             isOwner: true, shareURL: share?.url)
            } else if let zone = try await container.sharedCloudDatabase.allRecordZones()
                .first(where: { $0.zoneID.zoneName.hasPrefix("Group-") }) {
                membership = GroupMembership(zoneName: zone.zoneID.zoneName, ownerName: zone.zoneID.ownerName,
                                             isOwner: false, shareURL: nil)
            }
            guard membership != nil else { return }
            await subscribeIfNeeded()
            await refresh()
            if myName.trimmingCharacters(in: .whitespaces).isEmpty,
               let me = members.first(where: { $0.id == myID }) {
                myName = me.name
            }
        } catch {
            // Not fatal: the group can still be joined again from the invite link.
        }
    }

    // MARK: - Refreshing

    func refresh() async {
        guard let membership else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            _ = try await currentUserID()
            var records: [CKRecord] = []
            var token: CKServerChangeToken?
            var moreComing = true
            while moreComing {
                let changes = try await database.recordZoneChanges(inZoneWith: membership.zoneID, since: token)
                for (_, result) in changes.modificationResultsByID {
                    if case .success(let modification) = result { records.append(modification.record) }
                }
                token = changes.changeToken
                moreComing = changes.moreComing
            }
            apply(records)
            errorMessage = nil
            deliverNewNudges()
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
            clearLocalGroup()
            errorMessage = "This group no longer exists. The leader may have deleted it."
        } catch {
            errorMessage = describe(error, context: "Couldn't update the group")
        }
    }

    private func apply(_ records: [CKRecord]) {
        var newMembers: [GroupMember] = []
        var newReflections: [SharedReflection] = []
        var newPrompts: [Int: WeeklyPrompt] = [:]
        var newNudges: [Nudge] = []
        for record in records {
            if let share = record as? CKShare {
                if let url = share.url, membership?.shareURL != url { membership?.shareURL = url }
                continue
            }
            switch record.recordType {
            case GroupRecordType.group: group = StudyGroupInfo(record: record)
            case GroupRecordType.member: if let member = GroupMember(record: record) { newMembers.append(member) }
            case GroupRecordType.reflection: if let reflection = SharedReflection(record: record) { newReflections.append(reflection) }
            case GroupRecordType.prompt: if let prompt = WeeklyPrompt(record: record) { newPrompts[prompt.week] = prompt }
            case GroupRecordType.nudge: if let nudge = Nudge(record: record) { newNudges.append(nudge) }
            default: break
            }
        }
        members = newMembers.sorted { lhs, rhs in
            lhs.completedDays != rhs.completedDays ? lhs.completedDays > rhs.completedDays : lhs.name < rhs.name
        }
        reflections = newReflections.sorted { $0.updatedAt > $1.updatedAt }
        prompts = newPrompts
        nudgesForMe = newNudges.filter { $0.toID == myID }.sorted { $0.createdAt > $1.createdAt }
        if let myID, lastSyncedMember == nil { lastSyncedMember = members.first { $0.id == myID } }
    }

    // MARK: - My progress

    /// Publishes this man's progress to the group a moment after it changes.
    func scheduleMemberSync(from progress: ProgressStore) {
        guard membership != nil, !needsName else { return }
        memberSyncTask?.cancel()
        memberSyncTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self else { return }
            await self.syncMember(from: progress)
        }
    }

    func syncMember(from progress: ProgressStore) async {
        guard let membership else { return }
        do {
            let me = try await currentUserID()
            let member = makeMember(from: progress, id: me)
            if let last = lastSyncedMember, last.name == member.name, last.completedDayKeys == member.completedDayKeys,
               last.currentStreak == member.currentStreak, last.nextDayKey == member.nextDayKey { return }
            try await save([member.record(in: membership.zoneID)])
            lastSyncedMember = member
            if let index = members.firstIndex(where: { $0.id == me }) { members[index] = member } else { members.append(member) }
        } catch {
            errorMessage = "Couldn't share your progress: " + describe(error)
        }
    }

    func setName(_ name: String, progress: ProgressStore) async {
        myName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        needsName = false
        lastSyncedMember = nil
        await syncMember(from: progress)
    }

    private func makeMember(from progress: ProgressStore, id: String) -> GroupMember {
        let dates = progress.snapshot.dayCompletionDates
        return GroupMember(id: id, name: myName.isEmpty ? "Member" : myName,
                           completedDays: progress.completedDays,
                           completedDayKeys: dates.keys.sorted(),
                           currentStreak: progress.currentStreak,
                           lastReadAt: dates.values.max(),
                           nextDayKey: progress.nextDay?.id.key,
                           updatedAt: Date())
    }

    // MARK: - Reflections

    func shareReflection(dayKey: String, text: String) async {
        guard let membership else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let me = try await currentUserID()
            if trimmed.isEmpty {
                await unshareReflection(dayKey: dayKey)
                return
            }
            let reflection = SharedReflection(authorID: me, authorName: myName.isEmpty ? "Member" : myName,
                                              dayKey: dayKey, text: trimmed, updatedAt: Date())
            try await save([reflection.record(in: membership.zoneID)])
            reflections.removeAll { $0.id == reflection.id }
            reflections.insert(reflection, at: 0)
        } catch {
            errorMessage = "Couldn't share your reflection: " + describe(error)
        }
    }

    func unshareReflection(dayKey: String) async {
        guard let membership else { return }
        do {
            let me = try await currentUserID()
            let name = SharedReflection.recordName(authorID: me, dayKey: dayKey)
            try await delete([CKRecord.ID(recordName: name, zoneID: membership.zoneID)])
            reflections.removeAll { $0.id == name }
        } catch {
            errorMessage = "Couldn't remove your reflection: " + describe(error)
        }
    }

    // MARK: - Leader tools

    func setPrompt(_ text: String, week: Int) async {
        guard let membership, isLeader else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if trimmed.isEmpty {
                try await delete([CKRecord.ID(recordName: WeeklyPrompt.recordName(week: week), zoneID: membership.zoneID)])
                prompts[week] = nil
            } else {
                let prompt = WeeklyPrompt(week: week, text: trimmed, updatedAt: Date())
                try await save([prompt.record(in: membership.zoneID)])
                prompts[week] = prompt
            }
        } catch {
            errorMessage = "Couldn't save the question: " + describe(error)
        }
    }

    func sendNudge(to member: GroupMember, message: String) async -> Bool {
        guard let membership, isLeader else { return false }
        let nudge = Nudge(toID: member.id, fromName: myName.isEmpty ? "Your group leader" : myName,
                          message: message, createdAt: Date())
        do {
            try await save([nudge.record(in: membership.zoneID)])
            return true
        } catch {
            errorMessage = "Couldn't send the nudge: " + describe(error)
            return false
        }
    }

    func dismiss(_ nudge: Nudge) async {
        nudgesForMe.removeAll { $0.id == nudge.id }
        guard let membership else { return }
        _ = try? await database.modifyRecords(saving: [], deleting: [CKRecord.ID(recordName: nudge.id, zoneID: membership.zoneID)])
    }

    /// Shows a notification for each nudge addressed to this man that he hasn't seen yet.
    private func deliverNewNudges() {
        var seen = Set(UserDefaults.standard.stringArray(forKey: Keys.seenNudges) ?? [])
        let fresh = nudgesForMe.filter { !seen.contains($0.id) }
        guard !fresh.isEmpty else { return }
        for nudge in fresh {
            let content = UNMutableNotificationContent()
            content.title = "\(nudge.fromName) sent you a nudge"
            content.body = nudge.message
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: nudge.id, content: content, trigger: nil))
            seen.insert(nudge.id)
        }
        UserDefaults.standard.set(Array(seen), forKey: Keys.seenNudges)
    }

    // MARK: - Leaving

    /// Members leave the group; the leader deletes it for everyone.
    func leaveGroup() async {
        guard let membership else { return }
        do {
            if membership.isOwner {
                _ = try await container.privateCloudDatabase.modifyRecordZones(saving: [], deleting: [membership.zoneID])
            } else {
                if let me = myID {
                    let mine = [CKRecord.ID(recordName: GroupMember.recordName(for: me), zoneID: membership.zoneID)]
                        + reflections.filter { $0.authorID == me }.map { CKRecord.ID(recordName: $0.id, zoneID: membership.zoneID) }
                    _ = try? await database.modifyRecords(saving: [], deleting: mine)
                }
                _ = try await container.sharedCloudDatabase.modifyRecordZones(saving: [], deleting: [membership.zoneID])
            }
            clearLocalGroup()
        } catch {
            errorMessage = "Couldn't leave the group: " + describe(error)
        }
    }

    private func clearLocalGroup() {
        membership = nil
        group = nil
        members = []
        reflections = []
        prompts = [:]
        nudgesForMe = []
        lastSyncedMember = nil
        needsName = false
        UserDefaults.standard.removeObject(forKey: Keys.subscribedZone)
    }

    // MARK: - Saving

    /// Saves records and reports the first record that failed. CloudKit reports most problems,
    /// such as a full iCloud, per record rather than for the whole request.
    @discardableResult
    private func save(_ records: [CKRecord], in database: CKDatabase? = nil,
                      policy: CKModifyRecordsOperation.RecordSavePolicy = .changedKeys) async throws -> [CKRecord] {
        let results = try await (database ?? self.database).modifyRecords(saving: records, deleting: [], savePolicy: policy)
        return try results.saveResults.values.map { try $0.get() }
    }

    private func delete(_ ids: [CKRecord.ID]) async throws {
        let results = try await database.modifyRecords(saving: [], deleting: ids)
        for result in results.deleteResults.values {
            do { try result.get() } catch let error as CKError where error.code == .unknownItem { continue }
        }
    }

    /// Plain-language reasons for the errors men are most likely to see.
    func describe(_ error: Error, context: String? = nil) -> String {
        if let ckError = error as? CKError {
            switch ckError.code {
            case .quotaExceeded:
                return membership?.isOwner == true
                    ? "Your iCloud storage is full, so the group can't sync. Free up some space in Settings › your name › iCloud."
                    : "Your group leader's iCloud storage is full, so the group can't sync until he frees up some space."
            case .notAuthenticated:
                return "Sign in to iCloud in the Settings app to use the group."
            case .networkUnavailable, .networkFailure:
                return "You're offline. The group will update when you're back online."
            case .partialFailure:
                if let first = ckError.partialErrorsByItemID?.values.first { return describe(first, context: context) }
            default:
                break
            }
        }
        return context.map { "\($0): \(error.localizedDescription)" } ?? error.localizedDescription
    }

    // MARK: - Plumbing

    private func currentUserID() async throws -> String {
        if let myID { return myID }
        let id = try await container.userRecordID().recordName
        myID = id
        return id
    }

    private func requireAccount() async throws {
        let status = try await container.accountStatus()
        guard status == .available else {
            throw NSError(domain: "LeadershipPathway", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Sign in to iCloud in the Settings app to use groups."])
        }
    }

    /// Asks iCloud to wake the app quietly when anything in the group changes.
    func subscribeIfNeeded() async {
        guard let membership, UserDefaults.standard.string(forKey: Keys.subscribedZone) != membership.zoneName else { return }
        let subscription = CKDatabaseSubscription(subscriptionID: membership.isOwner ? "group-private" : "group-shared")
        let info = CKSubscription.NotificationInfo()
        info.shouldSendContentAvailable = true
        subscription.notificationInfo = info
        do {
            _ = try await database.save(subscription)
            UserDefaults.standard.set(membership.zoneName, forKey: Keys.subscribedZone)
        } catch {
            // Not fatal: the group still refreshes when the app opens.
        }
    }

    private func requestNotificationPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
    }

    #if DEBUG
    /// Debug builds on a real iPhone: create one record of every group type in a throwaway zone and
    /// delete it again. That makes CloudKit build the full structure in Development, ready to deploy
    /// to Production before TestFlight. Runs once per install.
    func seedSchemaIfNeeded() async {
        let key = "groupSchemaSeeded-v1"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        do {
            try await requireAccount()
            let zoneID = CKRecordZone.ID(zoneName: "SchemaSeed-\(UUID().uuidString)", ownerName: CKCurrentUserDefaultName)
            let db = container.privateCloudDatabase
            _ = try await db.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])
            let share = CKShare(recordZoneID: zoneID)
            share.publicPermission = .readWrite
            let now = Date()
            let records: [CKRecord] = [
                share,
                StudyGroupInfo(name: "Seed", startDate: now, leaderID: "seed", leaderName: "Seed").record(in: zoneID),
                GroupMember(id: "seed", name: "Seed", completedDays: 1, completedDayKeys: ["w1d1"], currentStreak: 1,
                            lastReadAt: now, nextDayKey: "w1d2", updatedAt: now).record(in: zoneID),
                SharedReflection(authorID: "seed", authorName: "Seed", dayKey: "w1d1", text: "Seed", updatedAt: now).record(in: zoneID),
                WeeklyPrompt(week: 1, text: "Seed", updatedAt: now).record(in: zoneID),
                Nudge(toID: "seed", fromName: "Seed", message: "Seed", createdAt: now).record(in: zoneID),
            ]
            try await save(records, in: db, policy: .ifServerRecordUnchanged)
            _ = try await db.modifyRecordZones(saving: [], deleting: [zoneID])
            UserDefaults.standard.set(true, forKey: key)
            print("Group schema seeded in CloudKit Development")
        } catch {
            print("Group schema seeding failed: \(error)")
        }
    }
    #endif

    private func saveMembership() {
        if let membership, let data = try? JSONEncoder().encode(membership) {
            UserDefaults.standard.set(data, forKey: Keys.membership)
        } else {
            UserDefaults.standard.removeObject(forKey: Keys.membership)
        }
    }
}
