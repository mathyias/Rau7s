import SwiftUI

/// Where things stand while a post is made: exactly as they do on its page in the feed. The picture begins at the leading
/// edge, on the folded Duo at the very top and as wide as the screen, with the words and the buttons over it; what belongs to it is below (beside it on the unfolded screen), and the buttons stand
/// in the column of the menu; an iPhone without that column has them in a row at the bottom, where its menu is, and the
/// picture takes the whole width. Nothing jumps between the camera, the cut and the studio.
struct StagePlan {
    let wide: Bool
    let screen: CGSize
    let picture: CGRect
    /// Below the picture or beside it, up to the column of the buttons.
    let panel: CGRect
    /// The line of words over the picture, folded.
    let header: CGRect
    static let line: CGFloat = 40
    /// The buttons stand in a row at the bottom, and this much of the page belongs to them.
    let row: Bool
    let foot: CGFloat
    /// The picture takes the whole width, and the words at the top and the buttons lie on it.
    let over: Bool

    init(_ proxy: GeometryProxy, column: CGFloat) {
        let inset = proxy.safeAreaInsets
        // A keyboard makes the page lower and the inset as much higher, so the picture stays where it is.
        screen = CGSize(width: proxy.size.width + inset.leading + inset.trailing,
                        height: proxy.size.height + inset.top + inset.bottom)
        wide = screen.width > screen.height * 1.1
        row = column == 0 && !wide
        over = column > 0 && !wide
        foot = row ? Rail.width + max(inset.bottom, 12) + 8 : 0
        let side = column > 0 ? column : row ? 0 : 2 * Rail.middle(0)
        let room = max(1, screen.width - side)
        if wide {
            let width = min(screen.height * 0.8, room * 0.68)
            picture = CGRect(x: 0, y: (screen.height - width * 1.25) / 2, width: width, height: width * 1.25)
            panel = CGRect(x: width, y: 0, width: room - width, height: screen.height)
            header = .zero
        } else {
            let top = max(inset.top, 10)
            let width = max(1, min(room, (screen.height - top - Self.line - 6 - 126 - foot) * 0.8))
            header = CGRect(x: 0, y: top, width: room, height: Self.line)
            if over {
                let width = min(screen.width, (screen.height - 88) * 0.8)
                picture = CGRect(x: 0, y: 0, width: width, height: width * 1.25)
                panel = CGRect(x: 0, y: screen.height - 126, width: room, height: 126)
            } else {
                picture = CGRect(x: row ? (screen.width - width) / 2 : 0, y: top + Self.line + 6, width: width, height: width * 1.25)
                panel = CGRect(x: 0, y: picture.maxY, width: room, height: max(0, screen.height - foot - picture.maxY))
            }
        }
    }
}

/// The page itself: its parts are put where the plan says, over the whole screen, and the buttons in their column.
struct Stage<Content: View, Buttons: View>: View {
    @Environment(\.railColumn) private var column
    var buttonsShown = true
    /// A window of glass lies over the bottom of the page: the row there would shine through it.
    var covered = false
    /// The second value is how much of the bottom is covered: by the keyboard while it is up.
    @ViewBuilder let content: (StagePlan, CGFloat) -> Content
    /// Told whether the page is the wide one.
    @ViewBuilder let buttons: (Bool) -> Buttons

