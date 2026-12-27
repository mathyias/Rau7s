import ActivityKit
import Foundation
import UIKit

/// A Live Activity (lock screen and Dynamic Island) for the post or the Drop being published.
@MainActor
final class LiveUpload {
    private var activity: Activity<PublishAttributes>?
    private var lastSent = 0.0

    func start(drop: Bool, picture: Data?) {
        // One that a closed app left behind would stand there for hours.
        for old in Activity<PublishAttributes>.activities { Task { await old.end(nil, dismissalPolicy: .immediate) } }
        activity = nil
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let item = PublishAttributes(drop: drop, picture: picture.flatMap(Self.small))
        let content = ActivityContent(state: PublishAttributes.ContentState(progress: 0.02, phase: .uploading),
                                      staleDate: nil)
        activity = try? Activity.request(attributes: item, content: content)
        lastSent = 0
    }

    /// A picture that fits in the four kilobytes of an activity, where it is written as text and so a third longer.
    private static func small(_ data: Data) -> Data? {
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        for side in [96.0, 72, 52] {
            let ratio = side / min(image.size.width, image.size.height)
            let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let little = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
            for quality in [0.6, 0.4, 0.25] {
                if let small = little.jpegData(compressionQuality: quality), small.count <= 2300 { return small }
            }
        }
        return nil
    }

    func update(_ progress: Double) {
        guard let activity, progress - lastSent >= 0.04 else { return }
        lastSent = progress
        let content = ActivityContent(state: PublishAttributes.ContentState(progress: progress, phase: .uploading),
                                      staleDate: nil)
        Task { await activity.update(content) }
    }

    func finish(success: Bool) {
        guard let activity else { return }
        self.activity = nil
        let state = PublishAttributes.ContentState(progress: success ? 1 : lastSent,
                                                    phase: success ? .done : .failed)
        Task {
            await activity.end(ActivityContent(state: state, staleDate: nil),
                               dismissalPolicy: .after(Date(timeIntervalSinceNow: success ? 4 : 12)))
        }
    }
}
