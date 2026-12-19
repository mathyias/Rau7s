import SwiftUI
import UIKit

/// The soft blur that lets pictures slide under the system menu on the unfolded Duo, the way text slides under a
/// title bar: a system blur that is strongest at the screen edge and fades out towards the picture.
/// It is placed over the strip and only shown while the pages move.
struct EdgeBlur: UIViewRepresentable {
    func makeUIView(context: Context) -> FadingBlurView { FadingBlurView() }
    func updateUIView(_ view: FadingBlurView, context: Context) {}

    final class FadingBlurView: UIVisualEffectView {
        private let fade = CAGradientLayer()

        init() {
            super.init(effect: UIBlurEffect(style: .systemUltraThinMaterial))
            fade.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
            fade.locations = [0, 0.5]
            fade.startPoint = CGPoint(x: 0, y: 0.5)
            fade.endPoint = CGPoint(x: 1, y: 0.5)
            layer.mask = fade
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func layoutSubviews() {
            super.layoutSubviews()
            fade.frame = bounds
        }
    }
}
