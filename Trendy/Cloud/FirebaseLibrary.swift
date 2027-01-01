import SwiftUI
import FirebaseFirestore
import FirebaseAuth
import FirebaseStorage

/// One instance per authenticated session. There is no shared cache of private frames.
@MainActor
final class FirebaseLibrary {
    let viewer: Person
    let db = Firestore.firestore()
    weak var owner: SocialStore?
    private var listeners: [ListenerRegistration] = []
    private var commentListeners: [String: ListenerRegistration] = [:]
    private var commentViews: [String: Int] = [:]
    /// Threads of pages that are off screen but still kept, oldest first.
    private var recentThreads: [String] = []
    /// How far the posts of a person or with a tag have been read; no entry when there are no more.
    private var shelfEnds: [String: DocumentSnapshot] = [:]
    private var shelfSeen: Set<String> = []
    private var turningShelves: Set<String> = []
    /// How many places of a trend have been read, from the top.
    private var climbed: [String: Int] = [:]
    /// The comments of a post: the latest are followed, older ones come as somebody scrolls down to them.
    private var talks: [String: PagedList<Comment, DocumentSnapshot>] = [:]
    private var turningTalks: Set<String> = []
    private static let talkPage = 40
    /// Older comments that replies in the thread belong to; nil for one that has been deleted.
    private var strays: [String: [UUID: Comment?]] = [:]
    /// The comments the viewer has given a heart, by post, and the hearts of this visit with the number that stood there.
    private var commentHearts: [String: Set<UUID>] = [:]
    private var askedCommentHearts: Set<String> = []
    private var touchedHearts: [String: [UUID: (on: Bool, counted: Int)]] = [:]
    private var profiles: [Person: ProfileData] = [:]
    private var relationships: [Person: Relation] = [:]
    private var saved: Set<String> = []
    private var blocked: Set<Person> = []
    private var favourites: Set<Person> = []
    private var awaitingFirstSnapshot: Set<String> = []
    private var timeline: [Post] = []
    /// Posts outside the newest ones: older pages of the feed and whatever a screen has asked for.
    private var fetched: [String: Post] = [:]
    /// How far back the feed has been read, and whether there is more.
    private var reached: Date?
    private var ended = false
    private var turning = false
    private var asked: Set<Person> = []
    private var waiting: Set<Person> = []
    private var askedNicks: Set<String> = []
    /// What the timeline is made of: the posts for everybody, the viewer's own, and those of friends with a private account.
    private var open: [Post] = []
    private var mine: [Post] = []
    /// What friends have put up, as the server lays it out for the viewer (functions/home.js): one list, however many friends.
    private var homeDrops: [String] = []
    private var homeReached: Date?
    private var homeEnded = false
    private var friendPosts: [String: Post] = [:]
    private var friendDrops: [String: Post] = [:]
    private var homeRead: Set<String> = []
    private lazy var dropRows = FriendRows(read: { [weak self] in
        (self?.timelinePosts($0) ?? []).map { var drop = $0; drop.isDrop = true; return drop }
    }, changed: { [weak self] in self?.emit() })
    /// A Drop of the viewer from this visit, until the server has it as well, and those they have taken away.
    private var justDropped: [Post] = []
    private var dropsGone = Set<String>()
    var drops: CollectionReference { db.collection("drops") }
    private var threads: [String: [Comment]] = [:]

    init(uid: String) { viewer = Person(rawValue: uid) }

    var people: [Person] {
        profiles.keys.sorted { (profiles[$0]?.handle ?? "") < (profiles[$1]?.handle ?? "") }
    }
    var posts: CollectionReference { db.collection("posts") }
    var users: CollectionReference { db.collection("users") }
    var user: DocumentReference { users.document(viewer.id) }

