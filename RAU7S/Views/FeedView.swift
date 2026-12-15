import SwiftUI

enum Route: Hashable {
    case profile(Person)
    case post(String)
    case comments(String)
}

private enum SectionTab: Hashable { case feed, friends, saved, profile }

struct FeedView: View {
    @EnvironmentObject private var store: SocialStore
    @State private var selected = SectionTab.feed
    @State private var homePath: [Route] = []
    @State private var friendsOnly = false
    @State private var timelineID = UUID()

    var body: some View {
        TabView(selection: $selected) {
            NavigationStack(path: $homePath) {
                Timeline(friendsOnly: $friendsOnly)
                    .id(timelineID)
                    .navigationDestination(for: Route.self, destination: destination)
            }
            .tabItem { Label("Główna", systemImage: "house") }
            .tag(SectionTab.feed)

            NavigationStack {
                FriendsView().navigationDestination(for: Route.self, destination: destination)
            }
            .tabItem { Label("Znajomi", systemImage: "person.2") }
            .badge(Person.allCases.filter { store.relation(to: $0) == .incoming }.count)
            .tag(SectionTab.friends)

            NavigationStack {
                SavedView().navigationDestination(for: Route.self, destination: destination)
            }
            .tabItem { Label("Zapisane", systemImage: "bookmark") }
            .tag(SectionTab.saved)

            NavigationStack {
                ProfileView(person: store.viewer)
                    .navigationDestination(for: Route.self, destination: destination)
            }
            .tabItem { Label("Profil", systemImage: "person.crop.circle") }
            .tag(SectionTab.profile)
        }
        .fullScreenCover(isPresented: $store.cameraPresented) {
            CameraView { main, film, caption in
                try store.publish(main: main, film: film, caption: caption)
                friendsOnly = false
                homePath = []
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
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var friendsOnly: Bool
    @State private var switching = false

    private var visible: [Post] {
        friendsOnly ? store.posts.filter { store.relation(to: $0.author) == .friend } : store.posts
    }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 680 && !typeSize.isAccessibilitySize
            let columns = Array(repeating: GridItem(.flexible(), spacing: 28, alignment: .top), count: wide ? 2 : 1)
            ScrollView {
                if visible.isEmpty {
                    empty.padding(.top, 60)
                } else {
                    LazyVGrid(columns: columns, alignment: .center, spacing: 0) {
                        ForEach(visible) { post in
                            VStack(spacing: 0) {
                                PostContent(post: post, detail: false)
                                Divider().padding(.top, 16)
                            }
                        }
                    }
                    .frame(maxWidth: wide ? 1080 : 540)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 16)
                }
            }
            .id(friendsOnly)
            .scrollIndicators(.hidden)
            .safeAreaInset(edge: .top, spacing: 0) { header }
        }
        .background(Color.canvas)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $switching) { AccountSwitcher() }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Button { switching = true } label: {
                HStack(spacing: 7) {
                    Wordmark().frame(width: 105, height: 26.25)
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                }
                .frame(minHeight: 44)
            }
            .accessibilityLabel("RAU7S, przełącz profil. Teraz \(store.handle(store.viewer))")
            Spacer()
            Menu {
                Picker("Wpisy", selection: $friendsOnly) {
                    Text("Wszystkie posty").tag(false)
                    Text("Tylko znajomi").tag(true)
                }
            } label: {
                Image(systemName: friendsOnly ? "person.2.fill" : "line.3.horizontal.decrease")
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(friendsOnly ? "Wpisy znajomych" : "Filtruj posty")
            Button { store.openCamera() } label: {
                Image(systemName: "camera").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Zrób zdjęcie")
        }
        .font(.title2.weight(.regular))
        .buttonStyle(.plain)
        .foregroundStyle(Color.primary)
        .padding(.leading, 17)
        .padding(.trailing, 7)
        .padding(.vertical, 5)
        .frame(maxWidth: 1080)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var empty: some View {
        ContentUnavailableView {
            Label(friendsOnly ? "Brak postów znajomych" : "Pierwsze zdjęcie", systemImage: "photo.on.rectangle")
        } description: {
            Text(friendsOnly ? "W zakładce Znajomi możesz przyjąć zaproszenie." : "Uchwyć chwilę i dodaj ją do swojego profilu.")
        } actions: {
            if friendsOnly {
                Button("Pokaż wszystkie posty") { friendsOnly = false }
            } else {
                Button("Otwórz aparat") { store.openCamera() }
            }
        }
        .buttonStyle(.bordered)
    }
}

private struct SavedView: View {
    @EnvironmentObject private var store: SocialStore

    var body: some View {
        let saved = store.posts.filter { $0.saved(by: store.viewer) }
        Group {
            if saved.isEmpty {
                ContentUnavailableView("Brak zapisanych zdjęć", systemImage: "bookmark",
                    description: Text("Stuknij zakładkę pod zdjęciem, by móc do niego wrócić."))
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 146), spacing: 6)], spacing: 6) {
                        ForEach(saved) { post in
                            NavigationLink(value: Route.post(post.id)) {
                                Photo(url: store.photo(post), maxSide: 600)
                                    .aspectRatio(4/5, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                            .accessibilityLabel("Zdjęcie \(store.name(post.author)), \(post.caption)")
                        }
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: 900)
                    .padding(12)
                }
            }
        }
        .navigationTitle("Zapisane")
        .background(Color.canvas)
    }
}
