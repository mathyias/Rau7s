import SwiftUI

enum Route: Hashable {
    case profile(Person)
    case post(String)
    case comments(String)
}

private enum SectionTab: Hashable { case feed, discover, create, messages, profile }

struct FeedView: View {
    @EnvironmentObject private var store: SocialStore
    @State private var selected = SectionTab.feed
    @State private var homePath: [Route] = []
    @State private var friendsOnly = false
    @State private var timelineID = UUID()

    @State private var activeID: String?
    @State private var discoverPath: [Route] = []
    @State private var messagesPath: [Route] = []
    @State private var profilePath: [Route] = []

    private var tabSelection: Binding<SectionTab> {
        Binding(get: { selected }, set: { new in
            // The middle item is an action, not a place: it opens the camera and leaves the tab as it was.
            if new == .create { store.openCamera() } else { selected = new }
        })
    }

    var body: some View {
        let requests = store.people.filter { store.relation(to: $0) == .incoming }.count
        // The system tab bar: the system places it, keeps it clear of the home indicator and of the
        // Duo status strip, and adapts it to the fold, so nothing is measured or drawn by hand here.
        TabView(selection: tabSelection) {
            NavigationStack(path: $homePath) {
                Timeline(friendsOnly: $friendsOnly, pageID: $activeID, openSearch: { selected = .discover })
                    .id(timelineID)
                    .navigationDestination(for: Route.self, destination: destination)
            }
            .tabItem { Label("Feed", systemImage: "house") }
            .tag(SectionTab.feed)

            NavigationStack(path: $discoverPath) {
                FriendsView().navigationDestination(for: Route.self, destination: destination)
            }
            .tabItem { Label("Odkrywaj", systemImage: "magnifyingglass") }
            .badge(requests)
            .tag(SectionTab.discover)

            Color.canvas
                .tabItem { Label("Utwórz", systemImage: "plus.app.fill") }
                .tag(SectionTab.create)

            NavigationStack(path: $messagesPath) {
                MessagesView().navigationDestination(for: Route.self, destination: destination)
            }
            .tabItem { Label("Wiadomości", systemImage: "bubble.left") }
            .tag(SectionTab.messages)

            NavigationStack(path: $profilePath) {
                ProfileView(person: store.viewer)
                    .navigationDestination(for: Route.self, destination: destination)
            }
            .tabItem { Label("Profil", systemImage: "person") }
            .tag(SectionTab.profile)
        }
        .tint(.white)
        .toolbarBackground(Color.surface, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .toolbarColorScheme(.dark, for: .tabBar)
        .background(Color.canvas.ignoresSafeArea())
        .fullScreenCover(isPresented: $store.cameraPresented) {
            CameraView { main, film, caption in
                try await store.publish(main: main, film: film, caption: caption)
                friendsOnly = false
                homePath = []
                activeID = store.posts.first?.id
                timelineID = UUID()
                selected = .feed
            }
        }
        .modifier(SocialError())
    }

    @ViewBuilder private func destination(_ route: Route) -> some View {
        switch route {
        case .profile(let person): ProfileView(person: person)
        case .post(let id): PostDetail(id: id, jumpToComments: false)
        case .comments(let id): PostDetail(id: id, jumpToComments: true)
        }
    }
}


private struct Timeline: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var friendsOnly: Bool
    @Binding var pageID: String?
    let openSearch: () -> Void

    private var visible: [Post] {
        friendsOnly ? store.posts.filter { store.relation(to: $0.author) == .friend } : store.posts
    }

    var body: some View {
        let posts = visible
        let ids = posts.map(\.id)
        GeometryReader { viewport in
            VStack(spacing: 0) {
                header(ids)
                if let error = store.syncError {
                    ContentUnavailableView {
                        Label("Nie udało się pobrać postów", systemImage: "icloud.slash")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Połącz ponownie") { store.reconnect() }
                    }
                } else if store.loading {
                    ProgressView("Pobieranie postów…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if posts.isEmpty {
                    empty
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    GeometryReader { proxy in
                        // The outer stack already put the entire page inside
                        // the safe content column. Duo propagates its status strip
                        // inset to nested readers too. Do not subtract it again.
                        let width = proxy.size.width
                        let height = max(0, proxy.size.height - 12)
                        ScrollView(.horizontal) {
                            LazyHStack(spacing: 0) {
                                ForEach(posts.reversed()) { post in
                                    PostContent(post: post, detail: false)
                                        .frame(width: width, height: height)
                                        .id(post.id)
                                }
                            }
                            .scrollTargetLayout()
                        }
                        .scrollTargetBehavior(.paging)
                        .scrollIndicators(.hidden)
                        .scrollPosition(id: $pageID, anchor: .center)
                        // Newest is at the right edge. Keep visual coordinates
                        // and accessibility hit testing in the same direction.
                        .defaultScrollAnchor(.trailing)
                        .frame(width: width, height: height)
                        .clipped()
                        .contentMargins(.all, 0, for: .scrollContent)
                    }
                }
            }
        }
        .background(NightBackdrop())
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: friendsOnly) { _, _ in pageID = visible.first?.id }
        .onChange(of: ids, initial: true) { previous, current in
            guard let pageID else { self.pageID = current.first; return }
            guard !current.contains(pageID) else { return }
            // Deletions and access changes can remove the open page.
            let index = previous.firstIndex(of: pageID) ?? 0
            self.pageID = current.isEmpty ? nil : current[min(index, current.count - 1)]
        }
    }

