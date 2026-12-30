import AVFoundation
import FirebaseFirestore
import FirebaseStorage

/// A sound somebody added for everybody's posts.
struct Sound: Identifiable, Equatable, Sendable {
    let id: String
    let author: Person
    let name: String
    /// In seconds, fifteen at most.
    let length: Double
    /// How many posts of other people use it.
    var uses = 0

    static let longest = 15.0
    static let nameLimit = 40
    /// How many one person can add in a day; the rules of Firestore say the same.
    static let daily = 5
}

/// How the sounds are listed.
enum SoundOrder: Hashable { case popular, newest, mine }

enum SoundFiles {
    /// The recordings played lately, so that one heard before starts at once.
    private static let cache = NSCache<NSString, NSData>()

    static func ready(_ id: String) -> Data? { cache.object(forKey: id as NSString) as Data? }
    static func keep(_ data: Data, _ id: String) { cache.setObject(data as NSData, forKey: id as NSString) }

    static func load(_ id: String, owner: String) async throws -> Data {
        if let data = ready(id) { return data }
        guard let url = URL(string: Storage.storage().reference(withPath: "sounds/\(owner)/\(id).m4a").description) else {
            throw LibraryError.incomplete
        }
        let data = try await MediaLoader.data(url)
        keep(data, id)
        return data
    }
}

extension FirebaseLibrary {
    private var sounds: CollectionReference { db.collection("sounds") }

    /// At which second of a song its preview begins, as somebody set it by ear before.
    func shift(of song: String) async -> Double? {
        guard let entry = try? await db.collection("songs").document(song).getDocument() else { return nil }
        return (entry.get("shift") as? NSNumber)?.doubleValue
    }

    func keepShift(_ shift: Double, of song: String) {
        db.collection("songs").document(song).setData(["shift": shift, "by": viewer.id, "at": FieldValue.serverTimestamp()])
    }

    func sounds(_ order: SoundOrder) async throws -> [Sound] {
        try requireSession()
        let query: Query
        switch order {
        case .popular: query = sounds.order(by: "uses", descending: true).limit(to: 100)
        case .newest: query = sounds.order(by: "created", descending: true).limit(to: 100)
        case .mine: query = sounds.whereField("author", isEqualTo: viewer.id).limit(to: 200)
        }
        return try await query.getDocuments().documents.compactMap { row in
            let data = row.data()
            guard let author = data["author"] as? String, let name = data["name"] as? String,
                  let length = (data["length"] as? NSNumber)?.doubleValue, data["hidden"] as? Bool != true else { return nil }
            return Sound(id: row.documentID, author: Person(rawValue: author), name: name, length: length,
                         uses: (data["uses"] as? NSNumber)?.intValue ?? 0)
        }
    }

    /// The document first, counted against the day, then the recording: Storage takes no sound without its document.
    func addSound(name: String, length: Double, data: Data) async throws -> Sound {
        try requireSession()
        let quota = db.collection("soundQuota").document(viewer.id)
        let day = try await quota.getDocument(source: .server).data()
        var since: Any = FieldValue.serverTimestamp()
        var count = 1
        if let begun = day?["since"] as? Timestamp, Date().timeIntervalSince(begun.dateValue()) < 24 * 3600 {
            count = ((day?["count"] as? NSNumber)?.intValue ?? 0) + 1
            guard count <= Sound.daily else {
                throw CloudFailure(String(localized: "Możesz dodać 5 dźwięków dziennie. Spróbuj jutro."))
            }
            since = begun
        }
        let sound = Sound(id: UUID().uuidString, author: viewer, name: name, length: length)
        let batch = db.batch()
        batch.setData(["last": sound.id, "since": since, "count": count], forDocument: quota)
        batch.setData(["author": viewer.id, "name": name, "length": length, "uses": 0, "hidden": false,
                       "created": FieldValue.serverTimestamp()], forDocument: sounds.document(sound.id))
        try await batch.commit()
        do {
            let metadata = StorageMetadata()
            metadata.contentType = "audio/mp4"
            _ = try await Storage.storage().reference(withPath: "sounds/\(viewer.id)/\(sound.id).m4a")
                .putDataAsync(data, metadata: metadata)
        } catch {
            try? await sounds.document(sound.id).delete()
            throw error
        }
        SoundFiles.keep(data, sound.id)
        return sound
    }

    /// The recording goes with the document, on the server.
    func removeSound(_ sound: Sound) async throws {
        try requireSession()
        try await sounds.document(sound.id).delete()
    }

    func report(sound: Sound, reason: String) async throws {
        try requireSession()
        try await db.collection("reports").document(UUID().uuidString).setData([
            "sound": sound.id, "author": sound.author.id, "reporter": viewer.id,
            "reason": reason, "created": FieldValue.serverTimestamp()
        ])
    }
}
