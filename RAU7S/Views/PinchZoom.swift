import SwiftUI
import UIKit

/// Two fingers zoom a picture and the same fingers move it around, like on Instagram; letting go springs it back.
/// SwiftUI's own gestures cannot zoom and pan together, and a drag on the picture fights the feed for the finger
/// that should turn the page. So this listens through UIKit: one recogniser sits on the window (not one per page, as
/// the feed keeps every page it has shown), begins only when two fingers touch down inside a picture, and switches
/// the enclosing scroll views off while they are down.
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

    /// The one recogniser on the window, and the pictures that have asked for it. It hands a pinch to the picture
    /// under the fingers.
    @MainActor
    final class Hub: NSObject, UIGestureRecognizerDelegate {
        static let shared = Hub()
        private let listeners = NSHashTable<Coordinator>.weakObjects()
        private var recogniser: UIPinchGestureRecognizer?
        private weak var active: Coordinator?

        func register(_ listener: Coordinator, in window: UIWindow) {
            listeners.add(listener)
            guard recogniser?.view !== window else { return }
            if let recogniser { recogniser.view?.removeGestureRecognizer(recogniser) }
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
            pinch.delegate = self
            pinch.cancelsTouchesInView = false
            window.addGestureRecognizer(pinch)
            recogniser = pinch
        }

        func unregister(_ listener: Coordinator) {
            listeners.remove(listener)
            if listeners.count == 0, let recogniser {
                recogniser.view?.removeGestureRecognizer(recogniser)
                self.recogniser = nil
            }
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard gesture.numberOfTouches == 2 else { return false }
            for listener in listeners.allObjects {
                if let anchor = listener.anchor, anchor.window != nil, anchor.bounds.contains(gesture.location(in: anchor)) {
                    active = listener
                    return true
                }
            }
            return false
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
            active?.pinched(gesture)
            switch gesture.state {
            case .ended, .cancelled, .failed: active = nil
            default: break
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var scale: Binding<CGFloat> = .constant(1)
        var offset: Binding<CGSize> = .constant(.zero)
        fileprivate weak var anchor: Anchor?
        private var frozen: [UIScrollView] = []
        private var last = CGPoint.zero

        func attach(to anchor: Anchor) {
            self.anchor = anchor
            guard let window = anchor.window else { return }
            Hub.shared.register(self, in: window)
        }

        func detach() {
            Hub.shared.unregister(self)
            unfreeze()
        }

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

        func pinched(_ gesture: UIPinchGestureRecognizer) {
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
