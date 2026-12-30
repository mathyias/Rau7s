import UIKit

/// A swipe down anywhere above the keyboard puts it away, on every page of the app and in every sheet: also where nothing
/// scrolls, or where there is too little on the page to scroll. It only watches, so whatever lies under the finger still
/// gets the touch.
@MainActor
final class KeyboardSwipe: NSObject, UIGestureRecognizerDelegate {
    static let shared = KeyboardSwipe()

    private var isUp = false
    private let watched = NSHashTable<UIWindow>.weakObjects()
    /// The finger came down on the field itself, where a slow move chooses text.
    private var inField = false

    func start() {
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(shown), name: UIResponder.keyboardWillShowNotification, object: nil)
        center.addObserver(self, selector: #selector(hidden), name: UIResponder.keyboardDidHideNotification, object: nil)
    }

    @objc private func shown() {
        isUp = true
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows where !watched.contains(window) {
                let swipe = UIPanGestureRecognizer(target: self, action: #selector(swiped))
                swipe.cancelsTouchesInView = false
                swipe.delaysTouchesEnded = false
                swipe.maximumNumberOfTouches = 1
                swipe.delegate = self
                window.addGestureRecognizer(swipe)
                watched.add(window)
            }
        }
    }

    @objc private func hidden() { isUp = false }

    @objc private func swiped(_ swipe: UIPanGestureRecognizer) {
        guard isUp, swipe.state == .changed || swipe.state == .ended, let window = swipe.view else { return }
        let moved = swipe.translation(in: window)
        guard moved.y > 28, moved.y > abs(moved.x) * 1.5, !inField || swipe.velocity(in: window).y > 450 else { return }
        isUp = false
        window.endEditing(true)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard isUp else { return false }
        inField = false
        var view = touch.view
        while let current = view {
            if current is UITextField { inField = true; break }
            if let text = current as? UITextView {
                // A long text scrolls under the finger.
                if text.isScrollEnabled, text.contentSize.height > text.bounds.height + 1 { return false }
                inField = true
                break
            }
            view = current.superview
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}
