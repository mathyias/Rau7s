import Foundation

/// Dimensions are those of the page after the app header and safe areas.
struct FeedLayout {
    let split: Bool
    let inset: CGFloat
    let gap: CGFloat
    let panel: CGFloat
    let width: CGFloat
    let scrollDetails: Bool

    init(size: CGSize, regular: Bool, accessibility: Bool) {
        width = min(1180, max(0, size.width))
        let landscape = width > size.height * 1.16
        split = width >= (accessibility ? 830 : regular ? 610 : 650)
            || (landscape && width >= (accessibility ? 740 : 510))
        inset = split ? (width >= 740 ? 20 : 10) : (width < 380 ? 8 : 14)
        gap = width >= 740 ? 20 : 12
        let available = max(0, width - 2 * inset - gap)
        panel = min(460, max(min(274, available * 0.54), available * 0.48))
        scrollDetails = accessibility || size.height < 380
    }
}

extension FeedLayout {
    /// Side margin of a page's first row (the pills, the search field) and of grids. On the unfolded Duo, 12 pt puts the
    /// row against the rounded frame, so wide pages get more room; narrow ones keep the snug 12 pt.
    static func margin(forWidth width: CGFloat) -> CGFloat { width >= 630 ? 24 : 12 }
}

/// Where the advertisements stand among the posts of the feed.
enum AdPlaces {
    static let mark = "ad-"

    /// The pages of the feed in their order: after every `every` posts one of them, never the last page. The number
    /// says which one it is, counted from 0, so that a page keeps its name while older posts are added.
    static func weave(_ posts: [String], every: Int, on: Bool) -> [String] {
        guard on, every > 0, posts.count > every else { return posts }
        var pages: [String] = []
        for (index, id) in posts.enumerated() {
            if index > 0, index.isMultiple(of: every) { pages.append(mark + String(index / every - 1)) }
            pages.append(id)
        }
        return pages
    }

    /// The number of the advertisement, or nil for a post.
    static func number(_ page: String) -> Int? {
        page.hasPrefix(mark) ? Int(page.dropFirst(mark.count)) : nil
    }
}
