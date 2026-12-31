import SwiftUI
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

/// Where the name of the feed stands. At the start of the list it is at the left, beside the Drops. When they go away it
/// springs over to the middle, stays there for a moment and goes; it comes back when the list moves up again.
@MainActor
final class FeedBar: ObservableObject {
    @Published private(set) var shown = true
    /// It has gone over to the middle, and the Drops have left.
    @Published private(set) var middle = false
    /// How far the list is pulled down past its start.
    @Published private(set) var pulled: CGFloat = 0
    /// How high the line with the Drops is.
    var header: CGFloat = 62
    /// The furthest point the feed came to since the last change.
    private var turn: CGFloat = 0

    func moved(to y: CGFloat) {
        let gone = y / max(1, header), down = max(0, -y)
        // A little further on than back, so that it does not change its mind under a finger that rests.
        let over = gone > (middle ? 0.2 : 0.4)
        if over != middle { middle = over }
        if down != pulled { pulled = down }
        if y <= header {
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
    let refreshing: Bool
    let tap: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let middle = bar.middle, light = scheme == .light
        #if DEBUG
        let own = ScreenTour.screen?.hasSuffix("-own") == true && !light
        #else
        let own = false
        #endif
        let start = bar.header - 62 + bar.pulled + (refreshing ? 62 : 0)
        ZStack(alignment: .top) {
            // On the way through the feed only the very edge is a little soft. Under the name it is more: in the dark look
            // the blur alone, without any shade, because a shade is seen coming and going.
            EdgeBlur(near: middle, deep: middle && bar.shown && own, still: reduceMotion)
                .frame(height: EdgeBlur.height).ignoresSafeArea(edges: .top)
                .allowsHitTesting(false).accessibilityHidden(true)
            if light {
                // Dark letters could not be read on a dark picture. It stays in its place and only fades.
                LinearGradient(stops: [.init(color: .canvas.opacity(0.72), location: 0), .init(color: .canvas.opacity(0.58), location: 0.4),
                                       .init(color: .canvas.opacity(0.2), location: 0.75), .init(color: .canvas.opacity(0), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 104).ignoresSafeArea(edges: .top).opacity(middle && bar.shown ? 1 : 0)
                    .animation(.easeInOut(duration: 0.35), value: middle && bar.shown)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            NameOnTheEdge(focus: focus, name: name, label: label, open: open, middle: middle, moves: !reduceMotion,
                          soft: !own && bar.shown && middle, shadow: !light && middle, tap: tap)
                .frame(height: 50)
                .offset(y: middle ? 0 : start)
                .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.18), value: middle)
                .scaleEffect(bar.shown || reduceMotion ? 1 : 0.88, anchor: .top)
                .opacity(bar.shown ? 1 : 0)
                .offset(y: bar.shown || reduceMotion ? 0 : -14)
                .allowsHitTesting(bar.shown).accessibilityHidden(!bar.shown)
                .animation(.smooth(duration: 0.35), value: bar.shown)
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .onAppear { bar.look(at: focus.view) }
    }
}

/// The upper edge of the pictures out of focus, more and more towards the top. It has no colour of its own.
private struct EdgeBlur: UIViewRepresentable {
    static let height: CGFloat = 96
    /// The narrow one that is always there on the way, and the one under the name.
    let near: Bool, deep: Bool
    let still: Bool

    func makeUIView(context: Context) -> Pane { Pane() }
    func updateUIView(_ pane: Pane, context: Context) {
        pane.near.go(near ? 0.09 : 0, still: still)
        pane.deep.go(deep ? 0.3 : 0, still: still)
    }

    @MainActor final class Pane: UIView {
        let near = Blur(height: 30), deep = Blur(height: EdgeBlur.height)

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            addSubview(deep)
            addSubview(near)
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            for blur in [near, deep] { blur.frame = CGRect(x: 0, y: 0, width: bounds.width, height: blur.height) }
        }
    }

    /// A blur of the system that is stopped early on its way to its full strength.
    @MainActor final class Blur: UIVisualEffectView {
        let height: CGFloat
        private let fade = Fade()
        private var way: UIViewPropertyAnimator?
        private var clock: CADisplayLink?
        private var strength: CGFloat = 0
        private var from: CGFloat = 0, to: CGFloat = 0
        private var began: CFTimeInterval = 0

        init(height: CGFloat) {
            self.height = height
            super.init(effect: nil)
            mask = fade
            isHidden = true
            // In the background the system runs such an animation to its end.
            NotificationCenter.default.addObserver(self, selector: #selector(again), name: UIApplication.willEnterForegroundNotification, object: nil)
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            fade.frame = bounds
        }

        override func willMove(toWindow window: UIWindow?) {
            super.willMove(toWindow: window)
            guard window == nil else { return }
            clock?.invalidate()
            clock = nil
            strength = to
            drop()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { again() }
        }

        func go(_ new: CGFloat, still: Bool) {
            guard new != to else { return }
            to = new
            guard window != nil, !still else {
                strength = new
                show()
                return
            }
            from = strength
            began = CACurrentMediaTime()
            guard clock == nil else { return }
            clock = CADisplayLink(target: self, selector: #selector(step))
            clock?.add(to: .main, forMode: .common)
        }

        @objc private func step() {
            let part = min(1, (CACurrentMediaTime() - began) / 0.35)
            strength = from + (to - from) * part * part * (3 - 2 * part)
            if part >= 1 {
                clock?.invalidate()
                clock = nil
            }
            show()
        }

        @objc private func again() {
            drop()
            show()
        }

        private func drop() {
            way?.stopAnimation(true)
            way = nil
            effect = nil
        }

        private func show() {
            guard window != nil else { return }
            isHidden = strength <= 0 || UIAccessibility.isReduceTransparencyEnabled
            // Nothing is worked out while there is nothing to see.
            guard !isHidden else { drop(); return }
            if way == nil {
                let new = UIViewPropertyAnimator(duration: 1, curve: .linear) { [weak self] in self?.effect = UIBlurEffect(style: .light) }
                new.pausesOnCompletion = true
                new.fractionComplete = 0
                way = new
                // What lies over the blur is its shade.
                for shade in subviews.dropFirst() { shade.isHidden = true }
            }
            way?.fractionComplete = strength
        }
    }

    private final class Fade: UIView {
        override class var layerClass: AnyClass { CAGradientLayer.self }

        override init(frame: CGRect) {
            super.init(frame: frame)
            guard let layer = layer as? CAGradientLayer else { return }
            layer.colors = [1, 0.9, 0.45, 0].map { UIColor.black.withAlphaComponent($0).cgColor }
            layer.locations = [0, 0.4, 0.72, 1]
        }

        required init?(coder: NSCoder) { nil }
    }
}

/// The plus and the Drops leave one after another, small and out of focus, when the name goes to the middle, and come back
/// the same way. They are there or they are gone, wherever the list comes to rest.
struct LeavesInTurn: ViewModifier {
    @ObservedObject var bar: FeedBar
    /// Its place in the row.
    let turn: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let gone = bar.middle, still = reduceMotion || !gone
        content
            .scaleEffect(still ? 1 : 0.35)
            .blur(radius: still ? 0 : 7)
            .offset(x: still ? 0 : -16, y: still ? 0 : -8)
            .opacity(gone ? 0 : 1)
            .allowsHitTesting(!gone).accessibilityHidden(gone)
            .animation(.spring(duration: gone ? 0.32 : 0.46, bounce: gone ? 0 : 0.28).delay(Double(min(turn, 8)) * 0.035), value: gone)
    }
}

/// The edge of a list under what stands on it: soft, never a strip with a line. Said to SwiftUI, which otherwise puts its
/// own choice back on the list whenever it draws it.
struct SoftEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) { content.scrollEdgeEffectStyle(.soft, for: .top) } else { content }
    }
}

