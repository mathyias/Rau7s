import Foundation

/// Dimensions are those of the page after the app header and safe areas.
struct FeedLayout {
    let split: Bool
    let inset: CGFloat
    let gap: CGFloat
    let panel: CGFloat
    let width: CGFloat
    let scrollDetails: Bool

    static func sideControls(_ size: CGSize) -> Bool {
        size.width >= 350 && size.height >= 370
    }

    init(size: CGSize, regular: Bool, accessibility: Bool) {
        width = min(1180, max(0, size.width))
        let landscape = width > size.height * 1.16
        split = width >= (accessibility ? 830 : regular ? 610 : 650)
            || (landscape && width >= (accessibility ? 740 : 510))
        inset = split ? (width >= 740 ? 20 : 10) : (width < 380 ? 8 : 14)
        gap = width >= 740 ? 20 : 12
        let available = max(0, width - 2 * inset - gap)
        panel = min(460, max(min(274, available * 0.54), available * 0.43))
        scrollDetails = accessibility || size.height < 475
    }
}
