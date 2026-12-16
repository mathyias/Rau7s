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
            .badge(store.people.filter { store.relation(to: $0) == .incoming }.count)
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
            CameraView { main, film, caption, privateFilm in
                try await store.publish(main: main, film: film, caption: caption, privateFilm: privateFilm)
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
    @Environment(\.layoutDirection) private var contentDirection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var friendsOnly: Bool
    @State private var switching = false
    @State private var pageID: String?

    private var visible: [Post] {
        friendsOnly ? store.posts.filter { store.relation(to: $0.author) == .friend } : store.posts
    }

    var body: some View {
        let posts = visible
        let ids = posts.map(\.id)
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
                    // A floating tab bar may leave part of the proposed rectangle
                    // unsafe. Consume only the insets that reach this reader, so a
                    // tab bar already outside this area is never counted twice.
                    let inset = proxy.safeAreaInsets
                    let width = max(0, proxy.size.width - inset.leading - inset.trailing)
                    let height = max(0, proxy.size.height - inset.top - inset.bottom - 12)
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 0) {
                            ForEach(posts) { post in
                                PostContent(post: post, detail: false)
                                    .environment(\.layoutDirection, contentDirection)
                                    .frame(width: width, height: height)
                                    .id(post.id)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.paging)
                    .scrollIndicators(.hidden)
                    .scrollPosition(id: $pageID, anchor: .center)
                    // Swiping right advances. Only page order is reversed.
                    .environment(\.layoutDirection, .rightToLeft)
                    .frame(width: width, height: height)
                    .clipped()
                    .padding(inset)
                }
            }
        }
        .background(Color.canvas)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $switching) {
            if !store.isCloud { AccountSwitcher() }
        }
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
        HStack(spacing: 0) {
            if store.isCloud {
                logo
            } else {
                Button { switching = true } label: {
                    HStack(spacing: 4) {
                        logo
                        Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                    }
                }
                .accessibilityLabel("RAU7S, przełącz profil. Teraz \(store.handle(store.viewer))")
            }
            Spacer(minLength: 4)
            if ids.count > 1 {
                let current = pageID.flatMap { ids.firstIndex(of: $0) } ?? 0
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) {
                        stepButton(-1, current: current, ids: ids)
                        marker(current, count: ids.count)
                        stepButton(1, current: current, ids: ids)
                    }
                    marker(current, count: ids.count)
                }
                .font(.footnote.weight(.medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Post \(current + 1) z \(ids.count)")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: move(to: current + 1, ids: ids)
                    case .decrement: move(to: current - 1, ids: ids)
                    @unknown default: break
                    }
                }
                Spacer(minLength: 4)
            }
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
        .padding(.leading, 16)
        .padding(.trailing, 7)
        .padding(.vertical, 3)
        .frame(maxWidth: 1120)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var logo: some View {
        Wordmark()
            .frame(width: 94, height: 23.5)
            .frame(minHeight: 44)
    }

    private func marker(_ current: Int, count: Int) -> some View {
        Text("\(current + 1) / \(count)")
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .contentTransition(.numericText())
    }

    private func stepButton(_ step: Int, current: Int, ids: [String]) -> some View {
        let enabled = ids.indices.contains(current + step)
        return Button { move(to: current + step, ids: ids) } label: {
            Image(systemName: step > 0 ? "chevron.right" : "chevron.left")
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .disabled(!enabled).opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(step > 0 ? "Następny post" : "Poprzedni post")
    }

    private func move(to index: Int, ids: [String]) {
        guard ids.indices.contains(index) else { return }
        withAnimation(reduceMotion ? nil : .snappy) { pageID = ids[index] }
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
