import SwiftUI

enum Route: Hashable {
    case profile(Person)
    case post(String)
    case comments(String)
    case saved
}

private enum SectionTab: Hashable { case feed, discover, messages, profile }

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

    var body: some View {
        GeometryReader { proxy in
            let side = FeedLayout.sideControls(proxy.size, trailingInset: proxy.safeAreaInsets.trailing)
            // Duo reserves a vertical system strip. Share that space below
            // the status area instead of subtracting a second strip from the feed.
            let clearance = side ? proxy.safeAreaInsets.trailing : 0
            let expansion = clearance >= 60 ? min(60, clearance - 12) : 0
            let layout = side ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                ZStack {
                    NavigationStack(path: $homePath) {
                        Timeline(friendsOnly: $friendsOnly, pageID: $activeID, openSearch: { selected = .discover })
                            .id(timelineID)
                            .navigationDestination(for: Route.self, destination: destination)
                    }
                    .sectionVisible(selected == .feed)
                    NavigationStack(path: $discoverPath) {
                        FriendsView().navigationDestination(for: Route.self, destination: destination)
                    }
                    .sectionVisible(selected == .discover)
                    NavigationStack(path: $messagesPath) {
                        MessagesView().navigationDestination(for: Route.self, destination: destination)
                    }
                    .sectionVisible(selected == .messages)
                    NavigationStack(path: $profilePath) {
                        ProfileView(person: store.viewer)
                            .navigationDestination(for: Route.self, destination: destination)
                    }
                    .sectionVisible(selected == .profile)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                if side {
                    GeometryReader { rail in
                        let top = statusClearance(rail, shared: expansion > 0)
                        controls(side: true, height: max(0, rail.size.height - top))
                            .padding(.top, top)
                    }
                    .frame(width: 60)
                } else {
                    controls(side: false, height: proxy.size.height)
                }
            }
            .padding(.trailing, -expansion)
            .background(Color.canvas.ignoresSafeArea())
        }
        .tint(Color.volt)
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

    private func statusClearance(_ rail: GeometryProxy, shared: Bool) -> CGFloat {
        guard shared else { return 0 }
        let fallback = rail.size.height * 0.24
        #if DUO_SDK
        if #available(iOS 27.1, *) {
            let regions = rail.reservedRegions(kind: .occlusion, options: .includeInactive)
            let bottom = regions.filter { $0.isActive && $0.frame.maxX > 0 && $0.frame.minX < rail.size.width }
                .map { $0.frame.maxY + 10 }.max() ?? 0
            return max(fallback, bottom)
        }
        #endif
        return fallback
    }

    private func controls(side: Bool, height: CGFloat) -> some View {
        let group = side ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        let requests = store.people.filter { store.relation(to: $0) == .incoming }.count
        let post = activeID.flatMap { store.library.post($0) }
        let stack = group {
            if side {
                Spacer(minLength: 0)
                VStack(spacing: 6) {
                    create
                    if selected == .feed, homePath.isEmpty, let post {
                        let liked = post.liked(by: store.viewer)
                        Button { store.toggleLike(post.id) } label: {
                            Image(systemName: liked ? "heart.fill" : "heart")
                                .foregroundStyle(liked ? Color.pink : .white)
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(liked ? "Cofnij polubienie" : "Polub")
                        .accessibilityIdentifier("rail-like")
                    }
                }
                .padding(3).glassPanel(radius: 26)
                Spacer(minLength: 8)
            }
            if side {
                group {
                    tab(.feed, "Główna", "house", labeled: false)
                    tab(.discover, "Odkrywaj", "magnifyingglass", count: requests, labeled: false)
                    tab(.messages, "Wiadomości", "bubble.left", labeled: false)
                    tab(.profile, "Profil", "person", labeled: false)
                }
                .padding(3).glassPanel(radius: 26)
            } else {
                // Phone and tablet bottom bar: five equal slots, the camera in the middle.
                group {
                    tab(.feed, "Feed", "house", labeled: true)
                    tab(.discover, "Odkrywaj", "magnifyingglass", count: requests, labeled: true)
                    create.frame(maxWidth: .infinity)
                    tab(.messages, "Wiadomości", "bubble.left", labeled: true)
                    tab(.profile, "Profil", "person", labeled: true)
                }
            }
        }
        .font(.system(size: 20, weight: .medium))
        .buttonStyle(.plain)
        .padding(.horizontal, side ? 5 : 8)
        .padding(.vertical, 6)
        return Group {
            if side && height < 328 {
                ScrollView { stack }
                    .scrollIndicators(.hidden)
            } else {
                stack
            }
        }
        .frame(width: side ? 60 : nil, height: side ? height : 64)
        .frame(maxWidth: side ? 60 : .infinity)
        .background {
            if !side {
                // A solid bar that continues under the home indicator.
                Color.surface.ignoresSafeArea(edges: .bottom)
                    .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 0.5) }
            }
        }
    }

    private var create: some View {
        Button { store.openCamera() } label: {
            Image(systemName: "plus").font(.title2.weight(.semibold))
                .frame(width: 44, height: 44).foregroundStyle(Color.canvas)
                .background(Color.volt, in: Circle())
                .contentShape(Circle())
        }
        .accessibilityLabel("Utwórz")
        .accessibilityIdentifier("create-post")
    }

    private func tab(_ tab: SectionTab, _ title: String, _ symbol: String, count: Int = 0,
                     labeled: Bool) -> some View {
        let active = selected == tab
        return Button {
            if active {
                switch tab {
                case .feed: homePath = []
                case .discover: discoverPath = []
                case .messages: messagesPath = []
                case .profile: profilePath = []
                }
            }
            selected = tab
        } label: {
            VStack(spacing: 2) {
                Group {
                    if tab == .profile {
                        Avatar(person: store.viewer, size: labeled ? 26 : 31)
                    } else {
                        Image(systemName: active && tab != .discover ? symbol + ".fill" : symbol)
                    }
                }
                .frame(width: 44, height: labeled ? 30 : 44)
                .background(active && !labeled ? Color.volt.opacity(0.16) : .clear, in: Circle())
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        Text("\(count)").font(.caption2.bold()).padding(4)
                            .foregroundStyle(Color.canvas).background(Color.volt, in: Circle())
                    }
                }
                if labeled {
                    Text(title).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .frame(maxWidth: labeled ? .infinity : 44, minHeight: 44)
            .contentShape(Rectangle())
            .foregroundStyle(active ? Color.volt : (labeled ? Color.textSecondary : .white))
        }
        .accessibilityLabel(title)
        .accessibilityIdentifier("navigation-\(tab)")
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    @ViewBuilder private func destination(_ route: Route) -> some View {
        switch route {
        case .profile(let person): ProfileView(person: person)
        case .post(let id): PostDetail(id: id, jumpToComments: false)
        case .comments(let id): PostDetail(id: id, jumpToComments: true)
        case .saved: SavedView()
        }
    }
}

