import Combine
import SwiftUI
import UIKit
import FirebaseFirestore

@MainActor
final class SocialStore: ObservableObject {
    @Published private(set) var library: Library
    @Published var problem: String?
    @Published var cameraPresented = false
    @Published var loading = true
    @Published var syncError: String?
    /// The photo being published in the background, if any.
    @Published private(set) var upload: UploadState?
    @Published private(set) var lastPublished: String?
    /// The film of the upload once it is made, so that a second try only sends it.
    private var renderedFilm: RenderedFilm?
    private var pendingUpload: (photo: NewPhoto, challenge: Post?)?
    /// The post the camera has been opened to challenge.
    @Published private(set) var challengeTarget: Post?
    /// The music of the post that is being answered or whose sound somebody wants to use.
    @Published private(set) var offeredMusic: PostMusic?
    /// The camera has been opened for a Drop.
    @Published private(set) var dropping = false
    /// The Drops being watched.
    @Published var watching: DropQueue?
    /// Pictures and films on the whole screen.
    @Published var show: Show?
    /// What was asked for on the whole screen and opens somewhere else: once that page is gone.
    private var afterShow: (() -> Void)?
    func leaveShow(_ then: @escaping () -> Void) {
        guard show != nil else { return then() }
        afterShow = then
        show = nil
    }
    func showGone() {
        let then = afterShow
        afterShow = nil
        then?()
    }
    /// Drops the viewer has seen on this phone.
    @Published private(set) var seenDrops: Set<String> = []
    /// False while the songs of Apple are turned off for everybody.
    @Published var appleMusic = true
    private let liveUpload = LiveUpload()
    private var cloud: FirebaseLibrary
    let messaging: Messaging
    let notifications: Notifications
    private var forwarding = Set<AnyCancellable>()

