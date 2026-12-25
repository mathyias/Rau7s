import SwiftUI

/// Where things stand while a post is made: exactly as they do on its page in the feed. The picture begins at the leading
/// edge under the words at the top, what belongs to it is below (beside it on the unfolded screen), and the buttons stand
/// in the column of the menu. Nothing jumps between the camera, the cut and the studio.
struct StagePlan {
    let wide: Bool
    let screen: CGSize
    let picture: CGRect
    /// Below the picture or beside it, up to the column of the buttons.
    let panel: CGRect
    /// The line of words over the picture, folded.
    let header: CGRect
    static let line: CGFloat = 40

    init(_ proxy: GeometryProxy, column: CGFloat) {
        let inset = proxy.safeAreaInsets
        // A keyboard makes the page lower and the inset as much higher, so the picture stays where it is.
        screen = CGSize(width: proxy.size.width + inset.leading + inset.trailing,
                        height: proxy.size.height + inset.top + inset.bottom)
        let side = column > 0 ? column : 2 * Rail.middle(0)
        let room = max(1, screen.width - side)
        wide = screen.width > screen.height * 1.1
        if wide {
            let width = min(screen.height * 0.8, room * 0.68)
            picture = CGRect(x: 0, y: (screen.height - width * 1.25) / 2, width: width, height: width * 1.25)
            panel = CGRect(x: width, y: 0, width: room - width, height: screen.height)
            header = .zero
        } else {
            let top = max(inset.top, 10)
            let width = max(1, min(room, (screen.height - top - Self.line - 6 - 126) * 0.8))
            header = CGRect(x: 0, y: top, width: room, height: Self.line)
            picture = CGRect(x: 0, y: top + Self.line + 6, width: width, height: width * 1.25)
            panel = CGRect(x: 0, y: picture.maxY, width: room, height: max(0, screen.height - picture.maxY))
        }
    }
}

/// The page itself: its parts are put where the plan says, over the whole screen, and the buttons in their column.
struct Stage<Content: View, Buttons: View>: View {
    @Environment(\.railColumn) private var column
    var buttonsShown = true
    /// The second value is how much of the bottom is covered: by the keyboard while it is up.
    @ViewBuilder let content: (StagePlan, CGFloat) -> Content
    /// Told whether the page is the wide one.
    @ViewBuilder let buttons: (Bool) -> Buttons

    var body: some View {
        GeometryReader { proxy in
            let plan = StagePlan(proxy, column: column)
            ZStack(alignment: .topLeading) { content(plan, proxy.safeAreaInsets.bottom) }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .overlay(alignment: .bottomTrailing) {
                    if buttonsShown {
                        VStack(spacing: 4) { buttons(plan.wide) }
                            .buttonStyle(RailPress())
                            .padding(5)
                            .frame(width: Rail.width)
                            .liquidGlass(RoundedRectangle(cornerRadius: 18, style: .continuous))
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
            Image(systemName: symbol).font(.system(size: word == nil ? 19 : 16, weight: .bold)).frame(height: 20)
            if let word { Text(word).font(.system(size: 9, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6) }
        }
        .foregroundStyle(on ? Color.white : Color.textPrimary)
        .frame(width: 44, height: 44)
        .background { if on { RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.brand) } }
        .overlay(alignment: .topTrailing) {
            if dot, !on { RoundedRectangle(cornerRadius: 2, style: .continuous).fill(Color.brand).frame(width: 7, height: 7).padding(3) }
        }
        .opacity(enabled ? 1 : 0.4)
        .contentShape(Rectangle())
    }
}

/// The way on (next, publish), as wide as its place.
struct StageButton: View {
    let title: LocalizedStringKey
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if busy { RaulsLoader(size: 24) } else { Text(title).font(.display(15)).lineLimit(1).minimumScaleFactor(0.7) }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity).frame(height: 48)
            .background(busy ? Color.ink.opacity(0.12) : Color.brand, in: Tile())
            .contentShape(Tile())
        }
        .buttonStyle(RailPress())
        .disabled(busy)
    }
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
