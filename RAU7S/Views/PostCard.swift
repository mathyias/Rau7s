import SwiftUI

struct PostCard: View {
    @EnvironmentObject private var store: SocialStore
    let post: Post
    let show: (Destination) -> Void

    var body: some View {
        ZStack {
            Photo(url: store.photo(post))
                .contentShape(Rectangle())
                .onTapGesture { show(.zoom(post)) }
                .accessibilityHidden(true)
            LinearGradient(stops: [
                .init(color: .black.opacity(0.35), location: 0),
                .init(color: .clear, location: 0.25),
                .init(color: .clear, location: 0.5),
                .init(color: .black.opacity(0.87), location: 1)
            ], startPoint: .top, endPoint: .bottom)
            .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    if post.sample != nil {
                        visibility
                    }
                    Spacer(minLength: 4)
                    Button { show(.zoom(post)) } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.subheadline.bold()).frame(width: 44, height: 44)
                            .background(.black.opacity(0.55), in: Circle())
                    }
                    .accessibilityLabel("Powiększ zdjęcie")
                }
                Spacer(minLength: 0)
                Button { show(.profile(post.author)) } label: {
                    HStack(spacing: 10) {
                        Avatar(person: post.author)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(post.author.name)
                                .font(.system(.headline, design: .rounded, weight: .bold))
                            Text(post.author.handle)
                                .font(.system(.caption, design: .monospaced)).opacity(0.8)
                        }
                        Image(systemName: "chevron.right").font(.caption.bold()).opacity(0.75)
                    }
                }
                if !post.caption.isEmpty {
                    Text(post.caption)
                        .font(.subheadline.weight(.medium)).lineLimit(3)
                        .onTapGesture { show(.comments(post)) }
                }
                actions
            }
            .padding(16)
        }
        .foregroundStyle(.white)
        .background(Color.panel)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private var visibility: some View {
        HStack(spacing: 0) {
            choice(false, title: "Nieznajomy")
            choice(true, title: "Znajomy")
        }
        .padding(4)
        .background(.black.opacity(0.63), in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Podgląd przykładowego posta")
    }

    private func choice(_ friend: Bool, title: String) -> some View {
        let selected = store.showsFilm(post) == friend
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { store.preview(friend, for: post) }
        } label: {
            Text(title).font(.system(.footnote, design: .rounded, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(selected ? Color.ink : Color.white)
                .padding(.horizontal, 13).frame(minHeight: 36)
                .background(selected ? Color.lime : Color.clear, in: Capsule())
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var actions: some View {
        HStack(spacing: 14) {
            Button {
                store.update { $0.toggleLike(post.id) }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: post.liked ? "heart.fill" : "heart")
                        .foregroundStyle(post.liked ? Color.lime : Color.white)
                        .symbolEffect(.bounce, value: post.liked)
                    Text("\(post.likeCount)").font(.subheadline.bold())
                }.frame(minHeight: 44)
            }
            .accessibilityLabel(post.liked ? "Cofnij polubienie" : "Polub")
            .accessibilityValue("\(post.likeCount)")
            Button { show(.comments(post)) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "bubble.left")
                    Text("\(post.comments.count)").font(.subheadline.bold())
                }.frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Komentarze, \(post.comments.count)")
            if let url = store.photo(post) {
                ShareLink(item: url, preview: SharePreview("Zdjęcie • \(post.author.handle)")) {
                    Image(systemName: "square.and.arrow.up").frame(width: 38, height: 44)
                }
                .accessibilityLabel("Udostępnij zdjęcie główne")
            }
            Spacer(minLength: 0)
            if store.showsFilm(post) {
                Button { show(.film(post)) } label: {
                    Label("RAULS", systemImage: "film")
                        .font(.system(.caption, design: .monospaced, weight: .bold))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, 12).frame(height: 40)
                        .background(Color.lime, in: Capsule()).foregroundStyle(Color.ink)
                }
                .accessibilityLabel("Zobacz kliszę RAULS")
            }
        }
        .font(.title3.weight(.medium))
    }
}
