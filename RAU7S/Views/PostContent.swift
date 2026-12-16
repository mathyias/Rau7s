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
                    image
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

    // One post always occupies one viewport. In a short or accessibility-sized
    // window only its text and controls may need extra vertical space.
    @ViewBuilder private func page(size: CGSize, frames: [URL]) -> some View {
        let wide = size.width >= 680 || (size.width >= 490 && size.width > size.height)
        let short = size.height < 440 || typeSize.isAccessibilitySize
        if wide {
            HStack(spacing: 24) {
                image
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        byline
                        Divider().padding(.horizontal, 16)
                        discussionPreview(frames: frames, stripWidth: 420)
                        if !post.comments.isEmpty {
                            NavigationLink(value: Route.comments(post.id)) {
                                Text("Zobacz komentarze (\(post.comments.count))")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .frame(minHeight: 44)
                                    .padding(.horizontal, 16)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: max(0, size.height - 24), alignment: .center)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, size.width >= 680 ? 18 : 8)
            .padding(.vertical, 12)
            .frame(maxWidth: 1120)
            .frame(width: size.width, height: size.height)
        } else {
            VStack(spacing: 0) {
                byline
                image
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .layoutPriority(-1)
                if short {
                    ScrollView {
                        discussionPreview(frames: frames, stripWidth: 300)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: max(0, size.height - 64) * 0.53)
                } else {
                    discussionPreview(frames: frames, stripWidth: min(420, size.height * 0.59))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: 540)
            .frame(width: size.width, height: size.height)
        }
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
                        Text(store.name(post.author)).font(.subheadline.weight(.semibold))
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
                    Button {
                        store.setFilmPrivate(post.privateFilm != true, on: post.id)
                    } label: {
                        if post.privateFilm == true {
                            Label("Pokaż RAULS uprawnionym znajomym", systemImage: "person.2")
                        } else {
                            Label("Zachowaj RAULS tylko dla siebie", systemImage: "lock")
                        }
                    }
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

    @ViewBuilder private var image: some View {
        let photo = Photo(url: store.photo(post), fill: false, onReady: { url, bitmap in
            shareImage = (url, Image(decorative: bitmap, scale: 1))
        })
        .background(Color.surface).contentShape(Rectangle())
        if detail {
            Button { selection = .photo } label: {
                photo.aspectRatio(4/5, contentMode: .fit)
            }
            .accessibilityLabel("Powiększ zdjęcie")
        } else {
            NavigationLink(value: Route.post(post.id)) { photo }
                .accessibilityLabel("Otwórz zdjęcie i dyskusję")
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
            }
            .accessibilityLabel(liked ? "Cofnij polubienie" : "Polub")
            .accessibilityValue("\(post.likeCount)")
            .accessibilityIdentifier("like-\(post.id)")
            if !detail {
                NavigationLink(value: Route.comments(post.id)) {
                    HStack(spacing: 6) {
                        Image(systemName: "bubble.left")
                        if !compact { count(post.comments.count) }
                    }.frame(minWidth: 44, minHeight: 44)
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
            .font(.subheadline).lineSpacing(2)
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

    private func film(_ frames: [URL], maxWidth: CGFloat = 420) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("RAULS").tracking(1.2).font(.caption.weight(.semibold))
                if mine {
                    Text(post.privateFilm == true ? "Tylko Ty" : "Dla znajomych")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            FrameStrip(frames: frames, selected: nil) { selection = .frame($0) }
                .frame(maxWidth: maxWidth)
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 5)
    }
}
