import Foundation

/// What somebody likes to watch, worked out on their phone from how long they stay with a post. It never leaves the phone.
struct Taste: Codable, Equatable {
    /// How much is made of an author ("a:"), a tag ("t:"), a song ("m:"), a word somebody looked for ("w:").
    private(set) var weights: [String: Double] = [:]
    /// When a post was last looked at.
    private(set) var seen: [String: Date] = [:]
    private var updated: Date?

    /// After this many days a habit counts half.
    private static let halfLife = 14.0
    private static let keptWeights = 300, keptSeen = 500

    static func keys(of post: Post) -> [String] {
        ["a:" + post.author.rawValue] + Tags.tags(in: post.caption).prefix(5).map { "t:" + $0 }
            + (post.music.map { ["m:" + $0.song] } ?? [])
    }

    /// What a post has to do with a taste: all of the above, and the words of its caption.
    private static func traits(of post: Post) -> [String] {
        keys(of: post) + words(in: Tags.plain(post.caption)).prefix(12).map { "w:" + $0 }
    }

    private static func words(in text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count >= 3 }
    }

    /// Somebody looked for something, or opened a tag. It counts as a tag and as a word.
    mutating func searched(_ text: String, now: Date = Date()) {
        let found = Self.words(in: Tags.plain(text)).prefix(4)
        guard !found.isEmpty else { return }
        add(1.5, to: found.flatMap { ["w:" + $0, "t:" + $0] }, now: now)
    }

    /// Whom of a trend to show in place of its leader: somebody of these not seen yet, sooner one who suits the viewer and one
    /// who has few hearts. `luck` is between zero and one, so that it is not always the same.
    func chance(among posts: [Post], for viewer: Person, luck: (Post) -> Double = { _ in .random(in: 0...1) }) -> Post? {
        posts.filter { seen[$0.id] == nil && $0.author != viewer }
            .map { post -> (post: Post, value: Double) in
                let interest = Self.traits(of: post).reduce(0.0) { $0 + (weights[$1] ?? 0) }
                return (post, 1.2 * interest / (abs(interest) + 4) + 0.3 * exp(-Double(post.score) / 10) + 0.5 * luck(post))
            }
            .max { $0.value < $1.value }?.post
    }

    /// A post was on the screen, at rest, for so many seconds.
    mutating func watched(_ post: Post, seconds: Double, now: Date = Date()) {
        guard seconds >= 0.5 else { return }
        let length = post.film.map { min(max($0.length, 3), 15) } ?? 6
        // Left at once it counts a little against, watched to the end for one, twice through for a little more. Passing
        // by a post that is known already says nothing.
        let share = min(seconds / length, 1.6)
        if share >= 0.25 { add(share, for: post, now: now) }
        else if seen[post.id] == nil { add(-0.25, for: post, now: now) }
        seen[post.id] = now
        if seen.count > Self.keptSeen {
            for old in seen.sorted(by: { $0.value < $1.value }).prefix(seen.count - Self.keptSeen) { seen[old.key] = nil }
        }
    }

    /// The newest first.
    var history: [String] { seen.sorted { $0.value > $1.value }.map(\.key) }
    mutating func forget() { seen = [:] }

    /// Somebody did more than watch: wrote a comment, say.
    mutating func add(_ amount: Double, for post: Post, now: Date = Date()) {
        add(amount, to: Self.keys(of: post), now: now)
    }

    private mutating func add(_ amount: Double, to keys: [String], now: Date) {
        if let updated {
            let fade = pow(0.5, max(0, now.timeIntervalSince(updated)) / 86_400 / Self.halfLife)
            weights = weights.mapValues { $0 * fade }
        }
        updated = now
        for key in keys { weights[key, default: 0] += amount }
        if weights.count > Self.keptWeights {
            for weak in weights.sorted(by: { abs($0.value) < abs($1.value) }).prefix(weights.count - Self.keptWeights) {
                weights[weak.key] = nil
            }
        }
    }

    /// The pages of the feed in the order in which they suit the viewer: what they like, what is new and what is going
    /// well, mixed. Every fifth page is simply the newest one left, so that nobody stays unseen.
    func arrange(_ pages: [Post], in library: Library, now: Date = Date()) -> [String] {
        let viewer = library.viewer
        // Hearts, saved posts and answers are kept with the account, so a new phone knows them as well.
        var liking = weights
        for post in library.posts {
            var amount = 0.0
            if post.author == viewer {
                guard let answered = post.challenge.flatMap({ library.post($0) }), answered.author != viewer else { continue }
                for key in Self.keys(of: answered) { liking[key, default: 0] += 2 }
                continue
            }
            if post.liked(by: viewer) { amount += 1.5 }
            if post.saved(by: viewer) { amount += 1.5 }
            if amount > 0 { for key in Self.keys(of: post) { liking[key, default: 0] += amount } }
        }

        struct Page { let id: String, author: Person, keys: Set<String>, newest: Date, score: Double, own: Bool }
        var rest: [Page] = pages.map { root in
            let trend = library.trend(of: root.id)
            let group = trend.isEmpty ? [root] : trend
            let newest = group.compactMap(\.published).max() ?? .distantPast
            let interest = group.map { post in Self.traits(of: post).reduce(0.0) { $0 + (liking[$1] ?? 0) } }.max() ?? 0
            let going = Double(group.reduce(0) { $0 + $1.score })
            var score = 1.2 * interest / (abs(interest) + 4)
            score += exp(-max(0, now.timeIntervalSince(newest)) / 86_400 / 2)
            score += 0.35 * going / (going + 10)
            if group.contains(where: { library.relation(to: $0.author) == .friend }) { score += 0.3 }
            // Seen already: it steps back for some days, unless somebody has answered since.
            if let last = group.compactMap({ seen[$0.id] }).max(), last >= newest {
                score -= 1.6 * exp(-now.timeIntervalSince(last) / 86_400 / 3)
            }
            let own = group.allSatisfy { $0.author == viewer }
            if own { score -= 0.6 }
            return Page(id: root.id, author: group[0].author, keys: Set(group.prefix(3).flatMap(Self.keys)),
                        newest: newest, score: score, own: own)
        }.sorted { $0.score == $1.score ? $0.newest > $1.newest : $0.score > $1.score }

        var result: [Page] = []
        // What the viewer has just posted stands first, for them to see it there.
        if let mine = rest.filter({ $0.own && now.timeIntervalSince($0.newest) < 600 }).max(by: { $0.newest < $1.newest }) {
            result.append(mine)
            rest.removeAll { $0.id == mine.id }
        }
        while !rest.isEmpty, result.count < 100 {
            var pick = 0
            if result.count % 5 == 4 {
                pick = rest.indices.filter { !rest[$0].own && seen[rest[$0].id] == nil }.max { rest[$0].newest < rest[$1].newest } ?? 0
            } else {
                // Not the same person or the same thing over and over.
                let last = result.suffix(3)
                var best = -Double.infinity
                // Of each person only the best page is weighed, or one who posts a lot would leave no room for others.
                var weighed: Set<Person> = []
                for place in rest.indices {
                    let page = rest[place]
                    guard weighed.insert(page.author).inserted else { continue }
                    if weighed.count > 60 { break }
                    var value = page.score
                    for other in last {
                        if other.author == page.author { value -= 0.7 }
                        else if !other.keys.isDisjoint(with: page.keys) { value -= 0.2 }
                    }
                    if value > best { (best, pick) = (value, place) }
                }
            }
            result.append(rest.remove(at: pick))
        }
        return (result + rest).map(\.id)
    }
}