private extension View {
    func sectionVisible(_ active: Bool) -> some View {
        opacity(active ? 1 : 0).allowsHitTesting(active).accessibilityHidden(!active)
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
                if viewport.size.height >= 530 && !store.loading && store.syncError == nil {
                    authors(posts)
                }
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
        ZStack {
            HStack {
                Wordmark().frame(width: 72, height: 18)
                Spacer()
                Button(action: openSearch) {
                    Image(systemName: "magnifyingglass").font(.system(size: 19, weight: .medium))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Szukaj osób")
                if ids.count > 1 {
                    let current = pageID.flatMap { ids.firstIndex(of: $0) } ?? 0
                    Text("\(current + 1)/\(ids.count)").font(.caption.monospacedDigit())
                        .lineLimit(1).foregroundStyle(.secondary)
                        .accessibilityLabel("Post \(current + 1) z \(ids.count)")
                        .accessibilityAdjustableAction { direction in
                            move(to: current + (direction == .increment ? 1 : -1), ids: ids)
                        }
                }
            }
            Menu {
                Picker("Wpisy", selection: $friendsOnly) {
                    Text("Dla Ciebie").tag(false)
                    Text("Znajomi").tag(true)
                }
            } label: {
                HStack(spacing: 5) {
                    Text(friendsOnly ? "Znajomi" : "Dla Ciebie").font(.headline)
                    Image(systemName: "chevron.down").font(.caption.bold())
                }
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
        .padding(.horizontal, 12)
    }

    private func authors(_ posts: [Post]) -> some View {
        var seen = Set<Person>()
        let authors = posts.filter { $0.author != store.viewer && seen.insert($0.author).inserted }
        return ScrollView(.horizontal) {
            LazyHStack(spacing: 12) {
                Button { store.openCamera() } label: {
                    portrait(store.viewer, title: "Dodaj", create: true)
                }
                .accessibilityLabel("Dodaj zdjęcie")
                .accessibilityIdentifier("add-photo")
                ForEach(authors) { post in
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy) { pageID = post.id }
                    } label: {
                        portrait(post.author, title: String(store.handle(post.author).dropFirst()), create: false)
                    }
                    .accessibilityLabel("Najnowszy post \(store.handle(post.author))")
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
        }
        .scrollIndicators(.hidden)
        .frame(height: 84)

    }

    private func portrait(_ person: Person, title: String, create: Bool) -> some View {
        VStack(spacing: 5) {
            Avatar(person: person, size: 48)
                .padding(3)
                .overlay {
                    Circle().strokeBorder(create ? Color.hairline : Color.volt, lineWidth: 1.5)
                }
                .overlay(alignment: .bottomTrailing) {
                    if create {
                        Image(systemName: "plus").font(.caption.bold()).frame(width: 20, height: 20)
                            .foregroundStyle(Color.canvas).background(Color.volt, in: Circle())
                    }
                }
            Text(title).font(.caption).lineLimit(1)
        }
        .frame(width: 64)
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
            .buttonStyle(VoltButton())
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
                        HStack(spacing: 4) {
                            ForEach(-2...2, id: \.self) { i in
                                Button { offset = i } label: {
                                    Text(i > 0 ? "+\(i)" : "\(i)")
                                        .font(.subheadline.monospacedDigit().weight(.medium))
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .foregroundStyle(i == offset ? Color.canvas : .white)
                                        .background(i == offset ? Color.volt : .clear, in: Capsule())
                                }
                                .accessibilityLabel("Klatka \(i)")
                                .accessibilityAddTraits(i == offset ? .isSelected : [])
                            }
                        }
                        .buttonStyle(.plain)
                        .glassPanel()
                        Text("Twoje pierwsze ujęcie").font(.title2.bold())
                        Text("Naciśnij migawkę raz. Zdjęcie zobaczą wszyscy, a cztery sąsiednie klatki możesz pokazać znajomym.")
                            .foregroundStyle(.secondary).font(.subheadline)
                        Button { store.openCamera() } label: {
                            Label("Zrób zdjęcie", systemImage: "camera.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(VoltButton())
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
        .background(NightBackdrop())
    }
}
