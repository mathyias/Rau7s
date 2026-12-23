import SwiftUI

struct PostDetail: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The post whose comments this page has asked for.
    @State private var listening: String?
    @State private var focus = FeedFocus()
    let id: String
    let jumpToComments: Bool
    /// The friend's photo of a shared moment has no page of its own: it is shown in the post it belongs to.
    private var root: String { store.library.root(of: id) }

    var body: some View {
        Group {
            if let post = store.library.post(root) {
                GeometryReader { proxy in
                    let wide = proxy.size.width >= 630 && !typeSize.isAccessibilitySize
                    if wide {
                        let panel = min(420, proxy.size.width * 0.44)
                        HStack(spacing: 0) {
                            ScrollView { content(post, width: proxy.size.width - panel - 1, room: proxy.size.height, rounded: true) }
                                .scrollBounceBehavior(.basedOnSize)
                            Rectangle().fill(Color.hairline).frame(width: 1).ignoresSafeArea(.container, edges: .vertical)
                            DiscussionPanel(post: post) { EmptyView() }.frame(width: panel)
                        }
                    } else {
                        DiscussionPanel(post: post, jumpToComments: jumpToComments) {
                            // Opened from the picture, the page begins with the whole picture (two fingers zoom it); opened
                            // from the comments, with one line that reminds what they are about.
                            if jumpToComments || typeSize.isAccessibilitySize { summary(post) }
                            else { content(post, width: proxy.size.width, room: .infinity, rounded: false) }
                        }
                        .centeredTitle("Post")
                    }
                }
            } else {
                Color.clear.onAppear { dismiss() }
            }
        }
        .background(Color.canvas.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        // The page listens to the comments itself: a post in the feed lets go of them when it leaves the screen, and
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

    private func content(_ post: Post, width: CGFloat, room: CGFloat, rounded: Bool) -> some View {
        PostContent(post: post, style: .detail, media: min((width - (rounded ? 32 : 0)) * 1.25, max(260, room - 118)),
                    answer: store.library.answer(to: post), key: focus.key, rounded: rounded)
    }

    /// The post in one line: the conversation is the point, the picture only reminds what it is about.
    private func summary(_ post: Post) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Photo(url: store.preview(post), maxSide: 240)
                .frame(width: 44, height: 55)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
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
        .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: 0.5) }
        .accessibilityElement(children: .combine)
    }
}

/// A post opened from a grid of pictures: as it stands in the feed, and under it the older ones of the same person, to go
/// on scrolling.
struct PostCardPage: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let id: String
    @State private var focus = FeedFocus()

    private var posts: [Post] {
        let root = store.library.root(of: id)
        guard let first = store.library.post(root) else { return [] }
        let others = store.feedPosts.filter { $0.author == first.author && $0.id != root }
        return [first] + others.filter { ($0.published ?? .distantPast) <= (first.published ?? .distantFuture) }
    }

    var body: some View {
        let posts = posts
        GeometryReader { proxy in
            if posts.isEmpty {
                Color.clear.onAppear { dismiss() }
            } else if proxy.size.width >= 630, !typeSize.isAccessibilitySize {
                // Unfolded: the post with its comments beside it, as everywhere else.
                PostDetail(id: id, jumpToComments: false)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        PostRows(posts: posts, focus: focus, width: proxy.size.width, room: proxy.size.height + 40)
                    }
                }
                .scrollIndicators(.hidden)
                .modifier(FeedTracking(focus: focus))
                .centeredTitle("Posty")
            }
        }
        .background(Color.canvas.ignoresSafeArea())
        .toolbar(.visible, for: .navigationBar)
        .onChange(of: posts.map(\.id), initial: true) { _, ids in focus.order = ids }
        .onAppear { focus.settle() }
        .onDisappear { focus.leave() }
    }
}
