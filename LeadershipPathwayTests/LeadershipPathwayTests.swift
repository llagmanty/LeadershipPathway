import XCTest
@testable import LeadershipPathway

final class ReadingPlanTests: XCTestCase {
    func testBundledPlanHas34WeeksOfFiveDays() {
        let plan = ReadingPlan.bundled
        XCTAssertEqual(plan.weeks.map(\.number), Array(1...34))
        XCTAssertTrue(plan.weeks.allSatisfy { $0.days.count == 5 })
        XCTAssertEqual(plan.allDays.count, 170)
    }

    func testPassagesAreCategorised() throws {
        let day = try XCTUnwrap(ReadingPlan.bundled.day(DayID(week: 16, day: 3)))
        XCTAssertEqual(day.passages.map(\.displayName), ["Ephesians 1–2", "Psalms 77", "Psalms 78:1–25"])
        XCTAssertEqual(day.passages.map(\.category), [.newTestament, .psalms, .psalms])
    }

    func testBookOnlyPassagesHaveNoReference() throws {
        let day = try XCTUnwrap(ReadingPlan.bundled.day(DayID(week: 31, day: 4)))
        XCTAssertEqual(day.passages.map(\.displayName), ["2 John", "3 John", "Proverbs 29:3–12"])
    }
}

@MainActor
final class ProgressStoreTests: XCTestCase {
    private let storageURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func makeStore(now: Date = Date()) -> ProgressStore {
        let url = storageURL
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return ProgressStore(plan: .bundled, storageURL: storageURL, calendar: calendar, now: { now })
    }

    private func date(_ string: String) -> Date {
        ISO8601DateFormatter().date(from: string + "T12:00:00Z")!
    }

    func testDayCompletesOnlyWhenAllPassagesRead() {
        let store = makeStore()
        let day = store.plan.allDays[0]
        store.togglePassage(day, index: 0)
        XCTAssertFalse(store.isComplete(day))
        XCTAssertEqual(store.nextDay?.id, day.id)

        store.togglePassage(day, index: 1)
        XCTAssertTrue(store.isComplete(day))
        XCTAssertEqual(store.nextDay?.id, DayID(week: 1, day: 2))

        store.togglePassage(day, index: 1)
        XCTAssertFalse(store.isComplete(day))
    }

    func testProgressPersistsAcrossInstances() {
        let day = ReadingPlan.bundled.allDays[3]
        do {
            let store = makeStore()
            store.setDay(day, complete: true)
            store.setNote("Lead by serving", for: day)
        }
        let reloaded = makeStore()
        XCTAssertTrue(reloaded.isComplete(day))
        XCTAssertEqual(reloaded.note(for: day), "Lead by serving")
    }

    func testStreakCountsConsecutiveCalendarDays() {
        var today = date("2026-10-19")
        let store = ProgressStore(plan: .bundled, storageURL: storageURL, calendar: calendar, now: { today })
        let url = storageURL
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let days = store.plan.allDays
        for (offset, day) in days.prefix(3).enumerated() {
            today = date("2026-10-1\(7 + offset)")
            store.setDay(day, complete: true)
        }
        today = date("2026-10-19")
        XCTAssertEqual(store.currentStreak, 3)
        today = date("2026-10-20")
        XCTAssertEqual(store.currentStreak, 3, "a streak survives until the end of the next day")
        today = date("2026-10-21")
        XCTAssertEqual(store.currentStreak, 0)
    }

    func testScheduleStatusUsesFiveDaysPerWeek() {
        let store = makeStore(now: date("2026-10-19"))
        XCTAssertEqual(store.scheduleStatus, .notStarted)

        store.setStartDate(date("2026-10-12")) // 7 days ago → second week, first day
        XCTAssertEqual(store.expectedCompletedDays, 6)
        XCTAssertEqual(store.scheduleStatus, .behind(6))

        for day in store.plan.allDays.prefix(7) { store.setDay(day, complete: true) }
        XCTAssertEqual(store.scheduleStatus, .ahead(1))
    }

