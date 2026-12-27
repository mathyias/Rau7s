import Foundation

@main
struct CommentOrderTests {
    static func main() {
        let me = Person(rawValue: "me"), you = Person(rawValue: "you")
        func comment(_ text: String, _ age: TimeInterval?, likes: Set<Person>? = nil) -> Comment {
            Comment(author: me, text: text, parent: nil, created: age.map { Date(timeIntervalSince1970: 1000 - $0) }, likedBy: likes)
        }
        let old = comment("old", 30, likes: [me, you])
        let mid = comment("mid", 20)
        let new = comment("new", 10, likes: [you])
        let sending = comment("sending", nil)
        let all = [old, mid, new, sending]
        precondition(CommentOrder.newest.sorted(all).map(\.text) == ["sending", "new", "mid", "old"])
        precondition(CommentOrder.popular.sorted(all).map(\.text) == ["old", "new", "sending", "mid"])
        precondition(old.likeCount == 2 && mid.likeCount == 0)
        precondition(old.liked(by: me) && !mid.liked(by: me))
        // A card shows what the post document says until the thread is loaded.
        var post = Post(id: "p", author: me, caption: "")
        post.commentTotal = 5
        post.previewComments = [new, old]
        precondition(post.commentsCount == 5 && post.previewSource.map(\.text) == ["new", "old"])
        precondition(Comment(author: me, text: "x", parent: nil, created: nil, likedBy: nil, likes: 7).likeCount == 7)
        post.comments = [mid]
        precondition(post.commentsCount == 5 && post.previewSource.map(\.text) == ["mid"])
        // Once the thread is loaded it decides alone: a deleted comment is gone at once, from the count as well.
        post.commentsLoaded = true
        precondition(post.commentsCount == 1)
        // Unless only the latest part of a long one is here.
        post.moreComments = true
        precondition(post.commentsCount == 5)
        post.moreComments = false
        precondition(Comment(author: me, text: "x", likedBy: [me], likes: 2).likeCount == 3)
        post.comments = []
        precondition(post.commentsCount == 0 && post.previewSource.isEmpty)
        print("CommentOrderTests passed")
    }
}
