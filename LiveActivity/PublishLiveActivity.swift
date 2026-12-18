import ActivityKit
import SwiftUI
import WidgetKit

@main
struct RaulsLiveActivityBundle: WidgetBundle {
    var body: some Widget { PublishLiveActivity() }
}

private func title(_ state: PublishAttributes.ContentState) -> String {
    switch state.phase {
    case .uploading: String(localized: "Publikowanie zdjęcia")
    case .done: String(localized: "Opublikowano")
    case .failed: String(localized: "Nie udało się opublikować")
    }
}

private struct Ring: View {
    let state: PublishAttributes.ContentState

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.25), lineWidth: 3)
            switch state.phase {
            case .uploading:
                Circle().trim(from: 0, to: max(0.03, state.progress))
                    .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            case .done:
                Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.white)
            case .failed:
                Image(systemName: "exclamationmark").font(.caption.weight(.bold)).foregroundStyle(.white)
            }
        }
        .padding(2)
    }
}

struct PublishLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PublishAttributes.self) { context in
            HStack(spacing: 14) {
                Ring(state: context.state).frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 6) {
                    Text(title(context.state)).font(.headline).foregroundStyle(.white)
                    ProgressView(value: context.state.progress).tint(.white)
                }
            }
            .padding(16)
            .activityBackgroundTint(.black)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Ring(state: context.state).frame(width: 34, height: 34)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.progress, format: .percent.precision(.fractionLength(0)))
                        .font(.title3.monospacedDigit().weight(.semibold))
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(title(context.state)).font(.headline)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ProgressView(value: context.state.progress).tint(.white)
                }
            } compactLeading: {
                Image(systemName: "camera.fill")
            } compactTrailing: {
                Ring(state: context.state).frame(width: 20, height: 20)
            } minimal: {
                Ring(state: context.state).frame(width: 20, height: 20)
            }
        }
    }
}
