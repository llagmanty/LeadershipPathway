import Foundation

/// The church course calendar: when each week's homework is due, which weeks have a group meeting,
/// the Knowing God chapter, and the memory work. Loaded from `course.json`.
struct Course: Decodable {
    let title: String
    let church: String
    let meetingTime: String
    let weeks: [CourseWeek]

    static let bundled: Course = {
        guard let url = Bundle.main.url(forResource: "course", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let course = try? JSONDecoder().decode(Course.self, from: data) else {
            fatalError("Unable to load course.json")
        }
        return course
    }()

    func week(_ number: Int) -> CourseWeek? { weeks.first { $0.week == number } }

    /// The week whose homework is due next (on or after today). Nil once the course is over.
    func currentWeek(on date: Date = Date(), calendar: Calendar = .current) -> CourseWeek? {
        let today = calendar.startOfDay(for: date)
        return weeks.first { $0.dueDate >= today }
    }

    /// Nicene Creed clauses learned so far, in order.
    func creedClauses(through part: Int) -> [String] {
        weeks.compactMap { week in
            guard let clause = week.memory.clause, week.memory.part <= part else { return nil }
            return clause
        }
    }
}

struct CourseWeek: Decodable, Identifiable, Hashable {
    let week: Int
    let dueDate: Date
    let meeting: Bool
    let knowingGod: String?
    let memory: MemoryWork
    let note: String?

    var id: Int { week }

    /// The Thursday group meeting the evening after homework is due.
    var meetingDate: Date? {
        meeting ? Calendar.current.date(byAdding: .day, value: 1, to: dueDate) : nil
    }

    private enum CodingKeys: String, CodingKey { case week, dueDate, meeting, knowingGod, memory, note }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        week = try container.decode(Int.self, forKey: .week)
        let dateString = try container.decode(String.self, forKey: .dueDate)
        guard let date = Self.dateFormatter.date(from: dateString) else {
            throw DecodingError.dataCorruptedError(forKey: .dueDate, in: container, debugDescription: "Bad date \(dateString)")
        }
        dueDate = date
        meeting = try container.decode(Bool.self, forKey: .meeting)
        knowingGod = try container.decodeIfPresent(String.self, forKey: .knowingGod)
        memory = try container.decode(MemoryWork.self, forKey: .memory)
        note = try container.decodeIfPresent(String.self, forKey: .note)
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}

/// One week's memory work. Weeks 1–17 add a verse of Colossians 3; weeks 18–34 add a clause of the
/// Nicene Creed. Each week the men recite everything learned so far.
struct MemoryWork: Decodable, Hashable {
    let series: String
    let part: Int
    /// Scripture weeks: the verse added this week and the whole passage to recite.
    let newReference: String?
    let reciteReference: String?
    /// Creed weeks: the clause added this week.
    let clause: String?

    var isScripture: Bool { newReference != nil }

    var partLabel: String { isScripture ? "v. \(part)" : "clause \(part)" }

    /// What the men recite this week, e.g. "Colossians 3:1–7" or "Nicene Creed, clauses 1–4".
    var reciteTitle: String {
        if let reciteReference { return reciteReference }
        return part == 1 ? "Nicene Creed, clause 1" : "Nicene Creed, clauses 1–\(part)"
    }
}

/// How the daily memory practice steps up through the week, ending with a test before homework is due.
enum PracticeMode: String, CaseIterable, Identifiable {
    case read, firstLetters, gaps, mostlyHidden, test

    var id: String { rawValue }

    var title: String {
        switch self {
        case .read: "Read"
        case .firstLetters: "First letters"
        case .gaps: "Gaps"
        case .mostlyHidden: "Mostly hidden"
        case .test: "Test"
        }
    }

    var instruction: String {
        switch self {
        case .read: "Listen to the whole passage and read along out loud. Focus on the new part."
        case .firstLetters: "Each word shows only its first letter. Say each word, then tap it to check yourself."
        case .gaps: "Half the words are hidden. Say each missing word, then tap it to check yourself."
        case .mostlyHidden: "Most words are hidden. Recite from memory, tapping each hidden word to check it."
        case .test: "Type the whole passage from memory, then check how you did."
        }
    }

    /// Steps get harder through the week. Finishing today's step or a harder one counts as practice.
    var difficulty: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    /// The step for a given day: read early in the week, test on the last two days before it's due.
    static func forDay(_ date: Date, dueDate: Date, calendar: Calendar = .current) -> PracticeMode {
        let daysLeft = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: dueDate).day ?? 0
        switch daysLeft {
        case ...1: return .test
        case 2: return .mostlyHidden
        case 3: return .gaps
        case 4: return .firstLetters
        default: return .read
        }
    }
}