    func start(_ store: SocialStore) {
        owner = store
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard let self, let owner = self.owner, owner.loading, owner.syncError == nil else { return }
            owner.syncError = String(localized: "Oczekiwanie na połączenie trwa zbyt długo. Sprawdź dostęp do internetu.")
        }
        // Only the viewer's own profile is followed. The others are fetched when somebody is about to be shown.
        observe(users.whereField(FieldPath.documentID(), isEqualTo: viewer.id)) { cloud, rows in
            cloud.keepProfiles(rows)
            cloud.followCircles()
        }
        AdShelf.shared.start()
        TrendyPlus.shared.start()
        listeners.append(db.collection("config").document("music").addSnapshotListener { [weak self] entry, _ in
            // Without an answer everything stays as it is.
            guard let entry else { return }
            let on = entry.get("apple") as? Bool ?? true
            Task { @MainActor in
                guard let self, let owner = self.owner, owner.appleMusic != on else { return }
                AppleMusic.allowed = on
                if !on { MusicPlayer.shared.stop() }
                owner.appleMusic = on
            }
        })
        observe(user.collection("saved")) { cloud, rows in
            cloud.saved = Set(rows.map(\.documentID))
        }
        observe(user.collection("edges")) { cloud, rows in
            cloud.replaceEdges(rows)
            cloud.want(Array(cloud.relationships.keys))
            cloud.followCircles()
        }
        followHome()
        observe(user.collection("blocks")) { cloud, rows in
            cloud.blocked = Set(rows.map { Person(rawValue: $0.documentID) })
            cloud.want(Array(cloud.blocked))
        }
        // Without an answer there are no favourites for now; the feed does not stop for that.
        listeners.append(user.collection("close").addSnapshotListener { [weak self] rows, _ in
            guard let rows else { return }
            let people = Set(rows.documents.map { Person(rawValue: $0.documentID) })
            Task { @MainActor in
                guard let self, self.owner != nil else { return }
                self.favourites = people
                self.emit()
            }
        })
        // The rules hand out a list only when the question itself leaves the closed posts out.
        observe(newest) { cloud, rows in cloud.moveWindow(cloud.timelinePosts(rows)) }
        observe(posts.whereField("author", isEqualTo: viewer.id).order(by: "published", descending: true).limit(to: Self.window)) { cloud, rows in
            cloud.mine = cloud.timelinePosts(rows)
            cloud.arrange()
        }
    }

    // MARK: What is fetched, and when

    /// The newest posts are followed live, this many of them. Everything older comes page by page.
    private static let window = 60
    private var newest: Query {
        posts.whereField("audience", isEqualTo: "all").order(by: "published", descending: true).limit(to: Self.window)
    }

    /// The newest posts have changed. One pushed out by newer ones is kept; one that is missing from among them is gone.
    private func moveWindow(_ now: [Post]) {
        let present = Set(now.map(\.id))
        let oldest = now.count >= Self.window ? now.compactMap(\.published).min() : nil
        for post in open where !present.contains(post.id) {
            if let oldest, let published = post.published, published <= oldest { fetched[post.id] = post } else { fetched[post.id] = nil }
        }
        open = now
        if reached == nil { reached = now.compactMap(\.published).min(); ended = now.count < Self.window }
        arrange()
        completeTrends()
    }

    private func keep(_ list: [Post]) {
        for post in list { fetched[post.id] = post }
        arrange()
        emit()
    }

    /// The next page of older posts. False when there are no more.
    func older() async -> Bool {
        guard !ended, !turning, let reached else { return !ended }
        turning = true
        defer { turning = false }
        guard let snapshot = try? await newest.start(after: [Timestamp(date: reached)]).getDocuments(source: .server) else { return true }
        let list = timelinePosts(snapshot.documents)
        ended = snapshot.documents.count < Self.window
        self.reached = list.compactMap(\.published).min() ?? reached
        for post in list { fetched[post.id] = post }
        arrange()
        let trends = completeTrends()
        emit()
        // Their trends come with them: a page that is there once must not go again.
        await trends?.value
        return !ended
    }

    /// Posts by their names, unless they are here already. What the viewer may not see is simply missing.
    func fetch(_ ids: [String]) async {
        let missing = Set(ids).filter { id in UUID(uuidString: id) != nil && !timeline.contains { $0.id == id } }
        guard !missing.isEmpty else { return }
        let jobs = missing.prefix(120).map { id in
            Task { @MainActor [weak self] () -> Post? in
                guard let self, let row = try? await self.posts.document(id).getDocument(), row.exists else { return nil }
                return self.timelinePost(row)
            }
        }
        var found: [Post] = []
        for job in jobs { if let post = await job.value { found.append(post) } }
        keep(found)
    }

    /// The whole of the trend a post belongs to.
    func fetchTrend(of id: String) async {
        await fetch([id])
        let root = timeline.first { $0.id == id }?.challenge ?? id
        await fetch([root])
        await climb(root, past: 1)
        // Down to the place of the post itself, so that its number is right; not for ever, though.
        guard root != id, let score = timeline.first(where: { $0.id == id })?.score else { return }
        let steps = ladder(root)
        for _ in 0..<5 {
            guard let end = shelfEnds[steps.key], (end.get("score") as? Int ?? 0) >= score else { return }
            await turn([steps], size: Self.rungs)
        }
    }

    // A trend from its best answer down, a few places ahead of whoever looks through it.
    private static let rungs = 20
    private func ladder(_ root: String) -> Shelf {
        Shelf(key: "^" + root, query: posts.whereField("challenge", isEqualTo: root).whereField("audience", isEqualTo: "all")
            .order(by: "score", descending: true).order(by: "published"))
    }

    /// The places under a suggested post have a shelf of their own: what is between them and the top is not read.
    private func lower(_ root: String) -> Shelf { Shelf(key: "v" + root, query: ladder(root).query) }

    /// A handful of the answers of a trend, picked blindly: the names of posts are random, so any of them is as likely.
    func sample(_ root: String) async {
        let all = posts.whereField("challenge", isEqualTo: root).whereField("audience", isEqualTo: "all").order(by: FieldPath.documentID())
        guard var rows = try? await all.start(at: [UUID().uuidString]).limit(to: 8).getDocuments().documents else { return }
        if rows.count < 4, let first = try? await all.limit(to: 8 - rows.count).getDocuments().documents {
            let have = Set(rows.map(\.documentID))
            rows += first.filter { !have.contains($0.documentID) }
        }
        keep(timelinePosts(rows))
    }

    /// The true place of a post in its trend, counted by the server, with the next few under it brought along.
    func place(of id: String, in root: String) async -> Int? {
        guard let row = try? await posts.document(id).getDocument(), row.exists,
              let first = timeline.first(where: { $0.id == root }), let own = timelinePost(row),
              let above = try? await ladder(root).query.end(beforeDocument: row).count.getAggregation(source: .server) else { return nil }
        let steps = lower(root)
        shelfSeen.insert(steps.key)
        shelfEnds[steps.key] = row
        await turn([steps], size: 6)
        // The first post of the trend is not among its answers.
        return above.count.intValue + 1 + (Post.ranks(first, before: own) ? 1 : 0)
    }

    /// Further down from a suggested post.
    func climbLower(_ root: String) async { await turn([lower(root)], size: Self.rungs) }

    func climb(_ root: String, past place: Int) async {
        let steps = ladder(root)
        if !shelfSeen.contains(steps.key) {
            guard turningShelves.insert(steps.key).inserted else { return }
            defer { turningShelves.remove(steps.key) }
            await start([steps], size: 10)
        } else if place + 6 > climbed[steps.key] ?? 0 {
            await turn([steps], size: Self.rungs)
        }
    }

    /// The feed shows a trend as one page, so an answer among the new posts brings the post it answers along.
    @discardableResult private func completeTrends() -> Task<Void, Never>? {
        let have = Set(timeline.map(\.id))
        // And whoever leads it, for the page begins with them.
        let roots = Set(timeline.compactMap(\.challenge)).union(timeline.compactMap(\.trendLeader)).subtracting(have)
        guard !roots.isEmpty else { return nil }
        let firsts = Set(timeline.compactMap(\.challenge)).subtracting(have).subtracting(gone)
        awaited.formUnion(firsts)
        return Task {
            await fetch(Array(roots))
            awaited.subtract(firsts)
            // Whatever has not come does not exist any more: its answers stand for themselves.
            let missing = firsts.subtracting(timeline.map(\.id))
            guard !missing.isEmpty else { return }
            gone.formUnion(missing)
            emit()
        }
    }
    /// First posts of trends that are being fetched, and those that could not be.
    private var awaited: Set<String> = []
    private var gone: Set<String> = []

    // The posts of a person or with a tag: the newest at once, older ones as somebody scrolls down to them.
    private struct Shelf { let key: String; let query: Query }

    private func shelves(of person: Person) -> [Shelf] {
        let own = posts.whereField("author", isEqualTo: person.id)
        func shelf(_ audience: String) -> Shelf {
            Shelf(key: person.id + "/" + audience, query: own.whereField("audience", isEqualTo: audience).order(by: "published", descending: true))
        }
        let near = person == viewer || relationships[person] == .friend
        return near ? [shelf("all"), shelf("friends")] : [shelf("all")]
    }

    private func shelves(tagged tag: String) -> [Shelf] {
        [Shelf(key: "#" + tag, query: posts.whereField("audience", isEqualTo: "all").whereField("tags", arrayContains: tag)
            .order(by: "published", descending: true))]
    }

    func fetchPosts(of person: Person) async { await start(shelves(of: person)) }
    func fetchPosts(tagged tag: String) async { await start(shelves(tagged: tag)) }
    func olderPosts(of person: Person) async { await turn(shelves(of: person)) }
    func olderPosts(tagged tag: String) async { await turn(shelves(tagged: tag)) }
    func hasOlderPosts(of person: Person) -> Bool { shelves(of: person).contains { shelfEnds[$0.key] != nil } }
    func hasOlderPosts(tagged tag: String) -> Bool { shelves(tagged: tag).contains { shelfEnds[$0.key] != nil } }

    /// How many posts of a person the viewer may see. The server counts them, so nobody has to load them for that.
    func postCount(of person: Person) async -> Int? {
        var sum = 0
        for shelf in shelves(of: person) {
            guard let answer = try? await shelf.query.count.getAggregation(source: .server) else { return nil }
            sum += answer.count.intValue
        }
        return sum
    }

    private func start(_ shelves: [Shelf], size first: Int = 60) async {
        for shelf in shelves {
            // Coming back to a page only brings what is new.
            let again = shelfSeen.contains(shelf.key), size = again ? 30 : first
            guard let rows = try? await shelf.query.limit(to: size).getDocuments() else { continue }
            if !again {
                shelfSeen.insert(shelf.key)
                shelfEnds[shelf.key] = rows.documents.count >= size ? rows.documents.last : nil
                climbed[shelf.key] = rows.documents.count
            }
            keep(timelinePosts(rows.documents))
        }
    }

    private func turn(_ shelves: [Shelf], size: Int = 45) async {
        for shelf in shelves {
            guard let end = shelfEnds[shelf.key], turningShelves.insert(shelf.key).inserted else { continue }
            defer { turningShelves.remove(shelf.key) }
            guard let rows = try? await shelf.query.start(afterDocument: end).limit(to: size).getDocuments() else { continue }
            shelfEnds[shelf.key] = rows.documents.count >= size ? rows.documents.last : nil
            climbed[shelf.key, default: 0] += rows.documents.count
            keep(timelinePosts(rows.documents))
        }
    }

    func fetchSaved() async { await fetch(Array(saved)) }

    private func keepProfiles(_ rows: [QueryDocumentSnapshot]) {
        for row in rows {
            let data = row.data()
            guard let name = data["name"] as? String, let handle = data["handle"] as? String else { continue }
            let avatar = data["avatarPostID"] as? String ?? ""
            let person = Person(rawValue: row.documentID)
            #if DEBUG
            if ScreenTour.clean, person != viewer, !ScreenTour.shows(person.id) { continue }
            #endif
            asked.insert(person)
            profiles[person] = ProfileData(
                name: name, handle: handle, bio: data["bio"] as? String ?? "",
                avatarPostID: avatar.isEmpty ? nil : avatar,
                handleChanged: (data["handleChanged"] as? Timestamp)?.dateValue(),
                invites: data["invites"] as? String ?? "everyone",
                messages: data["messages"] as? String ?? "everyone",
                avatarFile: (data["avatarFile"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                isPrivate: data["private"] as? Bool ?? false,
                friendsPolicy: data["friends"] as? String ?? "friends",
                verified: data["verified"] as? String
            )
            #if DEBUG
            // The pictures show the sign on some of the demo people.
            if ScreenTour.screen != nil, !ScreenTour.clean, person != viewer, handle.utf8.count % 3 == 0 { profiles[person]?.verified = "yes" }
            #endif
        }
        #if DEBUG
        if ScreenTour.clean {
            // The test account has a private picture; the website shows its initials.
            profiles[viewer]?.avatarFile = nil
            profiles[viewer]?.avatarPostID = nil
        }
        #endif
        Task { [weak self] in await self?.bringFaces() }
    }

    /// Somebody is about to be shown. Everybody asked for within a moment is fetched together, thirty at a time.
    func want(_ people: [Person]) {
        let fresh = Set(people).subtracting(asked)
        guard !fresh.isEmpty else { return }
        asked.formUnion(fresh)
        let first = waiting.isEmpty
        waiting.formUnion(fresh)
        guard first else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(40))
            await self?.bringProfiles()
        }
    }

    private func bringProfiles() async {
        let ids = waiting.map(\.id).filter { !$0.isEmpty }
        waiting = []
        for start in stride(from: 0, to: ids.count, by: 30) {
            let part = Array(ids[start..<min(start + 30, ids.count)])
            guard let rows = try? await users.whereField(FieldPath.documentID(), in: part).getDocuments() else {
                // Not reached: they may be asked for again.
                asked.subtract(part.map { Person(rawValue: $0) })
                continue
            }
            keepProfiles(rows.documents)
        }
        guard owner != nil else { return }
        followCircles()
        emit()
    }

    /// Some use a post of theirs as the profile picture. Those are kept apart, or the feed would show them as well.
    private(set) var faces: [String: Post] = [:]
    private var askedFaces: Set<String> = []
    private func bringFaces() async {
        let wanted = Set(profiles.values.compactMap { $0.avatarFile == nil ? $0.avatarPostID : nil })
            .subtracting(askedFaces).filter { UUID(uuidString: $0) != nil }
        guard !wanted.isEmpty else { return }
        askedFaces.formUnion(wanted)
        let jobs = wanted.map { id in
            Task { @MainActor [weak self] in
                guard let self, let row = try? await self.posts.document(id).getDocument() else { return }
                if row.exists, let post = self.timelinePost(row) { self.faces[id] = post }
            }
        }
        for job in jobs { await job.value }
        guard owner != nil else { return }
        emit()
    }

    /// A profile that is opened is read afresh.
    func refreshProfile(_ person: Person) async {
        guard let rows = try? await users.whereField(FieldPath.documentID(), isEqualTo: person.id).getDocuments() else { return }
        keepProfiles(rows.documents)
        followCircles()
        emit()
    }

    /// Finds somebody by the whole nick, for mentions and links.
    @discardableResult func find(nick: String) async -> Person? {
        let nick = nick.lowercased()
        if let known = profiles.first(where: { $0.value.handle == nick })?.key { return known }
        guard nick.range(of: "^[a-z0-9._]{1,30}$", options: .regularExpression) != nil, nick != ".", nick != "..",
              askedNicks.insert(nick).inserted else { return nil }
        guard let row = try? await db.collection("handles").document(nick).getDocument() else { askedNicks.remove(nick); return nil }
        guard let uid = row.data()?["uid"] as? String else { return nil }
        await refreshProfile(Person(rawValue: uid))
        return Person(rawValue: uid)
    }

    /// Brings the people whose nick begins like this.
    func search(_ start: String) async {
        let term = start.lowercased().filter { $0 != "@" }
        guard !term.isEmpty, let rows = try? await users.whereField("handle", isGreaterThanOrEqualTo: term)
            .whereField("handle", isLessThanOrEqualTo: term + "\u{f8ff}").limit(to: 30).getDocuments() else { return }
        keepProfiles(rows.documents)
        emit()
    }

    /// Every post once, the newest first.
    private func arrange() {
        var seen = Set<String>()
        timeline = (mine + Array(friendPosts.values) + open + Array(fetched.values)).filter { seen.insert($0.id).inserted }
            .sorted { a, b in
                let (x, y) = (a.published ?? .distantFuture, b.published ?? .distantFuture)
                return x == y ? a.id < b.id : x > y
            }
        #if DEBUG
        // For the pictures: the first posts answer one of them.
        if ScreenTour.clean {
            timeline.removeAll { !ScreenTour.shows($0.author.id) }
            // The feed begins with a trend: the posts newer than the newest answer are left out.
            if ScreenTour.screen == "trend", let answer = timeline.firstIndex(where: { $0.challenge != nil }) {
                timeline.removeFirst(answer)
            }
        } else if ScreenTour.trend, let root = timeline.dropFirst(3).first?.id {
            for index in timeline.indices {
                timeline[index].challenge = index < 7 && timeline[index].id != root ? root : nil
            }
        }
        #endif
    }

    /// The Drops of the viewer. Those of friends come with the home list.
    private func followCircles() {
        dropRows.follow([
            viewer.id: drops.whereField("author", isEqualTo: viewer.id),
        ])
        arrange()
    }

    private static let homeWindow = 40
    private func home(_ kind: String) -> Query {
        user.collection("home").whereField("kind", isEqualTo: kind).order(by: "at", descending: true)
    }

    private func followHome() {
        homeRows.follow(["post": home("post").limit(to: Self.homeWindow), "drop": home("drop").limit(to: 200)])
    }

    /// The home list says what there is; the posts themselves are read one by one, by their own rules.
    private lazy var homeRows = HomeRows { [weak self] kind, rows in
        guard let self else { return }
        let ids = rows.map(\.id)
        if kind == "drop" {
            homeDrops = rows.filter { $0.at > Date().addingTimeInterval(-24 * 3600) }.map(\.id)
            for id in friendDrops.keys where !homeDrops.contains(id) { friendDrops[id] = nil; homeRead.remove(id) }
        } else {
            // One that is missing from among the newest has been taken away. Older pages stay.
            let oldest = rows.count < Self.homeWindow ? .distantPast : rows.last?.at ?? .distantPast
            for (id, post) in friendPosts where !ids.contains(id) && (post.published ?? .distantFuture) > oldest { friendPosts[id] = nil }
            if homeReached == nil { homeReached = rows.last?.at; homeEnded = rows.count < Self.homeWindow }
        }
        Task { await self.readHome(kind, kind == "drop" ? self.homeDrops : ids) }
    }

    private func readHome(_ kind: String, _ ids: [String]) async {
        let fresh = ids.filter { !homeRead.contains($0) }
        homeRead.formUnion(fresh)
        let place = kind == "drop" ? drops : posts
        for start in stride(from: 0, to: fresh.count, by: 20) {
            let jobs = fresh[start..<min(start + 20, fresh.count)].map { id in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    guard let row = try? await place.document(id).getDocument() else { self.homeRead.remove(id); return }
                    guard row.exists, var post = self.timelinePost(row) else { return }
                    if kind == "drop" { post.isDrop = true; self.friendDrops[id] = post } else { self.friendPosts[id] = post }
                }
            }
            for job in jobs { await job.value }
        }
        guard owner != nil else { return }
        arrange()
        completeTrends()
        emit()
    }

    /// The next page of what friends have posted. False when there is no more.
    func olderOfFriends() async -> Bool {
        guard !homeEnded, !turning, let homeReached else { return !homeEnded }
        turning = true
        defer { turning = false }
        guard let page = try? await home("post").start(after: [Timestamp(date: homeReached)]).limit(to: Self.homeWindow)
            .getDocuments(source: .server) else { return true }
        let rows = page.documents.compactMap(HomeRow.init)
        homeEnded = page.documents.count < Self.homeWindow
        self.homeReached = rows.last?.at ?? homeReached
        await readHome("post", rows.map(\.id))
        return !homeEnded
    }

    /// The Drops of every person that still have time left, the oldest first.
    private func dropped() -> [Person: [Post]] {
        #if DEBUG
        // For the pictures: posts of a few people stand in for Drops.
        if ScreenTour.clean || ScreenTour.screen?.hasPrefix("drop") == true {
            var result: [Person: [Post]] = [:]
            for (place, post) in timeline.enumerated() where result.count < 7 || result[post.author] != nil {
                var drop = post
                drop.published = Date().addingTimeInterval(-3600 * Double(place * 2 % 23) - 600)
                drop.friendsOnly = true
                drop.favouritesOnly = post.author.id.utf8.reduce(0) { $0 + Int($1) } % 2 == 0
                // Begun anew it has to have its song and the words of it again.
                if ScreenTour.screen == "dropagain", let song = SongBook.all.first(where: { !$0.lines.isEmpty }) { drop.music = PostMusic(song); drop.film = nil }
                result[post.author, default: []].append(drop)
            }
            return result.mapValues { Array($0.prefix(3)) }
        }
        #endif
        var seen = Set<String>()
        let all = (justDropped + dropRows.values.flatMap { $0 } + Array(friendDrops.values)).filter {
            !blocked.contains($0.author) && $0.remaining() > 0 && !dropsGone.contains($0.id) && seen.insert($0.id).inserted
        }
        return Dictionary(grouping: all, by: \.author)
            .mapValues { $0.sorted { ($0.published ?? .distantFuture) < ($1.published ?? .distantFuture) } }
    }

    /// What the viewer dropped more than a day ago is deleted for good.
    func clearOldDrops() async {
        guard let rows = try? await drops.whereField("author", isEqualTo: viewer.id).getDocuments(source: .server) else { return }
        for drop in timelinePosts(rows.documents) where drop.remaining() <= 0 {
            try? await drops.document(drop.id).delete()
        }
    }

    func confirmDropped(_ drop: Post) {
        justDropped.append(drop)
        emit()
    }

    func removeDrop(_ drop: Post) async throws {
        try requireSession()
        guard drop.author == viewer else { throw LibraryError.forbidden }
        try await drops.document(drop.id).delete()
        dropsGone.insert(drop.id)
        emit()
    }

    func sawDrop(_ drop: Post) async {
        guard drop.author != viewer, drop.isDrop else { return }
        // Written once; a second time is refused, and that is fine.
        try? await drops.document(drop.id).collection("seen").document(viewer.id).setData(["at": FieldValue.serverTimestamp()])
    }

    /// Who has seen a Drop of the viewer, the last one first.
    func watchers(of drop: Post) async -> [Person] {
        guard let rows = try? await drops.document(drop.id).collection("seen").order(by: "at", descending: true).getDocuments() else { return [] }
        return rows.documents.map { Person(rawValue: $0.documentID) }
    }

    private func timelinePosts(_ rows: [QueryDocumentSnapshot]) -> [Post] {
        rows.compactMap { timelinePost($0) }
    }

    private func timelinePost(_ row: DocumentSnapshot) -> Post? {
            guard let data = row.data() else { return nil }
            guard let author = data["author"] as? String,
                  let revision = UUID(uuidString: data["revision"] as? String ?? ""),
                  UUID(uuidString: row.documentID) != nil else { return nil }
            var post = Post(id: row.documentID, author: Person(rawValue: author),
                            caption: data["caption"] as? String ?? "",
                            published: (data["published"] as? Timestamp)?.dateValue(),
                            revision: revision)
            post.likes = data["likeCount"] as? Int ?? 0
            post.authorLiked = author != viewer.id && data["selfLiked"] as? Bool == true
            post.trendCount = data["trendCount"] as? Int
            post.trendHeat = data["trendHeat"] as? Int
            post.trendLeader = data["trendLeader"] as? String
            // "held" is a post the back office looks into: until then only its author sees it.
            post.friendsOnly = ["friends", "close", "held"].contains(data["audience"] as? String)
            post.favouritesOnly = data["audience"] as? String == "close"
            post.closed = data["closed"] as? Bool ?? false
            post.place = data["place"] as? String
            post.hasThumb = data["thumb"] as? Bool ?? false
            post.hasLive = data["live"] as? Bool ?? false
            post.hasFrames = data["live"] == nil
            if let film = data["film"] as? [String: Any], let length = (film["length"] as? NSNumber)?.doubleValue {
                post.film = PostFilm(length: length, sound: film["sound"] as? Bool ?? false)
            }
            if let music = data["music"] as? [String: Any], let song = music["song"] as? String,
               let start = (music["start"] as? NSNumber)?.doubleValue {
                post.music = PostMusic(song: song, start: start, words: music["words"] as? Bool ?? true)
                func number(_ key: String) -> Double? { (music[key] as? NSNumber)?.doubleValue }
                if let x = number("x"), let y = number("y") {
                    post.music?.x = x
                    post.music?.y = y
                }
                if let spots = (music["spots"] as? String).map(WordSpot.read), !spots.isEmpty {
                    post.music?.spots = spots
                    post.music?.place = .avoid
                }
                if let span = number("span") { post.music?.span = min(Song.longest, max(Song.shortest, span)) }
                post.music?.style = number("style").flatMap { WordStyle(rawValue: Int($0)) } ?? .line
                post.music?.font = number("font").map { Int($0) }
                post.music?.size = number("size")
                if let title = music["title"] as? String, let artist = music["artist"] as? String, let preview = music["preview"] as? String {
                    post.music?.apple = AppleTrack(title: title, artist: artist, preview: preview, cover: music["cover"] as? String,
                                                   lyrics: music["lyrics"] as? String ?? "", shift: number("shift"))
                } else if let title = music["title"] as? String, let artist = music["artist"] as? String,
                   let link = music["link"] as? String, let length = (music["length"] as? NSNumber)?.doubleValue {
                    post.music?.track = OnlineTrack(title: title, artist: artist, link: link, length: length)
                } else if let title = music["title"] as? String, let artist = music["artist"] as? String,
                          let owner = music["owner"] as? String, let length = (music["length"] as? NSNumber)?.doubleValue {
                    post.music?.sound = PersonSound(title: title, artist: artist, owner: owner, length: length)
                }
            }
            #if DEBUG
            if ScreenTour.screen == "muted" { post.closed = true }
            if ScreenTour.reel { post.film = PostFilm(length: 3, sound: true) }
            // For the pictures: a song on every post, so that the card can be seen with one.
            if ScreenTour.screen == "song", let song = SongBook.all.first {
                post.music = PostMusic(song: song.id, start: song.start)
            }
            #endif
            // The earlier shared moments were answers as well.
            post.challenge = data["challenge"] as? String ?? data["joint"] as? String
            post.talkers = data["talkers"] as? Int
            post.commentTotal = data["commentCount"] as? Int
            post.previewComments = (data["commentPreview"] as? [[String: Any]])?.compactMap { item in
                guard let id = UUID(uuidString: item["id"] as? String ?? ""), let author = item["author"] as? String,
                      let text = item["text"] as? String else { return nil }
                return Comment(id: id, author: Person(rawValue: author), text: text, parent: nil,
                               created: (item["created"] as? Timestamp)?.dateValue(), likedBy: nil,
                               likes: item["likes"] as? Int)
            }
            #if DEBUG
            if ScreenTour.clean {
                post.previewComments?.removeAll { !ScreenTour.shows($0.author.id) }
            }
            #endif
            return post
    }

    /// Asks the server for the newest posts right now, instead of waiting for the live connection.
    /// Returns false when the server could not be reached.
    func refreshTimeline() async -> Bool {
        guard owner != nil,
              let snapshot = try? await newest.getDocuments(source: .server)
        else { return false }
        moveWindow(timelinePosts(snapshot.documents))
        emit()
        return true
    }

    private func observe(_ query: Query, action: @escaping @MainActor (FirebaseLibrary, [QueryDocumentSnapshot]) -> Void) {
        let key = UUID().uuidString
        awaitingFirstSnapshot.insert(key)
        let registration = query.addSnapshotListener(includeMetadataChanges: true) { [weak self] snapshot, error in
            Task { @MainActor in
                guard let self, self.owner != nil else { return }
                if let error {
                    self.owner?.loading = false
                    self.owner?.syncError = CloudFailure.describe(error)
                    return
                }
                guard let snapshot else { return }
                if self.awaitingFirstSnapshot.contains(key) {
                    guard !snapshot.metadata.isFromCache else { return }
                    self.awaitingFirstSnapshot.remove(key)
                } else if snapshot.documentChanges.isEmpty { return }
                action(self, snapshot.documents)
                self.emit()
                if self.awaitingFirstSnapshot.isEmpty, self.owner?.loading == true {
                    self.owner?.loading = false
                    self.owner?.syncError = nil
                }
            }
        }
        listeners.append(registration)
    }

    private func replaceEdges(_ rows: [QueryDocumentSnapshot]) {
        relationships = [:]
        for row in rows {
            let other = Person(rawValue: row.documentID)
            let data = row.data()
            guard let status = Relation(rawValue: data["status"] as? String ?? "") else { continue }
            relationships[other] = status
        }
    }

    // Only keep listeners for onscreen threads (including a detail pushed over a page).
    func showComments(_ id: String) {
        commentViews[id, default: 0] += 1
        askHeart(id)
        askCommentHearts(id)
        recentThreads.removeAll { $0 == id }
        guard commentListeners[id] == nil else { return }
        listenToComments(id, attempt: 0)
    }

    /// A post that has just been published can be on screen before the server has it. The rules then refuse the
    /// read, and a refused listener is dead for good, so it is dropped and tried again a moment later instead of
    /// leaving the thread empty until the page is reopened.
    private func listenToComments(_ id: String, attempt: Int) {
        let query = posts.document(id).collection("comments").order(by: "created", descending: true).limit(to: Self.talkPage)
        commentListeners[id] = query.addSnapshotListener { [weak self] snapshot, error in
            Task { @MainActor in
                guard let self, self.owner != nil, self.commentViews[id] != nil else { return }
                if let error {
                    self.commentListeners.removeValue(forKey: id)?.remove()
                    if attempt < 5 {
                        try? await Task.sleep(for: .seconds(Double(attempt + 1) * 1.5))
                        if self.owner != nil, self.commentViews[id] != nil, self.commentListeners[id] == nil {
                            self.listenToComments(id, attempt: attempt + 1)
                        }
                    } else if self.timeline.contains(where: { $0.id == id }) {
                        self.owner?.problem = CloudFailure.describe(error)
                    }
                    return
                }
                guard let snapshot else { return }
                self.talks[id, default: PagedList()].follow(snapshot.documents.compactMap { Self.comment($0) },
                                                            full: snapshot.documents.count >= Self.talkPage,
                                                            last: snapshot.documents.last) { $0.created }
                self.settle(id)
                self.fetchRoots(of: id)
            }
        }
    }

    nonisolated private static func comment(_ row: DocumentSnapshot) -> Comment? {
        guard let data = row.data(), let uuid = UUID(uuidString: row.documentID),
              let author = data["author"] as? String, let text = data["text"] as? String else { return nil }
        let likers = (data["likedBy"] as? [String] ?? []).map { Person(rawValue: $0) }
        return Comment(id: uuid, author: Person(rawValue: author), text: text,
                       parent: (data["parent"] as? String).flatMap { UUID(uuidString: $0) },
                       created: (data["created"] as? Timestamp)?.dateValue(), likedBy: Set(likers),
                       likes: (data["likeCount"] as? NSNumber)?.intValue, gif: Gif(data["gif"]))
    }

    /// Puts a thread together from what the listener has brought and the older comments that replies belong to.
    private func settle(_ id: String) {
        guard let rows = talks[id].map({ Array($0.items.reversed()) }) else { return }
        let here = Set(rows.map(\.id))
        let all = (strays[id] ?? [:]).values.compactMap { $0 }.filter { !here.contains($0.id) } + rows
        // A reply whose parent was removed is dropped from the thread.
        let roots = Set(all.filter { $0.parent == nil }.map(\.id))
        threads[id] = all.filter { $0.parent == nil || roots.contains($0.parent!) }
        #if DEBUG
        threads[id]?.removeAll { !ScreenTour.shows($0.author.id) }
        #endif
        emit()
    }

    /// A reply can be among the latest comments while the one it answers is older; that one is fetched by itself.
    private func fetchRoots(of id: String) {
        guard let rows = talks[id].map({ Array($0.items.reversed()) }) else { return }
        let here = Set(rows.map(\.id))
        let missing = Set(rows.compactMap(\.parent)).filter { !here.contains($0) && strays[id]?[$0] == nil }
        guard !missing.isEmpty else { return }
        Task {
            for parent in missing {
                guard let row = try? await posts.document(id).collection("comments").document(parent.uuidString).getDocument() else { continue }
                // One that is gone is remembered as gone, so that nobody asks for it again.
                strays[id, default: [:]][parent] = .some(Self.comment(row))
            }
            settle(id)
        }
    }

    /// The next older part of a long thread.
    func olderComments(_ id: String) async {
        guard let list = talks[id], list.more, let cursor = list.cursor, turningTalks.insert(id).inserted else { return }
        defer { turningTalks.remove(id) }
        guard let page = try? await posts.document(id).collection("comments").order(by: "created", descending: true)
            .start(afterDocument: cursor).limit(to: Self.talkPage).getDocuments() else { return }
        talks[id]?.append(page.documents.compactMap { Self.comment($0) }, full: page.documents.count >= Self.talkPage, last: page.documents.last)
        settle(id)
        fetchRoots(of: id)
    }

    /// The thread as it shows: with the viewer's own hearts, which lie in a list of their own.
    private func talk(_ id: String) -> [Comment] {
        guard let thread = threads[id] else { return [] }
        let own = commentHearts[id] ?? []
        let touched = touchedHearts[id] ?? [:]
        guard !own.isEmpty || !touched.isEmpty else { return thread }
        return thread.map { item in
            var item = item
            var counted = item.likes ?? 0
            // The server has not counted this one yet.
            if let touch = touched[item.id], touch.counted == counted { counted += touch.on ? 1 : -1 }
            if own.contains(item.id), item.likedBy?.contains(viewer) != true {
                item.likedBy = (item.likedBy ?? []).union([viewer])
                counted -= 1
            }
            item.likes = max(0, counted)
            return item
        }
    }

    private func askCommentHearts(_ id: String) {
        guard askedCommentHearts.insert(id).inserted else { return }
        Task {
            guard let row = try? await posts.document(id).collection("commentLikes").document(viewer.id).getDocument() else {
                askedCommentHearts.remove(id)
                return
            }
            var own = Set((row.data()?["ids"] as? [String] ?? []).compactMap { UUID(uuidString: $0) })
            // A heart given while the list was on its way counts as well.
            for (comment, touch) in touchedHearts[id] ?? [:] {
                if touch.on { own.insert(comment) } else { own.remove(comment) }
            }
            commentHearts[id] = own
            emit()
        }
    }

    func hideComments(_ id: String) {
        guard let count = commentViews[id] else { return }
        if count > 1 { commentViews[id] = count - 1; return }
        commentViews[id] = nil
        commentListeners.removeValue(forKey: id)?.remove()
        // The loaded thread stays for a while, so a page that comes back shows its comments at once and only the
        // listener brings in what has changed. The last thirty are kept.
        recentThreads.removeAll { $0 == id }
        recentThreads.append(id)
        while recentThreads.count > 30 {
            let old = recentThreads.removeFirst()
            threads[old] = nil
            talks[old] = nil
            strays[old] = nil
        }
    }

    private func emit() {
        let items = timeline.map { item -> Post in
            var post = item
            post.comments = talk(item.id)
            post.moreComments = talks[item.id]?.more == true
            post.commentsLoaded = threads[item.id] != nil
            post.likes = others(item)
            post.likedBy = hearts[item.id]?.on == true ? [viewer] : []
            post.savedBy = saved.contains(item.id) ? [viewer] : []
            return post
        }
        var library = Library(viewer: viewer, profiles: profiles, posts: items, edges: relationships, blocked: blocked)
        library.drops = dropped()
        library.awaited = awaited
        library.favourites = favourites.filter { relationships[$0] == .friend }
        owner?.receive(library)
    }

    func stop() {
        owner = nil
        for registration in listeners { registration.remove() }
        for registration in commentListeners.values { registration.remove() }
        homeRows.stop()
        AdShelf.shared.stop()
        dropRows.stop()
        listeners = []
        commentListeners = [:]
    }

    func confirmPublished(_ post: Post) {
        if !mine.contains(where: { $0.id == post.id }) { mine.insert(post, at: 0) }
        arrange()
        emit()
    }

    func requireSession() throws {
        guard owner != nil, Auth.auth().currentUser?.uid == viewer.id else { throw LibraryError.forbidden }
    }

    /// `avatarUpload` is a new profile picture from the gallery (a small JPEG); `keepFile` is the gallery picture the
    /// profile already has, which stays unless it is replaced or the picture is taken away.
    static func saveProfile(uid: String, name: String, handle: String, bio: String, avatarPostID: String?,
                            avatarUpload: Data? = nil, keepFile: String? = nil, previous: String?) async throws {
        guard Auth.auth().currentUser?.uid == uid else { throw LibraryError.forbidden }
        let db = Firestore.firestore()
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let username = normalizedHandle(handle)
        guard (1...50).contains(title.count), !title.contains(where: { $0.isNewline }) else { throw LibraryError.name }
        guard validCloudHandle(username) else { throw LibraryError.handle }
        guard bio.count <= 160 else { throw LibraryError.bio }
        let profile = db.collection("users").document(uid)
        // A new nickname stamps the server time; the rules refuse a second change within 30 days. The name changes freely.
        let existing = try await profile.getDocument(source: .server)
        let handleChanges = username != previous
        // Creating the profile (no previous nickname) is not a change and stamps nothing.
        let stamps = handleChanges && previous != nil
        if stamps, let last = (existing.data()?["handleChanged"] as? Timestamp)?.dateValue(),
           last.addingTimeInterval(ProfileData.handleCooldown) > Date() {
            throw LibraryError.handleLocked(last.addingTimeInterval(ProfileData.handleCooldown))
        }
        let batch = db.batch()
        let index = db.collection("handles")
        if handleChanges {
            let reservation = index.document(username)
            let document = try await reservation.getDocument(source: .server)
            guard !document.exists else { throw LibraryError.duplicate }
            // Even if two clients race, rules prohibit overwriting an existing handle.
            batch.setData(["uid": uid], forDocument: reservation)
            if let previous { batch.deleteDocument(index.document(previous)) }
        }
        // A picture from the gallery goes up first; the profile only points at it once it is there. A picture
        // chosen from a post, or none, replaces the one from the gallery.
        var file = avatarPostID == nil ? keepFile : nil
        var uploaded: StorageReference?
        if let avatarUpload {
            guard !avatarUpload.isEmpty, avatarUpload.count <= 3 * 1024 * 1024 else { throw LibraryError.incomplete }
            let name = UUID().uuidString
            let reference = Storage.storage().reference(withPath: "avatars/\(uid)/\(name).jpg")
            let metadata = StorageMetadata()
            metadata.contentType = "image/jpeg"
            _ = try await reference.putDataAsync(avatarUpload, metadata: metadata)
            uploaded = reference
            file = name
        }
        var fields: [String: Any] = ["name": title, "handle": username, "bio": bio,
                                     "avatarPostID": file == nil ? (avatarPostID ?? "") : "", "avatarFile": file ?? ""]
        if stamps { fields["handleChanged"] = FieldValue.serverTimestamp() }
        // merge keeps settings stored on the document (handleChanged, invites).
        batch.setData(fields, forDocument: profile, merge: true)
        do { try await batch.commit() } catch {
            try? await uploaded?.delete()
            throw error
        }
        // The picture the profile had before is not needed any more.
        if let old = existing.data()?["avatarFile"] as? String, !old.isEmpty, old != file {
            try? await Storage.storage().reference(withPath: "avatars/\(uid)/\(old).jpg").delete()
        }
    }

    var isPrivate: Bool { profiles[viewer]?.isPrivate == true }

    /// Closes or opens the account. The posts and the profile change together; with very many posts the closing ends
    /// with the profile and the opening begins with it, so that a failure never leaves a private account with open posts.
    func setPrivate(_ value: Bool) async throws {
        try requireSession()
        let rows = try await posts.whereField("author", isEqualTo: viewer.id).getDocuments(source: .server).documents
        let audience = value ? "friends" : "all"
        // Drops are only for friends in any case.
        let changing = rows.filter { ![audience, "held"].contains($0.get("audience") as? String) }.map(\.reference)
        var parts = stride(from: 0, to: changing.count, by: 400).map { Array(changing[$0..<min($0 + 400, changing.count)]) }
        if parts.isEmpty { parts = [[]] }
        for (index, part) in parts.enumerated() {
            let batch = db.batch()
            if index == (value ? parts.count - 1 : 0) { batch.updateData(["private": value], forDocument: user) }
            for post in part { batch.updateData(["audience": audience], forDocument: post) }
            try await batch.commit()
        }
    }

    /// Favourites also see the Drops meant for them alone.
    func setFavourite(_ person: Person, _ on: Bool) async throws {
        try requireSession()
        let ref = user.collection("close").document(person.id)
        if on { try await ref.setData(["created": FieldValue.serverTimestamp()]) } else { try await ref.delete() }
    }

    func setFriendsPolicy(_ policy: String) async throws {
        try requireSession()
        try await user.updateData(["friends": policy])
    }

    /// The friends of somebody else, or nil when that person does not show them.
    func friends(of person: Person) async -> [Person]? {
        let rows = try? await users.document(person.id).collection("edges").whereField("status", isEqualTo: "friend").getDocuments()
        return rows?.documents.map { Person(rawValue: $0.documentID) }
    }

    func setInvites(_ policy: String) async throws {
        try requireSession()
        try await user.updateData(["invites": policy])
    }

    /// Blocking also ends any friendship or open invitation between the two people.
    func block(_ person: Person, _ value: Bool) async throws {
        try requireSession()
        let ref = user.collection("blocks").document(person.id)
        guard value else { try await ref.delete(); return }
        let batch = db.batch()
        batch.setData(["created": FieldValue.serverTimestamp()], forDocument: ref)
        batch.deleteDocument(user.collection("edges").document(person.id))
        batch.deleteDocument(users.document(person.id).collection("edges").document(viewer.id))
        try await batch.commit()
    }

    func setMessages(_ policy: String) async throws {
        try requireSession()
        try await user.updateData(["messages": policy])
    }

    func relation(_ status: Relation, to person: Person) async throws {
        try requireSession()
        let myEdge = user.collection("edges").document(person.id)
        let otherEdge = users.document(person.id).collection("edges").document(viewer.id)
        let batch = db.batch()
        switch (relationships[person] ?? .stranger, status) {
        case (.stranger, .sent):
            batch.setData(["status": "sent"], forDocument: myEdge)
            batch.setData(["status": "incoming"], forDocument: otherEdge)
        case (.incoming, .friend):
            for edge in [myEdge, otherEdge] {
                batch.updateData(["status": "friend"], forDocument: edge)
            }
        case (_, .stranger):
            batch.deleteDocument(myEdge)
            batch.deleteDocument(otherEdge)
        default: throw LibraryError.forbidden
        }
        try await batch.commit()
    }

    /// The viewer's own heart on a post. The number on the post is the server's and follows a moment later, so until it
    /// moves the others are counted as they were when the heart was tapped.
    private struct Heart { var on: Bool; var others: Int?; var counted: Int? }
    private var hearts: [String: Heart] = [:]
    private var askedHearts: Set<String> = []

    /// Whether the viewer has liked a post is asked only for posts that come on the screen.
    private func askHeart(_ id: String) {
        guard askedHearts.insert(id).inserted else { return }
        Task { [weak self] in
            guard let self else { return }
            guard let row = try? await self.posts.document(id).collection("likes").document(self.viewer.id).getDocument() else {
                self.askedHearts.remove(id)
                return
            }
            guard self.hearts[id] == nil else { return }
            self.hearts[id] = Heart(on: row.exists)
            if row.exists { self.emit() }
        }
    }

    private func others(_ post: Post) -> Int {
        guard let heart = hearts[post.id] else { return post.likes }
        if let others = heart.others, heart.counted == post.likes { return others }
        return max(0, post.likes - (heart.on ? 1 : 0))
    }

    func like(_ value: Bool, id: String) async throws {
        try requireSession()
        let before = hearts[id]
        if let post = timeline.first(where: { $0.id == id }) {
            hearts[id] = Heart(on: value, others: others(post), counted: post.likes)
            emit()
        }
        let ref = posts.document(id).collection("likes").document(viewer.id)
        do {
            if value { try await ref.setData(["uid": viewer.id, "at": FieldValue.serverTimestamp()]) } else { try await ref.delete() }
        } catch {
            hearts[id] = before
            emit()
            throw error
        }
    }

    /// The busiest trends of all, with whoever leads them.
    func fetchTopTrends() async {
        guard let rows = try? await posts.whereField("audience", isEqualTo: "all").order(by: "trendHeat", descending: true)
            .limit(to: 5).getDocuments() else { return }
        let list = timelinePosts(rows.documents)
        keep(list)
        await fetch(list.compactMap(\.trendLeader))
    }

    /// Tags from the most used down; with a prefix only the ones that start with it. The counters are kept by Cloud
    /// Functions. Without a prefix the busiest come from the server sorted; with one the matching names are sorted here.
    func tagList(prefix: String, limit: Int) async -> [TagUsage] {
        var query: Query = db.collection("tags")
        if prefix.isEmpty {
            query = query.whereField("count", isGreaterThan: 0).order(by: "count", descending: true).limit(to: limit)
        } else {
            query = query.whereField("name", isGreaterThanOrEqualTo: prefix)
                .whereField("name", isLessThanOrEqualTo: prefix + "\u{f8ff}").limit(to: 200)
        }
        let snapshot = try? await query.getDocuments()
        let rows = (snapshot?.documents ?? []).compactMap { row -> TagUsage? in
            let data = row.data()
            guard let name = data["name"] as? String, let count = (data["count"] as? NSNumber)?.intValue, count > 0
            else { return nil }
            return TagUsage(name: name, count: count)
        }
        return Array(rows.sorted { $0.count > $1.count }.prefix(limit))
    }

    /// Closes the conversation under a post of the viewer, or opens it again.
    func close(_ post: Post, _ on: Bool) async throws {
        try requireSession()
        guard post.author == viewer else { throw LibraryError.forbidden }
        try await posts.document(post.id).updateData(["closed": on])
        // An older post is not followed, so what the server has now is fetched.
        if let row = try? await posts.document(post.id).getDocument(source: .server), let fresh = timelinePost(row) { keep([fresh]) }
    }

    /// The few most used tags that start like the word being typed in a caption or comment.
    func tagSuggestions(prefix: String) async -> [TagUsage] {
        prefix.isEmpty ? [] : await tagList(prefix: prefix, limit: 5)
    }

    func tagCount(_ tag: String) async -> Int {
        let snapshot = try? await db.collection("tags").document(tag).getDocument()
        return max(0, (snapshot?.data()?["count"] as? NSNumber)?.intValue ?? 0)
    }

    func likeComment(_ value: Bool, _ comment: UUID, on id: String) async throws {
        try requireSession()
        let item = threads[id]?.first { $0.id == comment }
        let ref = posts.document(id)
        // A heart from before the lists stands on the comment itself.
        if !value, item?.likedBy?.contains(viewer) == true {
            try await ref.collection("comments").document(comment.uuidString).updateData(["likedBy": FieldValue.arrayRemove([viewer.id])])
            return
        }
        let before = (commentHearts[id], touchedHearts[id]?[comment])
        // Taking back what has not been counted yet leaves the number as it was.
        let counted = item?.likes ?? 0
        if let touch = touchedHearts[id]?[comment], touch.counted == counted, touch.on != value {
            touchedHearts[id]?[comment] = nil
        } else {
            touchedHearts[id, default: [:]][comment] = (on: value, counted: counted)
        }
        if value { commentHearts[id, default: []].insert(comment) } else { commentHearts[id]?.remove(comment) }
        emit()
        do {
            let change = value ? FieldValue.arrayUnion([comment.uuidString]) : FieldValue.arrayRemove([comment.uuidString])
            try await ref.collection("commentLikes").document(viewer.id).setData(["uid": viewer.id, "ids": change], merge: true)
        } catch {
            commentHearts[id] = before.0
            touchedHearts[id, default: [:]][comment] = before.1
            emit()
            throw error
        }
    }

    func bookmark(_ value: Bool, id: String) async throws {
        let ref = user.collection("saved").document(id)
        if value { try await ref.setData(["postID": id]) } else { try await ref.delete() }
    }

    func comment(_ text: String, gif: Gif? = nil, on id: String, parent: UUID? = nil) async throws {
        let ref = posts.document(id).collection("comments").document(UUID().uuidString)
        var data: [String: Any] = ["author": viewer.id, "text": text, "created": FieldValue.serverTimestamp()]
        if let parent { data["parent"] = parent.uuidString }
        if let gif { data["gif"] = gif.fields }
        try await ref.setData(data)
    }

    /// A report is only written, never read back: moderators see it in the Firebase console.
    func report(post id: String, author: Person, reason: String) async throws {
        try await posts.firestore.collection("reports").document(UUID().uuidString).setData([
            "post": id, "author": author.id, "reporter": viewer.id,
            "reason": reason, "created": FieldValue.serverTimestamp()
        ])
    }

    /// A support request is only written; the support team answers by e-mail.
    func sendSupport(subject: String, message: String) async throws {
        try await posts.firestore.collection("support").document(UUID().uuidString).setData([
            "uid": viewer.id, "subject": subject, "message": message,
            "status": "open", "created": FieldValue.serverTimestamp()
        ])
    }

    /// Removes a comment together with the replies under it in one batch.
    func removeComment(_ ids: [UUID], on id: String) async throws {
        let batch = posts.firestore.batch()
        for item in ids {
            strays[id]?[item] = .some(nil)
            talks[id]?.remove(item)
        }
        for item in ids { batch.deleteDocument(posts.document(id).collection("comments").document(item.uuidString)) }
        try await batch.commit()
    }
}

