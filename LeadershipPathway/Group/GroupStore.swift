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
    static let containerID = "iCloud.com.miguelserna.leadershippathway"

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

    /// The plan week the group is on, from the group's start date (five reading days a week).
    func groupWeek(totalWeeks: Int, now: Date = Date()) -> Int? {
        guard let start = group?.startDate else { return nil }
        let calendar = Calendar.current
        let elapsed = calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: now)).day ?? 0
        return min(max(elapsed / 7 + 1, 1), totalWeeks)
    }

    /// Reading days a member should have finished by today, matching the app's own schedule maths.
    func expectedDays(totalDays: Int, now: Date = Date()) -> Int? {
        guard let start = group?.startDate else { return nil }
        let calendar = Calendar.current
        let elapsed = calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: now)).day ?? 0
        guard elapsed >= 0 else { return 0 }
        return min((elapsed / 7) * 5 + min(elapsed % 7 + 1, 5), totalDays)
    }

    func status(of member: GroupMember, totalDays: Int) -> ScheduleStatus {
        guard let expected = expectedDays(totalDays: totalDays) else { return .notStarted }
        let difference = member.completedDays - expected
        if difference > 0 { return .ahead(difference) }
        if difference < 0 { return .behind(-difference) }
        return .onTrack
    }

    // MARK: - Creating and joining

    func createGroup(name: String, yourName: String, startDate: Date?, progress: ProgressStore) async throws {
        try await requireAccount()
        let me = try await currentUserID()
        myName = yourName

        let zoneID = CKRecordZone.ID(zoneName: "Group-\(UUID().uuidString)", ownerName: CKCurrentUserDefaultName)
        _ = try await container.privateCloudDatabase.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])

        let share = CKShare(recordZoneID: zoneID)
        share[CKShare.SystemFieldKey.title] = name
        share.publicPermission = .readWrite

        let info = StudyGroupInfo(name: name, startDate: startDate.map { Calendar.current.startOfDay(for: $0) },
                                  leaderID: me, leaderName: yourName)
        let member = makeMember(from: progress, id: me)
        let results = try await container.privateCloudDatabase.modifyRecords(
            saving: [share, info.record(in: zoneID), member.record(in: zoneID)], deleting: [])
        var url: URL?
        for (_, result) in results.saveResults {
            let record = try result.get()
            if let saved = record as? CKShare { url = saved.url }
        }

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
            errorMessage = "Couldn't join the group: \(error.localizedDescription)"
        }
    }

    /// Leaves the current group and joins the one from a pending invite.
    func switchToPendingInvite() async {
        guard let invite = pendingInvite else { return }
        pendingInvite = nil
        await leaveGroup()
        await accept(invite)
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
            errorMessage = "Couldn't update the group: \(error.localizedDescription)"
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
            _ = try await database.modifyRecords(saving: [member.record(in: membership.zoneID)], deleting: [],
                                                 savePolicy: .changedKeys)
            lastSyncedMember = member
            if let index = members.firstIndex(where: { $0.id == me }) { members[index] = member } else { members.append(member) }
        } catch {
            errorMessage = "Couldn't share your progress: \(error.localizedDescription)"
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
            _ = try await database.modifyRecords(saving: [reflection.record(in: membership.zoneID)], deleting: [],
                                                 savePolicy: .changedKeys)
            reflections.removeAll { $0.id == reflection.id }
            reflections.insert(reflection, at: 0)
        } catch {
            errorMessage = "Couldn't share your reflection: \(error.localizedDescription)"
        }
    }

    func unshareReflection(dayKey: String) async {
        guard let membership else { return }
        do {
            let me = try await currentUserID()
            let name = SharedReflection.recordName(authorID: me, dayKey: dayKey)
            _ = try await database.modifyRecords(saving: [], deleting: [CKRecord.ID(recordName: name, zoneID: membership.zoneID)])
            reflections.removeAll { $0.id == name }
        } catch {
            errorMessage = "Couldn't remove your reflection: \(error.localizedDescription)"
        }
    }

    // MARK: - Leader tools

    func setStartDate(_ date: Date?) async {
        guard let membership, var info = group, isLeader else { return }
        info.startDate = date.map { Calendar.current.startOfDay(for: $0) }
        do {
            _ = try await database.modifyRecords(saving: [info.record(in: membership.zoneID)], deleting: [],
                                                 savePolicy: .changedKeys)
            group = info
        } catch {
            errorMessage = "Couldn't change the start date: \(error.localizedDescription)"
        }
    }

    func setPrompt(_ text: String, week: Int) async {
        guard let membership, isLeader else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if trimmed.isEmpty {
                _ = try await database.modifyRecords(saving: [], deleting: [
                    CKRecord.ID(recordName: WeeklyPrompt.recordName(week: week), zoneID: membership.zoneID)])
                prompts[week] = nil
            } else {
                let prompt = WeeklyPrompt(week: week, text: trimmed, updatedAt: Date())
                _ = try await database.modifyRecords(saving: [prompt.record(in: membership.zoneID)], deleting: [],
                                                     savePolicy: .changedKeys)
                prompts[week] = prompt
            }
        } catch {
            errorMessage = "Couldn't save the question: \(error.localizedDescription)"
        }
    }

    func sendNudge(to member: GroupMember, message: String) async -> Bool {
        guard let membership, isLeader else { return false }
        let nudge = Nudge(toID: member.id, fromName: myName.isEmpty ? "Your group leader" : myName,
                          message: message, createdAt: Date())
        do {
            _ = try await database.modifyRecords(saving: [nudge.record(in: membership.zoneID)], deleting: [])
            return true
        } catch {
            errorMessage = "Couldn't send the nudge: \(error.localizedDescription)"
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
            errorMessage = "Couldn't leave the group: \(error.localizedDescription)"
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

    private func saveMembership() {
        if let membership, let data = try? JSONEncoder().encode(membership) {
            UserDefaults.standard.set(data, forKey: Keys.membership)
        } else {
            UserDefaults.standard.removeObject(forKey: Keys.membership)
        }
    }
}
