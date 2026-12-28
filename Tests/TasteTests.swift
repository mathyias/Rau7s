import Foundation

@main
struct TasteTests {
    private static let me = Person(rawValue: "me")
    private static let now = Date(timeIntervalSince1970: 1_000_000)

    private static func post(_ id: String, by author: String, hours: Double, tag: String? = nil, answers: String? = nil) -> Post {
        var post = Post(id: id, author: Person(rawValue: author), caption: tag.map { "x " + Tags.markerString + $0 } ?? "x")
        post.published = now.addingTimeInterval(-hours * 3600)
        post.challenge = answers
        return post
    }

    private static func order(_ posts: [Post], _ taste: Taste) -> [String] {
        let library = Library(viewer: me, profiles: [:], posts: posts, edges: [:])
        return taste.arrange(library.feed, in: library, now: now)
    }

    private static func check(_ value: Bool, line: UInt = #line) { precondition(value, "line \(line)") }

    static func main() {
        let plain = [post("a", by: "ania", hours: 1), post("b", by: "ewa", hours: 10, tag: "ski"), post("c", by: "jan", hours: 20)]
        // Nothing is known yet: the newest stands first, and every page is there once.
        check(order(plain, Taste()) == ["a", "b", "c"])

        // Watching one thing brings the like of it up, and a glance does not.
        var taste = Taste()
        for number in 0..<4 { taste.watched(post("old\(number)", by: "ola", hours: 90, tag: "ski"), seconds: 12, now: now) }
        check(order(plain, taste).first == "b")
        var glance = Taste()
        glance.watched(post("old", by: "ewa", hours: 90), seconds: 0.2, now: now)
        check(glance == Taste())
        glance.watched(post("old", by: "ewa", hours: 90), seconds: 1, now: now)
        check(glance.weights["a:ewa"]! < 0)

        // What has been seen steps back, until somebody answers it.
        var seen = Taste()
        seen.watched(plain[0], seconds: 1, now: now)
        check(order(plain, seen).last == "a")
        let answered = plain + [post("d", by: "iza", hours: -0.1, answers: "a")]
        check(order(answered, seen).first == "a" && order(answered, seen).count == 3)

        // A heart counts without any history on the phone.
        var liked = post("old", by: "jan", hours: 900)
        liked.likedBy = [me]
        check(order(plain + [liked], Taste()).firstIndex(of: "c")! < 2)

        // One's own new post stands first, an older one does not.
        check(order(plain + [post("mine", by: "me", hours: 0.05)], taste).first == "mine")
        check(order(plain + [post("mine", by: "me", hours: 2)], taste).first != "mine")

        // Nobody fills the feed alone, and none is lost in a long one.
        var many = (0..<150).map { post("m\($0)", by: "same", hours: Double($0) / 100) }
        many += (0..<5).map { post("n\($0)", by: "other\($0)", hours: 30) }
        let long = order(many, Taste())
        check(Set(long).count == 155 && long.count == 155)
        check(long.prefix(4).contains { $0.hasPrefix("n") })

        // Habits fade, and the memory of the phone stays small.
        var habit = Taste()
        habit.add(4, for: plain[0], now: now)
        habit.add(0, for: plain[1], now: now.addingTimeInterval(14 * 86_400))
        check(abs(habit.weights["a:ania"]! - 2) < 0.001)
        for number in 0..<700 { habit.watched(post("p\(number)", by: "u\(number)", hours: 1), seconds: 5, now: now.addingTimeInterval(Double(number))) }
        check(habit.seen.count == 500 && habit.weights.count <= 300 && habit.seen["p699"] != nil && habit.seen["p0"] == nil)

        // What somebody looks for moves the posts that have to do with it.
        var search = Taste()
        search.searched("ab")
        check(search == Taste())
        search.searched("Citynights", now: now)
        check(search.weights["t:citynights"] == 1.5 && search.weights["w:citynights"] == 1.5)

        // Neither one already seen nor the viewer's own is suggested in a trend.
        let trend = [post("x", by: "bob", hours: 4), post("y", by: "cela", hours: 3), post("own", by: "me", hours: 2)]
        var chooser = Taste()
        check(chooser.chance(among: trend, for: me, luck: { $0.id == "y" ? 1 : 0 })?.id == "y")
        chooser.watched(trend[1], seconds: 5, now: now)
        check(chooser.chance(among: trend, for: me, luck: { $0.id == "y" ? 1 : 0 })?.id == "x")
        chooser.watched(trend[0], seconds: 5, now: now)
        check(chooser.chance(among: trend, for: me) == nil)
        print("TasteTests passed")
    }
}
