import SwiftUI

/// The conversation about one post. Unfolded, the post stands beside it.
struct PostDetail: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The post whose comments this page has asked for.
    @State private var listening: String?
    let id: String

    var body: some View {
        Group {
            if let post = store.library.post(id) {
                GeometryReader { proxy in
                    if proxy.size.width >= 630, !typeSize.isAccessibilitySize {
                        PostCardPage(id: id)
                    } else {
                        DiscussionPanel(post: post, jumpToComments: true) { summary(post) }
                            .centeredTitle("Komentarze")
                    }
                }
            } else {
                Fetching(id: id) { dismiss() }
            }
        }
        .background(Color.canvas.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        // The page listens to the comments itself: a post in the feed lets go of them when it leaves the screen, and
        // a comment that is added or deleted here has to show at once, not after the page is opened again.
        .onAppear { listening = id; store.showComments(id) }
        .onDisappear {
            if let listening { store.hideComments(listening) }
            listening = nil
        }
    }

    /// The post in one line: the conversation is the point, the picture only reminds what it is about.
    private func summary(_ post: Post) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Photo(url: store.preview(post), maxSide: 240)
                .frame(width: 44, height: 55)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                PersonText(person: post.author).font(.subheadline.weight(.semibold))
                if !post.caption.isEmpty {
                    OpeningCaption(text: post.caption, lines: 3).font(.subheadline)
                        .foregroundStyle(Color.textSecondary)
                }
                if let place = post.place { PlaceText(place).font(.caption).foregroundStyle(Color.textSecondary) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: 0.5) }
        .accessibilityElement(children: .contain)
    }
}

/// A post that is not among those already here is fetched when its page is opened. If there is none, the page closes.
private struct Fetching: View {
    @EnvironmentObject private var store: SocialStore
    let id: String
    let missing: () -> Void

    var body: some View {
        TrendyLoader(size: 46, glass: true).frame(maxWidth: .infinity, maxHeight: .infinity)
            .task {
                if store.library.post(id) == nil { await store.fetch(post: id) }
                if !Task.isCancelled, store.library.post(id) == nil { missing() }
            }
    }
}

/// A post opened from anywhere: its trend with this contender in view, and under it the older posts of the same person, to
/// go on scrolling. Unfolded, the conversation stands beside it.
struct PostCardPage: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let id: String
    @State private var focus = FeedFocus()
    /// Counted up to put the cursor in the comment field beside the post.
    @State private var writes = 0

    private var posts: [Post] {
        let library = store.library
        guard let opened = library.post(id), let first = library.post(library.root(of: id)) else { return [] }
        let others = store.feedPosts.filter { $0.author == opened.author && $0.id != first.id }
        return [first] + others.filter { ($0.published ?? .distantPast) <= (opened.published ?? .distantFuture) }
    }

    var body: some View {
        let posts = posts
        GeometryReader { proxy in
            if posts.isEmpty {
                Fetching(id: id) { dismiss() }
            } else {
                let wide = proxy.size.width >= 630 && !typeSize.isAccessibilitySize
                let panel = wide ? min(420, proxy.size.width * 0.44) : 0
                HStack(spacing: 0) {
                    pages(posts, size: CGSize(width: proxy.size.width - (wide ? panel + 1 : 0), height: proxy.size.height), wide: wide)
                    if wide {
                        Rectangle().fill(Color.hairline).frame(width: 1).ignoresSafeArea(.container, edges: .vertical)
                        ConversationPane(focus: focus, writes: writes).frame(width: panel)
                    }
                }
            }
        }
        .background(Color.canvas.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .onChange(of: posts.map(\.id), initial: true) { _, ids in focus.order = ids }
        .onAppear {
            focus.watched = { store.watched($0, seconds: $1) }
            focus.settle()
        }
        .onDisappear { focus.leave() }
        // The rest of its trend, and what else its author has posted.
        .task {
            await store.fetch(post: id)
            if let author = store.library.post(id)?.author { await store.fetchPosts(of: author) }
        }
    }

    private func pages(_ posts: [Post], size: CGSize, wide: Bool) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                PostPages(posts: posts, focus: focus, size: size, beside: wide, zoom: true, first: id) { writes += 1 }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
        .modifier(FeedTracking(focus: focus))
        .clipped()
        .frame(width: size.width, height: size.height)
    }
}