/// The name as a control of the system on the edge of the list. From iOS 26 on the system itself softens the pictures
/// that go under it.
struct NameOnTheEdge: UIViewRepresentable {
    let focus: FeedFocus
    let name: String
    let label: String
    let open: Bool
    let middle: Bool
    let moves: Bool
    let soft: Bool
    /// A little of it close around the letters, for a bright picture.
    let shadow: Bool
    let tap: () -> Void

    func makeUIView(context: Context) -> Strip { Strip() }

    func updateUIView(_ strip: Strip, context: Context) {
        strip.soften(soft ? focus.view : nil)
        strip.shadow = shadow
        strip.tap = tap
        strip.say(name, label, open: open)
        strip.go(middle, gliding: moves)
    }

    @MainActor final class Strip: UIView {
        fileprivate var tap: (() -> Void)?
        fileprivate var shadow = false { didSet { button.layer.shadowOpacity = shadow ? 0.5 : 0 } }
        private var middle = false
        private let button = UIButton(type: .system)
        private var edge: UIInteraction?
        private var said = ""

        override init(frame: CGRect) {
            super.init(frame: frame)
            button.addAction(UIAction { [weak self] _ in self?.tap?() }, for: .touchUpInside)
            button.layer.shadowColor = UIColor.black.cgColor
            button.layer.shadowRadius = 4
            button.layer.shadowOffset = .zero
            addSubview(button)
            if #available(iOS 26.0, *) {
                let edge = UIScrollEdgeElementContainerInteraction()
                edge.edge = .top
                addInteraction(edge)
                self.edge = edge
            }
        }

        required init?(coder: NSCoder) { nil }

        func soften(_ list: UIScrollView?) {
            guard #available(iOS 26.0, *), let edge = edge as? UIScrollEdgeElementContainerInteraction, edge.scrollView !== list else { return }
            edge.scrollView = list
        }

        func say(_ name: String, _ label: String, open: Bool) {
            guard said != "\(name) \(label) \(open)" else { return }
            said = "\(name) \(label) \(open)"
            var look = UIButton.Configuration.plain()
            look.attributedTitle = AttributedString(name, attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 17, weight: .bold)]))
            look.image = UIImage(systemName: open ? "chevron.up" : "chevron.down",
                                 withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
            look.imagePlacement = .trailing
            look.imagePadding = 4
            look.contentInsets = .zero
            look.baseForegroundColor = .label
            button.configuration = look
            button.accessibilityLabel = label
            setNeedsLayout()
        }

        func go(_ new: Bool, gliding: Bool) {
            guard new != middle else { return }
            middle = new
            setNeedsLayout()
            guard gliding, window != nil else { return }
            UIView.animate(springDuration: 0.5, bounce: 0.18, options: [.beginFromCurrentState, .allowUserInteraction]) { self.layoutIfNeeded() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            let width = button.sizeThatFits(CGSize(width: bounds.width, height: 44)).width.rounded(.up)
            button.frame = CGRect(x: middle ? (bounds.width - width) / 2 : 14, y: 6, width: width, height: 44)
        }

        /// Beside the name the finger goes to the pictures.
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            let hit = super.hitTest(point, with: event)
            return hit === self ? nil : hit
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
