import Foundation

/// The Bible version used for memory work, chosen in Settings. Daily readings stay in the ESV.
enum MemoryVersion: String, CaseIterable, Identifiable {
    case esv, nbla

    /// Where the choice is saved, for @AppStorage.
    static let storageKey = "memoryVersion"

    /// The saved choice, for code outside views.
    static var current: MemoryVersion {
        MemoryVersion(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .esv
    }

    var id: String { rawValue }

    var abbreviation: String {
        switch self {
        case .esv: "ESV"
        case .nbla: "NBLA"
        }
    }

    var name: String {
        switch self {
        case .esv: "English Standard Version"
        case .nbla: "Nueva Biblia de las Américas"
        }
    }

    /// YouVersion's id for the version, for Bible app links.
    var youVersionID: Int {
        switch self {
        case .esv: 59
        case .nbla: 103
        }
    }

    /// The system voice that reads the text aloud when there's no recording.
    var speechLanguage: String {
        switch self {
        case .esv: "en-US"
        case .nbla: "es-MX"
        }
    }
}
