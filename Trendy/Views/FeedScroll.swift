import SwiftUI
import ImageIO
import UIKit

/// Which post a list of posts rests on. It is told what is in view and whether the list moves, and decides only once the
/// list stands still: then the film of that post plays, and beside the unfolded feed its conversation is shown. The list
/// itself does not watch it, so a scroll draws nothing again.
@MainActor
final class FeedFocus: ObservableObject {
    /// Two pages can hold the same post (the feed and a profile). Each has a key, so that only one of them plays it.
    let key = UUID().uuidString + "/"
    let motion = FeedMotion()
    let pull = FeedPull()
    let bar = FeedBar()
    @Published private(set) var current: String?
    /// The contender each trend shows, by the first post of the trend.
    @Published private var chosen: [String: String] = [:]
    var order: [String] = []
    /// Called when the list has come to rest on another post, with its place.
    var onChange: ((Int) -> Void)?
    /// Told how long a post was looked at, once the look leaves it.
    var watched: ((String, Double) -> Void)?
    private var looked: (id: String, since: Date)?
    private var seen: Set<String> = []
    private var settling: Task<Void, Never>?

    /// The place among the posts; an advertisement counts as the post after it.
    var index: Int {
        guard let current, let place = order.firstIndex(of: current) else { return 0 }
        return order[..<place].filter { AdPlaces.number($0) == nil }.count
    }

    /// The post that is looked at: the page the list rests on, or the contender chosen on it.
    var active: String? { current.map { chosen[$0] ?? $0 } }

    func choose(_ id: String, on page: String) {
        guard chosen[page] != id else { return }
        chosen[page] = id
        if page == current, !motion.moving {
            look(at: id)
            FilmStage.shared.show(key + id)
        }
    }

    /// The pictures of the posts, to tell which of them has most of the screen.
    private struct Mark { weak var view: UIView? }
    private var marks: [String: Mark] = [:]
    /// Told while the list moves which post comes into view.
    var passing: ((String) -> Void)?

    func mark(_ id: String, _ view: UIView) { marks[id] = Mark(view: view) }

    /// How bright the picture of each post is, from its top down.
    private var tones: [String: [CGFloat]] = [:]

    func tone(_ id: String, _ rows: [CGFloat]) {
        tones[id] = rows
        tint()
    }

    /// The name of the feed is white while a dark picture goes under it.
    func tint() {
        guard bar.middle, let view, view.window != nil else { return }
        let y = view.bounds.minY + view.adjustedContentInset.top + EdgeStrip.line
        var under: CGFloat?
        for (id, mark) in marks {
            guard let rows = tones[id], !rows.isEmpty, let picture = mark.view, picture.window != nil else { continue }
            let place = picture.convert(picture.bounds, to: view)
            guard place.height > 0, place.minY <= y, y < place.maxY else { continue }
            under = rows[min(rows.count - 1, Int((y - place.minY) / place.height * CGFloat(rows.count)))]
        }
        let dark = under.map { $0 < (bar.dark ? 0.34 : 0.28) } ?? false
        if dark != bar.dark { bar.dark = dark }
    }

    /// The post most of which is seen. Between two that are seen alike it stays with the one it was on.
    private var nearest: String? {
        guard let view, view.window != nil else { return nil }
        let window = view.bounds.inset(by: view.adjustedContentInset)
        var best: (id: String, seen: CGFloat)?
        for (id, mark) in marks where order.contains(id) {
            guard let picture = mark.view, picture.window != nil else { continue }
            let part = picture.convert(picture.bounds, to: view).intersection(window)
            let seen = part.isNull ? 0 : part.height + (id == current ? 12 : 0)
            if seen > 40, seen > best?.seen ?? 0 { best = (id, seen) }
        }
        return best?.id
    }

    func see(_ id: String, _ on: Bool) {
        if on { seen.insert(id) } else { seen.remove(id) }
        if motion.moving {
            if on { passing?(id) } else if id == current {
                // On its way out: it is not heard any more.
                MusicPlayer.shared.stop()
                if FilmStage.shared.current?.hasPrefix(key) == true { FilmStage.shared.show(nil) }
            }
        }
        // Standing still, what is in view changes by itself (the keyboard comes, a post is deleted): the post stays the
        // same one then, unless it is gone.
        if !motion.moving, current.map({ !order.contains($0) }) ?? true { settle() }
    }

    func move(_ on: Bool) {
        motion.moving = on
        if on { settling?.cancel() } else { settle() }
    }