    private func header(_ ids: [String]) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Wordmark().frame(width: 72, height: 18)
                Spacer(minLength: 8)
                if ids.count > 1 {
                    let current = pageID.flatMap { ids.firstIndex(of: $0) } ?? 0
                    Text("\(current + 1)/\(ids.count)").font(.caption.monospacedDigit())
                        .lineLimit(1).foregroundStyle(.secondary)
                        .accessibilityLabel("Post \(current + 1) z \(ids.count)")
                        .accessibilityAdjustableAction { direction in
                            move(to: current + (direction == .increment ? 1 : -1), ids: ids)
                        }
                }
                Button(action: openSearch) {
                    Image(systemName: "magnifyingglass").font(.system(size: 19, weight: .medium))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Szukaj osób")
            }
            HStack(spacing: 6) {
                scopeButton("Dla Ciebie", friends: false)
                scopeButton("Znajomi", friends: true)
                Spacer(minLength: 0)
            }
            .padding(.bottom, 4)
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
        .padding(.horizontal, 12)
    }

    private func scopeButton(_ title: String, friends: Bool) -> some View {
        let on = friendsOnly == friends
        return Button {
            withAnimation(reduceMotion ? nil : .snappy) { friendsOnly = friends }
        } label: {
            Text(title).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).frame(minHeight: 34)
                .foregroundStyle(on ? Color.canvas : Color.textPrimary)
                .background(on ? Color.textPrimary : Color.surface, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func move(to index: Int, ids: [String]) {
        guard ids.indices.contains(index) else { return }
        withAnimation(reduceMotion ? nil : .snappy) { pageID = ids[index] }
    }

    @ViewBuilder private var empty: some View {
        if friendsOnly {
            ContentUnavailableView {
                Label("Brak postów znajomych", systemImage: "person.2")
            } actions: {
                Button("Pokaż wszystkie posty") { friendsOnly = false }
            }
            .buttonStyle(PrimaryButton())
        } else {
            FirstCapture()
        }
    }
}

/// A clearly labelled interactive example, separate from the Firestore timeline.
private struct FirstCapture: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var offset = 0

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 630 && !typeSize.isAccessibilitySize
            let layout = wide ? AnyLayout(HStackLayout(spacing: 28)) : AnyLayout(VStackLayout(spacing: 20))
            ScrollView {
                layout {
                    Photo(url: Bundle.main.url(forResource: "ridge\(offset + 2)", withExtension: "jpg"))
                        .id(offset)
                        .frame(height: max(160, min(470, proxy.size.height - (wide ? 48 : 300))))
                        .overlay(alignment: .bottomLeading) {
                            Text("Przykładowe ujęcie").font(.caption.weight(.medium))
                                .padding(10).glassPanel(radius: 12).padding(14)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 24))
                    VStack(spacing: 16) {
                        HStack(spacing: 6) {
                            ForEach(-2...2, id: \.self) { i in
                                Button { offset = i } label: {
                                    VStack(spacing: 5) {
                                        Photo(url: Bundle.main.url(forResource: "ridge\(i + 2)", withExtension: "jpg"), maxSide: 200)
                                            .aspectRatio(1, contentMode: .fit)
                                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                            .overlay {
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .strokeBorder(i == offset ? Color.white : .clear, lineWidth: 2)
                                            }
                                            .opacity(i == offset ? 1 : 0.6)
                                        Text(i > 0 ? "+\(i)" : i == 0 ? "0" : "\(i)")
                                            .font(.caption.monospacedDigit().weight(.semibold))
                                            .foregroundStyle(i == offset ? Color.white : Color.textSecondary)
                                    }
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                                .accessibilityLabel("Klatka \(i)")
                                .accessibilityAddTraits(i == offset ? .isSelected : [])
                            }
                        }
                        .buttonStyle(.plain)
                        Text("Twoje pierwsze ujęcie").font(.title2.bold())
                        Text("Naciśnij migawkę raz. Zdjęcie zobaczą wszyscy, a cztery sąsiednie klatki możesz pokazać znajomym.")
                            .foregroundStyle(.secondary).font(.subheadline)
                        Button { store.openCamera() } label: {
                            Label("Zrób zdjęcie", systemImage: "camera.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PrimaryButton())
                    }
                    .frame(maxWidth: 380)
                    .multilineTextAlignment(.center)
                }
                .frame(maxWidth: wide ? 950 : 460)
                .padding(18)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
        }
    }
}