    var body: some View {
        GeometryReader { proxy in
            // Read here as well: the environment knows the column only after the first layout.
            let edge = proxy.safeAreaInsets.trailing
            let column = self.column > 0 ? self.column : edge >= 40 ? edge : 0
            let plan = StagePlan(proxy, column: column)
            ZStack(alignment: .topLeading) { content(plan, proxy.safeAreaInsets.bottom) }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .overlay(alignment: .bottom) {
                    if buttonsShown, !covered, plan.row {
                        HStack(spacing: 4) { buttons(false) }
                            .buttonStyle(RailPress())
                            .padding(5)
                            .liquidGlass(Capsule())
                            .padding(.bottom, plan.foot - Rail.width - 8)
                            .transition(.opacity)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if buttonsShown, !plan.row {
                        VStack(spacing: 4) { buttons(plan.wide) }
                            .buttonStyle(RailPress())
                            .padding(5)
                            .frame(width: Rail.width)
                            .liquidGlass(Capsule())
                            .padding(.trailing, Rail.middle(column) - Rail.width / 2).padding(.bottom, Rail.low)
                            .transition(.opacity)
                    }
                }
                .ignoresSafeArea()
        }
        .background(Color.canvas.ignoresSafeArea())
    }
}

/// A sign in that column, as in the menu: on the colour of the app when it is the chosen one.
struct StageIcon: View {
    @Environment(\.isEnabled) private var enabled
    let symbol: String
    var word: LocalizedStringKey?
    var on = false
    /// Something has been done with it.
    var dot = false

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: symbol).font(.system(size: word == nil ? 20 : 16, weight: .semibold)).frame(height: 20)
            if let word { Text(word).font(.system(size: 9, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6) }
        }
        .foregroundStyle(on ? Color.white : Color.textPrimary)
        .frame(width: 44, height: 44)
        .background { if on { Circle().fill(Color.brand) } }
        .overlay(alignment: .topTrailing) {
            if dot, !on { Circle().fill(Color.brand).frame(width: 8, height: 8).padding(4) }
        }
        .opacity(enabled ? 1 : 0.4)
        .contentShape(Rectangle())
    }
}

/// The way on (next, publish), as wide as its place.
struct StageButton: View {
    @Environment(\.scenePhase) private var scene
    let title: LocalizedStringKey
    var busy = false
    /// It lies on a picture.
    var glass = false
    let action: () -> Void

    var body: some View {
        // It lies where the swipe that leaves the app begins: that swipe must not press it.
        Button { if scene == .active { action() } } label: {
            ZStack {
                if busy { TrendyLoader(size: 24) } else { Text(title).font(.heading(16)).lineLimit(1).minimumScaleFactor(0.7) }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity).frame(height: 48)
            .background { if !glass { Tile().fill(busy ? Color.ink.opacity(0.12) : Color.brand) } }
            .modifier(OnPicture(on: glass))
            .contentShape(Tile())
        }
        .buttonStyle(RailPress())
        .disabled(busy)
    }
}

struct OnPicture: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View { if on { content.liquidGlass(Tile()) } else { content } }
}

/// The white words at the top and the clock beside them have to be read on a bright picture as well.
struct StageShade: View {
    var body: some View {
        LinearGradient(colors: [.black.opacity(0.42), .black.opacity(0.18), .clear], startPoint: .top, endPoint: .bottom)
            .frame(height: 210).frame(maxWidth: .infinity).allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct StageTopKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
extension EnvironmentValues {
    /// How much of the top of the picture the words over it take.
    var stageTop: CGFloat {
        get { self[StageTopKey.self] }
        set { self[StageTopKey.self] = newValue }
    }
}

/// Short notes one under another in the corner of the picture, below the words that lie over it.
struct StageNotes<Notes: View>: View {
    @Environment(\.stageTop) private var top
    @ViewBuilder let notes: () -> Notes

    var body: some View { VStack(alignment: .leading, spacing: -4) { notes() }.padding(.top, top) }
}

/// A short note on the picture, like the song on a post.
struct StageNote: View {
    let text: Text
    let symbol: String

    var body: some View {
        Label { text } icon: { Image(systemName: symbol) }
            .font(.caption.weight(.semibold)).lineLimit(1).foregroundStyle(.white)
            .padding(.horizontal, 11).frame(height: 28)
            .background(.black.opacity(0.42), in: Tile())
            .overlay { Tile().strokeBorder(.white.opacity(0.22), lineWidth: 0.8) }
            .padding(.horizontal, 10).padding(.top, 12)
            .allowsHitTesting(false)
    }
}

extension View {
    func placed(_ place: CGRect, alignment: Alignment = .center) -> some View {
        frame(width: place.width, height: place.height, alignment: alignment).offset(x: place.minX, y: place.minY)
    }
}
