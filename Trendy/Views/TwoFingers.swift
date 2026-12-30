import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Carries something along under two fingers, and goes on when only one of them is left on the glass. SwiftUI ends a pinch
/// with the first finger that goes and gives the other one to nobody. It only watches: everything else still gets the touches.
struct TwoFingers: UIViewRepresentable {
    let enabled: Bool
    /// How far they went since the last time, and where they are now, in points of this view.
    let moved: (CGSize, CGPoint) -> Void
    /// All of them are gone; false when the system broke it off.
    let ended: (Bool) -> Void

    /// From the second finger until the last one is gone: meanwhile no drag of one finger moves anything.
    @MainActor private(set) static var joined = false

    func makeCoordinator() -> Watch { Watch() }

    func makeUIView(context: Context) -> Place {
        let place = Place()
        place.isUserInteractionEnabled = false
        place.watch = context.coordinator
        return place
    }

    func updateUIView(_ view: Place, context: Context) {
        context.coordinator.on = enabled
        context.coordinator.moved = moved
        context.coordinator.ended = ended
    }

    static func dismantleUIView(_ view: Place, coordinator: Watch) { coordinator.leave() }

    @MainActor final class Place: UIView {
        fileprivate var watch: Watch?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { watch?.sit(on: window, for: self) } else { watch?.leave() }
        }
    }

    @MainActor final class Watch: NSObject, UIGestureRecognizerDelegate {
        fileprivate var on = false
        fileprivate var moved: (CGSize, CGPoint) -> Void = { _, _ in }
        fileprivate var ended: (Bool) -> Void = { _ in }
        private weak var place: UIView?
        private var recogniser: Follower?
        private var carrying = false
        private var last: CGPoint?
        private var count = 0

        fileprivate func sit(on window: UIWindow, for place: UIView) {
            self.place = place
            guard recogniser?.view !== window else { return }
            leave()
            let follower = Follower(target: nil, action: nil)
            follower.changed = { [weak self] touches, broken in self?.follow(touches, broken) }
            follower.cancelsTouchesInView = false
            follower.delaysTouchesEnded = false
            follower.delegate = self
            window.addGestureRecognizer(follower)
            recogniser = follower
        }

        fileprivate func leave() {
            follow([], true)
            if let recogniser { recogniser.view?.removeGestureRecognizer(recogniser) }
            recogniser = nil
        }

        private func follow(_ touches: Set<UITouch>, _ broken: Bool) {
            guard let place, !touches.isEmpty else {
                last = nil
                count = 0
                guard carrying else { return }
                carrying = false
                ended(!broken)
                // A drag of SwiftUI hears of its end a moment later.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    if self?.carrying != true { TwoFingers.joined = false }
                }
                return
            }
            let points = touches.map { $0.location(in: place) }
            let middle = CGPoint(x: points.map(\.x).reduce(0, +) / CGFloat(points.count), y: points.map(\.y).reduce(0, +) / CGFloat(points.count))
            if points.count >= 2, on, !carrying {
                carrying = true
                TwoFingers.joined = true
            }
            // With another number of fingers their middle is elsewhere: that is no move.
            if carrying, on, count == points.count, let last, last != middle {
                moved(CGSize(width: middle.x - last.x, height: middle.y - last.y), middle)
            }
            count = points.count
            last = middle
        }

        /// Only what is on the picture and on the same page: a window over it has its own fingers.
        func gestureRecognizer(_ recogniser: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard on, let place, place.window != nil, place.bounds.contains(touch.location(in: place)), let view = touch.view else { return false }
            var next: UIResponder? = place
            while let now = next, !(now is UIViewController) { next = now.next }
            guard let page = (next as? UIViewController)?.view else { return false }
            return view.isDescendant(of: page)
        }

        func gestureRecognizer(_ recogniser: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}

/// Tells where the fingers are and never takes them from anybody.
private final class Follower: UIGestureRecognizer {
    var changed: ((Set<UITouch>, Bool) -> Void)?
    private var down: Set<UITouch> = []

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        down.formUnion(touches)
        changed?(down, false)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { changed?(down, false) }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lose(touches, false) }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lose(touches, true) }

    private func lose(_ touches: Set<UITouch>, _ broken: Bool) {
        down.subtract(touches)
        changed?(down, broken)
        if down.isEmpty { state = .failed }
    }

    override func reset() {
        super.reset()
        guard !down.isEmpty else { return }
        down = []
        changed?([], true)
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
}