    func settle() {
        settling?.cancel()
        settling = Task {
            try? await Task.sleep(for: .milliseconds(110))
            guard !Task.isCancelled, !motion.moving else { return }
            guard let id = nearest ?? order.first(where: seen.contains) ?? current ?? order.first, order.contains(id) else { return }
            if id != current {
                // The song belongs to the post it was started on.
                MusicPlayer.shared.stop()
                current = id
                onChange?(index)
            }
            look(at: active ?? id)
            FilmStage.shared.show(key + (active ?? id))
        }
    }

    func look(at id: String?) {
        guard id != looked?.id else { return }
        // Whoever puts the phone down for a while is not watching all that time.
        if let looked { watched?(looked.id, min(60, Date().timeIntervalSince(looked.since))) }
        looked = id.map { ($0, Date()) }
    }

    /// The page is left. What another page has begun meanwhile is its own.
    func leave() {
        settling?.cancel()
        look(at: nil)
        MusicPlayer.shared.stop()
        if FilmStage.shared.current?.hasPrefix(key) == true { FilmStage.shared.show(nil) }
    }

    /// The list itself, for what the system does at its edges.
    weak var view: UIScrollView?

    #if DEBUG

    /// Moves the feed at an even pace and writes down what came in its way. tools/screens.sh prints it: numbers only.
    func probe() async {
        var lines: [String] = []
        if let view {
            let from = view.contentOffset.y
            let clock = ProbeClock()
            for pass in ["first", "second"] {
                view.contentOffset.y = from
                try? await Task.sleep(for: .seconds(1))
                var last: CGFloat?
                var nudges = 0, slow = 0, frames = 0, longest = 0.0
                await clock.run(seconds: 4) { time, gap in
                    if let last, abs(view.contentOffset.y - last) > 1 { nudges += 1 }
                    frames += 1
                    if gap > 0.034 { slow += 1 }
                    longest = max(longest, gap)
                    let end = max(from, view.contentSize.height - view.bounds.height)
                    view.contentOffset.y = min(end, from + (CGFloat(time) * 900).rounded())
                    last = view.contentOffset.y
                }
                lines.append("\(pass) scroll: frames \(frames) slow \(slow) longest \(Int(longest * 1000)) ms, moved by others \(nudges) times, height \(Int(view.contentSize.height)) of \(Int(view.bounds.height))x\(Int(view.bounds.width))")
            }
            // Rests between two posts, for the picture.
            move(false)
        } else {
            lines.append("no scroll view found")
        }
        let file = URL.documentsDirectory.appending(path: "probe.txt")
        try? lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
    }
    #endif
}

#if DEBUG
/// Calls back on every frame of the screen for a while.
@MainActor
private final class ProbeClock: NSObject {
    private var link: CADisplayLink?
    private var body: ((Double, Double) -> Void)?
    private var start = 0.0, last = 0.0, length = 0.0
    private var done: CheckedContinuation<Void, Never>?

    func run(seconds: Double, _ body: @escaping (Double, Double) -> Void) async {
        await withCheckedContinuation { continuation in
            (self.body, done, length, start, last) = (body, continuation, seconds, 0, 0)
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        if start == 0 { start = now; last = now }
        body?(min(length, now - start), now - last)
        last = now
        guard now - start >= length else { return }
        link?.invalidate()
        (link, body) = (nil, nil)
        done?.resume()
        done = nil
    }
}

/// Where the feed is, in points, and every turn it took on the way: UITests/TapTests.swift reads it.
struct ScrollReport: View {
    let focus: FeedFocus
    @EnvironmentObject private var store: SocialStore
    @State private var text = "-"

    var body: some View {
        Text(text).font(.system(size: 9)).lineLimit(2).frame(maxWidth: 260, alignment: .leading)
            .background(.white).foregroundStyle(.black).allowsHitTesting(false).accessibilityIdentifier("scroll-report")
            .task {
                var turns: [Double] = [], last = 0.0, way = 0.0
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(16))
                    guard let view = focus.view else { continue }
                    let now = view.contentOffset.y + view.adjustedContentInset.top
                    if abs(now - last) > 8 {
                        let new: Double = now > last ? 1 : -1
                        if new != way { turns.append(last); way = new }
                        last = now
                    }
                    let trend = focus.current.map { store.trend(of: $0).count } ?? 0
                    let line = String(format: "%.0f trend %d open %@ turns ", now, trend, focus.active == focus.current ? "first" : "further")
                        + turns.suffix(8).map { String(format: "%.0f", $0) }.joined(separator: " ")
                    if line != text { text = line }
                }
            }
    }
}

#endif