/// A line of the home list: something a friend has put up.
struct HomeRow {
    let id: String
    let at: Date

    init?(_ row: QueryDocumentSnapshot) {
        guard UUID(uuidString: row.documentID) != nil, let at = row.data()["at"] as? Timestamp else { return nil }
        id = row.documentID
        self.at = at.dateValue()
    }
}

/// Follows the home list. Without it the rest of the app still works, so an error is no reason to stop anything.
@MainActor
final class HomeRows {
    private var listeners: [ListenerRegistration] = []
    private let read: (String, [HomeRow]) -> Void

    init(read: @escaping (String, [HomeRow]) -> Void) { self.read = read }

    func follow(_ queries: [String: Query]) {
        guard listeners.isEmpty else { return }
        for (kind, query) in queries {
            listeners.append(query.addSnapshotListener { [weak self] snapshot, _ in
                guard let snapshot, !snapshot.metadata.isFromCache || !snapshot.isEmpty else { return }
                Task { @MainActor in self?.read(kind, snapshot.documents.compactMap(HomeRow.init)) }
            })
        }
    }

    func stop() {
        for listener in listeners { listener.remove() }
        listeners = []
    }
}

/// Lists that have to be asked for one by one, such as what a friend shows only to friends. One that fails stays empty
/// and disturbs nobody.
@MainActor
final class FriendRows {
    private var queries: [String: Query] = [:]
    private var listeners: [String: ListenerRegistration] = [:]
    private var rows: [String: [Post]] = [:]
    private let read: ([QueryDocumentSnapshot]) -> [Post]
    private let changed: () -> Void

