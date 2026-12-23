import SwiftUI
import FirebaseFirestore
import FirebaseStorage

extension FirebaseLibrary {
    private func folder(_ author: Person, _ id: String) -> StorageReference {
        Storage.storage().reference(withPath: "media/\(author.id)/\(id)")
    }

    private func image(_ author: Person, _ id: String, _ revision: UUID) -> StorageReference {
        folder(author, id).child("public_\(revision.uuidString).jpg")
    }

    private func thumbImage(_ author: Person, _ id: String, _ revision: UUID) -> StorageReference {
        folder(author, id).child("thumb_\(revision.uuidString).jpg")
    }

    private func filmFile(_ author: Person, _ id: String, _ revision: UUID) -> StorageReference {
        folder(author, id).child("film_\(revision.uuidString).mp4")
    }

    /// The film of a post, for everybody who may see the post.
    func filmURL(_ post: Post) -> URL? {
        guard post.film != nil, let revision = post.revision else { return nil }
        let key = "f|\(post.author.id)|\(post.id)|\(revision.uuidString)" as NSString
        if let known = Self.addresses.object(forKey: key) { return known as URL }
        guard let url = URL(string: filmFile(post.author, post.id, revision).description) else { return nil }
        Self.addresses.setObject(url as NSURL, forKey: key)
        return url
    }

    /// A profile picture chosen from the gallery.
    func avatarURL(_ person: Person, file: String) -> URL? {
        let key = "a|\(person.id)|\(file)" as NSString
        if let known = Self.addresses.object(forKey: key) { return known as URL }
        guard let url = URL(string: Storage.storage().reference(withPath: "avatars/\(person.id)/\(file).jpg").description) else { return nil }
        Self.addresses.setObject(url as NSURL, forKey: key)
        return url
    }

    /// The small preview when the post has one, otherwise the full photo.
    func previewURL(_ post: Post) -> URL? {
        guard let revision = post.revision else { return nil }
        let key = "t\(post.hasThumb ? 1 : 0)|\(post.author.id)|\(post.id)|\(revision.uuidString)" as NSString
        if let known = Self.addresses.object(forKey: key) { return known as URL }
        let ref = post.hasThumb ? thumbImage(post.author, post.id, revision) : image(post.author, post.id, revision)
        guard let url = URL(string: ref.description) else { return nil }
        Self.addresses.setObject(url as NSURL, forKey: key)
        return url
    }

    func publicURL(_ post: Post) -> URL? {
        guard let revision = post.revision else { return nil }
        let key = "p|\(post.author.id)|\(post.id)|\(revision.uuidString)" as NSString
        if let known = Self.addresses.object(forKey: key) { return known as URL }
        guard let url = URL(string: image(post.author, post.id, revision).description) else { return nil }
        Self.addresses.setObject(url as NSURL, forKey: key)
        return url
    }

    /// The addresses of the pictures of a post never change for one revision, and every page asks for them on every
    /// draw; building a storage reference each time was work done in the middle of the swipe.
    private static let addresses = NSCache<NSString, NSURL>()

    /// The recording around the photo, for its author and the author's friends.
    func liveURL(_ post: Post) -> URL? {
        guard post.hasLive, owner?.library.canViewFilm(of: post.id) == true else { return nil }
        return URL(string: folder(post.author, post.id).child("live.mp4").description)
    }

    /// The four frames of a post from before the recordings: −2, −1, +1, +2.
    func frames(_ post: Post) -> [URL] {
        guard !post.hasLive, owner?.library.canViewFilm(of: post.id) == true else { return [] }
        let path = folder(post.author, post.id)
        return [0, 1, 3, 4].compactMap { URL(string: path.child("frame\($0).jpg").description) }
    }

    private func upload(_ data: Data, to reference: StorageReference, type: String = "image/jpeg",
                        progress: (@Sendable (Double) -> Void)? = nil) async throws {
        try requireSession()
        guard !data.isEmpty, data.count <= MediaLoader.largest else { throw LibraryError.incomplete }
        let metadata = StorageMetadata()
        metadata.contentType = type
        metadata.cacheControl = "private, no-store"
        _ = try await reference.putDataAsync(data, metadata: metadata) { value in
            if let value { progress?(value.fractionCompleted) }
        }
    }

    private func checkCaption(_ caption: String) throws {
        guard caption.count <= 5000 else { throw CloudFailure(String(localized: "Skróć opis do 5000 znaków.")) }
    }