/// Laid behind the posts; finds the scroll view they are in.
struct ScrollFinder: UIViewRepresentable {
    let focus: FeedFocus

    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) {
        view.found = { [focus] in focus.view = $0 }
        view.look()
    }

    final class Probe: UIView {
        var found: ((UIScrollView) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            look()
        }

        func look() {
            guard window != nil else { return }
            var parent = superview
            while let view = parent {
                if let scroll = view as? UIScrollView { found?(scroll); return }
                parent = view.superview
            }
        }
    }
}

/// Tells the focus how the list moves and how far it is pulled down past its start; letting go far enough asks for a
/// refresh. Needs iOS 18; before that the films still play, and the house in the menu refreshes.
struct FeedTracking: ViewModifier {
    let focus: FeedFocus
    var bar: FeedBar?
    var onRelease: (() -> Void)?

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .onScrollPhaseChange { old, new in
                    if old == .interacting, new != .interacting, focus.pull.armed { onRelease?() }
                    // Only a finger pulls: a list that runs back to its start by itself must not show the dot.
                    focus.pull.set(held: new == .interacting)
                    focus.move(new != .idle)
                }
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    (max(0, -(geometry.contentOffset.y + geometry.contentInsets.top)) / 2).rounded(.down) * 2
                } action: { _, pulled in
                    focus.pull.set(pulled)
                }
                .onScrollGeometryChange(for: CGFloat.self) { [start = bar?.header ?? 0, on = bar != nil] geometry in
                    guard on else { return 0 }
                    let end = max(0, geometry.contentSize.height + geometry.contentInsets.top + geometry.contentInsets.bottom - geometry.containerSize.height)
                    let y = min(end, geometry.contentOffset.y + geometry.contentInsets.top)
                    // Exactly where the Drops go away, further down only in steps.
                    return y <= start + 8 ? y : (y / 8).rounded() * 8
                } action: { _, now in
                    bar?.moved(to: now)
                    if bar != nil { focus.tint() }
                }
        } else {
            content
        }
    }
}

/// Laid behind the picture of a post, so that the focus can look how much of it is seen.
struct FocusMark: UIViewRepresentable {
    let focus: FeedFocus
    let id: String

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { focus.mark(id, view) }
}

/// Says when most of a picture is in view.
struct InView: ViewModifier {
    let report: ((Bool) -> Void)?

    func body(content: Content) -> some View {
        if let report {
            if #available(iOS 18.0, *) {
                content.onScrollVisibilityChange(threshold: 0.55) { report($0) }
                    // A page the list takes down while it is still in view (a jump, a new order) says nothing else.
                    .onDisappear { report(false) }
            } else {
                content.onAppear { report(true) }.onDisappear { report(false) }
            }
        } else {
            content
        }
    }
}

/// Where the name of the feed stands. At the start of the list it is at the left, beside the Drops, and goes away with them.
/// Then it comes out of the edge in the middle, stays there for a moment and goes; it comes back when the list moves up again.
@MainActor
final class FeedBar: ObservableObject {
    @Published private(set) var shown = true
    /// It has gone over to the middle, and the Drops have left.
    @Published private(set) var middle = false
    /// What goes under it is dark.
    @Published fileprivate(set) var dark = false
    /// The name stands in the middle.
    @Published private(set) var named = false
    /// Where on the screen the first picture of the list begins, for what may not lie on it.
    private(set) var top: CGFloat = 120
    var topMoved: (@MainActor (CGFloat) -> Void)? { didSet { topMoved?(top) } }
    func comes(_ new: CGFloat) {
        guard new != top else { return }
        top = new
        #if DEBUG
        Self.seen = new
        #endif
        topMoved?(new)
    }
    #if DEBUG
    static var seen: CGFloat = 120
    #endif
    /// That name is on the page itself as well, near its start: the one in the middle waits until that has gone.
    let waits: Bool
    /// Pictures go under it, not words.
    @Published fileprivate(set) var pictures = false
    /// How high the line with the Drops is.
    var header: CGFloat
    init(header: CGFloat = 62, waits: Bool = false) {
        self.header = header
        self.waits = waits
    }
    /// The furthest point the feed came to since the last change.
    private var turn: CGFloat = 0

    func moved(to y: CGFloat) {
        let gone = y / max(1, header)
        // A little further on than back, so that it does not change its mind under a finger that rests.
        let over = gone > (middle ? 0.2 : 0.4)
        if over != middle { middle = over }
        let name = waits ? y > (named ? 100 : 120) : over
        if name != named { named = name }
        if y <= (waits ? 120 : header) {
            turn = max(0, y)
            if !shown { shown = true }
        } else if shown {
            turn = min(turn, y)
            if y - turn > 150 { shown = false; turn = y }
        } else {
            turn = max(turn, y)
            if turn - y > 32 { shown = true; turn = y }
        }
    }

