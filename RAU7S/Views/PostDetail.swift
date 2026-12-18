import SwiftUI

struct PostDetail: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var tint: Color?
    let id: String
    let jumpToComments: Bool

    var body: some View {
        Group {
            if let post = store.library.post(id) {
                GeometryReader { proxy in
                    let wide = proxy.size.width >= 680 && !typeSize.isAccessibilitySize
                    HStack(spacing: 0) {
                        if wide {
                            // The picture is 4:5, so the pane is as wide as the screen's height lets it be:
                            // byline, picture, action row and caption then fit without cutting the actions off.
                            let paneWidth = min(proxy.size.width / 2, 540, max(300, (proxy.size.height - 200) * 0.8))
                            ScrollView { PostContent(post: post, detail: true).padding(.bottom) }
                                .frame(width: paneWidth)
                            Rectangle().fill(Color.hairline).frame(width: 1)
                        }
                        DiscussionPanel(post: post, jumpToComments: jumpToComments && !wide) {
                            if !wide { summary(post) }
                        }
                        .frame(maxWidth: 540)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                Color.clear.onAppear { dismiss() }
            }
        }
        .background(NightBackdrop(tint: tint))
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    /// The post in one line: the conversation is the point, the picture only reminds what it is about.
    private func summary(_ post: Post) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Photo(url: store.preview(post), maxSide: 240, onReady: { _, bitmap in
                if let wash = Tint.wash(from: bitmap) { tint = wash }
            })
            .frame(width: 52, height: 65)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.ink.opacity(0.14)) }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(store.handle(post.author)).font(.subheadline.weight(.semibold))
                if !post.caption.isEmpty {
                    MentionText(post.caption).font(.subheadline).lineLimit(2)
                        .foregroundStyle(Color.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }
}
