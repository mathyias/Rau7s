import SwiftUI
import UIKit

/// Two fingers zoom a picture and the same fingers move it around, like on Instagram; letting go springs it back.
/// SwiftUI's own gestures cannot zoom and pan together, and a drag on the picture fights the feed for the finger
/// that should turn the page. So this listens through UIKit: the recogniser sits on the window, begins only when
/// two fingers touch down inside the picture, and switches the enclosing scroll views off while they are down.
struct PinchZoomLayer: UIViewRepresentable {
    @Binding var scale: CGFloat
    @Binding var offset: CGSize

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> Anchor {
        let view = Anchor()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.onWindow = { [weak coordinator = context.coordinator] anchor in coordinator?.attach(to: anchor) }
        return view
    }

    func updateUIView(_ view: Anchor, context: Context) {
        context.coordinator.scale = $scale
        context.coordinator.offset = $offset
    }

    static func dismantleUIView(_ view: Anchor, coordinator: Coordinator) { coordinator.detach() }

    /// An invisible view that has the frame of the picture and tells when it reaches a window.
    final class Anchor: UIView {
        var onWindow: ((Anchor) -> Void)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            onWindow?(self)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var scale: Binding<CGFloat> = .constant(1)
        var offset: Binding<CGSize> = .constant(.zero)
        private weak var anchor: Anchor?
        private var recogniser: UIPinchGestureRecognizer?
        private var frozen: [UIScrollView] = []
        private var last = CGPoint.zero

        func attach(to anchor: Anchor) {
            detach()
            guard let window = anchor.window else { return }
            self.anchor = anchor
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
            pinch.delegate = self
            pinch.cancelsTouchesInView = false
            window.addGestureRecognizer(pinch)
            recogniser = pinch
        }

        func detach() {
            if let recogniser { recogniser.view?.removeGestureRecognizer(recogniser) }
            recogniser = nil
            unfreeze()
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let anchor, anchor.window != nil, gesture.numberOfTouches == 2 else { return false }
            return anchor.bounds.contains(gesture.location(in: anchor))
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        private func freeze() {
            var view: UIView? = anchor
            while let current = view {
                if let scroller = current as? UIScrollView, scroller.isScrollEnabled {
                    scroller.isScrollEnabled = false
                    frozen.append(scroller)
                }
                view = current.superview
            }
        }

        private func unfreeze() {
            for scroller in frozen { scroller.isScrollEnabled = true }
            frozen = []
        }

        @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
            guard let anchor else { return }
            let point = gesture.location(in: anchor)
            switch gesture.state {
            case .began:
                freeze()
                last = point
            case .changed:
                let old = scale.wrappedValue
                let new = min(max(gesture.scale, 1), 5)
                let ratio = new / old
                let centre = CGPoint(x: anchor.bounds.midX, y: anchor.bounds.midY)
                var moved = offset.wrappedValue
                // The point under the fingers stays under them while zooming, and follows them as they move.
                moved.width = moved.width * ratio + (point.x - centre.x) * (1 - ratio) + (point.x - last.x)
                moved.height = moved.height * ratio + (point.y - centre.y) * (1 - ratio) + (point.y - last.y)
                let room = CGSize(width: anchor.bounds.width / 2 * (new - 1), height: anchor.bounds.height / 2 * (new - 1))
                moved.width = min(max(moved.width, -room.width), room.width)
                moved.height = min(max(moved.height, -room.height), room.height)
                scale.wrappedValue = new
                offset.wrappedValue = moved
                last = point
            case .ended, .cancelled, .failed:
                unfreeze()
                withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                    scale.wrappedValue = 1
                    offset.wrappedValue = .zero
                }
            default:
                break
            }
        }
    }
}