    /// The page is there again, or a new list has taken the place of the old one.
    func look(at view: UIScrollView?) {
        guard let view else { moved(to: 0); return }
        moved(to: view.contentOffset.y + view.adjustedContentInset.top)
    }
}

/// The name of the feed over the list. On the pictures the top of them turns soft under it, without an edge.
struct BarOnTheWay: View {
    @ObservedObject var bar: FeedBar
    let focus: FeedFocus
    let name: String
    let label: String
    /// Its list is open.
    let open: Bool
    let tap: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let middle = bar.middle
        ZStack(alignment: .top) {
            if #unavailable(iOS 26.0) {
                LinearGradient(colors: [.canvas.opacity(0.8), .canvas.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 96).ignoresSafeArea(.container, edges: [.top, .trailing]).opacity(middle && bar.shown ? 1 : 0)
                    .animation(.easeInOut(duration: 0.35), value: middle && bar.shown)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            // Over the whole width, under the column of the menu too, or the softness would be cut off where the picture ends.
            NameOnTheEdge(list: middle ? focus.view : nil, name: name, label: label, open: open, shown: middle && bar.shown,
                          white: bar.dark || scheme == .dark, moves: !reduceMotion, tap: tap)
                .frame(height: EdgeStrip.height).ignoresSafeArea(.container, edges: .trailing)
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .onAppear { bar.look(at: focus.view) }
    }
}

/// The plus and the Drops leave one after another, small and out of focus, when the name goes to the middle, and come back
/// the same way. They are there or they are gone, wherever the list comes to rest.
struct LeavesInTurn: ViewModifier {
    @ObservedObject var bar: FeedBar
    /// Its place in the row.
    let turn: Int
    /// Something as wide as the page: it only steps back a little. Glass keeps its own look only without a blur.
    var broad = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let gone = bar.middle, still = reduceMotion || !gone
        content
            .scaleEffect(still ? 1 : broad ? 0.9 : 0.35)
            .modifier(OutOfFocus(radius: broad ? nil : still ? 0 : 7))
            .offset(x: still || broad ? 0 : -16, y: still ? 0 : broad ? -18 : -8)
            .opacity(gone ? 0 : 1)
            .allowsHitTesting(!gone).accessibilityHidden(gone)
            .animation(.spring(duration: gone ? 0.32 : 0.46, bounce: gone ? 0 : 0.28).delay(Double(min(turn, 8)) * 0.035), value: gone)
    }
}

private struct OutOfFocus: ViewModifier {
    let radius: CGFloat?
    func body(content: Content) -> some View { if let radius { content.blur(radius: radius) } else { content } }
}

private struct PageFaceKey: EnvironmentKey { static let defaultValue: Person? = nil }
private struct PageBarKey: EnvironmentKey { static let defaultValue: FeedBar? = nil }
extension EnvironmentValues {
    /// Whose page it is: a small picture stands beside the name once the large one has gone.
    var pageFace: Person? {
        get { self[PageFaceKey.self] }
        set { self[PageFaceKey.self] = newValue }
    }
    /// Where the name of the page stands, for what goes away together with it.
    var pageBar: FeedBar? {
        get { self[PageBarKey.self] }
        set { self[PageBarKey.self] = newValue }
    }
}

/// Tells the name of the page that pictures go under it.
struct PicturesUnderName: ViewModifier {
    @Environment(\.pageBar) private var bar

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: Bool.self) { let frame = $0.frame(in: .global); return frame.minY < 36 && frame.maxY > 10 } action: { bar?.pictures = $0 }
            // How far they still are, told past SwiftUI: it changes with every step of the list.
            .onGeometryChange(for: CGFloat.self) { min(120, max(0, $0.frame(in: .global).minY)).rounded() } action: { bar?.comes($0) }
            .onDisappear { bar?.pictures = false; bar?.comes(120) }
    }
}

/// A part of what stands over a list, such as the search field: it goes away as the Drops do over the feed.
struct LeavesWithPage: ViewModifier {
    @Environment(\.pageBar) private var bar
    let turn: Int

    func body(content: Content) -> some View {
        if let bar { content.modifier(LeavesInTurn(bar: bar, turn: turn, broad: true)) } else { content }
    }
}

/// Every list behaves as the feed: what stands at its top goes away with the first movement, the name comes out of the
/// edge in the middle, leaves while the list runs on, and is there again as soon as it is moved back.
struct NameOverList: ViewModifier {
    @ObservedObject var bar: FeedBar
    /// Without a name the page only tells how far it has moved.
    let name: String?

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    let end = max(0, geometry.contentSize.height + geometry.contentInsets.top + geometry.contentInsets.bottom - geometry.containerSize.height)
                    let y = min(end, geometry.contentOffset.y + geometry.contentInsets.top)
                    return y <= 48 ? (y / 2).rounded() * 2 : (y / 8).rounded() * 8
                } action: { _, y in bar.moved(to: y) }
                .overlay { if let name { PageName(bar: bar, name: name) } }
        } else {
            content
        }
    }
}