    func testResetKeepsStartDate() {
        let store = makeStore()
        store.setStartDate(date("2026-10-01"))
        store.setDay(store.plan.allDays[0], complete: true)
        store.resetProgress()
        XCTAssertEqual(store.completedDays, 0)
        XCTAssertNotNil(store.startDate)
    }
}

@MainActor
final class MemoryPracticeTests: XCTestCase {
    private let text = MemoryText(full: "If then you have been raised with Christ, seek the things that are above,", newPart: nil)

    func testFirstLettersAsksForEveryWord() {
        XCTAssertEqual(text.wordsToCheck(for: .firstLetters, seed: 12), Set(text.words.indices))
    }

    func testHidingStepsAskOnlyForHiddenWords() {
        for mode in [PracticeMode.gaps, .mostlyHidden] {
            let hidden = text.hiddenIndices(for: mode, seed: 12)
            XCTAssertEqual(text.wordsToCheck(for: mode, seed: 12), hidden)
        }
    }

    func testReadAndTestHaveNoWordsToCheck() {
        XCTAssertTrue(text.wordsToCheck(for: .read, seed: 12).isEmpty)
        XCTAssertTrue(text.wordsToCheck(for: .test, seed: 12).isEmpty)
    }

    func testStepsGetHarderInOrder() {
        XCTAssertEqual(PracticeMode.allCases.map(\.difficulty), [0, 1, 2, 3, 4])
        XCTAssertGreaterThan(PracticeMode.test.difficulty, PracticeMode.mostlyHidden.difficulty)
    }
}

final class ProgressMergeTests: XCTestCase {
    private func snapshot(_ passages: Set<String>, scores: [Int: Int] = [:]) -> ProgressSnapshot {
        var snapshot = ProgressSnapshot()
        snapshot.completedPassages = passages
        snapshot.memoryBestScores = scores
        return snapshot
    }

    func testFirstSyncKeepsWorkFromBothDevices() {
        let merged = ProgressSnapshot.merge(base: ProgressSnapshot(), local: snapshot(["w1d1p0"]),
                                            remote: snapshot(["w1d2p0"]))
        XCTAssertEqual(merged.completedPassages, ["w1d1p0", "w1d2p0"])
    }

    func testNewDeviceTakesEverythingFromICloud() {
        let remote = snapshot(["w1d1p0", "w1d1p1"], scores: [1: 90])
        let merged = ProgressSnapshot.merge(base: ProgressSnapshot(), local: ProgressSnapshot(), remote: remote)
        XCTAssertEqual(merged, remote)
    }

    func testMarkingUnreadOnOneDeviceSticks() {
        let base = snapshot(["w1d1p0", "w1d1p1"])
        let merged = ProgressSnapshot.merge(base: base, local: snapshot(["w1d1p0"]), remote: base)
        XCTAssertEqual(merged.completedPassages, ["w1d1p0"])
    }

    func testResetOnAnotherDeviceClearsThisOne() {
        let base = snapshot(["w1d1p0"], scores: [1: 80])
        let merged = ProgressSnapshot.merge(base: base, local: base, remote: ProgressSnapshot())
        XCTAssertEqual(merged, ProgressSnapshot())
    }

    func testConflictingScoresKeepTheBest() {
        let base = snapshot([], scores: [1: 50])
        let merged = ProgressSnapshot.merge(base: base, local: snapshot([], scores: [1: 70]),
                                            remote: snapshot([], scores: [1: 90]))
        XCTAssertEqual(merged.memoryBestScores[1], 90)
    }

    @MainActor
    func testDayCompletesWhenItsPassagesWereReadOnDifferentDevices() {
        let store = ProgressStore(plan: .bundled,
                                  storageURL: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json"))
        let day = store.plan.allDays[0]
        let merged = ProgressSnapshot.merge(base: ProgressSnapshot(), local: snapshot([day.passageKey(0)]),
                                            remote: snapshot([day.passageKey(1)]))
        store.replaceSnapshot(store.normalized(merged))
        XCTAssertTrue(store.isComplete(day))
    }
}
