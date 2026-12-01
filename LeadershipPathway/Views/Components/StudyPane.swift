import SwiftUI

/// A study opened from Today: one of the day's readings, or the week's memory practice.
enum StudyItem: Hashable {
    case passage(day: DayID, index: Int)
    case memory(week: Int, mode: PracticeMode)
}

/// How a study screen is shown: as its own sheet (iPhone, or expanded on iPad), or inline in
/// Today's detail pane on iPad, with a button that opens the same study as a large sheet.
enum StudyPresentation {
    case sheet
    case inline(expand: () -> Void)

    var isInline: Bool {
        if case .inline = self { return true }
        return false
    }
}

extension EnvironmentValues {
    /// Set by Today when it shows studies side by side (iPad): tapping a study card selects it for
    /// the detail pane instead of opening a sheet.
    @Entry var studySelection: Binding<StudyItem?>? = nil

    /// Height of the floating tab bar at the bottom on wide screens (0 when there's none), so
    /// panes with their own bottom bars can end above it.
    @Entry var floatingTabBarInset: CGFloat = 0
}

/// The top of a study shown in Today's detail pane: its title, any actions, and a button that
/// opens the study as a large sheet.
struct InlineStudyHeader<Actions: View>: View {
    let title: String
    let expand: () -> Void
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.headline)
                .lineLimit(1)
                .studyHeaderGlass()
            Spacer()
            Group {
                actions
                Button(action: expand) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
                .accessibilityLabel("Open in a larger view")
                .help("Open in a larger view")
            }
            .studyHeaderButtonStyle()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }
}

extension StudyItem: Identifiable {
    var id: Self { self }
}

extension View {
    /// Floats a study's header over its content in Today's detail pane. On iOS 26 and later it's a
    /// safe-area bar, so the study scrolls under the header and the status bar into the soft
    /// scroll edge blur, as under the tab bar. Earlier systems stack the header above the content.
    @ViewBuilder
    func floatingStudyHeader<Header: View>(@ViewBuilder _ header: () -> Header) -> some View {
        let header = header()
        if #available(iOS 26.0, *) {
            safeAreaBar(edge: .top, spacing: 0) { header }
        } else {
            VStack(spacing: 0) {
                header.background(.bar)
                self
            }
        }
    }
}

private extension View {
    /// On iOS 26 and later the header's title and buttons sit on Liquid Glass, as in a navigation
    /// bar, so they stay readable over the text scrolling beneath them.
    @ViewBuilder
    func studyHeaderGlass() -> some View {
        if #available(iOS 26.0, *) {
            padding(.horizontal, 14)
                .frame(minHeight: 38)
                .glassEffect(.regular, in: .capsule)
        } else {
            self
        }
    }

    @ViewBuilder
    func studyHeaderButtonStyle() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glass)
                .buttonBorderShape(.circle)
        } else {
            buttonStyle(.bordered)
                .buttonBorderShape(.circle)
        }
    }
}
