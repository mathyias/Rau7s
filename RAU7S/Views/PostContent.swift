import SwiftUI

private enum ImageSelection: Identifiable {
    case photo
    case frame(Int)
    var id: Int {
        switch self {
        case .photo: -1
        case .frame(let index): index
        }
    }
}

/// A page is drawn again only when its post, its mode or its width changed: the feed keeps every page it has shown,
/// and without this each of them was worked out again whenever the feed moved on by a page.
extension PostContent: Equatable {
    static func == (a: PostContent, b: PostContent) -> Bool {
        a.post == b.post && a.detail == b.detail && a.cardWidth == b.cardWidth
    }
}

struct PostContent: View {
    @EnvironmentObject private var store: SocialStore
    /// True while this page has the listener for the talk of its post running.
    @State private var listening = false
    @Environment(\.feedMotion) private var motion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.flushBottom) private var flushBottom
    let post: Post
    let detail: Bool
    /// The width of the post card on a page of the unfolded feed; the narrow feed uses the width of the page.
    var cardWidth: CGFloat?
    @State private var selection: ImageSelection?
    @State private var shareImage: (url: URL, image: Image)?
    @State private var editing = false
    @State private var deleting = false
    @State private var reporting = false
    @State private var pinch: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var captionOpen = false
    @AppStorage("commentOrder") private var orderRaw = CommentOrder.newest.rawValue

    private var mine: Bool { post.author == store.viewer }
    private var liked: Bool { post.liked(by: store.viewer) }
    private var saved: Bool { post.saved(by: store.viewer) }

    var body: some View {
        Group {
            if detail {
                // The same card as in the feed, the whole height of its pane: the person above, the icons beside it,
                // the caption on it.
                let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
                photoCard
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(shape)
                    .overlay { shape.strokeBorder(Color.hairline).allowsHitTesting(false) }
                    .padding(.horizontal, 12).padding(.vertical, 8)
            } else {
                GeometryReader { proxy in
                    page(size: proxy.size)
                }
            }
        }
        .buttonStyle(.plain)
        // The talk of a post is listened to as soon as the feed is still. Every listener that answers makes the whole
        // library publish again and the whole feed draw again, so one started in the middle of a swipe, by a page
        // that is only passing by, costs a stutter; the page the feed stops on gets its listener at once.
        .task(id: post.id) {
            while motion.moving, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(80)) }
            guard !Task.isCancelled, !listening else { return }
            listening = true
            store.showComments(post.id)
        }
        .onDisappear {
            if listening {
                listening = false
                store.hideComments(post.id)
            }
            shareImage = nil
        }
        .fullScreenCover(item: $selection) { item in
            Viewer(id: post.id, initialFrame: item.id)
        }
        .fullScreenCover(isPresented: $editing) {
            if let url = store.photo(post), mine {
                EditPostView(main: url, film: store.originals(post), caption: post.caption) { data, caption in
                    try await store.edit(post.id, replacement: data, caption: caption)
                }
            } else {
                ContentUnavailableView {
                    Label("Zdjęcie niedostępne", systemImage: "photo")
                } description: {
                    Text("Nie można otworzyć tego posta do edycji.")
                } actions: {
                    Button("Zamknij") { editing = false }
                }
            }
        }
        .confirmationDialog("Dlaczego zgłaszasz ten post?", isPresented: $reporting, titleVisibility: .visible) {
            ForEach(ReportReason.allCases) { reason in
                Button(reason.title) { Task { await store.report(post, reason: reason) } }
            }
            Button("Anuluj", role: .cancel) {}
        } message: {
            Text("Zgłoszenie jest anonimowe. Ukryjemy ten post w Twoim feedzie.")
        }
        .confirmationDialog("Usunąć zdjęcie i wszystkie jego klatki?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Usuń post", role: .destructive) { store.remove(post.id) }
            Button("Anuluj", role: .cancel) {}
        } message: { Text("Usuniesz też komentarze i polubienia. Tej operacji nie można cofnąć.") }
    }

    @Environment(\.horizontalSizeClass) private var horizontalClass

    @ViewBuilder private func page(size: CGSize) -> some View {
        if let cardWidth {
            // Unfolded: a card of its own width, centred on a narrow page, so the posts lie close together.
            postCard(width: min(cardWidth, size.width), size: size)
        } else {
            let layout = FeedLayout(size: size, regular: horizontalClass == .regular,
                                    accessibility: typeSize.isAccessibilitySize)
            if layout.scrollDetails {
                VStack(spacing: 0) {
                    byline
                    hero(fill: false).layoutPriority(-1)
                    ScrollView {
                        discussionPreview()
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: max(0, size.height - 70) * 0.54)
                }
                .modifier(PagePanel(enabled: true, inset: layout.inset))
                .frame(width: size.width, height: size.height)
            } else {
                // A margin on the left, so the card does not stand against the edge of the screen, and a thin one on
                // the right, towards the system menu; the posts then lie 8 pt apart, as on the unfolded screen.
                postCard(width: max(0, size.width - 8), size: size, leading: 6)
            }
        }
    }

    /// A post as one capsule: the picture takes three quarters of its height, and joined to it, on a background of its
    /// own, a preview of the talk about it takes the last quarter. The same on the narrow and on the unfolded screen.
    private func postCard(width: CGFloat, size: CGSize, leading: CGFloat? = nil) -> some View {
        let top: CGFloat = 4
        let bottom: CGFloat = flushBottom ? 0 : 8
        let room = max(0, size.height - top - bottom)
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return VStack(spacing: 0) {
            photoCard
                .frame(height: room * 0.75)
                .clipped()
            commentPreview
                .frame(height: room * 0.25)
                .background(Color.surface)
        }
        .frame(width: width)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Color.hairline).allowsHitTesting(false) }
        .padding(.top, top).padding(.bottom, bottom)
        .padding(.leading, leading ?? 0)
        .frame(width: size.width, height: size.height, alignment: leading == nil ? .center : .leading)
    }

    /// The picture with who posted it above, the icons beside it and, at the bottom, the caption on the picture; a long
    /// one opens over the whole picture, where it scrolls. The capsule around it does the rounding.
    private var photoCard: some View {
        mainImage(fill: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.surface)
            .overlay(alignment: .top) {
                byline
                    .padding(.bottom, 30)
                    .background(LinearGradient(colors: [.black.opacity(0.72), .clear],
                                               startPoint: .top, endPoint: .bottom))
                    .environment(\.colorScheme, .dark)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    likedByRow
                    if !post.caption.isEmpty { captionOnPhoto }
                }
                .padding(.top, 48).padding(.bottom, 14).padding(.trailing, 64)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    if post.likeCount > 0 || !post.caption.isEmpty {
                        LinearGradient(colors: [.clear, .black.opacity(0.74)], startPoint: .top, endPoint: .bottom)
                    }
                }
                .environment(\.colorScheme, .dark)
            }
            .overlay(alignment: .bottomTrailing) {
                rail.padding(.trailing, 8).padding(.bottom, 14)
            }
            .overlay {
                if captionOpen { openCaption.transition(.opacity) }
            }
    }

    private var longCaption: Bool { post.caption.count > 60 || post.caption.contains("\n") }

    /// Two lines of the caption in white on the picture, and "więcej" when there is more.
    private var captionOnPhoto: some View {
        VStack(alignment: .leading, spacing: 3) {
            MentionText(post.caption)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .shadow(color: .black.opacity(0.45), radius: 2)
            if longCaption {
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { captionOpen = true }
                } label: {
                    Text("więcej").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.78))
                        .frame(minHeight: 28, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Pokaż cały opis")
            }
        }
        .padding(.horizontal, 16)
    }

    /// The whole caption over the whole picture, with a scroll bar when it is long.
    private var openCaption: some View {
        ZStack(alignment: .bottomTrailing) {
            Rectangle().fill(.black.opacity(0.76)).background(.ultraThinMaterial)
            ScrollView {
                MentionText(post.caption)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.top, 84).padding(.bottom, 76)
            }
            .scrollIndicators(.visible)
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { captionOpen = false }
            } label: {
                Text("mniej").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 16).frame(minHeight: 40)
                    .liquidGlass(Capsule(), interactive: true)
            }
            .padding(.trailing, 14).padding(.bottom, 14)
            .accessibilityLabel("Zwiń opis")
        }
        .environment(\.colorScheme, .dark)
    }

    /// The last quarter of the card, on a background of its own: who wrote what, with the likes each comment has, in the
    /// order chosen (the newest or the most liked), and at the foot a field in the style of the comment box, which is
    /// the way into all of them. On a short card fewer comments are shown rather than cutting one off.
    private var commentPreview: some View {
        ViewThatFits(in: .vertical) {
            previewContent(rows: 2)
            previewContent(rows: 1)
            previewContent(rows: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("comments-\(post.id)")
    }

    private func previewContent(rows: Int) -> some View {
        let order = CommentOrder(rawValue: orderRaw) ?? .newest
        let shown = Array(order.sorted(post.previewSource).prefix(rows))
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                NavigationLink(value: Route.comments(post.id)) {
                    HStack(spacing: 6) {
                        Text("Komentarze").font(.subheadline.weight(.semibold))
                        Text(post.commentsCount, format: .number)
                            .font(.subheadline.monospacedDigit()).foregroundStyle(Color.textSecondary)
                    }
                    .contentShape(Rectangle())
                }
                Spacer(minLength: 0)
                CommentOrderChips(raw: $orderRaw)
            }
            ForEach(shown) { item in previewRow(item) }
            Spacer(minLength: 2)
            NavigationLink(value: Route.comments(post.id)) {
                HStack(spacing: 10) {
                    Avatar(person: store.viewer, size: 26)
                    Text(post.commentsCount == 0
                         ? LocalizedStringKey("Dodaj komentarz")
                         : LocalizedStringKey("Zobacz wszystkie komentarze (\(post.commentsCount))"))
                        .font(.subheadline)
                        .foregroundStyle(Color.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                }
                .padding(.horizontal, 10)
                .frame(height: 36)
                .background(Color.ink.opacity(0.07), in: Capsule())
                .contentShape(Capsule())
            }
        }
        .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 8)
    }

    /// One comment of the preview: the picture of the person, the nickname and the text, and the heart with the likes.
    private func previewRow(_ item: Comment) -> some View {
        HStack(alignment: .center, spacing: 4) {
            NavigationLink(value: Route.comments(post.id)) {
                HStack(alignment: .top, spacing: 8) {
                    Avatar(person: item.author, size: 22)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(store.nick(item.author))
                            .font(.footnote.weight(.semibold)).foregroundStyle(Color.textPrimary).lineLimit(1)
                        MentionText(item.text, linked: false)
                            .font(.footnote).foregroundStyle(Color.textSecondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            CommentLikeButton(comment: item, postID: post.id)
        }
    }

    private var rail: some View {
        railColumn
    }

    private var railColumn: some View {
        VStack(spacing: 14) {
            Button { store.toggleLike(post.id) } label: {
                railIcon(liked ? "heart.fill" : "heart", count: post.likeCount,
                         tint: liked ? Color(red: 0.85, green: 0.25, blue: 0.29) : .white)
            }
            .accessibilityLabel(liked ? LocalizedStringKey("Cofnij polubienie") : LocalizedStringKey("Polub"))
            .accessibilityValue("\(post.likeCount)")
            .accessibilityIdentifier("like-\(post.id)")
            if !detail {
                NavigationLink(value: Route.comments(post.id)) {
                    railIcon("bubble.left", count: post.commentsCount)
                }
                .accessibilityLabel("Komentarze, \(post.commentsCount)")
            }
            Button { store.toggleSave(post.id) } label: {
                railIcon(saved ? "bookmark.fill" : "bookmark", count: nil)
            }
            .accessibilityLabel(saved ? LocalizedStringKey("Usuń z zapisanych") : LocalizedStringKey("Zapisz post"))
            if let url = store.photo(post) {
                PhotoShareButton(url: url, rendered: shareImage)
                    .frame(width: 48, height: 48)
                    .lightGlass(Circle())
                    .accessibilityLabel("Udostępnij zdjęcie główne")
            }
        }
        .foregroundStyle(.white)
        .buttonStyle(RailPress())
    }

    private func railIcon(_ symbol: String, count: Int?, tint: Color = .white) -> some View {
        VStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 20, weight: .medium))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 48, height: 48)
                .lightGlass(Circle())
            if let count {
                Text(count, format: .number.notation(.compactName))
                    .font(.caption.weight(.semibold).monospacedDigit()).lineLimit(1)
                    .shadow(color: .black.opacity(0.55), radius: 3)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private var likedByRow: some View {
        let likers = Array((post.likedBy ?? []).sorted { $0.rawValue < $1.rawValue }.prefix(3))
        if post.likeCount > 0 {
            HStack(spacing: 8) {
                HStack(spacing: -8) {
                    ForEach(likers, id: \.self) { person in
                        Avatar(person: person, size: 22)
                            .overlay { Circle().strokeBorder(Color.black, lineWidth: 1.5) }
                    }
                }
                Text(likedText(likers)).font(.caption).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
            }
            .padding(.horizontal, 16)
        }
    }

    private func likedText(_ likers: [Person]) -> String {
        guard let first = likers.first else { return String(localized: "\(post.likeCount) polubień") }
        let others = post.likeCount - 1
        return others > 0 ? String(localized: "Polubił \(store.nick(first)) i \(others) innych") : String(localized: "Polubił \(store.nick(first))")
    }

    private func hero(fill: Bool, navigates: Bool = true) -> some View {
        mainImage(fill: fill, navigates: navigates)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.surface)
            .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .strokeBorder(Color.hairline).allowsHitTesting(false)
            }
    }

    private var conversation: some View {
        VStack(alignment: .leading, spacing: 14) {
            Divider()
            ForEach(post.topLevelComments.suffix(3)) { item in
                HStack(alignment: .top, spacing: 10) {
                    NavigationLink(value: Route.profile(item.author)) {
                        Avatar(person: item.author, size: 32)
                    }
                    .accessibilityLabel(store.nick(item.author))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(store.nick(item.author)).font(.caption.weight(.semibold))
                        MentionText(item.text, linked: false).font(.subheadline).lineLimit(3)
                    }
                }
            }
            NavigationLink(value: Route.comments(post.id)) {
                HStack {
                    Text(post.commentsCount == 0 ? LocalizedStringKey("Dodaj komentarz") : LocalizedStringKey("Komentarze (\(post.commentsCount))"))
                    Spacer()
                    Image(systemName: "arrow.up.right")
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.textSecondary)
                .padding(.horizontal, 14).frame(minHeight: 46)
                .glassPanel(radius: 15)
            }
        }
        .padding(16)
    }

    private func discussionPreview() -> some View {
        VStack(alignment: .leading, spacing: 0) {
            actions
            if !post.caption.isEmpty { caption }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var byline: some View {
        HStack(spacing: 6) {
            NavigationLink(value: Route.profile(post.author)) {
                HStack(spacing: 10) {
                    Avatar(person: post.author, size: 38)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(store.name(post.author)).font(.headline)
                        Text(store.nick(post.author)).font(.caption).foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.leading)
                    .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if !typeSize.isAccessibilitySize {
                Image(systemName: "globe")
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityLabel("Publiczne zdjęcie główne, klatka 0")
            }
            if let published = post.published, !typeSize.isAccessibilitySize {
                AgeText(date: published)
                    .lineLimit(1).font(.caption).foregroundStyle(.secondary)
            }
            Menu {
                if mine {
                    Button { editing = true } label: { Label("Edytuj post", systemImage: "pencil") }
                    Divider()
                    Button(role: .destructive) { deleting = true } label: { Label("Usuń post", systemImage: "trash") }
                } else {
                    Button(role: .destructive) { reporting = true } label: { Label("Zgłoś post", systemImage: "flag") }
                }
            } label: {
                Image(systemName: "ellipsis").font(.body.weight(.semibold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Opcje posta")
        }
        .padding(.leading, 16).padding(.trailing, 5)
        .padding(.vertical, 9)
    }

    @ViewBuilder private func mainImage(fill: Bool, navigates: Bool = true) -> some View {
        let photo = Photo(url: store.photo(post), fill: fill, preview: store.preview(post), onReady: { url, bitmap in
            shareImage = (url, Image(decorative: bitmap, scale: 1))
        })
        .contentShape(Rectangle())
        // Like on Instagram: two fingers zoom the picture inside its card and the same fingers move it around;
        // letting go springs it back. One finger is left to the feed, so the page still turns from the photo.
        // Only on the post opened from the comments: a feed card has no zoom, which saves it a recogniser and the
        // scaled layer while the pages go by.
        let zoomable = ZStack {
            if navigates && !detail {
                photo
            } else {
                photo
                    .scaleEffect(pinch)
                    .offset(pan)
            }
        }
        .background { if !navigates || detail { PinchZoomLayer(scale: $pinch, offset: $pan) } }
        if detail {
            Button { selection = .photo } label: {
                zoomable.aspectRatio(4/5, contentMode: .fit)
            }
            .accessibilityLabel("Powiększ zdjęcie")
        } else if !navigates {
            zoomable
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("photo-\(post.id)")
        } else {
            NavigationLink(value: Route.post(post.id)) {
                zoomable.contentShape(Rectangle())
            }
            .accessibilityLabel("Otwórz zdjęcie i dyskusję")
            .accessibilityValue(fill ? post.caption : "")
            .accessibilityIdentifier("photo-\(post.id)")
        }
    }

    private var actions: some View {
        GeometryReader { proxy in
            actionList(compact: proxy.size.width < 310 || typeSize.isAccessibilitySize)
        }
        .frame(height: 52)
    }

    private func actionList(compact: Bool) -> some View {
        HStack(spacing: compact ? 2 : 9) {
            Button {
                store.toggleLike(post.id)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: liked ? "heart.fill" : "heart")
                        .foregroundStyle(liked ? Color(red: 0.85, green: 0.25, blue: 0.29) : Color.primary)
                        .symbolEffect(.bounce, value: liked)
                    if !compact { count(post.likeCount) }
                }
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(liked ? LocalizedStringKey("Cofnij polubienie") : LocalizedStringKey("Polub"))
            .accessibilityValue("\(post.likeCount)")
            .accessibilityIdentifier("like-\(post.id)")
            if !detail {
                NavigationLink(value: Route.comments(post.id)) {
                    HStack(spacing: 6) {
                        Image(systemName: "bubble.left")
                        if !compact { count(post.commentsCount) }
                    }.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Komentarze, \(post.commentsCount)")
            }
            if let url = store.photo(post) {
                PhotoShareButton(url: url, rendered: shareImage)
                    .accessibilityLabel("Udostępnij zdjęcie główne")
            }
            Spacer(minLength: 0)
            Button { store.toggleSave(post.id) } label: {
                Image(systemName: saved ? "bookmark.fill" : "bookmark")
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(saved ? LocalizedStringKey("Usuń z zapisanych") : LocalizedStringKey("Zapisz post"))
        }
        .font(.system(size: 21, weight: .regular))
        .padding(.leading, 16).padding(.trailing, 4)
        .padding(.vertical, 4)
    }

    private func count(_ value: Int) -> some View {
        Text(value, format: .number.notation(.compactName))
            .font(.subheadline.weight(.medium))
            .monospacedDigit().contentTransition(.numericText()).lineLimit(1)
    }

    @ViewBuilder private var caption: some View {
        let content = MentionText(post.caption)
            .font(.body.weight(.medium)).lineSpacing(2)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.bottom, 4)
        if detail {
            content.textSelection(.enabled)
        } else {
            NavigationLink(value: Route.post(post.id)) { content.lineLimit(3) }
                .accessibilityIdentifier("caption-\(post.id)")
        }
    }
}

/// Large-text and very short pages keep the inset glass panel; the normal page is full-bleed.
private struct PagePanel: ViewModifier {
    let enabled: Bool
    let inset: CGFloat

    func body(content: Content) -> some View {
        if enabled {
            content
                .glassPanel(radius: 24)
                .padding(.horizontal, inset)
                .padding(.top, 6)
                .frame(maxWidth: 590)
        } else {
            content.clipped()
        }
    }
}
