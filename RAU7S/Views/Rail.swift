import SwiftUI

/// The buttons of a page. On the Duo they stand in the column of the clock, right above the menu and under the thumb;
/// other iPhones, which have no such column, keep them in the bar at the top.
enum Rail {
    static let width: CGFloat = 54
    /// Every button in the column is a circle.
    static let side: CGFloat = 52
    static let gap: CGFloat = 8
    /// How far the lowest button is from the bottom of the screen: over the menu, and in the same place on a page
    /// without one, so the way back never moves.
    static let aboveMenu: CGFloat = 278
    /// How far the menu itself is.
    static let low: CGFloat = 22

    /// From the edge of the screen to the middle of the tiles, which is the middle of the clock and the menu as well.
    static func middle(_ column: CGFloat) -> CGFloat { max(width / 2 + 6, column * 0.59) }
}

private struct RailColumnKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
private struct RailBaseKey: EnvironmentKey { static let defaultValue = 0 }
private struct OnRailKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// How wide the column of the clock is; zero on an iPhone without it.
    var railColumn: CGFloat {
        get { self[RailColumnKey.self] }
        set { self[RailColumnKey.self] = newValue }
    }
    /// How many buttons stand under those of the page: the way back does.
    fileprivate var railBase: Int {
        get { self[RailBaseKey.self] }
        set { self[RailBaseKey.self] = newValue }
    }
    fileprivate var onRail: Bool {
        get { self[OnRailKey.self] }
        set { self[OnRailKey.self] = newValue }
    }
}

private struct RailSpot<Tiles: View>: ViewModifier {
    @Environment(\.railColumn) private var column
    @Environment(\.railBase) private var inherited
    var base: Int?
    /// Over something more than the menu.
    var extra: CGFloat = 0
    /// Without the column there is no such button: the page has it somewhere else.
    var columnOnly = false
    var shown = true
    var placement = ToolbarItemPlacement.topBarTrailing
    @ViewBuilder let tiles: () -> Tiles

    func body(content: Content) -> some View {
        content
            .toolbar {
                if shown, column == 0, !columnOnly {
                    BarTile(placement: placement) { HStack(spacing: Rail.gap, content: tiles) }
                }
            }
            .overlay {
                if shown, column > 0 {
                    GeometryReader { proxy in
                        let bottom = proxy.safeAreaInsets.bottom
                        let lift = max(Rail.aboveMenu + extra, bottom + 8) + CGFloat(base ?? inherited) * (Rail.side + Rail.gap)
                        VStack(spacing: Rail.gap, content: tiles)
                            .environment(\.onRail, true)
                            .buttonStyle(RailTileStyle())
                            .menuStyle(.button)
                            .foregroundStyle(Color.textPrimary)
                            .frame(width: Rail.width)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                            // The page ends at the column, the tiles stand in it. A keyboard lifts them.
                            .offset(x: column - Rail.middle(column) + Rail.width / 2, y: bottom - lift)
                    }
                }
            }
    }
}

struct RailTileStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 19, weight: .semibold)).lineLimit(1)
            .frame(width: Rail.side, height: Rail.side)
            .liquidGlass(Tile())
            .contentShape(Tile())
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// What the page is there for (save, next, publish): a circle of glass in the colour of the sign, read out as its
/// word. In a bar it is the word itself.
struct RailLabel: View {
    @Environment(\.onRail) private var onRail
    let title: LocalizedStringKey
    let symbol: String

    init(_ title: LocalizedStringKey, _ symbol: String) {
        self.title = title
        self.symbol = symbol
    }

    var body: some View {
        if onRail {
            Image(systemName: symbol).font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: Rail.side, height: Rail.side)
                .signGlass()
                .accessibilityLabel(title)
        } else {
            Text(title).fontWeight(.semibold)
        }
    }
}

extension View {
    /// A drop of glass in the colour of the sign. The system's tint alone lies flat on black, so the light on it is drawn:
    /// brighter at the top, and an edge that catches it above and a little below, as the edge of the menu does.
    fileprivate func signGlass() -> some View {
        background {
            Circle().fill(Color.brand)
            Circle().fill(LinearGradient(colors: [.white.opacity(0.22), .clear, .black.opacity(0.14)],
                                         startPoint: .top, endPoint: .bottom))
        }
        .overlay {
            Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.08), .white.opacity(0.3)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .liquidGlass(Circle(), tint: Color.brand, interactive: true)
    }
}

/// In the place of a button while its work is being done.
struct RailBusy: View {
    @Environment(\.onRail) private var onRail

    var body: some View {
        if onRail {
            RaulsLoader(size: 26).frame(width: Rail.side, height: Rail.side).liquidGlass(Tile())
        } else {
            RaulsLoader()
        }
    }
}

/// The way back, the lowest of the tiles.
private struct BackTile: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    let hidden: Bool

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden()
            .environment(\.railBase, hidden ? 0 : 1)
            .modifier(RailSpot(base: 0, shown: !hidden, placement: .topBarLeading) {
                Button { dismiss() } label: { Image(systemName: "chevron.left") }
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityLabel("Wstecz")
            })
    }
}

extension View {
    /// The buttons of a page, from the top down.
    func rail<Tiles: View>(@ViewBuilder _ tiles: @escaping () -> Tiles) -> some View {
        modifier(RailSpot(tiles: tiles))
    }

    /// "Trenduj" for the post that is looked at, over the menu of the Duo. In the feed the menu carries the name as well.
    func trendButton(_ focus: FeedFocus, inFeed: Bool = false) -> some View {
        modifier(RailSpot(extra: inFeed ? 88 : 0, columnOnly: true) { TrendButton(focus: focus) })
    }

    /// For every page that is pushed onto another one.
    func backTile(hidden: Bool = false) -> some View { modifier(BackTile(hidden: hidden)) }

    /// Tells the pages inside how wide the column of the clock is.
    func measuresRail() -> some View { modifier(RailMeasure()) }
}

extension View {
    /// A button that is there but cannot be used now: grey and quiet.
    func switchedOff(_ off: Bool) -> some View { disabled(off).saturation(off ? 0 : 1).opacity(off ? 0.4 : 1) }
}

/// The one filled button of the column: answer the post on the screen with one of your own. It stays where it is while the
/// posts go by, and leaves for the viewer's own.
private struct TrendButton: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var focus: FeedFocus

    var body: some View {
        let post = focus.active.flatMap { store.library.post($0) }
        let on = post.map { store.offersTrend($0) } ?? false
        ZStack {
            if on, let post {
                Button { store.challenge(post) } label: {
                    TrendMark(height: 23)
                        .foregroundStyle(.white)
                        .frame(width: Rail.side, height: Rail.side)
                        .signGlass()
                        .contentShape(Circle())
                }
                .buttonStyle(RailPress())
                .switchedOff(store.isPrivate)
                .accessibilityLabel("Trenduj ten post")
                .accessibilityHint("Odpowiedz swoim zdjęciem albo filmem i powalcz o miejsce w trendzie")
                .accessibilityIdentifier("challenge-\(post.id)")
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: on)
    }
}

private struct RailMeasure: ViewModifier {
    @State private var column: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .environment(\.railColumn, column)
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.trailing } action: { column = $0 >= 40 ? $0 : 0 }
    }
}
