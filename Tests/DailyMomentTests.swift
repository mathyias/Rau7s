import Foundation

@main
struct DailyMomentTests {
    static func main() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let first = utc.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 12))!
        var minutes = Set<Int>()
        for day in 0..<800 {
            let noon = first.addingTimeInterval(Double(day) * 86400)
            let start = DailyMoment.start(on: noon), last = start.addingTimeInterval(DailyMoment.window - 1)
            // The whole window lies on one date, in Warsaw and in UTC.
            for moment in [start, last] {
                let parts = utc.dateComponents([.year, .month, .day], from: moment)
                precondition(parts.year! * 10000 + parts.month! * 100 + parts.day! == DailyMoment.key(for: start))
            }
            precondition(DailyMoment.start(on: start) == start && DailyMoment.start(on: last) == start)
            precondition(DailyMoment.end(ifOnAt: start) != nil && DailyMoment.end(ifOnAt: last) != nil)
            precondition(DailyMoment.end(ifOnAt: start.addingTimeInterval(-1)) == nil)
            precondition(DailyMoment.end(ifOnAt: last.addingTimeInterval(1)) == nil)
            let hour = utc.component(.hour, from: start)
            precondition((8..<19).contains(hour))
            minutes.insert(hour * 60 + utc.component(.minute, from: start))
        }
        precondition(minutes.count > 300) // spread over the day, not a handful of hours
        let next = DailyMoment.upcoming(after: first, count: 14)
        precondition(next.count == 14 && next == next.sorted() && next[0] > first)

        // A shared moment: the answer stands inside the post it answers, and only the first one of the right person.
        let a = Person(rawValue: "a"), b = Person(rawValue: "b"), c = Person(rawValue: "c")
        var root = Post(id: "root", author: a, caption: "")
        root.partner = b
        root.published = first
        func answer(_ id: String, _ who: Person, _ age: TimeInterval) -> Post {
            var post = Post(id: id, author: who, caption: "")
            post.joint = "root"
            post.published = first.addingTimeInterval(age)
            return post
        }
        let library = Library(viewer: a, profiles: [:], posts: [answer("late", b, 90), answer("ok", b, 60), answer("no", c, 10), root],
                              edges: [:], allowedBy: [])
        precondition(library.answer(to: root)?.id == "ok")
        precondition(library.root(of: "ok") == "root" && library.root(of: "root") == "root" && library.root(of: "no") == "no")
        precondition(library.feed.map(\.id) == ["late", "no", "root"])
        precondition(root.jointDeadline == first.addingTimeInterval(15 * 60))
        // Without the post it answers, the answer is a post like any other.
        let alone = Library(viewer: a, profiles: [:], posts: [answer("ok", b, 60)], edges: [:], allowedBy: [])
        precondition(alone.feed.map(\.id) == ["ok"] && alone.root(of: "ok") == "ok")
        print("DailyMomentTests passed")
    }
}
