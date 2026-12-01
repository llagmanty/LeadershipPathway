import SwiftUI

// Material 3 building blocks for the app. Colours always come in M3 pairs: a container colour
// and the "on" colour for content placed on it, so contrast holds in light and dark mode.

extension M3 {
    /// Memory work's accent outside its card, taken from the memory card's own scheme so the
    /// verse text and the card match.
    static let memory = M3Custom(color: memoryScheme.primary, onColor: memoryScheme.onPrimary,
                                 container: memoryScheme.secondaryContainer,
                                 onContainer: memoryScheme.onSecondaryContainer)

    /// The scheme's primary colour as a group, for general tiles.
    static let primaryGroup = M3Custom(color: primary, onColor: onPrimary,
                                       container: primaryContainer, onContainer: onPrimaryContainer)
}

extension PassageCategory {
    /// Each reading track's card scheme (content-based dynamic colour).
    var scheme: M3Scheme {
        switch self {
        case .newTestament: M3.newTestamentScheme
        case .psalms: M3.psalmsScheme
        case .proverbs: M3.proverbsScheme
        }
    }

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

extension M3 {
    /// M3's disabled container is on-surface at 12% over the surface. Laid on the surface colour
    /// itself, so it looks the same but stays solid when the button floats over scrolling content.
    static let disabledContainer = Color(uiColor: UIColor { traits in
        let base = UIColor(M3.surface).resolvedColor(with: traits)
        let tint = UIColor(M3.onSurface).resolvedColor(with: traits)
        var (r1, g1, b1, a1): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var (r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        base.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        tint.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        let t: CGFloat = 0.12
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: 1)
    })
}

/// M3 filled button: the highest-emphasis action. Fully rounded, container colour with its
/// on-colour for the label; disabled uses on-surface at 12% / 38% as M3 specifies.
struct M3FilledButtonStyle: ButtonStyle {
    var container: Color = M3.primary
    var content: Color = M3.onPrimary
    /// Colours while the button isn't available yet. Nil uses M3's standard disabled look.
    var waitingContainer: Color?
    var waitingContent: Color?
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(isEnabled ? content : waitingContent ?? M3.onSurface.opacity(0.38))
            .frame(minHeight: 50)
            .padding(.horizontal, 20)
            .background(isEnabled ? container : waitingContainer ?? M3.disabledContainer, in: Capsule())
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
            .background(isEnabled ? M3.secondaryContainer : M3.disabledContainer, in: Capsule())
            .overlay(Capsule().fill(M3.onSecondaryContainer.opacity(configuration.isPressed ? 0.12 : 0)))
            .contentShape(Capsule())
    }
}

extension ButtonStyle where Self == M3FilledButtonStyle {
    static var m3Filled: M3FilledButtonStyle { M3FilledButtonStyle() }
    static func m3Filled(_ role: M3Custom) -> M3FilledButtonStyle {
        M3FilledButtonStyle(container: role.color, content: role.onColor)
    }

    /// A filled button in a study's own scheme. Until it's available it shows as the scheme's
    /// tonal secondary container instead of grey, so the next step stays easy to see; the label
    /// keeps 4.5:1 contrast. Once available it fills with the study's primary colour.
    static func m3Filled(_ scheme: M3Scheme) -> M3FilledButtonStyle {
        M3FilledButtonStyle(container: scheme.primary, content: scheme.onPrimary,
                            waitingContainer: scheme.secondaryContainer,
                            waitingContent: scheme.onSecondaryContainer)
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
    /// The study's own scheme. Every colour on the card comes from it, so each kind of study keeps
    /// its identity while contrast holds in light and dark mode.
    let scheme: M3Scheme
    let title: String
    let subtitle: String
    let done: Bool
    var trailing: Trailing = .chevron
    /// Shown in Today's detail pane on iPad: outlined in the study's colour.
    var selected = false

    var body: some View {
        HStack(spacing: 14) {
            // The study's source colour (primaryContainer); once done it deepens to primary.
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(done ? scheme.onPrimary : scheme.onPrimaryContainer)
                .frame(width: 48, height: 48)
                .background(done ? scheme.primary : scheme.primaryContainer,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(scheme.onSurface)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text(subtitle)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(scheme.primary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            trailingMark
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        // M3 filled card with no outline, on the study's own low surface containers so the cards
        // stay close to the page: surfaceContainer, and one step deeper (High) once done. The check,
        // the deeper icon and the "Read" label carry the done state, not a strong fill.
        .background(done ? scheme.surfaceContainerHigh : scheme.surfaceContainer,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(scheme.primary, lineWidth: 2)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        // With a trackpad or mouse on iPad, the pointer highlights the whole tile.
        .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 16, style: .continuous))
        .hoverEffect(.highlight)
    }

    @ViewBuilder
    private var trailingMark: some View {
        if done {
            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(scheme.primary)
        } else if trailing == .checkbox {
            Image(systemName: "circle")
                .font(.title2)
                .foregroundStyle(scheme.onSurfaceVariant)
        } else {
            Image(systemName: "chevron.right")
                .font(.body.weight(.semibold))
                .foregroundStyle(scheme.onSurfaceVariant)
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
    /// Both edges, because on iPad the tab bar sits at the top. Earlier systems keep their
    /// standard behaviour.
    /// The navigation bar and the status bar above it stay transparent, on the app's surface
    /// colour instead of the system's white, so content blurs under them too.
    @ViewBuilder
    func tabBarEdgeBlur() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectStyle(.soft, for: .vertical)
                .containerBackground(M3.surface, for: .navigation)
                .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        } else {
            self
        }
    }

    /// Keeps content at a comfortable width on wide screens (iPad, large windows) by widening the
    /// horizontal safe area, so backgrounds and scroll edges still reach the window edges. Narrow
    /// screens, including every iPhone, are unchanged.
    func readableWidth(_ maxWidth: CGFloat = LayoutWidth.readable) -> some View {
        modifier(ReadableWidth(maxWidth: maxWidth))
    }

    /// Reading and practice sheets open page-sized on iPad (iPadOS 18 and later), the size Apple
    /// recommends for long-form content. iPhone sheets are unchanged.
    @ViewBuilder
    func pageSheetSizing() -> some View {
        if #available(iOS 18.0, *) {
            presentationSizing(.page)
        } else {
            self
        }
    }

    /// Pins actions to the bottom of a scrolling screen as Apple does on iOS 26 and later: a
    /// safe-area bar with no background of its own, so the content scrolling under it fades into the
    /// soft scroll edge blur, the same treatment as under the tab bar. Earlier systems get the
    /// standard bar material.
    @ViewBuilder
    func bottomActionBar<Bar: View>(@ViewBuilder _ content: () -> Bar) -> some View {
        let bar = content()
        if #available(iOS 26.0, *) {
            safeAreaBar(edge: .bottom) { bar }
                .scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            safeAreaInset(edge: .bottom) { bar.background(.bar) }
        }
    }

    /// Rows sit directly on the surface, with no card background.
    func m3Rows() -> some View {
        listRowBackground(Color.clear)
    }
}

// MARK: - Large screens

enum LayoutWidth {
    /// Text and forms: about Apple's readable content width at the default text size.
    static let readable: CGFloat = 680
    /// Multi-column pages (Today, Progress).
    static let wide: CGFloat = 1080
}

private struct ReadableWidth: ViewModifier {
    let maxWidth: CGFloat
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .safeAreaPadding(.horizontal, max(0, (width - maxWidth) / 2))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}
