import Combine
import SwiftUI
import UIKit
import FirebaseFirestore

@MainActor
final class SocialStore: ObservableObject {
    @Published private(set) var library: Library
    @Published var problem: String?
    /// A search that Discover should show next: set by a tap on a tag anywhere in the app.
    @Published var pendingSearch: String?
    @Published var cameraPresented = false
    @Published var loading = true
    @Published var syncError: String?
    /// The photo being published in the background, if any.
    @Published private(set) var upload: UploadState?
    @Published private(set) var lastPublished: String?
    /// The film of the upload once it is made, so that a second try only sends it.
    private var renderedFilm: RenderedFilm?
    private var pendingUpload: (photo: NewPhoto, partner: Person?, joint: Post?)?
    /// The shared moment the camera has been opened for, when it is an answer to a friend.
    @Published private(set) var jointTarget: Post?
    private let liveUpload = LiveUpload()
    private var cloud: FirebaseLibrary
    let messaging: Messaging
    let notifications: Notifications
    private var forwarding = Set<AnyCancellable>()

    init(cloud: FirebaseLibrary) {
        self.cloud = cloud
        library = Library(viewer: cloud.viewer, profiles: [:], posts: [], edges: [:], allowedBy: [])
        messaging = Messaging(me: cloud.viewer)
        // Views read conversations through the store, so they refresh when messaging changes.
        notifications = Notifications(me: cloud.viewer)
        messaging.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &forwarding)
        notifications.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &forwarding)
        hiddenPosts = Set(UserDefaults.standard.stringArray(forKey: "hidden-posts-" + cloud.viewer.id) ?? [])
        messaging.start()
        notifications.start()
        cloud.start(self)
    }

    /// Posts the viewer reported are hidden for them on this device and never come back.
    @Published private(set) var hiddenPosts: Set<String> = []
    @Published var notice: String?

    var posts: [Post] { library.posts.filter { !hiddenPosts.contains($0.id) } }

    /// The posts of the feed and of Discover, where a shared moment is one post.
    var feedPosts: [Post] { library.feed.filter { !hiddenPosts.contains($0.id) } }
    /// Today's moment as friends and the viewer caught it.
    var momentPosts: [Post] {
        let today = DailyMoment.key(for: Date())
        return feedPosts.filter { $0.moment == today && ($0.author == viewer || relation(to: $0.author) == .friend) }
    }
    var friends: [Person] { people.filter { $0 != viewer && relation(to: $0) == .friend } }

    private var hiddenKey: String { "hidden-posts-" + cloud.viewer.id }

    func person(handle: String) -> Person? {
        let target = "@" + handle.lowercased()
        return ([viewer] + people).first { self.handle($0).lowercased() == target }
    }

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
        library = Library(viewer: viewer, profiles: [:], posts: [], edges: [:], allowedBy: [])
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
    func hideComments(_ id: String) { cloud.hideComments(id) }
    func name(_ person: Person) -> String { library.profile(person).name }
    func handle(_ person: Person) -> String { "@" + library.profile(person).handle }
    /// The nickname as it is shown to people: no "@" in front. `handle` keeps the "@" for mentions and lookups.
    func nick(_ person: Person) -> String { library.profile(person).handle }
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
        guard let id = avatarPostID(person), let post = library.post(id), post.author == person else { return nil }
        return preview(post)
    }

    func photo(_ post: Post) -> URL? { cloud.publicURL(post) }
    /// The small file when the post has one: quick to fetch, used for grids and as a first look.
    func preview(_ post: Post) -> URL? { cloud.previewURL(post) }
    func filmFile(_ post: Post) -> URL? { cloud.filmURL(post) }
    func live(_ post: Post) -> URL? { cloud.liveURL(post) }
    func film(_ post: Post) -> [URL] { cloud.frames(post) }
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

    func setInvites(everyone: Bool) async throws {
        try cloud.requireSession()
        do { try await cloud.setInvites(everyone ? "everyone" : "nobody") }
        catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    func setRelation(_ relation: Relation, to person: Person) {
        apply { try await $0.relation(relation, to: person) }
    }

    func toggleLike(_ id: String) {
        guard let post = library.post(id) else { return }
        let value = !post.liked(by: viewer)
        apply { try await $0.like(value, id: id) }
    }

    /// Follows the stamps on a post's frames; the returned closure stops it.
    func watchStamps(on id: String, _ handler: @escaping @MainActor ([FrameStamp]) -> Void) -> () -> Void {
        let registration = cloud.observeStamps(on: id, handler)
        return { registration.remove() }
    }

    func setStamp(_ stamp: Stamp?, on slot: FrameSlot, post id: String) {
        apply { try await $0.stamp(stamp, on: slot, post: id) }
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

    func comment(_ text: String, on id: String, parent: UUID? = nil) async -> Bool {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return false }
        do {
            guard cleaned.count <= 3000 else { throw CloudFailure(String(localized: "Skróć komentarz do 3000 znaków.")) }
            try cloud.requireSession()
            try await cloud.comment(cleaned, on: id, parent: parent)
            return true
        } catch {
            problem = CloudFailure.describe(error)
            return false
        }
    }

    /// The camera for the other half of a friend's shared moment.
    func answerJoint(_ post: Post) {
        openCamera()
        if cameraPresented { jointTarget = post }
    }

    func openCamera() {
        jointTarget = nil
        if let upload, upload.failure == nil, !upload.finished {
            problem = String(localized: "Poczekaj, aż zakończy się publikowanie poprzedniego zdjęcia.")
            return
        }
        cameraPresented = true
    }

    /// Returns at once: the files go up in the background while the person keeps browsing. Progress shows
    /// in the app and in the Dynamic Island; a failure keeps the photo in memory so it can be retried.
    func startPublish(_ photo: NewPhoto) {
        pendingUpload = (photo, jointTarget == nil ? photo.partner : nil, jointTarget)
        jointTarget = nil
        renderedFilm = nil
        runUpload()
    }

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
        liveUpload.start()
        let grant = BackgroundGrant()
        grant.begin()
        let cloud = self.cloud
        // The post being answered can be gone by now; the photo then goes out as an ordinary one.
        let answered = job.joint.flatMap { library.post($0.id) }
        Task {
            defer { grant.end() }
            let thumb = await PhotoProcessor.shared.thumbnail(from: job.photo.main)
            do {
                // A film is made first; that is about a third of the way.
                let making = job.photo.film != nil && renderedFilm == nil ? 0.35 : 0
                if let recipe = job.photo.film, renderedFilm == nil {
                    renderedFilm = try await FilmRenderer.render(recipe) { value in
                        Task { @MainActor [weak self] in self?.report(value * 0.35) }
                    }
                }
                let id = try await cloud.publish(main: job.photo.main, live: job.photo.live, thumb: thumb, film: renderedFilm,
                                                 caption: job.photo.caption, music: job.photo.music,
                                                 partner: job.partner, joint: answered) { value in
                    Task { @MainActor [weak self] in self?.report(making + value * (1 - making)) }
                }
                job.photo.film?.film.discard()
                pendingUpload = nil
                renderedFilm = nil
                lastPublished = answered?.id ?? id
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

    private func report(_ value: Double) {
        guard upload != nil, upload?.failure == nil, upload?.finished != true else { return }
        upload?.progress = value
        liveUpload.update(value)
    }

    func edit(_ id: String, caption: String) async throws {
        guard let post = library.post(id) else { throw LibraryError.forbidden }
        do { try await cloud.edit(post, caption: caption) }
        catch { throw CloudFailure(CloudFailure.describe(error)) }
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
        identifier = UIApplication.shared.beginBackgroundTask(withName: "RAULS publish") { [weak self] in self?.end() }
    }

    func end() {
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
    }
}

enum ReportReason: String, CaseIterable, Identifiable {
    case spam, inappropriate, harassment, other
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .spam: "Spam"
        case .inappropriate: "Nieodpowiednie treści"
        case .harassment: "Nękanie lub nienawiść"
        case .other: "Inny powód"
        }
    }
}
