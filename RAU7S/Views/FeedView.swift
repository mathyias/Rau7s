import SwiftUI

enum Destination: Identifiable {
    case friends
    case profile(Person)
    case comments(Post)
    case film(Post)
    case zoom(Post)

    var id: String {
        switch self {
        case .friends: "friends"
        case .profile(let person): "profile-" + person.id
        case .comments(let post): "comments-" + post.id
        case .film(let post): "film-" + post.id
        case .zoom(let post): "zoom-" + post.id
        }
    }
}

struct FeedView: View {
    @EnvironmentObject private var store: SocialStore
    @State private var page = 0
    @State private var destination: Destination?
    @State private var camera = false
    @GestureState(resetTransaction: Transaction(animation: .snappy(duration: 0.32)))
    private var translation: CGFloat = 0
    @AppStorage("hasSwiped") private var hasSwiped = false

    var body: some View {
        VStack(spacing: 0) {
            header
            GeometryReader { proxy in
                let size = proxy.size
                let stride = size.width + 12
                let indices = max(0, page - 1)...min(store.posts.count - 1, page + 1)
                ZStack {
                    ForEach(Array(indices), id: \.self) { i in
                        PostCard(post: store.posts[i], show: { destination = $0 })
                            .id(store.posts[i].id)
                            .frame(width: size.width, height: size.height)
                            // The next photo lives to the left of the current photo.
                            .offset(x: CGFloat(page - i) * stride + dragOffset(stride))
                            .accessibilityHidden(i != page)
                            .allowsHitTesting(i == page)
                    }
                }
                .contentShape(Rectangle())
                .simultaneousGesture(swipe(width: size.width))
                .accessibilityScrollAction { edge in
                    if edge == .trailing { move(1) }
                    if edge == .leading { move(-1) }
                }
            }
            .padding(.horizontal, 12)
            .clipped()
            if !hasSwiped {
                Label("Przesuń w prawo po kolejny post", systemImage: "hand.draw")
                    .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                    .padding(.top, 10)
            }
            controls
        }
        .background(Color.ink.ignoresSafeArea())
        .foregroundStyle(Color.paper)
        .buttonStyle(.plain)
        .fullScreenCover(isPresented: $camera) {
            CameraView { main, film, caption in
                try store.publish(main: main, film: film, caption: caption)
                page = 0
            }
        }
        .sheet(item: $destination) { target in
            Group {
                switch target {
                case .friends:
                    SocialView(person: nil, select: select)
                case .profile(let person):
                    SocialView(person: person, select: select)
                case .comments(let post):
                    CommentsView(postID: post.id)
                        .presentationDetents([.medium, .large])
                case .film(let post):
                    Viewer(post: post, withFilm: true)
                case .zoom(let post):
                    Viewer(post: post, withFilm: false)
                }
            }
            .presentationBackground(Color.ink)
            .modifier(SocialError())
        }
        .modifier(SocialError())
    }

    private func select(_ post: Post) {
        if let index = store.posts.firstIndex(where: { $0.id == post.id }) { page = index }
        destination = nil
    }

    private func move(_ step: Int) {
        guard store.posts.indices.contains(page + step) else { return }
        withAnimation(.snappy(duration: 0.32)) {
            page += step
            hasSwiped = true
        }
    }

    private func dragOffset(_ stride: CGFloat) -> CGFloat {
        let blocked = translation > 0 ? page == store.posts.count - 1 : page == 0
        return min(stride, max(-stride, translation)) * (blocked ? 0.12 : 1)
    }

    private func swipe(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 14)
            .updating($translation) { value, state, _ in
                if abs(value.translation.width) > abs(value.translation.height) {
                    state = value.translation.width
                }
            }
            .onEnded { value in
                let delta = value.translation.width
                guard abs(delta) > abs(value.translation.height),
                      abs(delta) > width * 0.2 || abs(value.predictedEndTranslation.width) > width * 0.45
                else { return }
                move(delta > 0 ? 1 : -1)
            }
    }

    private var header: some View {
        HStack {
            Wordmark().frame(width: 108, height: 30)
            Spacer()
            HStack(spacing: 0) {
                Button { move(-1) } label: {
                    Image(systemName: "chevron.left").frame(width: 40, height: 44)
                }
                .disabled(page == 0).opacity(page == 0 ? 0.3 : 1)
                .accessibilityLabel("Poprzedni post")
                Text(String(format: "%02d / %02d", page + 1, store.posts.count))
                    .font(.system(.footnote, design: .monospaced, weight: .semibold))
                    .contentTransition(.numericText())
                Button { move(1) } label: {
                    Image(systemName: "chevron.right").frame(width: 40, height: 44)
                }
                .disabled(page + 1 == store.posts.count)
                .opacity(page + 1 == store.posts.count ? 0.3 : 1)
                .accessibilityLabel("Następny post")
            }
            .font(.footnote.bold())
            .background(Color.panel, in: Capsule())
        }
        .padding(.leading, 22).padding(.trailing, 14).padding(.vertical, 10)
    }

    private var controls: some View {
        HStack(spacing: 0) {
            Button { destination = .friends } label: {
                VStack(spacing: 4) {
                    Image(systemName: "person.2.fill").font(.title3)
                        .overlay(alignment: .topTrailing) {
                            if Person.allCases.contains(where: { store.library.relation(to: $0) == .incoming }) {
                                Circle().fill(Color.lime).frame(width: 8, height: 8).offset(x: 4, y: -2)
                            }
                        }
                    Text("Znajomi")
                }.frame(maxWidth: .infinity, minHeight: 50)
            }
            Button { camera = true } label: {
                Label("Aparat", systemImage: "camera.fill")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .frame(minWidth: 132, minHeight: 52)
                    .foregroundStyle(Color.ink).background(Color.lime, in: Capsule())
            }
            Button { destination = .profile(.me) } label: {
                VStack(spacing: 4) {
                    Image(systemName: "person.crop.circle").font(.title3)
                    Text("Profil")
                }.frame(maxWidth: .infinity, minHeight: 50)
            }
        }
        .font(.caption.weight(.semibold))
        .padding(.vertical, 14)
    }
}
