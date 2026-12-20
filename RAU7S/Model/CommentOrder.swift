import Foundation

/// How the comments under a post are ordered: the newest first, or the ones with the most likes first (the newer
/// of two equally liked ones above). A comment that is still being sent has no time yet and counts as the newest.
enum CommentOrder: String, CaseIterable, Identifiable {
    case newest, popular

    var id: String { rawValue }

    func sorted(_ items: [Comment]) -> [Comment] {
        items.sorted { a, b in
            let first = a.created ?? .distantFuture
            let second = b.created ?? .distantFuture
            if self == .popular, a.likeCount != b.likeCount { return a.likeCount > b.likeCount }
            return first > second
        }
    }
}
