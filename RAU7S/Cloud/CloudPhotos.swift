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

    func publicURL(_ post: Post) -> URL? {
        guard let revision = post.revision else { return nil }
        return URL(string: image(post.author, post.id, revision).description)
    }

    func frames(_ post: Post, editing: Bool) -> [URL] {
        guard let current = owner?.library.post(post.id), current.author == post.author,
              editing ? current.author == viewer : owner?.library.canViewFilm(of: post.id) == true
        else { return [] }
        let indices = editing ? [0, 1, 2, 3, 4] : [0, 1, 3, 4]
        let path = folder(post.author, post.id)
        return indices.compactMap { URL(string: path.child("frame\($0).jpg").description) }
    }

    private func upload(_ data: Data, to reference: StorageReference) async throws {
        try requireSession()
        guard !data.isEmpty, data.count <= 12 * 1024 * 1024 else { throw LibraryError.incomplete }
        let metadata = StorageMetadata()
        metadata.contentType = "image/jpeg"
        metadata.cacheControl = "private, no-store"
        _ = try await reference.putDataAsync(data, metadata: metadata)
    }

    private func checkCaption(_ caption: String) throws {
        guard caption.count <= 5000 else { throw CloudFailure("Skróć opis do 5000 znaków.") }
    }

    func publish(main: Data, film: [Data], caption: String, privateFilm: Bool) async throws {
        guard film.count == 5 else { throw LibraryError.incomplete }
        try checkCaption(caption)
        let id = UUID().uuidString
        let revision = UUID()
        let folder = self.folder(viewer, id)
        var uploaded: [StorageReference] = []
        do {
            // Publish the index only once the entire capture exists in Storage.
            for (index, frame) in film.enumerated() {
                let ref = folder.child("frame\(index).jpg")
                try await upload(frame, to: ref)
                uploaded.append(ref)
            }
            let ref = image(viewer, id, revision)
            try await upload(main, to: ref)
            uploaded.append(ref)
            try requireSession()
            try await posts.document(id).setData([
                "author": viewer.id, "caption": caption, "revision": revision.uuidString,
                "privateFilm": privateFilm, "likedBy": [String](), "published": FieldValue.serverTimestamp()
            ])
            confirmPublished(Post(id: id, author: viewer, caption: caption, sample: nil,
                                  published: Date(), revision: revision, privateFilm: privateFilm))
        } catch {
            for ref in uploaded { try? await ref.delete() }
            throw error
        }
    }

    func edit(_ post: Post, replacement: Data?, caption: String) async throws {
        try requireSession()
        try checkCaption(caption)
        guard viewer == post.author, let old = post.revision else { throw LibraryError.forbidden }
        let document = posts.document(post.id)
        guard let replacement else {
            try await document.updateData(["caption": caption])
            return
        }
        let revision = UUID()
        let ref = image(viewer, post.id, revision)
        try await upload(replacement, to: ref)
        do {
            try await document.updateData(["caption": caption, "revision": revision.uuidString])
        } catch {
            try? await ref.delete()
            throw error
        }
        try? await image(viewer, post.id, old).delete()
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
        let files = (0...4).map { path.child("frame\($0).jpg") } + [image(viewer, post.id, revision)]
        var failed = false
        for file in files {
            do { try await file.delete() } catch { failed = true }
        }
        if failed { throw CloudFailure("Post został usunięty. Część plików pozostała w prywatnym katalogu Storage.") }
    }
}
