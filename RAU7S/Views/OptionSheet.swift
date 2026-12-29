import SwiftUI

/// The window of the app for everything that is chosen or set over a page: the sheet of the system, as high as it needs.
/// Every window of the app: give it `.optionSheet`, take its height from `OptionSheet.tall` or `ClockColumn.fitting`, and
/// watch `ClockColumn.shared`. Then it stays below the clock and goes lower by itself when the island grows.
@MainActor
enum OptionSheet {
    /// Lists that can be long end below the clock, which stands at the side of the folded Duo. Whoever uses it has to
    /// watch ClockColumn, so that the window follows.
    static var tall: PresentationDetent {
        let clock = ClockColumn.shared
        return clock.beside ? .height(clock.free) : .fraction(0.74)
    }
}

/// How low the column of the clock reaches on the folded Duo. Music or a call puts the Dynamic Island above the clock and
/// moves it further down; an open window then goes lower by itself.
@MainActor
final class ClockColumn: ObservableObject {
    static let shared = ClockColumn()
    /// The height a tall window may ask for. In points: the system counts a part of the screen from a height of its own,
    /// and the window ended far below the clock.
    @Published private(set) var free: CGFloat = 380
    /// The clock stands beside the page: only on the folded Duo.
    @Published private(set) var beside = false
    /// Between the clock and the window.
    private static let gap: CGFloat = 20
    /// What the system adds to the height asked for: the edge at the bottom of the screen.
    private static let edge: CGFloat = 34
    /// From the end of the island, or of the camera when nothing goes on, to the end of the clock and the battery.
    private static let clock: CGFloat = 101
    /// Where the column ends with the whole island in it.
    private static let longest: CGFloat = 234
    private var height: CGFloat = 0
    /// The shortest and the longest island this phone has told of. Until it has told of two there is always room for the
    /// longest one: a system that does not speak of the island must not lead to a window over the clock.
    private var least = UserDefaults.standard.object(forKey: "island-least") as? Double
    private var longestSeen = UserDefaults.standard.object(forKey: "island-most") as? Double

    /// `height` is that of the screen, or nil when no clock stands beside the page.
    func stands(_ height: CGFloat?, island: CGFloat?) {
        self.height = height ?? 0
        if beside != (self.height > 0) { beside.toggle() }
        if height != nil, let island { remember(island) }
        guard let height, height > 0 else { return }
        var end = Self.longest
        if let island { end = speaks ? island + Self.clock : max(end, island + Self.clock) }
        let now = max(270, height - end - Self.gap - Self.edge).rounded(.down)
        if now != free { withAnimation(.snappy(duration: 0.3)) { free = now } }
    }

    /// No window higher than what is free under the clock.
    func fitting(_ wanted: CGFloat) -> CGFloat { beside ? min(wanted, free) : wanted }

    #if DEBUG
    /// The simulator has no music to play: this stands for it in a picture.
    func grows() { if height > 0 { stands(height, island: Self.longest - Self.clock) } }
    #endif

    private var speaks: Bool {
        #if DEBUG
        if ScreenTour.screen != nil { return true }
        #endif
        guard let least, let longestSeen else { return false }
        return longestSeen - least > 20
    }

    private func remember(_ island: CGFloat) {
        let end = Double(island)
        if end < least ?? .infinity { least = end; UserDefaults.standard.set(end, forKey: "island-least") }
        if end > longestSeen ?? 0 { longestSeen = end; UserDefaults.standard.set(end, forKey: "island-most") }
    }
}

/// Lies under a whole page and reads where the island is. The system draws it anew when the island grows or goes.
struct IslandReader: View {
    /// How wide the column of the clock is.
    let column: CGFloat

    private struct Place: Equatable {
        let height: CGFloat?
        let island: CGFloat?
    }

    var body: some View {
        GeometryReader { proxy in
            // On the unfolded screen a window stands in the middle, clear of the clock.
            let beside = column > 0 && proxy.size.width < proxy.size.height
            let place = Place(height: beside ? proxy.size.height : nil, island: beside ? island(proxy) : nil)
            Color.clear.onChange(of: place, initial: true) { _, now in ClockColumn.shared.stands(now.height, island: now.island) }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func island(_ proxy: GeometryProxy) -> CGFloat? {
        guard #available(iOS 27.1, *) else { return nil }
        return proxy.reservedRegions(kind: .occlusion).map(\.frame)
            .filter { $0.midX > proxy.size.width / 2 && $0.minY < proxy.size.height / 2 }
            .map(\.maxY).max()
    }
}

/// The name of the window and the round way out of it.
struct SheetHead<Middle: View>: View {
    let title: Text
    var symbol = "checkmark"
    var label: LocalizedStringKey = "Gotowe"
    let close: () -> Void
    /// What stands between the two.
    @ViewBuilder let middle: () -> Middle

    var body: some View {
        HStack {
            title.font(.display(17)).lineLimit(1).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            middle().padding(.trailing, 6)
            Button(action: close) {
                Image(systemName: symbol).font(.subheadline.weight(.bold))
                    .foregroundStyle(symbol == "checkmark" ? Color.white : Color.textPrimary)
                    .frame(width: 46, height: 36)
                    .background(symbol == "checkmark" ? Color.brand : Color.ink.opacity(0.12), in: Tile())
                    // Smaller to the eye than to the finger.
                    .frame(height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
        }
        .padding(.horizontal, 16).padding(.top, 16)
    }
}

extension SheetHead where Middle == EmptyView {
    init(title: Text, symbol: String = "checkmark", label: LocalizedStringKey = "Gotowe", close: @escaping () -> Void) {
        self.init(title: title, symbol: symbol, label: label, close: close) { EmptyView() }
    }
}

extension View {
    /// On the inside of a window: its glass, and the whole of its width.
    func optionSheet(_ scheme: ColorScheme) -> some View { modifier(SheetInside(scheme: scheme)) }
}

private struct SheetInside: ViewModifier {
    let scheme: ColorScheme
    /// With the keyboard the window rises to the clock, and then the column at the side has to stay free.
    @State private var typing = false

    func body(content: Content) -> some View {
        content
            // The column of the clock ends above the window, so nothing in it has to make room.
            .ignoresSafeArea(.container, edges: typing ? [] : .horizontal)
            .presentationDragIndicator(.visible)
            .modifier(SheetGlass())
            // The glass is the system's, so the system has to know whether it lies on a dark page, as in the camera.
            .preferredColorScheme(scheme)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in typing = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in typing = false }
    }
}

/// From iOS 26 a window that does not fill the screen is of Liquid Glass by itself, as long as nothing is laid under it.
private struct SheetGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
        } else {
            content.presentationBackground(.regularMaterial)
        }
    }
}
