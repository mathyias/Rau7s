import SwiftUI
import UIKit

/// The scroll view under the feed, spoken to directly. SwiftUI's own `scrollPosition(id:)` holds on to a page: each time
/// the page in view changed, or a post of the feed was drawn again, it put the list back to where that page should be.
/// In a feed that scrolls freely that was seen as a tremble during the swipe, and as a step back and a gap after the
/// house was tapped. Here nothing touches the position while a finger or its momentum moves the feed; the only places
/// that are set are exact ones, counted from the newest post at the right end.
@MainActor
final class FeedScroll {
    let pull = FeedPull()
    let motion = FeedMotion()
    /// The post in view, counted from the newest (0).
    private(set) var index = 0
    /// Called when another post comes into view. It does not go through the state of the feed: a swipe draws nothing again.
    var onPage: ((Int) -> Void)?

    private weak var view: UIScrollView?
    private var observers: [NSKeyValueObservation] = []
    private var pageWidth: CGFloat = 0
    /// A distance from the end that is kept while the posts in the feed change.
    private var pinned: CGFloat?
    private var pinning: Task<Void, Never>?
    private var homing: Task<Void, Never>?

    /// The offset at which the newest post rests.
    private func end(_ view: UIScrollView) -> CGFloat {
        max(-view.adjustedContentInset.left,
            view.contentSize.width + view.adjustedContentInset.right - view.bounds.width)
    }

    /// How far the feed is from its newest post: 0 there, below 0 when pulled past it.
    private var distance: CGFloat? {
        guard let view, view.contentSize.width > 1, view.bounds.width > 1 else { return nil }
        return end(view) - view.contentOffset.x
    }

    func attach(_ found: UIScrollView, pageWidth: CGFloat) {
        self.pageWidth = pageWidth
        guard found !== view else { return }
        view = found
        // A new scroll view (the phone was folded or unfolded): the same post, at the new width.
        pin(CGFloat(index) * pageWidth)
        observers = [
            found.observe(\.contentOffset) { [weak self] _, _ in MainActor.assumeIsolated { self?.moved() } },
            found.observe(\.contentSize) { [weak self] _, _ in MainActor.assumeIsolated { self?.moved() } },
        ]
        moved()
    }

    private func moved() {
        guard let view, let distance else { return }
        if view.isTracking { pinned = nil }
        if let pinned {
            if abs(distance - pinned) > 0.5 {
                view.contentOffset.x = max(-view.adjustedContentInset.left, end(view) - pinned)
            }
            return
        }
        pull.set(max(0, -distance / 2).rounded(.down) * 2)
        guard pageWidth > 1 else { return }
        let now = max(0, Int((distance / pageWidth).rounded()))
        if now != index {
            index = now
            onPage?(now)
        }
    }

    /// `now` is false when the distance only comes true once the posts that are about to be added are in.
    private func pin(_ distance: CGFloat, now: Bool = true) {
        pinned = distance
        pinning?.cancel()
        pinning = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.pinned = nil
            self?.moved()
        }
        if now { moved() }
    }

    /// Called right before posts are added: `newer` of them come after the newest one, any number before the oldest.
    /// What is on screen stays where it is.
    func keepPlace(newer: Int = 0) {
        guard let distance else { return }
        pin(max(0, distance) + CGFloat(newer) * pageWidth, now: newer == 0)
        index += newer
    }

    /// The posts themselves have changed (one was deleted): the post at this place is the one to look at.
    func show(_ place: Int) {
        index = place
        pin(CGFloat(place) * pageWidth)
    }

    /// Runs to the newest post. From far away only the last two pages are run through: building all the others on the way
    /// would make it stumble. Returns once the feed is there, exactly.
    func toNewest() async {
        homing?.cancel()
        let run = Task { [weak self] in
            guard let self, let view = self.view, let distance = self.distance else { return }
            self.pinning?.cancel()
            self.pinned = nil
            // Stops a swipe that is still coasting.
            view.setContentOffset(view.contentOffset, animated: false)
            if distance > self.pageWidth * 2 { view.contentOffset.x = self.end(view) - self.pageWidth * 2 }
            guard abs(self.distance ?? 0) > 0.5 else { return }
            self.motion.moving = true
            view.setContentOffset(CGPoint(x: self.end(view), y: view.contentOffset.y), animated: true)
            try? await Task.sleep(for: .milliseconds(480))
            guard !Task.isCancelled else { return }
            if !view.isTracking, !view.isDecelerating {
                if abs(self.distance ?? 0) > 0.5 { view.contentOffset.x = self.end(view) }
                self.motion.moving = false
            }
        }
        homing = run
        await run.value
    }

    #if DEBUG
    /// Moves the feed at an even pace and writes down what came in its way. tools/screens.sh prints it: numbers only.
    func probe(home: @MainActor () -> Void) async {
        var lines: [String] = []
        if let view {
            lines.append("width \(Int(view.bounds.width)) page \(Int(pageWidth)) content \(Int(view.contentSize.width)) start \(distance ?? -1)")
            let clock = ProbeClock()
            let from = view.contentOffset.x
            let reach = min(pageWidth * 7, from + view.adjustedContentInset.left)
            // Twice over the same posts: the first time they are built on the way, the second time they are there already.
            for pass in ["first", "second"] {
                view.contentOffset.x = from
                try? await Task.sleep(for: .seconds(1))
                var last: CGFloat?
                var nudges = 0, slow = 0, frames = 0, worst: CGFloat = 0, longest = 0.0
                await clock.run(seconds: 4) { time, gap in
                    if let last, abs(view.contentOffset.x - last) > 1 {
                        nudges += 1
                        worst = max(worst, abs(view.contentOffset.x - last))
                    }
                    frames += 1
                    if gap > 0.034 { slow += 1 }
                    longest = max(longest, gap)
                    view.contentOffset.x = ((from - reach * CGFloat(time / 4)) * 3).rounded() / 3
                    last = view.contentOffset.x
                }
                lines.append("\(pass) swipe: frames \(frames) slow \(slow) longest \(Int(longest * 1000)) ms, moved by others \(nudges) times, at most \(Int(worst)) pt, page \(index)")
            }
            var back = 0, previous = view.contentOffset.x
            home()
            await clock.run(seconds: 4) { _, _ in
                if view.contentOffset.x < previous - 1 { back += 1 }
                previous = view.contentOffset.x
            }
            lines.append("house: steps back \(back), distance from the newest \(distance ?? -1), page \(index)")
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
#endif

/// Laid behind the pages; finds the scroll view they are in.
struct ScrollFinder: UIViewRepresentable {
    let scroll: FeedScroll
    let pageWidth: CGFloat

    func makeUIView(context: Context) -> Probe { Probe() }

    func updateUIView(_ view: Probe, context: Context) {
        view.found = { [scroll, pageWidth] in scroll.attach($0, pageWidth: pageWidth) }
        view.look()
    }

    final class Probe: UIView {
        var found: ((UIScrollView) -> Void)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }
        required init?(coder: NSCoder) { nil }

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

/// How far the newest post is pulled past the right edge, and whether a finger holds it there.
@MainActor
final class FeedPull: ObservableObject {
    /// How far the scroll view is pulled past its end, not how far the finger moves: the rubber band gives about a third.
    static let threshold: CGFloat = 32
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
        // A swipe through the feed never comes near the end, so there is nobody to tell.
        if value > 0 { objectWillChange.send() }
        held = new
    }
}