/// The same for a list without a title of its own.
struct NamedTop: ViewModifier {
    let name: String
    @StateObject private var bar = FeedBar(header: 40)

    func body(content: Content) -> some View {
        content.environment(\.pageBar, bar).modifier(SoftEdge()).modifier(NameOverList(bar: bar, name: name))
    }
}

private struct PageName: View {
    @ObservedObject var bar: FeedBar
    let name: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.pageFace) private var person
    @EnvironmentObject private var store: SocialStore
    @State private var face: UIImage?

    /// The picture as a small circle, or the initials as everywhere else.
    private func draw(_ person: Person) async -> UIImage? {
        let side: CGFloat = 30
        if let url = store.avatar(person), let data = try? await MediaLoader.data(url),
           let image = await UIImage(data: data)?.byPreparingThumbnail(ofSize: FacePicture.size(of: data, side: side * 3)) {
            return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
                UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: side, height: side)).addClip()
                let scale = max(side / image.size.width, side / image.size.height)
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
            }.withRenderingMode(.alwaysOriginal)
        }
        let renderer = ImageRenderer(content: Avatar(person: person, size: side).environmentObject(store))
        renderer.scale = 3
        return renderer.uiImage?.withRenderingMode(.alwaysOriginal)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Letters under letters cannot be read through the softness of the system: the colour of the page fades in under
            // the name. In the dark look only close around the letters: a black band over grey rows looked dirty.
            NameOnTheEdge(list: nil, seeks: true, moved: bar.middle, veil: bar.pictures ? (scheme == .dark ? 0 : 0.6) : 0.9, spot: scheme == .dark, bar: bar, name: name, label: name, open: nil, face: face, shown: bar.named && bar.shown,
                          white: scheme == .dark, moves: !reduceMotion, tap: nil)
                // Room for the status bar of other phones above it.
                .frame(height: EdgeStrip.height + 70)
            Spacer(minLength: 0)
        }
        .ignoresSafeArea(.container, edges: [.top, .trailing])
        .task(id: person.map { "\($0.rawValue) \(store.name($0)) \(store.avatar($0)?.absoluteString ?? "")" }) {
            if let person { face = await draw(person) } else { face = nil }
        }
    }
}

private enum FacePicture {
    /// How large the picture has to be drawn to fill a square, without reading all of it.
    static func size(of data: Data, side: CGFloat) -> CGSize {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let about = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = about[kCGImagePropertyPixelWidth] as? CGFloat, let height = about[kCGImagePropertyPixelHeight] as? CGFloat,
              width > 0, height > 0 else { return CGSize(width: side, height: side) }
        let turned = (about[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        let scale = side / min(width, height)
        return CGSize(width: (turned ? height : width) * scale, height: (turned ? width : height) * scale)
    }
}

/// The bar of the system goes out of the way with the list, and nothing in the list moves for it.
struct BarGoesAway: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 27.0, *) {
            content.toolbarMinimizationBehavior(.onScrollDown, for: .navigationBar)
                .toolbarMinimizationSafeAreaAdjustment(.disabled, for: .navigationBar)
        } else {
            content
        }
    }
}

/// The soft edges of the system at a list: everywhere the same, never a strip with a line. Said to SwiftUI, which otherwise puts its own choice back on the
/// list whenever it draws it.
struct SoftEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) { content.scrollEdgeEffectStyle(.soft, for: [.top, .bottom]) } else { content }
    }
}

/// The same for a page without a title at its top, as soon as something has gone under it.
struct SoftTop: ViewModifier {
    @State private var moved = false

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .modifier(SoftEdge())
                .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 12 } action: { _, new in moved = new }
                .overlay(alignment: .top) {
                    BareEdge(on: moved).frame(height: EdgeStrip.height).ignoresSafeArea(.container, edges: .trailing)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
        } else {
            content
        }
    }
}

private struct BareEdge: UIViewRepresentable {
    let on: Bool
    func makeUIView(context: Context) -> EdgeStrip { EdgeStrip() }
    func updateUIView(_ strip: EdgeStrip, context: Context) { strip.soften(on ? strip.nearest() : nil) }
}

