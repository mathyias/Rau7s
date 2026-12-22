import SwiftUI

struct PostDetail: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var tint: Color?
    /// The post whose comments this page has asked for.
    @State private var listening: String?
    let id: String
    let jumpToComments: Bool
    /// The friend's photo of a shared moment has no page of its own: it is shown in the post it belongs to.
    private var root: String { store.library.root(of: id) }

    var body: some View {
        Group {
            if let post = store.library.post(root) {
                GeometryReader { proxy in
                    let wide = proxy.size.width >= 680 && !typeSize.isAccessibilitySize
                    HStack(spacing: 0) {
                        if wide {
                            // The card takes the whole height of the pane and is about four fifths as wide as it is high.
                            let paneWidth = min(proxy.size.width / 2, 520, max(300, proxy.size.height * 0.8))
                            PostContent(post: post, detail: true, answer: store.library.answer(to: post))
                                .frame(width: paneWidth)
                            Rectangle().fill(Color.hairline).frame(width: 1)
                        }
                        DiscussionPanel(post: post, jumpToComments: jumpToComments && !wide) {
                            if !wide {
                                // Opened from the picture, the page begins with the whole picture (two fingers zoom it);
                                // opened from the comments, with one line that reminds what they are about.
                                if jumpToComments || typeSize.isAccessibilitySize { summary(post) }
                                else {
                                    PostContent(post: post, detail: true, answer: store.library.answer(to: post))
                                        .frame(height: max(0, proxy.size.width - 24) * 1.25 + 16)
                                }
                            }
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
        .onAppear { listening = root; store.showComments(root) }
        .onChange(of: root) { _, new in
            if let listening { store.hideComments(listening) }
            listening = new
            store.showComments(new)
        }
        .onDisappear {
            if let listening { store.hideComments(listening) }
            listening = nil
        }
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
    private var root: String { store.library.root(of: id) }

    var body: some View {
        Group {
            if let post = store.library.post(root) {
                GeometryReader { proxy in
                    let wide = proxy.size.width >= 680 && !typeSize.isAccessibilitySize
                    if wide {
                        // Unfolded: the post opens as everywhere else, the card on the left and its comments beside it.
                        PostDetail(id: id, jumpToComments: false)
                    } else {
                        // The card ends where the card of the feed does: on the trailing menu it runs on to its bottom edge.
                        let side = prefersTrailingControls(proxy.safeAreaInsets, size: proxy.size)
                        let height = max(0, proxy.size.height + (side ? 17 : -12))
                        PostContent(post: post, detail: false, cardWidth: nil, answer: store.library.answer(to: post))
                            .frame(width: proxy.size.width, height: height, alignment: .top)
                    }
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
