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
    @State private var editing = false
    @State private var deleting = false

    private var mine: Bool { post.author == store.viewer }
    private var liked: Bool { post.liked(by: store.viewer) }
    private var saved: Bool { post.saved(by: store.viewer) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            byline
            image
            actions
            if !post.caption.isEmpty { caption }
            let frames = store.film(post)
            if frames.count == 4 { film(frames) }
            if !detail && !post.comments.isEmpty {
                NavigationLink(value: Route.comments(post.id)) {
                    Text("Zobacz komentarze (\(post.comments.count))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 36)
                        .padding(.horizontal, 16)
                }
            }
        }
        .buttonStyle(.plain)
        .fullScreenCover(item: $selection) { item in
            Viewer(id: post.id, initialFrame: item.id)
        }
        .fullScreenCover(isPresented: $editing) {
            if let url = store.photo(post), mine {
                EditPostView(main: url, film: store.originals(post), caption: post.caption) { data, caption in
                    try store.edit(post.id, replacement: data, caption: caption)
                }
            }
        }
        .confirmationDialog("Usunąć zdjęcie i wszystkie jego klatki?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Usuń post", role: .destructive) { store.remove(post.id) }
            Button("Anuluj", role: .cancel) {}
        } message: { Text("Usuniesz też komentarze i polubienia. Tej operacji nie można cofnąć.") }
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
            if let published = post.published, !typeSize.isAccessibilitySize {
                Text(published, style: .relative)
                    .lineLimit(1).font(.caption).foregroundStyle(.secondary)
            }
            Menu {
                Button { store.update { $0.toggleSave(post.id) } } label: {
                    Label(saved ? "Usuń z zapisanych" : "Zapisz post", systemImage: saved ? "bookmark.slash" : "bookmark")
                }
                Button { selection = .photo } label: { Label("Powiększ", systemImage: "arrow.up.left.and.arrow.down.right") }
                if mine {
                    Button { editing = true } label: { Label("Edytuj post", systemImage: "pencil") }
                    Button {
                        store.update { $0.setFilmPrivate(post.privateFilm != true, on: post.id) }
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
        let photo = Photo(url: store.photo(post))
            .aspectRatio(4/5, contentMode: .fit)
            .contentShape(Rectangle())
        if detail {
            Button { selection = .photo } label: { photo }.accessibilityLabel("Powiększ zdjęcie")
        } else {
            NavigationLink(value: Route.post(post.id)) { photo }
                .accessibilityLabel("Otwórz zdjęcie i dyskusję")
        }
    }

    private var actions: some View {
        HStack(spacing: 9) {
            Button {
                store.update { $0.toggleLike(post.id) }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: liked ? "heart.fill" : "heart")
                        .foregroundStyle(liked ? Color(red: 0.85, green: 0.25, blue: 0.29) : Color.primary)
                        .symbolEffect(.bounce, value: liked)
                    count(post.likeCount)
                }
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
            }
            .accessibilityLabel(liked ? "Cofnij polubienie" : "Polub")
            .accessibilityValue("\(post.likeCount)")
            if !detail {
                NavigationLink(value: Route.comments(post.id)) {
                    HStack(spacing: 6) {
                        Image(systemName: "bubble.left")
                        count(post.comments.count)
                    }.frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Komentarze, \(post.comments.count)")
            }
            if let url = store.photo(post) {
                ShareLink(item: url, preview: SharePreview("Zdjęcie • \(store.handle(post.author))")) {
                    Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Udostępnij zdjęcie główne")
            }
            Spacer(minLength: 0)
            Button { store.update { $0.toggleSave(post.id) } } label: {
                Image(systemName: saved ? "bookmark.fill" : "bookmark")
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(saved ? "Usuń z zapisanych" : "Zapisz post")
        }
        .font(.system(size: 21, weight: .regular))
        .padding(.leading, 16).padding(.trailing, 4)
        .padding(.vertical, 4)
    }

    @ViewBuilder private func count(_ value: Int) -> some View {
        if !typeSize.isAccessibilitySize {
            Text(value, format: .number).font(.subheadline.weight(.medium))
                .monospacedDigit().contentTransition(.numericText()).lineLimit(1)
        }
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
        }
    }

    private func film(_ frames: [URL]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("RAULS").tracking(1.2).font(.caption.weight(.semibold))
                if mine {
                    Text(post.privateFilm == true ? "Tylko Ty" : "Dla znajomych")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            FrameStrip(frames: frames, selected: nil) { selection = .frame($0) }
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 5)
    }
}
