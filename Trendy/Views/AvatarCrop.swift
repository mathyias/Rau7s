import SwiftUI
import ImageIO
import UIKit

/// Decoding of a picture for the profile: shrunk while it is read, so a photo of many megapixels never sits in memory whole.
enum AvatarImage {
    nonisolated static func image(from data: Data, maxSide: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: maxSide]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}

/// The picture to crop, as an item a cover can present.
struct CropItem: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// Sets a picture into the circle of the profile: two fingers zoom it, one finger moves it, and "Gotowe" hands back a
/// square of 640 px with the part that lies inside the circle.
struct AvatarCropView: View {
    let image: UIImage
    let done: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    private static let output: CGFloat = 640
    private static let maxZoom: CGFloat = 5

    @State private var zoom: CGFloat = 1
    @State private var zoomBase: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var offsetBase: CGSize = .zero
    /// The side of the square on the screen, as the view has last measured it.
    @State private var measured: CGFloat = 300

    /// The size of the picture when it just covers a square of `side` (zoom 1), and when it is zoomed.
    private func shown(_ side: CGFloat) -> CGSize {
        let cover = side / max(1, min(image.size.width, image.size.height))
        return CGSize(width: image.size.width * cover * zoom, height: image.size.height * cover * zoom)
    }

    private func clamped(_ value: CGSize, side: CGFloat) -> CGSize {
        let size = shown(side)
        let limitX = max(0, (size.width - side) / 2), limitY = max(0, (size.height - side) / 2)
        return CGSize(width: min(limitX, max(-limitX, value.width)), height: min(limitY, max(-limitY, value.height)))
    }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let side = max(160, min(proxy.size.width - 32, proxy.size.height - 220))
                let size = shown(side)
                let place = clamped(offset, side: side)
                VStack(spacing: 18) {
                    Spacer(minLength: 0)
                    ZStack {
                        // The whole square dimmed, and what stays at full strength over it.
                        picture(size: size, place: place, side: side).opacity(0.38)
                        picture(size: size, place: place, side: side)
                            .clipShape(Avatar.shape(side))
                        Avatar.shape(side).strokeBorder(.white.opacity(0.85), lineWidth: 1.5)
                    }
                    .frame(width: side, height: side)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture()
                            .onChanged { offset = clamped(CGSize(width: offsetBase.width + $0.translation.width,
                                                                 height: offsetBase.height + $0.translation.height), side: side) }
                            .onEnded { _ in offsetBase = offset }
                    )
                    .simultaneousGesture(
                        MagnifyGesture()
                            .onChanged {
                                zoom = min(Self.maxZoom, max(1, zoomBase * $0.magnification))
                                offset = clamped(offset, side: side)
                            }
                            .onEnded { _ in zoomBase = zoom; offsetBase = offset }
                    )
                    VStack(spacing: 10) {
                        Slider(value: Binding(get: { zoom }, set: { new in
                            zoom = new; zoomBase = new
                            offset = clamped(offset, side: side); offsetBase = offset
                        }), in: 1...Self.maxZoom)
                        .tint(Color.brand)
                        .frame(width: side - 32)
                        Text("Przeciągnij i powiększ, by ustawić zdjęcie w kółku.")
                            .font(.footnote).foregroundStyle(.white.opacity(0.7))
                            .multilineTextAlignment(.center)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onChange(of: side, initial: true) { _, value in measured = value }
            }
            .background(Color.black.ignoresSafeArea())
            .centeredTitle("Przytnij zdjęcie")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .rail {
                Button(action: finish) { RailLabel("Gotowe", "checkmark") }
                Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Anuluj")
            }
        }
        .measuresRail()
        // The page is black, also while the app is light.
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
    }

    private func picture(size: CGSize, place: CGSize, side: CGFloat) -> some View {
        Image(uiImage: image)
            .resizable()
            .frame(width: size.width, height: size.height)
            .offset(place)
            .frame(width: side, height: side)
            .clipped()
    }

    /// Draws the part of the picture that lies in the square into a bitmap of 640 px.
    private func finish() {
        // The view works in points of the screen; the square on the screen is mapped to the whole bitmap.
        let side = measured
        let size = shown(side)
        let place = clamped(offset, side: side)
        let k = Self.output / side
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let result = UIGraphicsImageRenderer(size: CGSize(width: Self.output, height: Self.output), format: format).image { _ in
            UIColor.black.setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: Self.output, height: Self.output))
            let rect = CGRect(x: (side - size.width) / 2 * k + place.width * k,
                              y: (side - size.height) / 2 * k + place.height * k,
                              width: size.width * k, height: size.height * k)
            image.draw(in: rect)
        }
        done(result)
        dismiss()
    }

}
