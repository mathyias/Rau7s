import SwiftUI
import UIKit

extension View {
    /// Something that goes on for as long as a finger rests here, and stops the moment it is lifted.
    @ViewBuilder func holdToPlay(began: @escaping () -> Void, ended: @escaping () -> Void) -> some View {
        if #available(iOS 18.0, *) {
            gesture(HoldGesture(began: began, ended: ended))
        } else {
            onLongPressGesture(minimumDuration: 0.28, maximumDistance: 12, perform: began)
        }
    }
}

/// The long press of UIKit: unlike SwiftUI's it says when the finger is lifted, and it leaves a finger that moves away to
/// the scrolling feed.
@available(iOS 18.0, *)
private struct HoldGesture: UIGestureRecognizerRepresentable {
    let began: () -> Void
    let ended: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.28
        recognizer.allowableMovement = 12
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began: began()
        case .ended, .cancelled, .failed: ended()
        default: break
        }
    }
}
