import AVFoundation
import SwiftUI
import UIKit

/// The window of the app for everything that is chosen or set over a page: the sheet of the system, as high as it needs.
/// Every window of the app: give it `.optionSheet` and `.sheetHeights` with `OptionSheet.tall` or `ClockColumn.fitting`, and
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

/// How low the column of the clock reaches on the Duo. Music or a call puts the Dynamic Island above the clock and moves it
/// further down; an open window then goes lower by itself, and the buttons of a page make room.
@MainActor
final class ClockColumn: ObservableObject {
    static let shared = ClockColumn()
    /// The height a tall window may ask for. In points: the system counts a part of the screen from a height of its own,
    /// and the window ended far below the clock.
    @Published private(set) var free: CGFloat = 380
    /// The clock stands beside the page: only on the folded Duo.
    @Published private(set) var beside = false
    /// Where the clock and the battery under it end, from the top of the screen.
    @Published private(set) var end: CGFloat = 0
    /// Between the clock and the window.
    private static let gap: CGFloat = 20
    /// What the system adds to the height asked for: the edge at the bottom of the screen.
    private static let edge: CGFloat = 34
    /// Where the column ends with the whole island in it: for a system that does not tell, and for the sound of another app,
    /// which always shows there.
    private static let longest: CGFloat = 238
    private var height: CGFloat = 0
    private var told: CGFloat?
    private var sounding = false
    private var listening = false
    #if DEBUG
    private var posed = false
    private(set) var measured = "…"
    #endif

    /// `height` is that of the screen, or nil when no clock stands beside the page. `end` is what the system says.
    func stands(_ height: CGFloat?, end new: CGFloat?, about: String = "") {
        #if DEBUG
        measured = about
        #endif
        self.height = height ?? 0
        told = new
        listen()
        settle()
    }

    /// No window higher than what is free under the clock.
    func fitting(_ wanted: CGFloat) -> CGFloat { beside ? min(wanted, free) : wanted }

    private func settle() {
        if beside != (height > 0) { beside.toggle() }
        var low = told ?? Self.longest
        // On the unfolded screen the island is not above the clock.
        if sounding, height > 0 { low = max(low, Self.longest) }
        #if DEBUG
        if posed { low = max(low, Self.longest) }
        #endif
        if low != end { withAnimation(.snappy(duration: 0.3)) { end = low } }
        guard height > 0 else { return }
        let now = max(270, height - low - Self.gap - Self.edge).rounded(.down)
        if now != free { withAnimation(.snappy(duration: 0.3)) { free = now } }
    }

    /// The sound of another app keeps the island large, also for a while after it was paused.
    private func listen() {
        guard !listening else { return }
        listening = true
        let center = NotificationCenter.default
        for name in [AVAudioSession.silenceSecondaryAudioHintNotification, UIApplication.didBecomeActiveNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { note in
                let back = note.name == UIApplication.didBecomeActiveNotification
                Task { @MainActor in await ClockColumn.shared.hear(back: back) }
            }
        }
        Task { await hear(back: true) }
    }

    private func hear(back: Bool) async {
        // The question goes to another process.
        let playing = await Task.detached { AVAudioSession.sharedInstance().isOtherAudioPlaying }.value
        guard playing || back, playing != sounding else { return }
        sounding = playing
        settle()
    }

    #if DEBUG
    /// The simulator has no music to play: this stands for it in a picture.
    func grows() { posed = true; settle() }
    #endif
}

/// Lies under a whole page and reads where the clock ends, and again whenever the system moves it.
struct IslandReader: View {
    /// How wide the column of the clock is.
    let column: CGFloat

    var body: some View {
        if column > 0 { ColumnProbe().ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true) }
    }
}