    init(read: @escaping ([QueryDocumentSnapshot]) -> [Post], changed: @escaping () -> Void) {
        self.read = read
        self.changed = changed
    }

    var values: [[Post]] { Array(rows.values) }

    func follow(_ wanted: [String: Query]) {
        for key in Array(queries.keys) where wanted[key] == nil {
            queries[key] = nil
            rows[key] = nil
            listeners.removeValue(forKey: key)?.remove()
        }
        for (key, query) in wanted where queries[key] == nil {
            queries[key] = query
            listen(key, attempt: 0)
        }
    }

    func stop() {
        for listener in listeners.values { listener.remove() }
        listeners = [:]
        queries = [:]
    }

    private func listen(_ key: String, attempt: Int) {
        guard let query = queries[key] else { return }
        listeners[key] = query.addSnapshotListener { [weak self] snapshot, error in
            Task { @MainActor in
                guard let self, self.queries[key] != nil else { return }
                if error != nil {
                    // A friendship just accepted can be known here before the server has it: a refused listener is
                    // dead for good, so it is asked again a little later.
                    self.listeners.removeValue(forKey: key)?.remove()
                    self.rows[key] = nil
                    self.changed()
                    guard attempt < 5 else { return }
                    try? await Task.sleep(for: .seconds(Double(attempt + 1) * 1.5))
                    if self.queries[key] != nil, self.listeners[key] == nil { self.listen(key, attempt: attempt + 1) }
                    return
                }
                guard let snapshot else { return }
                self.rows[key] = self.read(snapshot.documents)
                self.changed()
            }
        }
    }
}
