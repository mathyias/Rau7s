import ActivityKit
import Foundation

/// Shared by the app (which starts and updates the activity) and the Live Activity extension (which draws it).
struct PublishAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var progress: Double
        var phase: Phase
    }

    enum Phase: String, Codable, Hashable {
        case uploading, done, failed
    }

    /// A Drop goes out for a day, everything else is a post.
    var drop = false
    /// A very small picture of it: an activity may carry four kilobytes in all.
    var picture: Data?
}