/// The system keeps a place for a bar under its clock, clear of it and of the island, and moves that place with them. Only
/// UIKit has it, and only there a page is told when what the system covers has changed.
private struct ColumnProbe: UIViewRepresentable {
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ probe: Probe, context: Context) {}

    final class Probe: UIView {
        /// From the start of that place down, so that it changes its height when the place moves.
        private final class Mark: UIView {
            var moved: () -> Void = {}
            override func layoutSubviews() { super.layoutSubviews(); moved() }
        }
        private let mark = Mark()
        private var covered: CGFloat?
        private var said: [CGFloat?] = []

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            guard #available(iOS 27.1, *) else { return }
            mark.translatesAutoresizingMaskIntoConstraints = false
            mark.moved = { [weak self] in self?.tell() }
            addSubview(mark)
            let place = layoutGuide(for: .bar(onEdge: NSDirectionalRectEdge.trailing, extent: Rail.width))
            NSLayoutConstraint.activate([
                mark.topAnchor.constraint(equalTo: place.topAnchor), mark.bottomAnchor.constraint(equalTo: bottomAnchor),
                mark.leadingAnchor.constraint(equalTo: place.leadingAnchor), mark.trailingAnchor.constraint(equalTo: place.trailingAnchor)
            ])
        }

        required init?(coder: NSCoder) { nil }
        override class var requiresConstraintBasedLayout: Bool { true }

        /// Run again by the system when the regions read here change.
        override func updateConstraints() {
            if #available(iOS 27.1, *) {
                covered = reservedRegions(kind: .occlusion).map(\.frame)
                    .filter { $0.midX > bounds.midX && $0.minY < bounds.midY }.map(\.maxY).max()
                setNeedsLayout()
            }
            super.updateConstraints()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            tell()
        }

        private func tell() {
            guard window != nil, bounds.height > 0 else { return }
            // On the unfolded screen a window stands in the middle, clear of the clock.
            let height = bounds.width < bounds.height ? bounds.height : nil
            var bar: CGFloat?
            if #available(iOS 27.1, *), mark.frame.minY > 0, mark.frame.minY < bounds.height * 0.6 { bar = mark.frame.minY }
            let end = [covered, bar].compactMap { $0 }.max()
            guard said != [height, end, bar] else { return }
            said = [height, end, bar]
            var about = ""
            #if DEBUG
            let status = window?.windowScene?.statusBarManager?.statusBarFrame ?? .zero
            about = "size \(bounds.size) covered \(covered ?? -1) bar \(mark.frame) status \(status) safe \(safeAreaInsets)"
            #endif
            // Not in the middle of a layout.
            Task { @MainActor in ClockColumn.shared.stands(height, end: end, about: about) }
        }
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
            title.font(.heading(17)).lineLimit(1).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            middle().padding(.trailing, 6)
            Button(action: close) {
                Image(systemName: symbol).font(.subheadline.weight(.semibold))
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
    /// How high a window is; an open one follows when that changes.
    func sheetHeights(_ heights: [PresentationDetent]) -> some View { modifier(SheetHeights(heights: heights)) }

    /// On the inside of a window: its glass, and the whole of its width.
    func optionSheet(_ scheme: ColorScheme) -> some View { modifier(SheetInside(scheme: scheme)) }
}

/// The heights a window can have, the first of them when it opens. An open window takes no notice of a new height unless it
/// is also told to go there, and the one it has must not vanish before it does.
private struct SheetHeights: ViewModifier {
    let heights: [PresentationDetent]
    @State private var chosen: PresentationDetent

    init(heights: [PresentationDetent]) {
        self.heights = heights
        _chosen = State(initialValue: heights[0])
    }

    func body(content: Content) -> some View {
        content
            .presentationDetents(Set(heights + [chosen]), selection: $chosen)
            .onChange(of: heights) { old, new in
                let place = old.firstIndex(of: chosen) ?? 0
                withAnimation(.snappy(duration: 0.3)) { chosen = new[min(place, new.count - 1)] }
            }
    }
}

private struct SheetInside: ViewModifier {
    let scheme: ColorScheme
    /// With the keyboard the window rises to the clock, and then the column at the side has to stay free.
    @State private var typing = false

    func body(content: Content) -> some View {
        content
            .modifier(SoftEdge())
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
