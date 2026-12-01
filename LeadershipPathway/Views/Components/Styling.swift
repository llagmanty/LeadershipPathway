import SwiftUI

extension PassageCategory {
    var color: Color {
        role.color
    }
}

extension ProgressStore {
    /// An in-memory store for SwiftUI previews, with the first two weeks read.
    static var preview: ProgressStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("preview-\(UUID().uuidString).json")
        let store = ProgressStore(plan: .bundled, storageURL: url)
        for day in store.plan.allDays.prefix(10) {
            store.setDay(day, complete: true)
        }
        return store
    }
}

/// A section of a screen. Sections sit directly on the surface, with no card background;
/// the spacing between them does the grouping.
struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }
}
