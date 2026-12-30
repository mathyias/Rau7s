import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import SwiftUI

/// Everything a push message can be about. The names are those of functions/push.js, which leaves out what is turned off.
enum PushKind: String, CaseIterable {
    case challenge, takeover, likes, comments, replies, mentions, invites, accepted, friendposts, messages, requests
}

/// Which push messages the signed-in person wants, kept at users/{uid}/settings/push. Until something is changed there is
/// no such document, and everything comes.
@MainActor
final class PushChoices: ObservableObject {
    struct Values: Equatable {
        var off: Set<PushKind> = []
        var friendsOnly = false
        var preview = true
        var sound = true
        var quiet = false
        /// In minutes after midnight.
        var from = 22 * 60
        var to = 8 * 60
        var paused: Date?
    }

    @Published private(set) var values = Values()
    @Published private(set) var loaded = false
    @Published var problem: String?
    private var saving: Task<Void, Never>?
    private var changing = false
    private var listener: ListenerRegistration?

    private var document: DocumentReference? {
        guard FirebaseApp.app() != nil, let uid = Auth.auth().currentUser?.uid else { return nil }
        return Firestore.firestore().document("users/\(uid)/settings/push")
    }

    /// Listens, so that a slow connection only delays the switches and never leaves them dead.
    func start() {
        guard listener == nil, let document else { return }
        listener = document.addSnapshotListener { [weak self] snapshot, error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    self.stop()
                    self.problem = CloudFailure.describe(error)
                } else if let snapshot, snapshot.exists || !snapshot.metadata.isFromCache {
                    self.read(snapshot.data() ?? [:])
                }
            }
        }
    }

    func stop() {
        listener?.remove()
        listener = nil
    }

    private func read(_ data: [String: Any]) {
        // What has just been changed here is newer than what comes back.
        guard !changing else { return }
        var found = Values()
        found.off = Set((data["off"] as? [String] ?? []).compactMap(PushKind.init(rawValue:)))
        found.friendsOnly = data["friendsOnly"] as? Bool ?? false
        found.preview = data["preview"] as? Bool ?? true
        found.sound = data["sound"] as? Bool ?? true
        found.quiet = data["quiet"] as? Bool ?? false
        found.from = data["from"] as? Int ?? found.from
        found.to = data["to"] as? Int ?? found.to
        found.paused = (data["paused"] as? Timestamp)?.dateValue()
        if let paused = found.paused, paused < Date() { found.paused = nil }
        values = found
        loaded = true
    }

    /// Shows at once; several changes in a row are written as one.
    func change(_ edit: (inout Values) -> Void) {
        guard loaded else { return }
        edit(&values)
        changing = true
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            guard let document else { changing = false; return }
            var data: [String: Any] = [
                "off": values.off.map(\.rawValue).sorted(), "friendsOnly": values.friendsOnly, "preview": values.preview,
                "sound": values.sound, "quiet": values.quiet, "from": values.from, "to": values.to,
                "zone": TimeZone.current.identifier,
            ]
            if let paused = values.paused { data["paused"] = Timestamp(date: paused) }
            changing = false
            do { try await document.setData(data) }
            catch { problem = CloudFailure.describe(error) }
        }
    }
}
