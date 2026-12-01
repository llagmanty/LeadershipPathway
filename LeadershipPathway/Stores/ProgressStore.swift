import Foundation

/// Everything the user has done, persisted as a single JSON file.
struct ProgressSnapshot: Codable, Equatable {
    var completedPassages: Set<String> = []
    /// Day key ("w3d2") → when the last passage of that day was checked off.
    var dayCompletionDates: [String: Date] = [:]
    var notes: [String: String] = [:]
    var startDate: Date?
    /// Calendar day ("2026-12-01") → the course week whose memory work was practised that day.
    var memoryPracticeDays: [String: Int] = [:]
    /// Course week → best memory test score, 0–100.
    var memoryBestScores: [Int: Int] = [:]
    /// Course weeks whose Knowing God chapter is read.
    var knowingGodRead: Set<Int> = []

    init(startDate: Date? = nil) {
        self.startDate = startDate
    }

    // Files saved before memory work existed don't have the newer keys.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        completedPassages = try container.decodeIfPresent(Set<String>.self, forKey: .completedPassages) ?? []
        dayCompletionDates = try container.decodeIfPresent([String: Date].self, forKey: .dayCompletionDates) ?? [:]
        notes = try container.decodeIfPresent([String: String].self, forKey: .notes) ?? [:]
        startDate = try container.decodeIfPresent(Date.self, forKey: .startDate)
        memoryPracticeDays = try container.decodeIfPresent([String: Int].self, forKey: .memoryPracticeDays) ?? [:]
        memoryBestScores = try container.decodeIfPresent([Int: Int].self, forKey: .memoryBestScores) ?? [:]
        knowingGodRead = try container.decodeIfPresent(Set<Int>.self, forKey: .knowingGodRead) ?? []
    }
}

/// Where the reader stands relative to a five-sessions-per-week pace from their start date.
enum ScheduleStatus: Equatable {
    case notStarted
    case onTrack
    case ahead(Int)
    case behind(Int)
}

@MainActor
final class ProgressStore: ObservableObject {
    let plan: ReadingPlan
    /// The church course calendar. When set, "on track" follows its Wednesday due dates;
    /// without it the app falls back to five reading days a week from a personal start date.
    let course: Course?

    @Published private(set) var snapshot: ProgressSnapshot {
        didSet { save() }
    }

    private let storageURL: URL
    private let calendar: Calendar
    private let now: () -> Date

    init(
        plan: ReadingPlan,
        course: Course? = nil,
        storageURL: URL = ProgressStore.defaultStorageURL,
        calendar: Calendar = .current,
        now: @escaping () -> Date = { Date() }
    ) {
        self.plan = plan
        self.course = course
        self.storageURL = storageURL
        self.calendar = calendar
        self.now = now
        if let data = try? Data(contentsOf: storageURL),
           let saved = try? JSONDecoder().decode(ProgressSnapshot.self, from: data) {
            snapshot = saved
        } else {
            snapshot = ProgressSnapshot()
        }
    }

    nonisolated static var defaultStorageURL: URL {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return directory.appendingPathComponent("progress.json")
    }

    // MARK: - Passages and days

    func isComplete(_ day: ReadingDay, passage index: Int) -> Bool {
        snapshot.completedPassages.contains(day.passageKey(index))
    }

    func togglePassage(_ day: ReadingDay, index: Int) {
        setPassage(day, index: index, complete: !isComplete(day, passage: index))
    }

    func setPassage(_ day: ReadingDay, index: Int, complete: Bool) {
        var updated = snapshot
        if complete {
            updated.completedPassages.insert(day.passageKey(index))
        } else {
            updated.completedPassages.remove(day.passageKey(index))
        }
        updateDayCompletion(day, in: &updated)
        snapshot = updated
    }

    func setDay(_ day: ReadingDay, complete: Bool) {
        var updated = snapshot
        for index in day.passages.indices {
            if complete {
                updated.completedPassages.insert(day.passageKey(index))
            } else {
                updated.completedPassages.remove(day.passageKey(index))
            }
        }
        updateDayCompletion(day, in: &updated)
        snapshot = updated
    }