/// What the system makes the edge of a list soft for. It looks at what stands in here: as far down as that goes, the list
/// turns soft (UIScrollEdgeElementContainerInteraction). Without anything to read on it, it is only the very edge.
@MainActor class EdgeStrip: UIView {
    static let height: CGFloat = 72
    /// The middle of the letters.
    static let line: CGFloat = 30
    private static let narrow: CGFloat = 12
    private var edge: UIInteraction?
    private(set) weak var list: UIScrollView?
    /// Says how far the softness goes. Nothing of it is seen.
    private let reach = UILabel()
    fileprivate var tall = false { didSet { if tall != oldValue { setNeedsLayout() } } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        reach.text = " "
        reach.isAccessibilityElement = false
        addSubview(reach)
        if #available(iOS 26.0, *) {
            let edge = UIScrollEdgeElementContainerInteraction()
            edge.edge = .top
            addInteraction(edge)
            self.edge = edge
        }
    }

    required init?(coder: NSCoder) { nil }

    /// The status bar, when the strip begins under it.
    var drop: CGFloat {
        guard let window else { return 0 }
        return max(0, window.safeAreaInsets.top - convert(bounds.origin, to: window).y)
    }

    func soften(_ list: UIScrollView?) {
        if let list { self.list = list }
        guard #available(iOS 26.0, *), let edge = edge as? UIScrollEdgeElementContainerInteraction, edge.scrollView !== list else { return }
        edge.scrollView = list
    }

    /// The list this stands over.
    func nearest() -> UIScrollView? {
        func look(_ view: UIView, _ depth: Int) -> UIScrollView? {
            if let list = view as? UIScrollView, list.bounds.height > 200 {
                let place = list.convert(list.bounds, to: nil)
                return place.contains(CGPoint(x: convert(bounds, to: nil).midX, y: place.midY)) ? list : nil
            }
            guard depth > 0 else { return nil }
            for child in view.subviews { if let found = look(child, depth - 1) { return found } }
            return nil
        }
        var place = superview
        for _ in 0..<8 {
            guard let here = place else { return nil }
            if let found = look(here, 6) { return found }
            place = here.superview
        }
        return nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        reach.frame = CGRect(x: 0, y: 0, width: bounds.width, height: drop + (tall ? Self.height : Self.narrow))
    }

    /// Beside what can be tapped the finger goes to the pictures.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

/// The name of the feed as a control of the system on the edge of the list.
private struct NameOnTheEdge: UIViewRepresentable {
    let list: UIScrollView?
    /// It looks for the list itself.
    var seeks = false
    /// It looks for it only once the list has moved.
    var moved = false
    /// How much of the colour of the page lies under the letters.
    var veil: CGFloat = 0
    /// Only close around them, and not over the whole width.
    var spot = false
    /// Says where the pictures of the page begin.
    var bar: FeedBar? = nil
    let name: String
    let label: String
    /// Whether its list of choices is open; nil when it has none.
    let open: Bool?
    var face: UIImage?
    let shown: Bool
    /// The letters stand on a picture that calls for white ones.
    let white: Bool
    let moves: Bool
    /// Without anything of its own it takes the list back to its start.
    let tap: (() -> Void)?

    func makeUIView(context: Context) -> Strip { Strip() }

    func updateUIView(_ strip: Strip, context: Context) {
        if seeks { strip.stand(over: moved ? strip.nearest() ?? strip.list : nil, veil: veil, spot: spot) } else { strip.soften(list) }
        bar?.topMoved = { [weak strip] in strip?.ends(at: $0) }
        strip.tap = tap
        strip.say(name, label, open: open, white: white, face: face)
        strip.show(shown, gliding: moves)
    }

    @MainActor final class Strip: EdgeStrip {
        fileprivate var tap: (() -> Void)?
        private var shown = false
        private let button = UIButton(type: .system)
        private var said = ""
        private var alone = false
        private var strength: CGFloat = 0
        private lazy var veil: Veil = {
            let veil = Veil()
            veil.alpha = 0
            shore.clipsToBounds = true
            shore.isUserInteractionEnabled = false
            shore.addSubview(veil)
            insertSubview(shore, at: 0)
            return veil
        }()
        /// The colour close around the letters ends where the pictures begin. It is the colour of the page, so on the page
        /// that end is not seen; on a picture it was a dark stain.
        private let shore = UIView()
        private var end: CGFloat = 120

        func ends(at new: CGFloat) {
            guard new != end else { return }
            end = new
            placeShore()
        }

        private func placeShore() {
            let low = veil.spot && window != nil ? max(0, end - convert(bounds.origin, to: nil).y) : bounds.height
            shore.frame = CGRect(x: 0, y: 0, width: bounds.width, height: min(bounds.height, low))
        }

