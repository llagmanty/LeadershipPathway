import SwiftUI

/// The app's colour mode, chosen in Settings. Light is the default.
enum AppAppearance: String, CaseIterable, Identifiable {
    case light, system, dark

    /// Where the choice is saved, for @AppStorage.
    static let storageKey = "appearance"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .light: "Light"
        case .system: "Device"
        case .dark: "Dark"
        }
    }

    var symbol: String {
        switch self {
        case .light: "sun.max.fill"
        case .system: "iphone"
        case .dark: "moon.fill"
        }
    }

    /// nil follows the device's light or dark setting.
    var colorScheme: ColorScheme? {
        switch self {
        case .light: .light
        case .system: nil
        case .dark: .dark
        }
    }
}
