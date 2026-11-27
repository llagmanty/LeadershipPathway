import CloudKit
import Foundation

/// Record types stored in a group's shared iCloud zone. Every member can read and write the zone;
/// each man writes only his own `Member` and `Reflection` records, and the leader writes the
/// group settings, prompts and nudges.
enum GroupRecordType {
    static let group = "StudyGroup"
    static let member = "Member"
    static let reflection = "Reflection"
    static let prompt = "Prompt"
    static let nudge = "Nudge"
}

/// The group itself: its name, the shared start date and who leads it.
struct StudyGroupInfo: Equatable {
    var name: String
    var startDate: Date?
    var leaderID: String
    var leaderName: String

    static let recordName = "group"

    init(name: String, startDate: Date?, leaderID: String, leaderName: String) {
        self.name = name
        self.startDate = startDate
        self.leaderID = leaderID
        self.leaderName = leaderName
    }

    init?(record: CKRecord) {
        guard let name = record["name"] as? String, let leaderID = record["leaderID"] as? String else { return nil }
        self.name = name
        startDate = record["startDate"] as? Date
        self.leaderID = leaderID
        leaderName = record["leaderName"] as? String ?? ""
    }

    func record(in zoneID: CKRecordZone.ID) -> CKRecord {
        let record = CKRecord(recordType: GroupRecordType.group, recordID: CKRecord.ID(recordName: Self.recordName, zoneID: zoneID))
        record["name"] = name
        record["startDate"] = startDate
        record["leaderID"] = leaderID
        record["leaderName"] = leaderName
        return record
    }
}

/// One man's progress as the rest of the group sees it.
struct GroupMember: Identifiable, Equatable {
    var id: String          // iCloud user record name
    var name: String
    var completedDays: Int
    var completedDayKeys: [String]
    var currentStreak: Int
    var lastReadAt: Date?
    var nextDayKey: String?
    var updatedAt: Date

    static func recordName(for id: String) -> String { "member-\(id)" }

    init(id: String, name: String, completedDays: Int, completedDayKeys: [String], currentStreak: Int,
         lastReadAt: Date?, nextDayKey: String?, updatedAt: Date) {
        self.id = id
        self.name = name
        self.completedDays = completedDays
        self.completedDayKeys = completedDayKeys
        self.currentStreak = currentStreak
        self.lastReadAt = lastReadAt
        self.nextDayKey = nextDayKey
        self.updatedAt = updatedAt
    }

    init?(record: CKRecord) {
        guard let id = record["memberID"] as? String else { return nil }
        self.id = id
        name = record["name"] as? String ?? "Member"
        completedDays = record["completedDays"] as? Int ?? 0
        completedDayKeys = record["completedDayKeys"] as? [String] ?? []
        currentStreak = record["currentStreak"] as? Int ?? 0
        lastReadAt = record["lastReadAt"] as? Date
        nextDayKey = record["nextDayKey"] as? String
        updatedAt = record["updatedAt"] as? Date ?? record.modificationDate ?? .distantPast
    }

    func record(in zoneID: CKRecordZone.ID) -> CKRecord {
        let record = CKRecord(recordType: GroupRecordType.member,
                              recordID: CKRecord.ID(recordName: Self.recordName(for: id), zoneID: zoneID))
        record["memberID"] = id
        record["name"] = name
        record["completedDays"] = completedDays
        record["completedDayKeys"] = completedDayKeys.isEmpty ? nil : completedDayKeys
        record["currentStreak"] = currentStreak
        record["lastReadAt"] = lastReadAt
        record["nextDayKey"] = nextDayKey
        record["updatedAt"] = updatedAt
        return record
    }
}

/// A note a man chose to share with the group for one reading day.
struct SharedReflection: Identifiable, Equatable {
    var authorID: String
    var authorName: String
    var dayKey: String
    var text: String
    var updatedAt: Date

    var id: String { Self.recordName(authorID: authorID, dayKey: dayKey) }

    static func recordName(authorID: String, dayKey: String) -> String { "reflection-\(authorID)-\(dayKey)" }

    init(authorID: String, authorName: String, dayKey: String, text: String, updatedAt: Date) {
        self.authorID = authorID
        self.authorName = authorName
        self.dayKey = dayKey
        self.text = text
        self.updatedAt = updatedAt
    }

    init?(record: CKRecord) {
        guard let authorID = record["authorID"] as? String,
              let dayKey = record["dayKey"] as? String,
              let text = record["text"] as? String else { return nil }
        self.authorID = authorID
        authorName = record["authorName"] as? String ?? "Member"
        self.dayKey = dayKey
        self.text = text
        updatedAt = record["updatedAt"] as? Date ?? record.modificationDate ?? .distantPast
    }

    func record(in zoneID: CKRecordZone.ID) -> CKRecord {
        let record = CKRecord(recordType: GroupRecordType.reflection, recordID: CKRecord.ID(recordName: id, zoneID: zoneID))
        record["authorID"] = authorID
        record["authorName"] = authorName
        record["dayKey"] = dayKey
        record["text"] = text
        record["updatedAt"] = updatedAt
        return record
    }
}

/// The leader's discussion question for one week of the plan.
struct WeeklyPrompt: Identifiable, Equatable {
    var week: Int
    var text: String
    var updatedAt: Date

    var id: Int { week }

    static func recordName(week: Int) -> String { "prompt-w\(week)" }

    init(week: Int, text: String, updatedAt: Date) {
        self.week = week
        self.text = text
        self.updatedAt = updatedAt
    }

    init?(record: CKRecord) {
        guard let week = record["week"] as? Int, let text = record["text"] as? String else { return nil }
        self.week = week
        self.text = text
        updatedAt = record["updatedAt"] as? Date ?? record.modificationDate ?? .distantPast
    }

    func record(in zoneID: CKRecordZone.ID) -> CKRecord {
        let record = CKRecord(recordType: GroupRecordType.prompt,
                              recordID: CKRecord.ID(recordName: Self.recordName(week: week), zoneID: zoneID))
        record["week"] = week
        record["text"] = text
        record["updatedAt"] = updatedAt
        return record
    }
}

/// A gentle reminder from the leader to one member.
struct Nudge: Identifiable, Equatable {
    var id: String
    var toID: String
    var fromName: String
    var message: String
    var createdAt: Date

    init(id: String = "nudge-\(UUID().uuidString)", toID: String, fromName: String, message: String, createdAt: Date) {
        self.id = id
        self.toID = toID
        self.fromName = fromName
        self.message = message
        self.createdAt = createdAt
    }

    init?(record: CKRecord) {
        guard let toID = record["toID"] as? String, let message = record["message"] as? String else { return nil }
        id = record.recordID.recordName
        self.toID = toID
        fromName = record["fromName"] as? String ?? "Your group leader"
        self.message = message
        createdAt = record["createdAt"] as? Date ?? record.creationDate ?? .distantPast
    }

    func record(in zoneID: CKRecordZone.ID) -> CKRecord {
        let record = CKRecord(recordType: GroupRecordType.nudge, recordID: CKRecord.ID(recordName: id, zoneID: zoneID))
        record["toID"] = toID
        record["fromName"] = fromName
        record["message"] = message
        record["createdAt"] = createdAt
        return record
    }
}

/// Which zone this phone's group lives in, saved on the device.
struct GroupMembership: Codable, Equatable {
    var zoneName: String
    var ownerName: String
    var isOwner: Bool
    var shareURL: URL?

    var zoneID: CKRecordZone.ID { CKRecordZone.ID(zoneName: zoneName, ownerName: ownerName) }
}