        /// The colour of the page, running out downwards.
        private final class Veil: UIView {
            override class var layerClass: AnyClass { CAGradientLayer.self }
            /// Running out to all sides.
            var spot = false { didSet { if spot != oldValue { paint() } } }
            override init(frame: CGRect) {
                super.init(frame: frame)
                isUserInteractionEnabled = false
                paint()
                registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: Veil, _: UITraitCollection) in view.paint() }
            }
            required init?(coder: NSCoder) { nil }
            override func didMoveToWindow() { super.didMoveToWindow(); paint() }
            private func paint() {
                let color = UIColor(Color.canvas).resolvedColor(with: traitCollection)
                guard let layer = layer as? CAGradientLayer else { return }
                layer.type = spot ? .radial : .axial
                layer.startPoint = spot ? CGPoint(x: 0.5, y: 0.5) : CGPoint(x: 0.5, y: 0)
                layer.endPoint = spot ? CGPoint(x: 1, y: 1) : CGPoint(x: 0.5, y: 1)
                layer.colors = [color.cgColor, color.withAlphaComponent(spot ? 0.9 : 1).cgColor, color.withAlphaComponent(0).cgColor]
                layer.locations = [0, 0.55, 1]
            }
        }

        /// A page whose list it has to find, and stands in the middle of.
        func stand(over list: UIScrollView?, veil new: CGFloat, spot: Bool) {
            alone = true
            veil.spot = spot
            soften(list)
            setNeedsLayout()
            guard new != strength else { return }
            strength = new
            if shown { UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { self.veil.alpha = new } }
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            button.addAction(UIAction { [weak self] _ in self?.tapped() }, for: .touchUpInside)
            button.layer.shadowColor = UIColor.black.cgColor
            button.layer.shadowRadius = 4
            button.layer.shadowOffset = .zero
            button.isHidden = true
            button.alpha = 0
            addSubview(button)
        }

        required init?(coder: NSCoder) { nil }

        private func tapped() {
            if let tap { tap(); return }
            guard let list else { return }
            list.setContentOffset(CGPoint(x: list.contentOffset.x, y: -list.adjustedContentInset.top), animated: !UIAccessibility.isReduceMotionEnabled)
        }

        func say(_ name: String, _ label: String, open: Bool?, white: Bool, face: UIImage?) {
            let now = "\(name) \(label) \(open.map { "\($0)" } ?? "-") \(white) \(face.map { "\(ObjectIdentifier($0).hashValue)" } ?? "")"
            guard said != now else { return }
            let first = said.isEmpty
            said = now
            var look = UIButton.Configuration.plain()
            look.attributedTitle = AttributedString(name, attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 22, weight: .bold)]))
            look.titleLineBreakMode = .byTruncatingTail
            if let open {
                look.image = UIImage(systemName: open ? "chevron.up" : "chevron.down",
                                     withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
            }
            look.imagePlacement = .trailing
            look.imagePadding = 5
            if let face {
                look.image = face
                look.imagePlacement = .leading
                look.imagePadding = 8
            }
            look.contentInsets = .zero
            look.baseForegroundColor = white ? .white : .label
            if first { button.configuration = look } else {
                UIView.transition(with: button, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction, .beginFromCurrentState]) {
                    self.button.configuration = look
                }
            }
            // A little of it close around white letters, for a bright place in the picture.
            button.layer.shadowOpacity = white ? 0.35 : 0
            button.accessibilityLabel = label
            setNeedsLayout()
            // The picture makes room for itself.
            if !first, shown, window != nil {
                UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { self.layoutIfNeeded() }
            }
        }

        /// It comes down out of the edge as the Drops go, and goes back up into it.
        func show(_ new: Bool, gliding: Bool) {
            guard new != shown else { return }
            shown = new
            tall = new
            button.isUserInteractionEnabled = new
            let away = gliding ? CGAffineTransform(translationX: 0, y: -30).scaledBy(x: 0.72, y: 0.72) : .identity
            if new {
                layoutIfNeeded()
                // From where it is, when it turns back halfway.
                if button.isHidden { button.transform = away }
                button.isHidden = false
                UIView.animate(withDuration: gliding ? 0.55 : 0.2, delay: gliding ? 0.06 : 0, usingSpringWithDamping: gliding ? 0.74 : 1,
                               initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                    self.button.transform = .identity
                }
                UIView.animate(withDuration: 0.28, delay: gliding ? 0.06 : 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]) {
                    self.button.alpha = 1
                    if self.alone { self.veil.alpha = self.strength }
                }
            } else {
                UIView.animate(withDuration: gliding ? 0.3 : 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseIn]) {
                    self.button.transform = away
                    self.button.alpha = 0
                    if self.alone { self.veil.alpha = 0 }
                } completion: { _ in
                    // What is hidden asks for no softness.
                    if !self.shown { self.button.isHidden = true }
                }
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            // In the middle of the posts, not of the whole screen.
            let room = bounds.width - safeAreaInsets.right
            let size = CGSize(width: min(max(44, room - 48), button.sizeThatFits(CGSize(width: bounds.width, height: 44)).width.rounded(.up)), height: 44)
            button.bounds = CGRect(origin: .zero, size: size)
            var middle = room / 2
            if alone, let list, list.window != nil {
                // Unfolded the list may have only a part of the page.
                let place = list.convert(list.bounds, to: self)
                let right = min(place.maxX, room)
                middle = (place.minX + right) / 2
                veil.frame = CGRect(x: place.minX, y: 0, width: right - place.minX, height: drop + Self.height)
            }
            button.center = CGPoint(x: middle, y: drop + Self.line)
            if alone, veil.spot {
                let size = CGSize(width: button.bounds.width + 120, height: 84)
                veil.frame = CGRect(x: middle - size.width / 2, y: drop + Self.line - size.height / 2, width: size.width, height: size.height)
            }
            if alone { placeShore() }
        }
    }
}

