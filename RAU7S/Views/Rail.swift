import SwiftUI

/// The buttons of a page. On the Duo they stand in the column of the clock, right above the menu and under the thumb;
/// other iPhones, which have no such column, keep them in the bar at the top.
enum Rail {
    static let width: CGFloat = 54
    static let height: CGFloat = 48
    static let gap: CGFloat = 8
    /// How far the lowest tile is from the bottom of the screen: over the menu, or where there is no menu.
    static let aboveMenu: CGFloat = 278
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
    /// How many tiles stand under those of the page: the way back does.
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
    var clear = Rail.aboveMenu
    /// Also without the column: over a page that has the screen to itself, such as the camera.
    var always = false
    var shown = true
    var placement = ToolbarItemPlacement.topBarTrailing
    @ViewBuilder let tiles: () -> Tiles

    func body(content: Content) -> some View {
        content
            .toolbar {
                if shown, column == 0, !always {
                    BarTile(placement: placement) { HStack(spacing: Rail.gap, content: tiles) }
                }
            }
            .overlay {
                if shown, column > 0 || always {
                    GeometryReader { proxy in
                        let bottom = proxy.safeAreaInsets.bottom
                        let lift = max(clear, bottom + 8) + CGFloat(base ?? inherited) * (Rail.height + Rail.gap)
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
            .frame(width: Rail.width, height: Rail.height)
            .liquidGlass(Tile())
            .contentShape(Tile())
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// What the page is there for (save, next, publish): filled, with its word under the sign. In a bar it is the word alone.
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
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 16, weight: .bold))
                Text(title).font(.system(size: 10, weight: .bold)).lineLimit(1).minimumScaleFactor(0.55)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 3)
            .frame(width: Rail.width, height: Rail.height)
            .background(Color.brand, in: Tile())
        } else {
            Text(title).fontWeight(.semibold)
        }
    }
}

/// In the place of a button while its work is being done.
struct RailBusy: View {
    @Environment(\.onRail) private var onRail

    var body: some View {
        if onRail {
            RaulsLoader(size: 26).frame(width: Rail.width, height: Rail.height).liquidGlass(Tile())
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
    func rail<Tiles: View>(clear: CGFloat = Rail.aboveMenu, always: Bool = false,
                           @ViewBuilder _ tiles: @escaping () -> Tiles) -> some View {
        modifier(RailSpot(clear: clear, always: always, tiles: tiles))
    }

    /// The same tiles where a page puts them itself.
    func railTiles() -> some View { environment(\.onRail, true).buttonStyle(RailTileStyle()) }

    /// For every page that is pushed onto another one.
    func backTile(hidden: Bool = false) -> some View { modifier(BackTile(hidden: hidden)) }

    /// Tells the pages inside how wide the column of the clock is.
    func measuresRail() -> some View { modifier(RailMeasure()) }
}

private struct RailMeasure: ViewModifier {
    @State private var column: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .environment(\.railColumn, column)
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.trailing } action: { column = $0 >= 40 ? $0 : 0 }
    }
}
