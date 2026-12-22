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
                            // The card takes the whole height of the pane and is about four fifths as wide as it is high.
                            let paneWidth = min(proxy.size.width / 2, 520, max(300, proxy.size.height * 0.8))
                            PostContent(post: post, detail: true)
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
        // The page listens to the comments itself: a card of the feed lets go of them when it leaves the screen, and
        // a comment that is added or deleted here has to show at once, not after the page is opened again.
        .onAppear { store.showComments(id) }
        .onDisappear { store.hideComments(id) }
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
                Text(store.nick(post.author)).font(.subheadline.weight(.semibold))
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

/// A post as the card of the feed, the whole page: the picture with the person above it and the icons beside it,
/// and under it the preview of the comments, which opens them. Opened from a grid of pictures, where a tap on a
/// picture shows the post as it looks, not its discussion.
struct PostCardPage: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let id: String

    var body: some View {
        Group {
            if let post = store.library.post(id) {
                GeometryReader { proxy in
                    let wide = proxy.size.width >= 680 && !typeSize.isAccessibilitySize
                    // On the unfolded screen the card has a width of its own, as in the feed; on the narrow one it
                    // takes the page.
                    let pictureHeight = max(0, proxy.size.height - 20) * 0.75
                    PostContent(post: post, detail: false,
                                cardWidth: wide ? min(proxy.size.width - 32, max(300, pictureHeight * 0.84)) : nil)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
            } else {
                Color.clear.onAppear { dismiss() }
            }
        }
        .background(NightBackdrop())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}
