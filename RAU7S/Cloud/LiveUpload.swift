import ActivityKit
import Foundation

/// A Live Activity (lock screen and Dynamic Island) for the photo being published.
@MainActor
final class LiveUpload {
    private var activity: Activity<PublishAttributes>?
    private var lastSent = 0.0

    func start() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let content = ActivityContent(state: PublishAttributes.ContentState(progress: 0.02, phase: .uploading),
                                      staleDate: nil)
        activity = try? Activity.request(attributes: PublishAttributes(), content: content)
        lastSent = 0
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
