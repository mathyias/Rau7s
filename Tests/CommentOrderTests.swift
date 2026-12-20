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
        precondition(CommentOrder.popular.sorted(all).map(\.text) == ["old", "sending", "new", "mid"])
        precondition(old.likeCount == 2 && mid.likeCount == 0)
        precondition(old.liked(by: me) && !mid.liked(by: me))
        print("CommentOrderTests passed")
    }
}
