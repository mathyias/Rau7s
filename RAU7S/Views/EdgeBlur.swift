import SwiftUI
import UIKit

/// The glass strip under the system menu on the unfolded Duo: a system blur along the whole right edge, from the top of
/// the screen to the bottom, that melts away towards the pictures instead of ending in a straight line. Clock, network,
/// logo and menu stand on it, so they do not merge with the picture sliding beneath.
/// It runs the full height of the screen, so it has no top or bottom edge to see, and it is only switched on while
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
            // Strongest at the screen edge, an even slope towards the picture.
            fade.colors = [
                UIColor.clear.cgColor,
                UIColor.black.withAlphaComponent(0.25).cgColor,
                UIColor.black.withAlphaComponent(0.65).cgColor,
                UIColor.black.cgColor,
            ]
            fade.locations = [0, 0.3, 0.55, 0.82]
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

/// The strip itself: the system's Liquid Glass on iOS 26 and later, the plain blur before that. The glass is clear (it
/// takes no tint of its own) and melts away towards the pictures with the same slope as the blur did.
struct GlassStrip: View {
    var active: Bool

    var body: some View {
        if #available(iOS 26.0, *) {
            Color.clear
                .glassEffect(.clear, in: Rectangle())
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black.opacity(0.25), location: 0.3),
                            .init(color: .black.opacity(0.65), location: 0.55),
                            .init(color: .black, location: 0.82),
                        ],
                        startPoint: .leading, endPoint: .trailing
                    )
                )
                .opacity(active ? 1 : 0)
                .animation(.smooth(duration: 0.25), value: active)
        } else {
            EdgeBlur(active: active)
        }
    }
}

/// The pictures end at the right edge of the comments panel, with the panel's rounded corners, so nothing shows past it.
struct UnderPanelClip: ViewModifier {
    let on: Bool
    let edge: CGFloat

    func body(content: Content) -> some View {
        if on {
            content.mask(alignment: .leading) {
                UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0,
                                       bottomTrailingRadius: 22, topTrailingRadius: 22, style: .continuous)
                    .frame(width: max(0, edge))
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        } else {
            content
        }
    }
}

/// A sheet of glass under the comments panel: the same height and rounded shape as the panel, reaching `reach` points
/// out to its left. The panel covers it; what shows is the part beside the panel, which melts away from the panel.
struct GlassUnderPanel: View {
    var active: Bool
    var reach: CGFloat

    var body: some View {
        GeometryReader { g in
            let w = max(1, g.size.width)
            let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
            let taper = LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black.opacity(0.25), location: reach * 0.4 / w),
                    .init(color: .black.opacity(0.65), location: reach * 0.75 / w),
                    .init(color: .black, location: reach / w),
                    .init(color: .black, location: 1),
                ],
                startPoint: .leading, endPoint: .trailing
            )
            Group {
                if #available(iOS 26.0, *) {
                    Color.clear.glassEffect(.clear, in: shape)
                } else {
                    shape.fill(.ultraThinMaterial)
                }
            }
            .mask(taper)
            .padding(.vertical, 10)
            .opacity(active ? 1 : 0)
            .animation(.smooth(duration: 0.25), value: active)
        }
    }
}