    func isComplete(_ day: ReadingDay) -> Bool {
        snapshot.dayCompletionDates[day.id.key] != nil
    }

    func completionDate(of day: ReadingDay) -> Date? {
        snapshot.dayCompletionDates[day.id.key]
    }

    func completedPassageCount(_ day: ReadingDay) -> Int {
        day.passages.indices.filter { isComplete(day, passage: $0) }.count
    }

    func dayFraction(_ day: ReadingDay) -> Double {
        guard !day.passages.isEmpty else { return 0 }
        return Double(completedPassageCount(day)) / Double(day.passages.count)
    }

    private func updateDayCompletion(_ day: ReadingDay, in snapshot: inout ProgressSnapshot) {
        let allDone = day.passages.indices.allSatisfy { snapshot.completedPassages.contains(day.passageKey($0)) }
        if allDone {
            if snapshot.dayCompletionDates[day.id.key] == nil {
                snapshot.dayCompletionDates[day.id.key] = now()
            }
        } else {
            snapshot.dayCompletionDates[day.id.key] = nil
        }
    }

    // MARK: - Notes

    func note(for day: ReadingDay) -> String {
        snapshot.notes[day.id.key] ?? ""
    }

    func setNote(_ text: String, for day: ReadingDay) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        snapshot.notes[day.id.key] = trimmed.isEmpty ? nil : text
    }

    // MARK: - Weeks

    func completedDayCount(_ week: ReadingWeek) -> Int {
        week.days.filter { isComplete($0) }.count
    }

    func isComplete(_ week: ReadingWeek) -> Bool {
        week.days.allSatisfy { isComplete($0) }
    }

    func weekFraction(_ week: ReadingWeek) -> Double {
        let total = week.days.reduce(0) { $0 + $1.passages.count }
        guard total > 0 else { return 0 }
        let done = week.days.reduce(0) { $0 + completedPassageCount($1) }
        return Double(done) / Double(total)
    }

    // MARK: - Overall progress

    /// The first day in plan order that still has unread passages, or nil when the plan is finished.
    var nextDay: ReadingDay? {
        plan.allDays.first { !isComplete($0) }
    }

    var completedDays: Int { snapshot.dayCompletionDates.count }
    var totalDays: Int { plan.allDays.count }
    var completedWeeks: Int { plan.weeks.filter { isComplete($0) }.count }

    var overallFraction: Double {
        let total = plan.totalPassages
        guard total > 0 else { return 0 }
        return Double(snapshot.completedPassages.count) / Double(total)
    }

    func fraction(for category: PassageCategory) -> Double {
        var total = 0
        var done = 0
        for day in plan.allDays {
            for (index, passage) in day.passages.enumerated() where passage.category == category {
                total += 1
                if isComplete(day, passage: index) { done += 1 }
            }
        }
        return total == 0 ? 0 : Double(done) / Double(total)
    }

    /// Consecutive calendar days, ending today (or yesterday), on which at least one reading day was finished.
    var currentStreak: Int {
        let activeDays = Set(snapshot.dayCompletionDates.values.map { calendar.startOfDay(for: $0) })
        var cursor = calendar.startOfDay(for: now())
        if !activeDays.contains(cursor) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor),
                  activeDays.contains(yesterday) else { return 0 }
            cursor = yesterday
        }
        var streak = 0
        while activeDays.contains(cursor) {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return streak
    }

    // MARK: - Schedule

    var startDate: Date? { snapshot.startDate }

    func setStartDate(_ date: Date?) {
        snapshot.startDate = date.map { calendar.startOfDay(for: $0) }
    }

    /// Number of sessions that should be done by today: five per seven calendar days, starting on the start date.
    var expectedCompletedDays: Int? {
        guard let start = snapshot.startDate else { return nil }
        let elapsed = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: now())).day ?? 0
        guard elapsed >= 0 else { return 0 }
        let expected = (elapsed / 7) * 5 + min(elapsed % 7 + 1, 5)
        return min(expected, totalDays)
    }

    var scheduleStatus: ScheduleStatus {
        if let course { return Self.courseStatus(completedDays: completedDays, course: course, plan: plan, now: now(), calendar: calendar) }
        guard let expected = expectedCompletedDays else { return .notStarted }
        let difference = completedDays - expected
        if difference > 0 { return .ahead(difference) }
        if difference < 0 { return .behind(-difference) }
        return .onTrack
    }

    // MARK: - Memory work and Knowing God

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private func dayKey(_ date: Date) -> String { Self.dayFormatter.string(from: date) }

    var practisedMemoryToday: Bool { snapshot.memoryPracticeDays[dayKey(now())] != nil }

    func markMemoryPractised(week: Int) {
        snapshot.memoryPracticeDays[dayKey(now())] = week
    }

    /// Days this week's memory work has been practised.
    func memoryPracticeCount(week: Int) -> Int {
        snapshot.memoryPracticeDays.values.filter { $0 == week }.count
    }

    func bestMemoryScore(week: Int) -> Int? { snapshot.memoryBestScores[week] }

    func recordMemoryScore(_ score: Int, week: Int) {
        if score > (snapshot.memoryBestScores[week] ?? -1) { snapshot.memoryBestScores[week] = score }
    }

    /// Consecutive days, ending today or yesterday, with memory practice.
    var memoryStreak: Int {
        var cursor = calendar.startOfDay(for: now())
        if snapshot.memoryPracticeDays[dayKey(cursor)] == nil {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor),
                  snapshot.memoryPracticeDays[dayKey(yesterday)] != nil else { return 0 }
            cursor = yesterday
        }
        var streak = 0
        while snapshot.memoryPracticeDays[dayKey(cursor)] != nil {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return streak
    }

    func isKnowingGodRead(week: Int) -> Bool { snapshot.knowingGodRead.contains(week) }

    func toggleKnowingGod(week: Int) {
        if snapshot.knowingGodRead.contains(week) {
            snapshot.knowingGodRead.remove(week)
        } else {
            snapshot.knowingGodRead.insert(week)
        }
    }

    /// Course rule: every week whose Wednesday due date has passed should be read in full. Finishing
    /// the week that's due next counts as on track; reading past it counts as ahead.
    nonisolated static func courseStatus(completedDays: Int, course: Course, plan: ReadingPlan,
                                         now: Date, calendar: Calendar) -> ScheduleStatus {
        let today = calendar.startOfDay(for: now)
        guard let first = course.weeks.first,
              let courseStart = calendar.date(byAdding: .day, value: -6, to: first.dueDate),
              today >= courseStart else { return .notStarted }
        let weeksPastDue = course.weeks.filter { $0.dueDate < today }.count
        let daysPerWeek = plan.weeks.first?.days.count ?? 5
        let total = plan.allDays.count
        let expected = min(weeksPastDue * daysPerWeek, total)
        let currentWeekEnd = min(expected + daysPerWeek, total)
        if completedDays < expected { return .behind(expected - completedDays) }
        if completedDays > currentWeekEnd { return .ahead(completedDays - currentWeekEnd) }
        return .onTrack
    }

    // MARK: - Syncing

    /// Takes in progress merged with iCloud. Does nothing when it's what this device already has.
    func replaceSnapshot(_ merged: ProgressSnapshot) {
        if merged != snapshot { snapshot = merged }
    }

    /// Makes day completion agree with the passages: after a merge, a day can have every passage
    /// read (one on each device) without a completion date, or the other way round.
    func normalized(_ snapshot: ProgressSnapshot) -> ProgressSnapshot {
        var result = snapshot
        for day in plan.allDays { updateDayCompletion(day, in: &result) }
        return result
    }

    // MARK: - Reset

    func resetProgress() {
        snapshot = ProgressSnapshot(startDate: snapshot.startDate)
    }

    // MARK: - Persistence

    private func save() {
        do {
            try FileManager.default.createDirectory(
                at: storageURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: storageURL, options: .atomic)
        } catch {
            print("Failed to save progress: \(error)")
        }
    }
}
