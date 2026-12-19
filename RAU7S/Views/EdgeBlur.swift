import SwiftUI
import UIKit

/// The soft blur that lets pictures slide under the system menu on the unfolded Duo, the way text slides under a
/// title bar: a system blur that is strongest at the screen edge and fades out towards the picture.
/// It runs the whole height of the screen, so it has no top or bottom edge to see, and it is only switched on while
/// there is something under it; the blur itself is faded in and out, which keeps it sampling what is behind it.
struct EdgeBlur: UIViewRepresentable {
    var active: Bool

    func makeUIView(context: Context) -> FadingBlurView { FadingBlurView() }
    func updateUIView(_ view: FadingBlurView, context: Context) { view.setBlurred(active) }

    final class FadingBlurView: UIVisualEffectView {
        private let fade = CAGradientLayer()
        private var blurred = false

        init() {
            super.init(effect: nil)
            fade.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
            fade.locations = [0, 0.55]
            fade.startPoint = CGPoint(x: 0, y: 0.5)
            fade.endPoint = CGPoint(x: 1, y: 0.5)
            layer.mask = fade
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        func setBlurred(_ on: Bool) {
            guard on != blurred else { return }
            blurred = on
            UIView.animate(withDuration: 0.25) {
                self.effect = on ? UIBlurEffect(style: .systemUltraThinMaterial) : nil
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            fade.frame = bounds
        }
    }
}

/// What lies under the system menu on the unfolded Duo. From iOS 26 it is a pane of clear Liquid Glass along the
/// edge of the screen, so pictures sliding under the menu are bent and softened by the glass itself, the way
/// other apps' chrome does it; before that, the blur above. It only shows while something is under it.
struct SideGlass: View {
    let active: Bool
    /// Width of the system strip.
    let strip: CGFloat

    var body: some View {
        if #available(iOS 26.0, *) {
            Color.clear
                .frame(width: strip + 16)
                .frame(maxHeight: .infinity)
                .glassEffect(.clear, in: UnevenRoundedRectangle(topLeadingRadius: 30, bottomLeadingRadius: 30))
                .offset(x: strip)
                .opacity(active ? 1 : 0)
                .animation(.easeOut(duration: 0.22), value: active)
        } else {
            EdgeBlur(active: active)
                .frame(width: strip + 44)
                .offset(x: strip)
        }
    }
}