    init(cloud: FirebaseLibrary) {
        self.cloud = cloud
        library = Library(viewer: cloud.viewer, profiles: [:], posts: [], edges: [:])
        messaging = Messaging(me: cloud.viewer)
        // Views read conversations through the store, so they refresh when messaging changes.
        notifications = Notifications(me: cloud.viewer)
        messaging.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &forwarding)
        notifications.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &forwarding)
        hiddenPosts = Set(UserDefaults.standard.stringArray(forKey: "hidden-posts-" + cloud.viewer.id) ?? [])
        seenDrops = Set(UserDefaults.standard.stringArray(forKey: "seen-drops-" + cloud.viewer.id) ?? [])
        suited = !UserDefaults.standard.bool(forKey: "unsuited-" + cloud.viewer.id)
        taste = UserDefaults.standard.data(forKey: "taste-" + cloud.viewer.id)
            .flatMap { try? JSONDecoder().decode(Taste.self, from: $0) } ?? Taste()
        messaging.start()
        notifications.start()
        cloud.start(self)
        Task { await cloud.clearOldDrops() }
    }

    /// Posts the viewer reported are hidden for them on this device and never come back.
    @Published private(set) var hiddenPosts: Set<String> = []
    @Published private(set) var suited = true
    /// Kept on this phone only. Not published: the feed is arranged anew when it is refreshed, not while it is watched.
    private var taste = Taste()
    @Published var notice: String?

    var posts: [Post] { library.posts.filter { !hiddenPosts.contains($0.id) } }

    /// The pages of the feed and of Discover, where a trend is one page.
    var feedPosts: [Post] { library.feed.filter { !hiddenPosts.contains($0.id) } }
    /// The same pages in the order that suits the viewer, or the newest first if they do not want that.
    func arranged(anew: Bool = false) -> [String] {
        if anew { openings = [:]; anchors = [:]; prepared = [] }
        #if DEBUG
        // The pictures of the screens need the same post in the same place every time.
        if ScreenTour.clean, ScreenTour.screen == "trend" { // the website opens with the liveliest trend
            return feedPosts.enumerated().sorted {
                let (a, b) = (min($0.element.trendCount ?? 0, 6), min($1.element.trendCount ?? 0, 6))
                if a != b { return a > b }
                return $0.element.commentsCount == $1.element.commentsCount
                    ? $0.offset < $1.offset : $0.element.commentsCount > $1.element.commentsCount
            }.map(\.element.id)
        }
        if let screen = ScreenTour.screen, screen != "feed" {
            // Trends first: they are what a scroll stumbles over.
            if screen.hasPrefix("scroll") { return feedPosts.sorted { min($0.trendCount ?? 0, 9) > min($1.trendCount ?? 0, 9) }.map(\.id) }
            return feedPosts.map(\.id)
        }
        #endif
        return suited ? taste.arrange(feedPosts, in: library) : feedPosts.map(\.id)
    }

    // A trend does not always open with its leader: now and then with somebody from further down who may suit the viewer,
    // so that the small ones are seen too.
    private var openings: [String: String?] = [:]
    private var anchors: [String: (id: String, place: Int)] = [:]
    private static let shortTrend = 11
    private static var often: Double {
        #if DEBUG
        if ScreenTour.screen == "scroll-chance" { return 1 }
        #endif
        return 0.4
    }

    /// The post a trend opens with, if it is not the leader.
    func opening(_ root: String) -> String? { openings[root] ?? nil }

    private var opens: [String: Task<String?, Never>] = [:]

    /// Whoever asks while it is still being looked for gets the same answer.
    func open(_ root: String) async -> String? {
        if let job = opens[root] { return await job.value }
        let job = Task { await self.pick(from: root) }
        opens[root] = job
        let found = await job.value
        opens[root] = nil
        return found
    }

    /// It came too late: the leader is on the screen already, and stays.
    func passOver(_ root: String) { openings[root] = .some(nil) }

    private var prepared: Set<String> = []

    /// The trends that come next in the feed: their places, and whom they open with, are known before they are seen.
    func prepare(_ roots: [Post], chances: Bool) {
        let fresh = roots.filter { ($0.trendCount ?? 0) > 1 || library.trend(of: $0.id).count > 1 }.map(\.id).filter { prepared.insert($0).inserted }
        guard !fresh.isEmpty else { return }
        Task {
            for root in fresh {
                if chances, await open(root) != nil { continue }
                await climb(root, past: 1, left: 0)
            }
        }
    }

    private func pick(from root: String) async -> String? {
        if let known = openings[root] { return known }
        guard suited, let first = library.post(root), let count = first.trendCount, count >= 4 else { return nil }
        #if DEBUG
        if ScreenTour.screen != nil, ScreenTour.screen != "chance", ScreenTour.screen != "scroll-chance" { return nil }
        #endif
        openings[root] = .some(nil)
        // Whoever has seen the leader already gets somebody else; the others in two trends of five.
        let leader = first.trendLeader ?? root
        guard taste.seen[leader] != nil || Double.random(in: 0...1) < Self.often else { return nil }
        if count <= Self.shortTrend { await cloud.climb(root, past: 1) } else { await cloud.sample(root) }
        // Of all that is loaded of it now, the new ones included.
        guard let pick = taste.chance(among: trend(of: root).filter { $0.id != leader }, for: viewer) else { return nil }
        if count > Self.shortTrend {
            guard let place = await cloud.place(of: pick.id, in: root) else { return nil }
            anchors[root] = (pick.id, place)
        }
        openings[root] = pick.id
        return pick.id
    }

    /// The place to show for the post at `index` of the loaded ones: under a suggested post the count goes on from its
    /// true place, though not everything above it is loaded.
    func rank(_ index: Int, in posts: [Post], of root: String) -> Int {
        guard let anchor = anchors[root], let at = posts.firstIndex(where: { $0.id == anchor.id }), index >= at else { return index + 1 }
        return index + 1 + max(0, anchor.place - 1 - at)
    }

    /// Somebody looked for this, or opened it as a tag.
    func searched(_ text: String) {
        guard suited else { return }
        taste.searched(text)
        saveTaste()
    }

    func watched(_ id: String, seconds: Double) {
        guard suited, let post = library.post(id), post.author != viewer else { return }
        taste.watched(post, seconds: seconds)
        saveTaste()
    }

    /// Whether "Dla Ciebie" follows what is watched. Turned off, what the phone knows about it is deleted.
    func setSuited(_ on: Bool) {
        UserDefaults.standard.set(!on, forKey: "unsuited-" + viewer.id)
        taste = Taste()
        UserDefaults.standard.removeObject(forKey: tasteKey)
        suited = on
    }

    /// What was watched on this phone, the newest first.
    var history: [String] { taste.history }
    func clearHistory() {
        taste.forget()
        saveTaste()
    }
    func fetch(posts ids: [String]) async { await cloud.fetch(ids) }

    private var tasteKey: String { "taste-" + cloud.viewer.id }
    private func saveTaste() { UserDefaults.standard.set(try? JSONEncoder().encode(taste), forKey: tasteKey) }

    /// The posts of the trend a post belongs to, the leader first; of an ordinary post only itself.
    func trend(of id: String) -> [Post] { library.trend(of: id).filter { !hiddenPosts.contains($0.id) } }
    var trends: [Post] { library.trends.filter { !hiddenPosts.contains($0.id) } }
    var friends: [Person] {
        #if DEBUG
        // The test account has no friends; the pictures show the list with some.
        if ScreenTour.friendly { return Array(people.filter { $0 != viewer }.prefix(7)) }
        #endif
        return people.filter { $0 != viewer && relation(to: $0) == .friend }
    }

    private var hiddenKey: String { "hidden-posts-" + cloud.viewer.id }

    func person(handle: String) -> Person? {
        let target = "@" + handle.lowercased()
        if let known = ([viewer] + people).first(where: { self.handle($0).lowercased() == target }) { return known }
        let cloud = self.cloud
        Task { await cloud.find(nick: handle) }
        return nil
    }

    // What a screen needs beyond the newest posts.
    func find(nick: String) async -> Person? { await cloud.find(nick: nick) }
    func search(_ term: String) async { await cloud.search(term) }
    func fetch(post id: String) async { await cloud.fetchTrend(of: id) }
    /// The next places of a trend, for whoever has come this far down in it.
    /// `left` says how many are still loaded under them.
    func climb(_ root: String, past place: Int, left: Int) async {
        if let anchor = anchors[root], let at = trend(of: root).firstIndex(where: { $0.id == anchor.id }), at > 0, place > at {
            if left < 3 { await cloud.climbLower(root) }
            return
        }
        guard let first = library.post(root), (first.trendCount ?? 0) > 1 || library.trend(of: root).count > 1 else { return }
        await cloud.climb(root, past: place)
    }
    func fetchPosts(of person: Person) async {
        await cloud.refreshProfile(person)
        await cloud.fetchPosts(of: person)
    }
    func fetchPosts(tagged tag: String) async { await cloud.fetchPosts(tagged: tag) }
    func olderPosts(of person: Person) async { await cloud.olderPosts(of: person) }
    func olderPosts(tagged tag: String) async { await cloud.olderPosts(tagged: tag) }
    func hasOlderPosts(of person: Person) -> Bool { cloud.hasOlderPosts(of: person) }
    func hasOlderPosts(tagged tag: String) -> Bool { cloud.hasOlderPosts(tagged: tag) }
    func postCount(of person: Person) async -> Int? { await cloud.postCount(of: person) }
    func fetchTopTrends() async { await cloud.fetchTopTrends() }
    func fetchSaved() async { await cloud.fetchSaved() }
    /// The next page of older posts; false when there are none left.
    func older(ofFriends: Bool = false) async -> Bool { ofFriends ? await cloud.olderOfFriends() : await cloud.older() }

    /// Returns true when the request was sent.
    func sendSupport(subject: String, message: String) async -> Bool {
        do {
            try cloud.requireSession()
            try await cloud.sendSupport(subject: subject, message: message)
            return true
        } catch {
            problem = CloudFailure.describe(error)
            return false
        }
    }

    func report(_ post: Post, reason: ReportReason) async {
        do {
            try cloud.requireSession()
            try await cloud.report(post: post.id, author: post.author, reason: reason.rawValue)
            hiddenPosts.insert(post.id)
            UserDefaults.standard.set(Array(hiddenPosts), forKey: hiddenKey)
            notice = String(localized: "Dziękujemy. Zgłoszenie zostało wysłane, a ten post jest dla Ciebie ukryty.")
        } catch {
            problem = CloudFailure.describe(error)
        }
    }

    func sounds(_ order: SoundOrder) async throws -> [Sound] {
        try await cloud.sounds(order).filter { !isBlocked($0.author) }
    }

    func shift(of song: String) async -> Double? { await cloud.shift(of: song) }

    func addSound(name: String, length: Double, data: Data) async throws -> Sound {
        try await cloud.addSound(name: name, length: length, data: data)
    }

    /// True when it worked.
    func removeSound(_ sound: Sound) async -> Bool {
        do { try await cloud.removeSound(sound); return true } catch { problem = CloudFailure.describe(error); return false }
    }

    func report(_ sound: Sound, reason: ReportReason) async -> Bool {
        do { try await cloud.report(sound: sound, reason: reason.rawValue); return true }
        catch { problem = CloudFailure.describe(error); return false }
    }

    var viewer: Person { library.viewer }
    var people: [Person] { cloud.people.filter { !library.isBlocked($0) } }
    var blockedPeople: [Person] { library.blockedPeople }
    var unreadMessages: Int { messaging.unreadCount { isBlocked($0) } }
    func isBlocked(_ person: Person) -> Bool { library.isBlocked(person) }
    func receive(_ state: Library) { if state.viewer == cloud.viewer { library = state } }

    func reconnect() {
        cloud.stop()
        let replacement = FirebaseLibrary(uid: viewer.id)
        cloud = replacement
        loading = true
        syncError = nil
        library = Library(viewer: viewer, profiles: [:], posts: [], edges: [:])
        replacement.start(self)
    }

    /// Pull the newest posts from the server now. True when it worked.
    func refreshFeed() async -> Bool { await cloud.refreshTimeline() }

    func close() {
        cloud.stop()
        messaging.stop()
        notifications.stop()
    }
    func showComments(_ id: String) { cloud.showComments(id) }
    /// Loads the comments of posts that come next, so that they are there when the feed arrives.
    func warmComments(_ ids: [String]) {
        for id in ids {
            guard let post = library.post(id), !post.commentsLoaded, (post.commentTotal ?? 1) > 0 else { continue }
            cloud.showComments(id)
            Task {
                try? await Task.sleep(for: .seconds(6))
                cloud.hideComments(id)
            }
        }
    }

    func hideComments(_ id: String) { cloud.hideComments(id) }
    func olderComments(_ id: String) async { await cloud.olderComments(id) }
    /// Whoever is shown is fetched by being shown: the profile is a placeholder until it has come.
    private func profile(_ person: Person) -> ProfileData {
        if !library.knows(person) { cloud.want([person]) }
        return library.profile(person)
    }
    /// Whoever is seen on these posts is fetched ahead, so that their names and pictures are there with them.
    /// True when all of them are here.
    @discardableResult func meet(_ posts: [Post]) -> Bool {
        let people = Set(posts.flatMap { (post: Post) -> [Person] in
            // The page of a trend opens on whoever leads it, with the comments on that post.
            let trend = trend(of: post.id), seen = [post] + trend.prefix(2)
            return trend.map(\.author) + seen.flatMap { [$0.author] + ($0.previewComments ?? []).map(\.author) }
        })
        let missing = people.filter { !library.knows($0) }
        cloud.want(Array(missing))
        return missing.isEmpty
    }
    func name(_ person: Person) -> String { profile(person).name }
    func handle(_ person: Person) -> String { "@" + profile(person).handle }
    /// The nickname as it is shown to people: no "@" in front. `handle` keeps the "@" for mentions and lookups.
    func nick(_ person: Person) -> String { profile(person).handle }
    /// Opens the page of a person in the tab being used (FeedView).
    func link(to person: Person) -> URL? { URL(string: "trendy-text://u/" + nick(person).lowercased()) }
    func verified(_ person: Person) -> String? { library.profile(person).verified }
    func bio(_ person: Person) -> String { library.profile(person).bio }
    func avatarPostID(_ person: Person) -> String? { library.profile(person).avatarPostID }
    func avatarFile(_ person: Person) -> String? { library.profile(person).avatarFile }
    func acceptsInvites(_ person: Person) -> Bool { library.profile(person).acceptsInvites }
    func acceptsMessages(_ person: Person) -> Bool { library.profile(person).acceptsMessages }
    /// True when a new conversation with this person may be started.
    func canMessage(_ person: Person) -> Bool {
        person != viewer && !library.isBlocked(person) && library.profile(person).allowsMessages(fromFriend: relation(to: person) == .friend)
    }
    var messagesPolicy: String { library.profile(viewer).messages }
    /// The date the viewer's nickname can change again, or nil when it can change now.
    var handleUnlocks: Date? { library.profile(viewer).handleUnlocks() }
    func avatar(_ person: Person) -> URL? {
        if let file = library.profile(person).avatarFile { return cloud.avatarURL(person, file: file) }
        guard let id = avatarPostID(person), let post = library.post(id) ?? cloud.faces[id], post.author == person else { return nil }
        return preview(post)
    }

    func photo(_ post: Post) -> URL? { cloud.publicURL(post) }
    /// The small file when the post has one: quick to fetch, used for grids and as a first look.
    func preview(_ post: Post) -> URL? { cloud.previewURL(post) }
    func filmFile(_ post: Post) -> URL? { cloud.filmURL(post) }
    func relation(to person: Person) -> Relation { library.relation(to: person) }

    private func apply(_ remote: @escaping @MainActor (FirebaseLibrary) async throws -> Void) {
        let cloud = self.cloud
        Task {
            do {
                try cloud.requireSession()
                try await remote(cloud)
            } catch { problem = CloudFailure.describe(error) }
        }
    }

    func updateProfile(name: String, handle: String, bio: String, avatarPostID: String?,
                       avatarUpload: Data? = nil, keepAvatarFile: Bool = false) async throws {
        try cloud.requireSession()
        do {
            try await FirebaseLibrary.saveProfile(uid: viewer.id, name: name, handle: handle,
                bio: bio, avatarPostID: avatarPostID, avatarUpload: avatarUpload,
                keepFile: keepAvatarFile ? library.profile(viewer).avatarFile : nil,
                previous: library.profile(viewer).handle)
        } catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    func setBlocked(_ person: Person, _ value: Bool) async throws {
        try cloud.requireSession()
        do { try await cloud.block(person, value) }
        catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    func setMessages(_ policy: String) async throws {
        try cloud.requireSession()
        do { try await cloud.setMessages(policy) }
        catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    var isPrivate: Bool { library.profile(viewer).isPrivate }
    var friendsPolicy: String { library.profile(viewer).friendsPolicy }
    /// True when the posts of this person are closed to the viewer.
    func isClosed(_ person: Person) -> Bool {
        #if DEBUG
        if ScreenTour.screen == "closed", person != viewer { return true }
        #endif
        return person != viewer && library.profile(person).isPrivate && relation(to: person) != .friend
    }
    func hasPrivateAccount(_ person: Person) -> Bool { library.profile(person).isPrivate }

    /// The friends of anybody, by nick, or nil when they are not shown to the viewer.
    func friends(of person: Person) async -> [Person]? {
        guard person != viewer else { return friends }
        return await cloud.friends(of: person)?.filter { !isBlocked($0) }.sorted { nick($0) < nick($1) }
    }

    func setPrivate(_ value: Bool) async throws {
        try cloud.requireSession()
        do {
            // A profile picture taken from a post would close together with the post, so it becomes a file of its own.
            if value, let url = avatarPostID(viewer).flatMap({ library.post($0) }).flatMap({ preview($0) }) {
                let data = try await MediaLoader.data(url)
                try await updateProfile(name: name(viewer), handle: nick(viewer), bio: bio(viewer), avatarPostID: nil, avatarUpload: data)
            }
            try await cloud.setPrivate(value)
        } catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    func setFriendsPolicy(_ policy: String) async throws {
        try cloud.requireSession()
        do { try await cloud.setFriendsPolicy(policy) }
        catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    func setInvites(everyone: Bool) async throws {
        try cloud.requireSession()
        do { try await cloud.setInvites(everyone ? "everyone" : "nobody") }
        catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    func setRelation(_ relation: Relation, to person: Person) {
        apply { try await $0.relation(relation, to: person) }
    }

    func isHidden(_ post: Post) -> Bool { hiddenPosts.contains(post.id) }
    /// Two quick taps only ever give a heart; they never take it away.
    func like(_ post: Post) { if !post.liked(by: viewer) { toggleLike(post.id) } }

    func toggleLike(_ id: String) {
        guard let post = library.post(id) else { return }
        let value = !post.liked(by: viewer)
        apply { try await $0.like(value, id: id) }
    }

    func tagSuggestions(prefix: String) async -> [TagUsage] { await cloud.tagSuggestions(prefix: prefix) }
    func tagList(prefix: String, limit: Int) async -> [TagUsage] { await cloud.tagList(prefix: prefix, limit: limit) }
    func tagCount(_ tag: String) async -> Int { await cloud.tagCount(tag) }

    func toggleCommentLike(_ comment: Comment, on id: String) {
        let value = !comment.liked(by: viewer)
        apply { try await $0.likeComment(value, comment.id, on: id) }
    }

    func toggleSave(_ id: String) {
        guard let post = library.post(id) else { return }
        let value = !post.saved(by: viewer)
        apply { try await $0.bookmark(value, id: id) }
    }

    func removeComment(_ commentID: UUID, on id: String) {
        let replies = library.post(id)?.comments.filter { $0.parent == commentID }.map(\.id) ?? []
        apply { try await $0.removeComment([commentID] + replies, on: id) }
    }

    func comment(_ text: String, gif: Gif? = nil, on id: String, parent: UUID? = nil) async -> Bool {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return false }
        do {
            guard cleaned.count <= 3000 else { throw CloudFailure(String(localized: "Skróć komentarz do 3000 znaków.")) }
            try cloud.requireSession()
            try await cloud.comment(cleaned, gif: gif, on: id, parent: parent)
            if suited, let post = library.post(id), post.author != viewer {
                taste.add(1.5, for: post)
                saveTaste()
            }
            return true
        } catch {
            problem = CloudFailure.describe(error)
            return false
        }
    }

    /// Whether a post has the button for trends. On a private account it is there but switched off (isPrivate), because
    /// trends are for everybody to see.
    func offersTrend(_ post: Post) -> Bool { post.author != viewer && !post.friendsOnly }

    /// The camera for an answer that competes with a post.
    func challenge(_ post: Post) {
        guard offersTrend(post), !isPrivate else { return }
        guard show == nil else { return leaveShow { self.challenge(post) } }
        openCamera()
        guard cameraPresented else { return }
        challengeTarget = library.post(library.root(of: post.id)) ?? post
        offeredMusic = post.music ?? challengeTarget?.music
    }

    /// The camera for an ordinary post with this music under it.
    func use(_ music: PostMusic) {
        guard show == nil else { return leaveShow { self.use(music) } }
        openCamera()
        if cameraPresented { offeredMusic = music }
    }

    #if DEBUG
    func poseOffer(_ music: PostMusic) {
        challengeTarget = posts.first
        offeredMusic = music
    }
    #endif

    func openCamera() {
        challengeTarget = nil
        offeredMusic = nil
        dropping = false
        if let upload, upload.failure == nil, !upload.finished {
            problem = String(localized: "Poczekaj, aż zakończy się publikowanie poprzedniego zdjęcia.")
            return
        }
        cameraPresented = true
    }

    /// Returns at once: the files go up in the background while the person keeps browsing. Progress shows
    /// in the app and in the Dynamic Island; a failure keeps the photo in memory so it can be retried.
    func startPublish(_ photo: NewPhoto) {
        pendingUpload = (photo, challengeTarget)
        challengeTarget = nil
        offeredMusic = nil
        renderedFilm = nil
        runUpload()
    }

    #if DEBUG
    /// Something on its way, for a picture of it.
    func poseUpload() { upload = UploadState(progress: 0.43) }
    #endif

    func retryUpload() { runUpload() }

    func dismissUpload() {
        pendingUpload?.photo.film?.film.discard()
        renderedFilm = nil
        pendingUpload = nil
        upload = nil
    }

    private func runUpload() {
        guard let job = pendingUpload else { return }
        upload = UploadState(progress: 0.02)
        let grant = BackgroundGrant()
        grant.begin()
        let cloud = self.cloud
        // The post being answered can be gone by now; the photo then goes out as an ordinary one.
        let answered = job.challenge.flatMap { library.post($0.id) }
        Task {
            defer { grant.end() }
            let thumb = await PhotoProcessor.shared.thumbnail(from: job.photo.main)
            liveUpload.start(drop: job.photo.drop != nil, picture: thumb)
            do {
                // A film is made first; that is about a third of the way.
                let making = job.photo.film != nil && renderedFilm == nil ? 0.35 : 0
                if let recipe = job.photo.film, renderedFilm == nil {
                    renderedFilm = try await FilmRenderer.render(recipe) { value in
                        Task { @MainActor [weak self] in self?.report(value * 0.35) }
                    }
                }
                let id = try await cloud.publish(main: job.photo.main, thumb: thumb, film: renderedFilm,
                                                 caption: job.photo.caption, music: job.photo.music, place: job.photo.place,
                                                 challenge: answered?.id, drop: job.photo.drop) { value in
                    Task { @MainActor [weak self] in self?.report(making + value * (1 - making)) }
                }
                job.photo.film?.film.discard()
                if let draft = job.photo.draft { Drafts.shared.remove(draft) }
                pendingUpload = nil
                renderedFilm = nil
                if job.photo.drop == nil { lastPublished = id }
                upload = UploadState(progress: 1, finished: true)
                liveUpload.finish(success: true)
                try? await Task.sleep(for: .seconds(2.5))
                if upload?.finished == true { upload = nil }
            } catch {
                upload = UploadState(progress: 0, failure: CloudFailure.describe(error))
                liveUpload.finish(success: false)
            }
        }
    }

    // MARK: Drops

    /// What a person has dropped and still shows, the oldest first.
    func drops(of person: Person) -> [Post] {
        (library.drops[person] ?? []).filter { $0.remaining() > 0 && !hiddenPosts.contains($0.id) }
    }

    func unseen(_ person: Person) -> Bool { drops(of: person).contains { !seenDrops.contains($0.id) } }

    /// Something new of this person is only for their favourites, and the viewer is one.
    func pickedOut(_ person: Person) -> Bool {
        let all = drops(of: person), new = all.filter { !seenDrops.contains($0.id) }
        return (new.isEmpty ? all.suffix(1) : new[...]).contains { $0.favouritesOnly }
    }

    func isFavourite(_ person: Person) -> Bool {
        #if DEBUG
        if ScreenTour.friendly { return friends.prefix(2).contains(person) }
        #endif
        return library.favourites.contains(person)
    }
    var favourites: [Person] { friends.filter { isFavourite($0) } }
    func setFavourite(_ person: Person, _ on: Bool) { apply { try await $0.setFavourite(person, on) } }

    /// Every friend with a Drop: the new ones first, those for favourites before the others, the latest first.
    var droppers: [Person] {
        let rows = library.drops.keys.filter { $0 != viewer }.compactMap { person -> (person: Person, rank: Int, last: Date)? in
            guard let last = drops(of: person).last else { return nil }
            return (person, (unseen(person) ? 0 : 2) + (pickedOut(person) ? 0 : 1), last.published ?? .distantFuture)
        }
        return rows.sorted { $0.rank != $1.rank ? $0.rank < $1.rank : $0.last > $1.last }.map(\.person)
    }

    /// Opens the Drops of a person, followed by those of the people after them in the row.
    func watch(_ person: Person, row: Bool) {
        guard !drops(of: person).isEmpty else { return }
        let people = row && person != viewer ? Array(droppers.drop { $0 != person }) : [person]
        watching = DropQueue(people: people)
    }

    func sawDrop(_ drop: Post) {
        guard !seenDrops.contains(drop.id) else { return }
        // Those that are gone need not be remembered.
        let present = Set(library.drops.values.joined().map(\.id))
        seenDrops = seenDrops.intersection(present).union([drop.id])
        UserDefaults.standard.set(Array(seenDrops), forKey: "seen-drops-" + viewer.id)
        // The viewer's own goes quiet as well, but nobody counts among those who saw it for that.
        guard drop.author != viewer else { return }
        let cloud = self.cloud
        Task { await cloud.sawDrop(drop) }
    }

    func watchers(of drop: Post) async -> [Person] { await cloud.watchers(of: drop).filter { !isBlocked($0) } }

    func removeDrop(_ drop: Post) async -> Bool {
        do { try await cloud.removeDrop(drop); return true } catch { problem = CloudFailure.describe(error); return false }
    }

    /// A draft goes on being what it was: a Drop, an answer to a post, or neither.
    func resume(_ draft: Draft) {
        dropping = draft.dropping
        offeredMusic = nil
        challengeTarget = draft.challenge.flatMap { library.post($0) }
    }

    func openCameraForDrop() {
        openCamera()
        dropping = cameraPresented
    }

    /// True when the answer to a Drop went to the conversation with its author.
    func answer(_ drop: Post, _ text: String) async -> Bool {
        do {
            try await messaging.send("↩︎ Drop: " + text, to: drop.author, friend: relation(to: drop.author) == .friend)
            return true
        } catch { problem = CloudFailure.describe(error); return false }
    }

    /// A Drop of the viewer goes out once more as an ordinary post, which stays and can be trended.
    func keepAsPost(_ drop: Post) {
        if let upload, upload.failure == nil, !upload.finished {
            problem = String(localized: "Poczekaj, aż zakończy się publikowanie poprzedniego zdjęcia.")
            return
        }
        guard drop.author == viewer, let picture = photo(drop) else { return }
        pendingUpload = nil
        upload = UploadState(progress: 0.02)
        let film = filmFile(drop), cloud = self.cloud
        Task {
            do {
                let main = try await MediaLoader.data(picture)
                var made: RenderedFilm?
                if let film, let about = drop.film {
                    made = RenderedFilm(data: try await MediaLoader.data(film), length: about.length, sound: about.sound)
                }
                let thumb = await PhotoProcessor.shared.thumbnail(from: main)
                lastPublished = try await cloud.publish(main: main, thumb: thumb, film: made, caption: drop.caption, music: drop.music) { value in
                    Task { @MainActor [weak self] in self?.report(value) }
                }
                upload = UploadState(progress: 1, finished: true)
                try? await Task.sleep(for: .seconds(2.5))
                if upload?.finished == true { upload = nil }
            } catch {
                upload = nil
                problem = CloudFailure.describe(error)
            }
        }
    }

    private func report(_ value: Double) {
        guard upload != nil, upload?.failure == nil, upload?.finished != true else { return }
        // A film is made again when the app was left meanwhile. The number then waits instead of starting over.
        guard let shown = upload?.progress, value > shown else { return }
        upload?.progress = value
        liveUpload.update(value)
    }

    func edit(_ id: String, caption: String, unplaced: Bool) async throws {
        guard let post = library.post(id) else { throw LibraryError.forbidden }
        do { try await cloud.edit(post, caption: caption, unplaced: unplaced) }
        catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    func close(_ post: Post, _ on: Bool) {
        let cloud = self.cloud
        Task {
            do { try await cloud.close(post, on) }
            catch { problem = CloudFailure.describe(error) }
        }
    }

    func remove(_ id: String) {
        guard let post = library.post(id) else { return }
        let cloud = self.cloud
        Task {
            do { try await cloud.remove(post) }
            catch { problem = CloudFailure.describe(error) }
        }
    }
}

struct UploadState: Equatable {
    var progress: Double
    var failure: String?
    var finished = false
}

/// Keeps the upload alive for a short while when the app goes to the background.
@MainActor
private final class BackgroundGrant {
    private var identifier = UIBackgroundTaskIdentifier.invalid

    func begin() {
        identifier = UIApplication.shared.beginBackgroundTask(withName: "Trendy publish") { [weak self] in self?.end() }
    }

    func end() {
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
    }
}

enum ReportReason: String, CaseIterable, Identifiable {
    case spam, inappropriate, harassment, rights, other
    var id: String { rawValue }
    var title: LocalizedStringResource {
        switch self {
        case .spam: "Spam"
        case .inappropriate: "Nieodpowiednie treści"
        case .harassment: "Nękanie lub nienawiść"
        case .rights: "Cudza muzyka lub treść"
        case .other: "Inny powód"
        }
    }
    var symbol: String {
        switch self {
        case .spam: "exclamationmark.bubble"
        case .inappropriate: "eye.slash"
        case .harassment: "hand.raised"
        case .rights: "music.note"
        case .other: "ellipsis"
        }
    }
}
