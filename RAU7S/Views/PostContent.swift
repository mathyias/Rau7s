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
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.flushBottom) private var flushBottom
    let post: Post
    let detail: Bool
    @State private var selection: ImageSelection?
    @State private var shareImage: (url: URL, image: Image)?
    @State private var editing = false
    @State private var deleting = false

    private var mine: Bool { post.author == store.viewer }
    private var liked: Bool { post.liked(by: store.viewer) }
    private var saved: Bool { post.saved(by: store.viewer) }

    var body: some View {
        let frames = store.film(post)
        Group {
            if detail {
                VStack(alignment: .leading, spacing: 0) {
                    byline
                    mainImage(fill: false)
                    actions
                    if !post.caption.isEmpty { caption }
                    if frames.count == 4 { film(frames) }
                }
            } else {
                GeometryReader { proxy in
                    page(size: proxy.size, frames: frames)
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
        .confirmationDialog("Usunąć zdjęcie i wszystkie jego klatki?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Usuń post", role: .destructive) { store.remove(post.id) }
            Button("Anuluj", role: .cancel) {}
        } message: { Text("Usuniesz też komentarze i polubienia. Tej operacji nie można cofnąć.") }
    }

    @Environment(\.horizontalSizeClass) private var horizontalClass

    @ViewBuilder private func page(size: CGSize, frames: [URL]) -> some View {
        let layout = FeedLayout(size: size, regular: horizontalClass == .regular,
                                accessibility: typeSize.isAccessibilitySize)
        if layout.split {
            HStack(spacing: layout.gap) {
                hero(fill: false)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        byline
                        Divider().padding(.horizontal, 16)
                        actions
                        if !post.caption.isEmpty { caption }
                        if frames.count == 4 { film(frames, includeCenter: true) }
                        conversation
                    }
                    .padding(.bottom, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(width: layout.panel)
                .glassPanel()
            }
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
                        discussionPreview(frames: frames, stripWidth: 310)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: max(0, size.height - 70) * 0.54)
                } else {
                    // A rounded photo card with a floating action rail; friends get the RAULS strip beneath it.
                    photoCard
                    if frames.count == 4 {
                        let width = min(440, size.width - 28)
                        film(frames, maxWidth: width).frame(height: width / 4.2 + 40)
                    }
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

    private var rail: some View {
        VStack(spacing: 14) {
            Button { store.toggleLike(post.id) } label: {
                railIcon(liked ? "heart.fill" : "heart", count: post.likeCount,
                         tint: liked ? Color(red: 0.85, green: 0.25, blue: 0.29) : .white)
            }
            .accessibilityLabel(liked ? "Cofnij polubienie" : "Polub")
            .accessibilityValue("\(post.likeCount)")
            .accessibilityIdentifier("like-\(post.id)")
            NavigationLink(value: Route.comments(post.id)) {
                railIcon("bubble.left", count: post.comments.count)
            }
            .accessibilityLabel("Komentarze, \(post.comments.count)")
            Button { store.toggleSave(post.id) } label: {
                railIcon(saved ? "bookmark.fill" : "bookmark", count: nil)
            }
            .accessibilityLabel(saved ? "Usuń z zapisanych" : "Zapisz post")
            if let url = store.photo(post) {
                PhotoShareButton(url: url, rendered: shareImage)
                    .background { if shareImage != nil { Circle().fill(.ultraThinMaterial) } }
                    .accessibilityLabel("Udostępnij zdjęcie główne")
            }
        }
        .foregroundStyle(.white)
    }

    private func railIcon(_ symbol: String, count: Int?, tint: Color = .white) -> some View {
        VStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 20, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 48, height: 48)
                .background(.ultraThinMaterial, in: Circle())
            if let count {
                Text(count, format: .number.notation(.compactName))
                    .font(.caption.weight(.semibold).monospacedDigit()).lineLimit(1)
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
        guard let first = likers.first else { return "\(post.likeCount) polubień" }
        let others = post.likeCount - 1
        return others > 0 ? "Polubił \(store.handle(first)) i \(others) innych" : "Polubił \(store.handle(first))"
    }

    private func hero(fill: Bool) -> some View {
        mainImage(fill: fill)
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
                    Text(post.comments.isEmpty ? "Dodaj komentarz" : "Komentarze (\(post.comments.count))")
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

    private func discussionPreview(frames: [URL], stripWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            actions
            if !post.caption.isEmpty { caption }
            if frames.count == 4 { film(frames, maxWidth: stripWidth) }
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
                Text(published, style: .relative)
                    .lineLimit(1).font(.caption).foregroundStyle(.secondary)
            }
            Menu {
                Button { store.toggleSave(post.id) } label: {
                    Label(saved ? "Usuń z zapisanych" : "Zapisz post", systemImage: saved ? "bookmark.slash" : "bookmark")
                }
                Button { selection = .photo } label: { Label("Powiększ", systemImage: "arrow.up.left.and.arrow.down.right") }
                if mine {
                    Button { editing = true } label: { Label("Edytuj post", systemImage: "pencil") }
                    Divider()
                    Button(role: .destructive) { deleting = true } label: { Label("Usuń post", systemImage: "trash") }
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

    @ViewBuilder private func mainImage(fill: Bool) -> some View {
        let photo = Photo(url: store.photo(post), fill: fill, onReady: { url, bitmap in
            shareImage = (url, Image(decorative: bitmap, scale: 1))
        })
        .background {
            if let rendered = shareImage, rendered.url == store.photo(post) {
                GeometryReader { proxy in
                    rendered.image.resizable().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .blur(radius: 26).opacity(0.31).clipped()
                }
                .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        if detail {
            Button { selection = .photo } label: {
                photo.aspectRatio(4/5, contentMode: .fit)
            }
            .accessibilityLabel("Powiększ zdjęcie")
        } else {
            NavigationLink(value: Route.post(post.id)) {
                photo.contentShape(Rectangle())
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
            .accessibilityLabel(liked ? "Cofnij polubienie" : "Polub")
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
            .accessibilityLabel(saved ? "Usuń z zapisanych" : "Zapisz post")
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
        let content = Text(post.caption)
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

    private func film(_ frames: [URL], maxWidth: CGFloat = 440, includeCenter: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("RAULS").foregroundStyle(Color.textSecondary).tracking(1.8).font(.caption.weight(.semibold))
                Spacer()
            }
            FrameStrip(frames: frames, selected: nil, published: includeCenter ? store.photo(post) : nil) { index in
                selection = index < 0 ? .photo : .frame(index)
            }
                .frame(maxWidth: maxWidth)
                .aspectRatio(includeCenter ? 5.2 : 4.2, contentMode: .fit)
        }
        .padding(.horizontal, 14).padding(.top, 2).padding(.bottom, 12)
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
