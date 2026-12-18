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
}
