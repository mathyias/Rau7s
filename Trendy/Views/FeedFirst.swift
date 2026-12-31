import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// A thumb moves the feed in a bow and not straight up. The list of a trend, which goes sideways, took such a movement for
/// its own: the feed stayed where it was, or began and ran back. With this behind its pages it waits until it is clear
/// where the finger goes, and leaves everything that goes up or down more than a little to the feed.
struct FeedFirst: UIViewRepresentable {
    func makeUIView(context: Context) -> Place {
        let place = Place()
        place.isUserInteractionEnabled = false
        return place
    }

    func updateUIView(_ view: Place, context: Context) {}

    @MainActor final class Place: UIView {
        private weak var list: UIScrollView?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var parent = superview
            while let view = parent, !(view is UIScrollView) { parent = view.superview }
            guard let found = parent as? UIScrollView, found !== list else { return }
            list = found
            guard !(found.gestureRecognizers ?? []).contains(where: { $0 is Upright }) else { return }
            let upright = Upright(target: nil, action: nil)
            upright.sideways = found.panGestureRecognizer
            upright.cancelsTouchesInView = false
            upright.delaysTouchesEnded = false
            found.addGestureRecognizer(upright)
            found.panGestureRecognizer.require(toFail: upright)
        }
    }
}

/// Recognises a movement that goes up or down rather than sideways, and stands in the way of nothing but the list it is on.
private final class Upright: UIGestureRecognizer {
    weak var sideways: UIGestureRecognizer?
    private var start: CGPoint?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard start == nil, touches.count == 1, let touch = touches.first else { state = .failed; return }
        start = touch.location(in: nil)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible, let start, let touch = touches.first else { return }
        let now = touch.location(in: nil), aside = abs(now.x - start.x), along = abs(now.y - start.y)
        guard hypot(aside, along) >= 8 else { return }
        // Up to some 35 degrees from the level it is a swipe to the next contender.
        state = along > aside * 0.7 ? .began : .failed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { state = state == .possible ? .failed : .ended }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = state == .possible ? .failed : .cancelled }
    override func reset() { start = nil }
    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { other === sideways }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
}

/// One page at a time, and a short pull is enough. Left to itself the system goes on only after a fast flick or past the
/// half of a page, and under a thumb that leans it takes the flick for none: the feed ran back to the post it came from.
struct OnePage: ScrollTargetBehavior {
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let from = context.originalTarget.rect.minY, page = context.containerSize.height
        let way = target.rect.minY - from
        if page > 0 { target.rect.origin.y = from + (abs(way) > page * 0.1 ? (way > 0 ? page : -page) : 0) }
        // Where exactly a page begins is known to the list.
        ViewAlignedScrollTargetBehavior(limitBehavior: .always).updateTarget(&target, context: context)
    }
}
