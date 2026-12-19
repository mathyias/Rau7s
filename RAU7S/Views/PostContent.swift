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

struct PostContent: View {
    @Environment(\.reportTint) private var reportTint
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.flushBottom) private var flushBottom
    /// Which part of the unfolded feed this is. On the unfolded screen the pictures scroll and the discussion stays
    /// put beside them, so they are two separate views of the same post.
    enum Role { case full, photo, discussion }

    let post: Post
    let detail: Bool
    var role: Role = .full
    /// The width of the picture card on a page of the unfolded feed.
    var cardWidth: CGFloat?
    @State private var selection: ImageSelection?
    @State private var shareImage: (url: URL, image: Image)?
    @State private var editing = false
    @State private var deleting = false
    @State private var reporting = false
    @State private var pinch: CGFloat = 1
    @State private var pan: CGSize = .zero
    /// The discussion beside the photo on the unfolded Duo can be put away: then the feed is the pictures alone.
    @AppStorage("feed.discussion") private var showDiscussion = true

    private var mine: Bool { post.author == store.viewer }
    private var liked: Bool { post.liked(by: store.viewer) }
    private var saved: Bool { post.saved(by: store.viewer) }

    var body: some View {
        Group {
            if detail {
                VStack(alignment: .leading, spacing: 0) {
                    byline
                    mainImage(fill: false)
                    actions
                    if !post.caption.isEmpty { caption }
                }
            } else {
                GeometryReader { proxy in
                    page(size: proxy.size)
                }
            }
        }
        .buttonStyle(.plain)
        .onAppear { store.showComments(post.id) }
        .onDisappear {
            store.hideComments(post.id)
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
        switch role {
        case .photo: photoPage(size: size)
        case .discussion: discussionPage
        case .full: fullPage(size: size)
        }
    }

    /// One picture of the unfolded feed: the card with its icons; with the discussion put away it also carries the
    /// author, the three dots and the caption.
    private func photoPage(size: CGSize) -> some View {
        splitHero
            .frame(width: min(cardWidth ?? size.width, size.width))
            .padding(.vertical, 10)
            .frame(width: size.width, height: size.height)
    }

    /// The discussion of the post in view on the unfolded feed: it does not scroll away with the pictures.
    private var discussionPage: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            byline
            if !post.caption.isEmpty {
                plainCaption
                    .padding(.horizontal, 16).padding(.bottom, 14)
            }
            Rectangle().fill(Color.hairline).frame(height: 1)
            DiscussionPanel(post: post) { EmptyView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.surface, in: shape)
        .overlay { shape.strokeBorder(Color.hairline) }
        .clipShape(shape)
        .padding(.vertical, 10)
    }

    @ViewBuilder private func fullPage(size: CGSize) -> some View {
        let layout = FeedLayout(size: size, regular: horizontalClass == .regular,
                                accessibility: typeSize.isAccessibilitySize)
        if layout.split {
            // Unfolded: the photo carries its own icons, the caption and the whole discussion sit to the right, and
            // nothing here opens another page.
            let room = max(0, layout.width - 2 * layout.inset)
            let alone = min(room, max(280, (size.height - 20) * 0.8))
            // Both widths are real numbers, so the photo glides between them instead of jumping.
            let heroWidth = showDiscussion ? max(0, room - layout.gap - layout.panel) : alone
            HStack(spacing: showDiscussion ? layout.gap : 0) {
                splitHero
                    .frame(width: heroWidth)
                if showDiscussion {
                    VStack(alignment: .leading, spacing: 0) {
                        byline
                        if !post.caption.isEmpty {
                            plainCaption
                                .padding(.horizontal, 16).padding(.bottom, 14)
                        }
                        Rectangle().fill(Color.hairline).frame(height: 1)
                        DiscussionPanel(post: post) { EmptyView() }
                    }
                    .frame(width: layout.panel)
                    .background(Color.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.hairline) }
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(.smooth(duration: 0.4), value: showDiscussion)
            .padding(.horizontal, layout.inset)
            .padding(.vertical, 10)
            .frame(width: layout.width)
            .frame(width: size.width, height: size.height)
        } else {
            VStack(spacing: 0) {
                if layout.scrollDetails {
                    byline
                    hero(fill: false).layoutPriority(-1)
                    ScrollView {
                        discussionPreview()
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: max(0, size.height - 70) * 0.54)
                } else {
                    // A rounded photo card with a floating action rail; friends get the RAULS strip beneath it.
                    photoCard
                }
            }
            .modifier(PagePanel(enabled: layout.scrollDetails, inset: layout.inset))
            .frame(width: size.width, height: size.height)
        }
    }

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
            .overlay(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    if !post.caption.isEmpty { caption }
                    likedByRow
                }
                .padding(.top, 56).padding(.bottom, 14).padding(.trailing, 64)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.85)],
                                           startPoint: .top, endPoint: .bottom))
                .environment(\.colorScheme, .dark)
            }
            .overlay(alignment: .bottomTrailing) {
                rail.padding(.trailing, 8).padding(.bottom, 14)
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(Color.hairline).allowsHitTesting(false)
            }
            .padding(.horizontal, 10).padding(.top, 4).padding(.bottom, flushBottom ? 0 : 8)
    }

    private var rail: some View { rail(inline: false) }

    private func rail(inline: Bool) -> some View {
        GlassGroup(spacing: 18) { railColumn(inline: inline) }
    }

    private func railColumn(inline: Bool) -> some View {
        VStack(spacing: 14) {
            Button { store.toggleLike(post.id) } label: {
                railIcon(liked ? "heart.fill" : "heart", count: post.likeCount,
                         tint: liked ? Color(red: 0.85, green: 0.25, blue: 0.29) : .white)
            }
            .accessibilityLabel(liked ? LocalizedStringKey("Cofnij polubienie") : LocalizedStringKey("Polub"))
            .accessibilityValue("\(post.likeCount)")
            .accessibilityIdentifier("like-\(post.id)")
            if inline {
                // The discussion is beside the photo: the bubble puts it away, so only the pictures are left, and brings it back.
                Button { showDiscussion.toggle() } label: {
                    railIcon(showDiscussion ? "bubble.left.fill" : "bubble.left", count: post.comments.count)
                }
                .accessibilityLabel(showDiscussion ? LocalizedStringKey("Ukryj komentarze") : LocalizedStringKey("Pokaż komentarze"))
            } else {
                NavigationLink(value: Route.comments(post.id)) {
                    railIcon("bubble.left", count: post.comments.count)
                }
                .accessibilityLabel("Komentarze, \(post.comments.count)")
            }
            Button { store.toggleSave(post.id) } label: {
                railIcon(saved ? "bookmark.fill" : "bookmark", count: nil)
            }
            .accessibilityLabel(saved ? LocalizedStringKey("Usuń z zapisanych") : LocalizedStringKey("Zapisz post"))
            if let url = store.photo(post) {
                PhotoShareButton(url: url, rendered: shareImage)
                    .frame(width: 48, height: 48)
                    .background { if shareImage != nil { Color.clear.liquidGlass(Circle(), interactive: true) } }
                    .accessibilityLabel("Udostępnij zdjęcie główne")
            }
        }
        .foregroundStyle(.white)
    }

    private func railIcon(_ symbol: String, count: Int?, tint: Color = .white) -> some View {
        VStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 20, weight: .medium))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 48, height: 48)
                .liquidGlass(Circle(), interactive: true)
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
        return others > 0 ? String(localized: "Polubił \(store.handle(first)) i \(others) innych") : String(localized: "Polubił \(store.handle(first))")
    }

    private var splitHero: some View {
        let corner = RoundedRectangle(cornerRadius: 19, style: .continuous)
        return hero(fill: true, navigates: false)
            // With the discussion put away, whatever it held comes back onto the picture: who posted it, the three
            // dots, the time and the caption, as on the narrow screen.
            .overlay(alignment: .top) {
                if !showDiscussion {
                    byline
                        .padding(.bottom, 30)
                        .background(LinearGradient(colors: [.black.opacity(0.72), .clear],
                                                   startPoint: .top, endPoint: .bottom))
                        .environment(\.colorScheme, .dark)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    if !showDiscussion, !post.caption.isEmpty {
                        plainCaption.lineLimit(4).padding(.horizontal, 16)
                    }
                    likedByRow.shadow(color: .black.opacity(0.7), radius: 4)
                }
                .padding(.top, showDiscussion ? 0 : 56).padding(.bottom, 16).padding(.trailing, 76)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    if !showDiscussion {
                        LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                            .transition(.opacity)
                    }
                }
                .environment(\.colorScheme, .dark)
            }
            .overlay(alignment: .bottomTrailing) { rail(inline: true).padding(.trailing, 10).padding(.bottom, 12) }
            .clipShape(corner)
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
                    .accessibilityLabel(store.handle(item.author))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(store.handle(item.author)).font(.caption.weight(.semibold))
                        Text(item.text).font(.subheadline).lineLimit(3)
                    }
                }
            }
            NavigationLink(value: Route.comments(post.id)) {
                HStack {
                    Text(post.comments.isEmpty ? LocalizedStringKey("Dodaj komentarz") : LocalizedStringKey("Komentarze (\(post.comments.count))"))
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
                        Text(store.handle(post.author)).font(.caption).foregroundStyle(.secondary)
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
            if let wash = Tint.wash(from: bitmap) { reportTint(post.id, wash) }
        })
        .contentShape(Rectangle())
        // Like on Instagram: two fingers zoom the picture inside its card and the same fingers move it around;
        // letting go springs it back. One finger is left to the feed, so the page still turns from the photo.
        let zoomable = ZStack {
            photo
                .scaleEffect(pinch)
                .offset(pan)
        }
        .background(PinchZoomLayer(scale: $pinch, offset: $pan))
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
                        if !compact { count(post.comments.count) }
                    }.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Komentarze, \(post.comments.count)")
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

    /// The caption without a link: on the unfolded screen the discussion is already open next to it.
    private var plainCaption: some View {
        MentionText(post.caption)
            .font(.body.weight(.medium)).lineSpacing(2)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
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