    /// All files go up at the same time, weighted by size into one progress value. The post document
    /// is written last, so nobody sees a post whose files are still on their way.
    @discardableResult
    func publish(main: Data, live: Data, thumb: Data?, film: RenderedFilm? = nil, caption: String, music: PostMusic? = nil,
                 partner: Person? = nil, joint: Post? = nil,
                 progress: @escaping @Sendable (Double) -> Void) async throws -> String {
        try checkCaption(caption)
        let id = UUID().uuidString
        let revision = UUID()
        let folder = self.folder(viewer, id)
        var jobs: [(data: Data, ref: StorageReference, type: String)] = [
            (live, folder.child("live.mp4"), "video/mp4"),
            (main, image(viewer, id, revision), "image/jpeg"),
        ]
        if let thumb { jobs.append((thumb, thumbImage(viewer, id, revision), "image/jpeg")) }
        if let film { jobs.append((film.data, filmFile(viewer, id, revision), "video/mp4")) }
        let tracker = UploadTracker(sizes: jobs.map(\.data.count), report: progress)
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                for (index, job) in jobs.enumerated() {
                    group.addTask { try await self.upload(job.data, to: job.ref, type: job.type) { tracker.update(index, $0) } }
                }
                try await group.waitForAll()
            }
            try requireSession()
            var fields: [String: Any] = [
                "author": viewer.id, "caption": caption, "revision": revision.uuidString,
                "likedBy": [String](), "live": true, "published": FieldValue.serverTimestamp()
            ]
            if thumb != nil { fields["thumb"] = true }
            var post = Post(id: id, author: viewer, caption: caption, published: Date(), revision: revision)
            if let film {
                // A little more than fifteen seconds can come out of the last frame.
                let length = min(film.length, FilmLimits.longest)
                fields["film"] = ["length": length, "sound": film.sound] as [String: Any]
                post.film = PostFilm(length: length, sound: film.sound)
            }
            if let music {
                fields["music"] = ["song": music.song, "start": music.start, "words": music.words] as [String: Any]
                post.music = music
            }
            // An answer that comes too late, or to a moment that is over, is still a photo worth keeping: it goes out as
            // an ordinary post.
            if let joint, let deadline = joint.jointDeadline, deadline.addingTimeInterval(4 * 60) > Date() {
                fields["joint"] = joint.id
                post.joint = joint.id
            } else if let partner {
                fields["partner"] = partner.id
                post.partner = partner
            }
            if DailyMoment.end(ifOnAt: Date()) != nil {
                fields["moment"] = DailyMoment.key(for: Date())
                post.moment = DailyMoment.key(for: Date())
            }
            try await posts.document(id).setData(fields)
            post.hasThumb = thumb != nil
            post.hasLive = true
            confirmPublished(post)
            return id
        } catch {
            for job in jobs { try? await job.ref.delete() }
            throw error
        }
    }

    func edit(_ post: Post, caption: String) async throws {
        try requireSession()
        try checkCaption(caption)
        guard viewer == post.author else { throw LibraryError.forbidden }
        try await posts.document(post.id).updateData(["caption": caption])
    }

    func remove(_ post: Post) async throws {
        try requireSession()
        guard viewer == post.author, let revision = post.revision else { throw LibraryError.forbidden }
        let document = posts.document(post.id)
        // Firestore does not delete subcollections with their parent.
        while true {
            let page = try await document.collection("comments").limit(to: 300).getDocuments(source: .server)
            guard !page.documents.isEmpty else { break }
            let batch = db.batch()
            for row in page.documents { batch.deleteDocument(row.reference) }
            try await batch.commit()
        }
        let batch = db.batch()
        if owner?.avatarPostID(viewer) == post.id {
            batch.updateData(["avatarPostID": ""], forDocument: user)
        }
        batch.deleteDocument(user.collection("saved").document(post.id))
        batch.deleteDocument(document)
        try await batch.commit()
        // Once the index is removed, only the author can access the objects.
        let path = folder(viewer, post.id)
        var files = post.hasLive ? [path.child("live.mp4")] : (0...4).map { path.child("frame\($0).jpg") }
        files.append(image(viewer, post.id, revision))
        if post.film != nil { files.append(filmFile(viewer, post.id, revision)) }
        if post.hasThumb { files.append(thumbImage(viewer, post.id, revision)) }
        var failed = false
        for file in files {
            do { try await file.delete() } catch { failed = true }
        }
        if failed { throw CloudFailure(String(localized: "Post został usunięty. Część plików pozostała w prywatnym katalogu Storage.")) }
    }
}

/// Adds up the progress of several uploads running side by side, weighted by file size.
final class UploadTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var fractions: [Double]
    private let weights: [Double]
    private let report: @Sendable (Double) -> Void
    private var last = -1.0

    init(sizes: [Int], report: @escaping @Sendable (Double) -> Void) {
        let total = Double(max(1, sizes.reduce(0, +)))
        weights = sizes.map { Double($0) / total }
        fractions = Array(repeating: 0, count: sizes.count)
        self.report = report
    }

    func update(_ index: Int, _ fraction: Double) {
        lock.lock()
        fractions[index] = max(fractions[index], min(1, fraction))
        let total = zip(fractions, weights).reduce(0) { $0 + $1.0 * $1.1 }
        let emit = total - last >= 0.01
        if emit { last = total }
        lock.unlock()
        if emit { report(min(total, 0.99)) }
    }
}