/// How far the list is pulled past its start, and whether a finger holds it there.
@MainActor
final class FeedPull: ObservableObject {
    static let threshold: CGFloat = 56
    private(set) var value: CGFloat = 0
    private(set) var held = false
    var armed: Bool { value >= Self.threshold }

    func set(_ new: CGFloat) {
        guard new != value else { return }
        if held { objectWillChange.send() }
        value = new
    }

    func set(held new: Bool) {
        guard new != held else { return }
        // A scroll through the feed never comes near its start, so there is nobody to tell.
        if value > 0 { objectWillChange.send() }
        held = new
    }
}

/// The dot of glass in the gap that opens above the newest post when it is pulled down. The letters of the name come in
/// it one at a time while the pull is held and while the feed refreshes.
struct PullHint: View {
    @ObservedObject var pull: FeedPull
    let refreshing: Bool

    var body: some View {
        let open = pull.held ? pull.value : 0
        ZStack {
            if refreshing || open > 10 {
                TrendyLoader(size: 46, glass: true)
                    .scaleEffect(refreshing ? 1 : 0.6 + 0.4 * min(1, open / FeedPull.threshold))
                    .opacity(refreshing ? 1 : min(1, (open - 10) / 24))
                    .padding(.top, refreshing ? 8 : max(0, open / 2 - 23))
            }
        }
        .accessibilityHidden(true)
        .sensoryFeedback(.impact(weight: .medium), trigger: pull.held && pull.armed) { _, armed in armed }
    }
}

/// The contenders of a trend beside each other. The list only ever moves itself sideways: a place asked for by the name of
/// what is on it is looked for in every list around it as well, and pulled the feed back whenever a trend came into view.
struct Contenders<Content: View>: View {
    let ids: [String]
    @Binding var chosen: String?
    let width: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        let list = ScrollView(.horizontal) {
            LazyHStack(spacing: 0) { content }.scrollTargetLayout().background { FeedFirst() }
        }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.paging)
        if #available(iOS 18.0, *) {
            list.modifier(Sideways(ids: ids, chosen: $chosen, width: width))
        } else {
            list.scrollPosition(id: $chosen)
        }
    }
}

@available(iOS 18.0, *)
private struct Sideways: ViewModifier {
    /// What the list does now. Nothing is drawn from it.
    private final class Hand {
        var moves = false
        var place = 0
    }

    let ids: [String]
    @Binding var chosen: String?
    let width: CGFloat
    @State private var position = ScrollPosition(x: 0)
    @State private var hand = Hand()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollPhaseChange { _, phase in hand.moves = phase == .interacting || phase == .decelerating }
            .onScrollGeometryChange(for: Int.self) { geometry in
                width > 0 ? Int((geometry.contentOffset.x / width).rounded()) : 0
            } action: { _, place in
                hand.place = place
                if hand.moves, ids.indices.contains(place), chosen != ids[place] { chosen = ids[place] }
            }
            .onAppear { go() }
            .onChange(of: chosen) { old, _ in go(gliding: old != nil && !reduceMotion) }
            // Others come in before it, or the phone is unfolded: it stays the one that is shown.
            .onChange(of: ids) { go() }
            .onChange(of: width) { go(anyway: true) }
    }

    private func go(gliding: Bool = false, anyway: Bool = false) {
        guard !hand.moves, let chosen, let place = ids.firstIndex(of: chosen), anyway || place != hand.place else { return }
        withAnimation(gliding ? .snappy : nil) { position.scrollTo(x: CGFloat(place) * width) }
    }
}
