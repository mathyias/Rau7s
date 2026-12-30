import ActivityKit
import SwiftUI
import WidgetKit

@main
struct TrendyLiveActivityBundle: WidgetBundle {
    var body: some Widget { PublishLiveActivity() }
}

struct PublishLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PublishAttributes.self) { context in
            PublishBanner(item: context.attributes, state: context.state)
                .activityBackgroundTint(.black)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let item = context.attributes, state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    PublishPicture(item: item, state: state, size: 50).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    PublishMark(state: state, size: 19).frame(height: 50).padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    PublishWords(item: item, state: state).frame(height: 50)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if !item.drop, state.phase == .uploading { PublishBar(state: state).padding(.top, 6).padding(.horizontal, 4) }
                }
            } compactLeading: {
                PublishPicture(item: item, state: state, size: 24)
            } compactTrailing: {
                PublishMark(state: state, size: 13)
            } minimal: {
                if state.phase == .uploading { PublishPicture(item: item, state: state, size: 24) } else { PublishMark(state: state, size: 13) }
            }
            .keylineTint(PublishLook.accent)
        }
    }
}
