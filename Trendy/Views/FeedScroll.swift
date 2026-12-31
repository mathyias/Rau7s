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

    func see(_ id: String, _ on: Bool) {
        if on { seen.insert(id) } else { seen.remove(id) }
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
            guard let id = order.first(where: seen.contains) ?? current ?? order.first, order.contains(id) else { return }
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

/// Where the feed is, in pages, and every turn it took on the way: UITests/TapTests.swift reads it.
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
                    let inset = view.adjustedContentInset, page = view.bounds.height - inset.top - inset.bottom
                    guard page > 0 else { continue }
                    let now = (view.contentOffset.y + inset.top) / page
                    if abs(now - last) > 0.02 {
                        let new: Double = now > last ? 1 : -1
                        if new != way { turns.append(last); way = new }
                        last = now
                    }
                    let trend = focus.current.map { store.trend(of: $0).count } ?? 0
                    let line = String(format: "%.2f trend %d open %@ turns ", now, trend, focus.active == focus.current ? "first" : "further")
                        + turns.suffix(8).map { String(format: "%.2f", $0) }.joined(separator: " ")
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
                .onScrollGeometryChange(for: CGPoint.self) { geometry in
                    guard bar != nil else { return .zero }
                    // Where the list is, in steps, and how high a page is.
                    return CGPoint(x: geometry.containerSize.height, y: (geometry.contentOffset.y / 8).rounded() * 8)
                } action: { _, now in
                    bar?.moved(to: now.y, page: now.x, held: focus.pull.held)
                }
        } else {
            content
        }
    }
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

/// Whether the name of the feed is shown over the pictures: it comes when a finger moves the feed back up and goes when it
/// moves on. The first page has it above its picture.
@MainActor
final class FeedBar: ObservableObject {
    @Published private(set) var shown = false
    /// The furthest point the feed came to since the last change.
    private var turn: CGFloat = 0

    func moved(to y: CGFloat, page: CGFloat, held: Bool) {
        guard page > 0 else { return }
        if y < page * 0.9 {
            turn = y
            if shown { shown = false }
        } else if shown {
            turn = min(turn, y)
            if held, y - turn > 32 { shown = false; turn = y }
        } else {
            turn = max(turn, y)
            // Back to the first page there is nothing to show: it has its own.
            if held, turn - y > 32, y > page { shown = true; turn = y }
        }
    }

    #if DEBUG
    func pose(_ on: Bool) { shown = on }
    #endif
}

/// It stands in the middle, on the picture itself: the top of the picture turns soft under it, without an edge, as under
/// the bars of the system.
struct BarOnTheWay<Content: View>: View {
    @ObservedObject var bar: FeedBar
    let focus: FeedFocus
    let name: String
    let label: String
    /// Its list is open.
    let open: Bool
    let tap: () -> Void
    /// Before iOS 26, which has no soft edge of its own.
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            if bar.shown, #available(iOS 26.0, *) {
                NameOnTheEdge(focus: focus, name: name, label: label, open: open, tap: tap)
                    .frame(height: 50)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            } else if bar.shown {
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.4),
                                                     .init(color: .black.opacity(0.4), location: 0.72), .init(color: .clear, location: 1)],
                                             startPoint: .top, endPoint: .bottom))
                    // In the colour of the page, so that the words can be read on any picture.
                    LinearGradient(stops: [.init(color: .canvas.opacity(0.62), location: 0), .init(color: .canvas.opacity(0.45), location: 0.42),
                                           .init(color: .canvas.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                }
                .frame(height: 104).ignoresSafeArea(edges: .top)
                .allowsHitTesting(false).accessibilityHidden(true)
                .transition(.opacity)
                content
                    .padding(.leading, 8).frame(height: 44)
                    .dynamicTypeSize(...DynamicTypeSize.large)
                    .padding(.top, 6)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .animation(.easeOut(duration: 0.22), value: bar.shown)
    }
}

/// The edge of a list under what stands on it: soft, never a strip with a line. Said to SwiftUI, which otherwise puts its
/// own choice back on the list whenever it draws it.
struct SoftEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) { content.scrollEdgeEffectStyle(.soft, for: .top) } else { content }
    }
}

/// The name as a control of the system on the edge of the list. The system itself softens the pictures that go under it.
@available(iOS 26.0, *)
struct NameOnTheEdge: UIViewRepresentable {
    let focus: FeedFocus
    let name: String
    let label: String
    let open: Bool
    let tap: () -> Void

    func makeUIView(context: Context) -> Strip {
        let strip = Strip()
        strip.edge.edge = .top
        strip.addInteraction(strip.edge)
        return strip
    }

    func updateUIView(_ strip: Strip, context: Context) {
        if strip.edge.scrollView !== focus.view { strip.edge.scrollView = focus.view }
        strip.tap = tap
        strip.say(name, label, open: open)
    }

    @MainActor final class Strip: UIView {
        let edge = UIScrollEdgeElementContainerInteraction()
        fileprivate var tap: (() -> Void)?
        private let button = UIButton(type: .system)

        override init(frame: CGRect) {
            super.init(frame: frame)
            button.translatesAutoresizingMaskIntoConstraints = false
            button.addAction(UIAction { [weak self] _ in self?.tap?() }, for: .touchUpInside)
            addSubview(button)
            NSLayoutConstraint.activate([button.centerXAnchor.constraint(equalTo: centerXAnchor),
                                         button.topAnchor.constraint(equalTo: topAnchor, constant: 6),
                                         button.heightAnchor.constraint(equalToConstant: 44)])
        }

        required init?(coder: NSCoder) { nil }

        func say(_ name: String, _ label: String, open: Bool) {
            var look = UIButton.Configuration.plain()
            look.attributedTitle = AttributedString(name, attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 18, weight: .bold)]))
            look.image = UIImage(systemName: open ? "chevron.up" : "chevron.down",
                                 withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
            look.imagePlacement = .trailing
            look.imagePadding = 5
            look.baseForegroundColor = .label
            button.configuration = look
            button.accessibilityLabel = label
        }

        /// Beside the name the finger goes to the pictures.
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            let hit = super.hitTest(point, with: event)
            return hit === self ? nil : hit
        }
    }
}

/// What stands at the top of a picture makes room for the name of the feed.
struct UnderBar: ViewModifier {
    let bar: FeedBar
    @State private var lower = false

    func body(content: Content) -> some View {
        content
            .padding(.top, lower ? 48 : 0)
            .animation(.easeOut(duration: 0.22), value: lower)
            .onReceive(bar.$shown) { lower = $0 }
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
