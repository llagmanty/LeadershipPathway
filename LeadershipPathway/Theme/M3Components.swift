import SwiftUI

// Material 3 building blocks for the app. Colours always come in M3 pairs: a container colour
// and the "on" colour for content placed on it, so contrast holds in light and dark mode.

extension M3 {
    /// Memory work uses the scheme's tertiary colour: M3's contrasting accent, derived from the
    /// seed, which sets it apart from the primary actions and the reading tracks.
    static let memory = M3Custom(color: tertiary, onColor: onTertiary,
                                 container: tertiaryContainer, onContainer: onTertiaryContainer)

    /// The scheme's primary colour as a group, for general tiles.
    static let primaryGroup = M3Custom(color: primary, onColor: onPrimary,
                                       container: primaryContainer, onContainer: onPrimaryContainer)
}

extension PassageCategory {
    /// Each reading track's harmonised M3 custom colour.
    var role: M3Custom {
        switch self {
        case .newTestament: M3.newTestament
        case .psalms: M3.psalms
        case .proverbs: M3.proverbs
        }
    }
}

// MARK: - Buttons

/// M3 filled button: the highest-emphasis action. Fully rounded, container colour with its
/// on-colour for the label; disabled uses on-surface at 12% / 38% as M3 specifies.
struct M3FilledButtonStyle: ButtonStyle {
    var container: Color = M3.primary
    var content: Color = M3.onPrimary
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(isEnabled ? content : M3.onSurface.opacity(0.38))
            .frame(minHeight: 50)
            .padding(.horizontal, 20)
            .background(isEnabled ? container : M3.onSurface.opacity(0.12), in: Capsule())
            .overlay(Capsule().fill(content.opacity(configuration.isPressed ? 0.12 : 0)))
            .contentShape(Capsule())
    }
}

/// M3 filled tonal button: a secondary action, on the secondary container.
struct M3TonalButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(isEnabled ? M3.onSecondaryContainer : M3.onSurface.opacity(0.38))
            .frame(minHeight: 44)
            .padding(.horizontal, 18)
            .background(isEnabled ? M3.secondaryContainer : M3.onSurface.opacity(0.12), in: Capsule())
            .overlay(Capsule().fill(M3.onSecondaryContainer.opacity(configuration.isPressed ? 0.12 : 0)))
            .contentShape(Capsule())
    }
}

extension ButtonStyle where Self == M3FilledButtonStyle {
    static var m3Filled: M3FilledButtonStyle { M3FilledButtonStyle() }
    static func m3Filled(_ role: M3Custom) -> M3FilledButtonStyle {
        M3FilledButtonStyle(container: role.color, content: role.onColor)
    }
}

extension ButtonStyle where Self == M3TonalButtonStyle {
    static var m3Tonal: M3TonalButtonStyle { M3TonalButtonStyle() }
}

// MARK: - Tiles

/// The large tile used on Today for readings, memory work and Knowing God.
/// Not done: a surface container with an outline and a tonal icon. Done: the role's container
/// fills the tile, the icon takes the role's colour, and a tick appears.
struct M3TileLabel: View {
    enum Trailing { case chevron, checkbox }

    let symbol: String
    let role: M3Custom
    let title: String
    let subtitle: String
    let done: Bool
    var trailing: Trailing = .chevron

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(done ? role.onColor : role.onContainer)
                .frame(width: 48, height: 48)
                .background(done ? role.color : role.container,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(done ? role.onContainer : M3.onSurface)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text(subtitle)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(done ? role.onContainer : role.color)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            trailingMark
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(done ? role.container : M3.surfaceContainerHigh,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(done ? Color.clear : M3.outlineVariant, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private var trailingMark: some View {
        if done {
            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(role.color)
        } else if trailing == .checkbox {
            Image(systemName: "circle")
                .font(.title2)
                .foregroundStyle(M3.outline)
        } else {
            Image(systemName: "chevron.right")
                .font(.body.weight(.semibold))
                .foregroundStyle(M3.outline)
        }
    }
}

// MARK: - Lists and forms

extension View {
    /// Puts a List or Form on the M3 surface. Pair with `m3Rows()` on its content.
    func m3ListBackground() -> some View {
        scrollContentBackground(.hidden)
            .background(M3.surface)
            .tabBarEdgeBlur()
    }

    /// Content scrolling under the Liquid Glass tab bar fades into a soft blur, Apple's scroll edge
    /// effect. iOS 27 defaults to the hard style; the soft one gives the blurred depth instead.
    /// Earlier systems keep their standard behaviour.
    @ViewBuilder
    func tabBarEdgeBlur() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            self
        }
    }

    /// Rows sit directly on the surface, with no card background.
    func m3Rows() -> some View {
        listRowBackground(Color.clear)
    }
}
