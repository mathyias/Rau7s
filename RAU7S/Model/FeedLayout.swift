import Foundation

/// Dimensions are those of the page after the app header and safe areas.
struct FeedLayout {
    let split: Bool
    let inset: CGFloat
    let gap: CGFloat
    let panel: CGFloat
    let width: CGFloat
    let scrollDetails: Bool

    /// A dedicated 60 pt side column only pays off where there is width to spare:
    /// next to the Duo system strip (a large trailing safe-area inset) or on wide
    /// and landscape screens. A normal portrait phone keeps the bottom bar.
    static func sideControls(_ size: CGSize, trailingInset: CGFloat = 0) -> Bool {
        guard size.width >= 350, size.height >= 370 else { return false }
        return trailingInset >= 40 || size.width >= 600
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
        scrollDetails = accessibility || size.height < 380
    }
}
