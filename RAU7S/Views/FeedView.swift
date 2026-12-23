import SwiftUI
import UIKit

enum Route: Hashable {
    case profile(Person)
    case post(String)
    /// A post as it stands in the feed, with the others of the same person under it: opened from a grid of pictures.
    case card(String)
    /// Films on the whole screen, beginning with this one.
    case films(String)
    case comments(String)
    case chat(Person)
    case newMessage
}

/// Whether the feed is being scrolled. Read by the pages when they want to start work: a page that only passes by
/// during a swipe starts nothing, one that the feed comes to rest on starts it at once. It is a plain object that
/// never changes identity, so reading it does not draw the pages again when the feed starts or stops.
final class FeedMotion {
    var moving = false
}

private struct FeedMotionKey: EnvironmentKey {
    static let defaultValue = FeedMotion()
}

extension EnvironmentValues {
    var feedMotion: FeedMotion {
        get { self[FeedMotionKey.self] }
        set { self[FeedMotionKey.self] = newValue }
    }
}

private enum SectionTab: Hashable { case feed, discover, create, messages, profile }

/// The picture of the account, round and small, for the profile item of the tab bar: one plain, one with a ring
/// for when the tab is chosen. Drawn in its own colours, because the tab bar would tint a template image.
private struct ProfileTabIcon {
    let plain: UIImage
    let ring: UIImage

    init?(data: Data) {
        guard let source = UIImage(data: data), source.size.width > 0, source.size.height > 0 else { return nil }
        func draw(ringed: Bool) -> UIImage {
            let side: CGFloat = 28
            let format = UIGraphicsImageRendererFormat()
            format.scale = 3
            let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
                let bounds = CGRect(x: 0, y: 0, width: side, height: side)
                let inner = ringed ? bounds.insetBy(dx: 2.5, dy: 2.5) : bounds
                UIBezierPath(ovalIn: inner).addClip()
                // The picture fills the circle, centred.
                let scale = max(inner.width / source.size.width, inner.height / source.size.height)
                let drawn = CGSize(width: source.size.width * scale, height: source.size.height * scale)
                source.draw(in: CGRect(x: inner.midX - drawn.width / 2, y: inner.midY - drawn.height / 2,
                                       width: drawn.width, height: drawn.height))
            }
            guard ringed else { return image.withRenderingMode(.alwaysOriginal) }
            let withRing = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
                image.draw(at: .zero)
                UIColor(Color.brand).setStroke()
                let ring = UIBezierPath(ovalIn: CGRect(x: 1, y: 1, width: side - 2, height: side - 2))
                ring.lineWidth = 2
                ring.stroke()
            }
            return withRing.withRenderingMode(.alwaysOriginal)
        }
        plain = draw(ringed: false)
        ring = draw(ringed: true)
    }
}

struct FeedView: View {
    @EnvironmentObject private var store: SocialStore
    @State private var selected = SectionTab.feed
    @State private var profileIcon: ProfileTabIcon?
    @State private var homePath: [Route] = []
    @State private var friendsOnly = false
    @State private var timelineID = UUID()
    @ObservedObject private var push = PushCenter.shared
    @AppStorage("pushAsked") private var pushAsked = false
    @State private var askingPush = false

    /// Counts the taps on the house while the feed is already open: the feed goes back to the newest post and refreshes.
    @State private var homeTaps = 0
    @State private var discoverPath: [Route] = []
    @State private var messagesPath: [Route] = []
    @State private var profilePath: [Route] = []

    private var tabSelection: Binding<SectionTab> {
        Binding(get: { selected }, set: { new in
            // The middle item is an action, not a place: it opens the camera and leaves the tab as it was.
            if new == .create { store.openCamera(); return }
            // The house tapped while the feed is the open tab: one tap takes it back to the newest post and fetches
            // new ones, from a post opened out of the feed as well.
            if new == .feed && selected == .feed {
                homePath = []
                homeTaps += 1
                return
            }
            selected = new
        })
    }

    var body: some View {
        let requests = store.people.filter { store.relation(to: $0) == .incoming }.count
        // The system tab bar: the system places it, keeps it clear of the home indicator and of the
        // Duo status strip, and adapts it to the fold, so nothing is measured or drawn by hand here.
        TabView(selection: tabSelection) {
            NavigationStack(path: $homePath) {
                Timeline(friendsOnly: $friendsOnly, homeTaps: homeTaps)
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
            .badge(store.unreadMessages)
            .tag(SectionTab.messages)

            NavigationStack(path: $profilePath) {
                ProfileView(person: store.viewer)
                    .navigationDestination(for: Route.self, destination: destination)
            }
            .tabItem {
                if let profileIcon {
                    Label { Text("Profil") } icon: { Image(uiImage: selected == .profile ? profileIcon.ring : profileIcon.plain) }
                } else {
                    Label("Profil", systemImage: "person")
                }
            }
            .badge(store.notifications.unreadCount)
            .tag(SectionTab.profile)
        }
        // The profile item shows the picture of the account when it has one.
        .task(id: store.avatar(store.viewer)) {
            guard let url = store.avatar(store.viewer), let data = try? await MediaLoader.data(url) else {
                profileIcon = nil
                return
            }
            profileIcon = ProfileTabIcon(data: data)
        }
        .tint(Color.ink)
        .background(Color.canvas.ignoresSafeArea())
        .fullScreenCover(isPresented: $store.cameraPresented) {
            CameraView { photo in
                // Publishing continues in the background: the camera closes at once and the feed stays usable.
                store.startPublish(photo)
                friendsOnly = false
                homePath = []
                selected = .feed
            }
        }
        .onChange(of: store.cameraPresented) { _, open in
            if open { MusicPlayer.shared.stop() }
            FilmStage.shared.cover(open)
        }
        .onChange(of: store.lastPublished) { _, id in
            guard id != nil else { return }
            // The new post waits at the start of the feed. Whoever is in the middle of something else by now (writing a
            // message, reading comments) is left where they are.
            friendsOnly = false
            timelineID = UUID()
        }

        .modifier(SocialError())
        .background {
            // Its own anchor view, so it never competes with the error alert of SocialError.
            Color.clear.alert("Zgłoszenie wysłane", isPresented: Binding(
                get: { store.notice != nil }, set: { if !$0 { store.notice = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: { Text(store.notice ?? "") }
        }
        // A tagged @handle anywhere in the app opens that person's profile in the tab being used.
        .environment(\.openURL, OpenURLAction { url in
            if url.scheme == "rauls", url.host == "t" {
                store.pendingSearch = Tags.markerString + url.lastPathComponent
                discoverPath = []
                selected = .discover
                return .handled
            }
            guard url.scheme == "rauls", url.host == "u",
                  let person = store.person(handle: url.lastPathComponent) else { return .handled }
            switch selected {
            case .feed: homePath.append(.profile(person))
            case .discover: discoverPath.append(.profile(person))
            case .messages: messagesPath.append(.profile(person))
            default: profilePath.append(.profile(person))
            }
            return .handled
        })
        #if DEBUG
        .task { await tour() }
        #endif
        .task {
            await push.start()
            guard !pushAsked, push.status == .notDetermined else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { askingPush = true }
        }
        .alert("Włączyć powiadomienia?", isPresented: $askingPush) {
            Button("Włącz") {
                pushAsked = true
                Task { await push.enable() }
            }
            Button("Nie teraz", role: .cancel) { pushAsked = true }
        } message: {
            Text("Dostaniesz wiadomość, gdy ktoś do Ciebie napisze, zaprosi Cię, skomentuje lub polubi Twoje zdjęcie. Zmienisz to w Ustawieniach.")
        }
        .onChange(of: push.target, initial: true) { _, target in
            guard let target else { return }
            push.target = nil
            Task {
                // A tap can start the app: the page of a post closes itself when the post is not there, so it waits
                // for the posts, and for one that has only just been published.
                for _ in 0..<150 where store.loading { try? await Task.sleep(for: .milliseconds(100)) }
                if let id = target.post {
                    for _ in 0..<30 where store.library.post(id) == nil { try? await Task.sleep(for: .milliseconds(100)) }
                }
                open(target)
            }
        }
        .onChange(of: store.unreadMessages, initial: true) { _, count in push.setBadge(count) }
    }

    #if DEBUG
    private func tour() async {
        guard let screen = ScreenTour.screen else { return }
        for _ in 0..<60 where store.loading { try? await Task.sleep(for: .milliseconds(250)) }
        let busiest = store.posts.max { $0.commentsCount < $1.commentsCount }
        let friend = store.people.first { store.relation(to: $0) == .friend }
            ?? store.posts.first { $0.author != store.viewer }?.author
        switch screen {
        case "song":
            try? await Task.sleep(for: .seconds(1))
            if let post = store.posts.first, let song = SongBook.all.first {
                MusicPlayer.shared.play(song, from: song.start, for: post.id)
            }
        case "films": if let post = store.posts.first { homePath = [.films(post.id)] }
        case "card": if let post = store.posts.first { homePath = [.card(post.id)] }
        case "post", "locked": if let busiest { homePath = [.post(busiest.id)] }
        case "comments": if let busiest { homePath = [.comments(busiest.id)] }
        case "discover": selected = .discover
        case "tags":
            store.pendingSearch = Tags.markerString
            selected = .discover
        case "messages": selected = .messages
        case "newmessage":
            selected = .messages
            messagesPath = [.newMessage]
        case "chat":
            selected = .messages
            if let person = store.messaging.conversations.first?.other ?? friend { messagesPath = [.chat(person)] }
        case "profile", "frames": selected = .profile
        case "person":
            selected = .discover
            if let friend { discoverPath = [.profile(friend)] }
        case let name where name.hasPrefix("camera") || name.hasPrefix("film-") || name.hasPrefix("studio"): store.openCamera()
        default: break
        }
    }
    #endif

    /// A tapped notification opens the matching place on top of the tab it belongs to.
    private func open(_ target: PushTarget) {
        let person = target.from.map { Person(rawValue: $0) }
        switch target.type {
        case "message", "request":
            guard let person else { return }
            selected = .messages
            messagesPath = [.chat(person)]
        case "invite", "accepted":
            guard let person else { return }
            selected = .discover
            discoverPath = [.profile(person)]
        case "comment", "reply":
            guard let post = target.post else { return }
            selected = .feed
            homePath = [.comments(post)]
        case "moment":
            if !store.cameraPresented { store.openCamera() }
        case "like", "mention", "stamp", "joint", "joined":
            guard let post = target.post else { return }
            selected = .feed
            homePath = [.post(post)]
        default:
            break
        }
    }

    @ViewBuilder private func destination(_ route: Route) -> some View {
        switch route {
        case .profile(let person): ProfileView(person: person)
        case .post(let id): PostDetail(id: id, jumpToComments: false)
        case .card(let id): PostCardPage(id: id)
        case .films(let id): FilmsView(start: id)
        case .comments(let id): PostDetail(id: id, jumpToComments: true)
        case .chat(let person): ChatView(person: person)
        case .newMessage: NewMessageView()
        }
    }
}


private struct Timeline: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var friendsOnly: Bool
    let homeTaps: Int
    @Environment(\.scenePhase) private var scene
    @Environment(\.horizontalSizeClass) private var horizontalClass
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Where the feed rests. Not watched here: a scroll changes it all the time and must not draw the feed again.
    @State private var focus = FeedFocus()
    /// The first post of the feed as it was last fetched. Posts published since wait until the feed is refreshed (or
    /// has only just been opened), so that nothing moves under the eyes of whoever is looking at it.
    @State private var head: String?
    @State private var opened = Date()
    /// How many of the newest posts are in the feed.
    @State private var shown = Timeline.batch
    @State private var loadingMore = false
    @State private var refreshing = false
    @State private var fetchingQuietly = false
    @State private var notice: String?
    /// Counted up to take the feed back to its newest post.
    @State private var rises = 0
    /// Counted up to put the cursor in the comment field beside the feed.
    @State private var writes = 0
    /// Today's moment of the day instead of the whole feed.
    @State private var momentOnly = false

    static let batch = 10

    private var visible: [Post] {
        if momentOnly { return store.momentPosts }
        return friendsOnly ? store.feedPosts.filter { store.relation(to: $0.author) == .friend } : store.feedPosts
    }

    /// What the feed is made of: everything from the head on.
    private var listed: [Post] {
        let list = visible
        guard let head, let first = list.firstIndex(where: { $0.id == head }) else { return list }
        return Array(list[first...])
    }

    var body: some View {
        let all = listed
        let posts = Array(all.prefix(shown))
        let ids = posts.map(\.id)
        GeometryReader { proxy in
            let side = prefersTrailingControls(proxy.safeAreaInsets, size: proxy.size)
            let layout = FeedLayout(size: proxy.size, regular: horizontalClass == .regular, accessibility: typeSize.isAccessibilitySize)
            let wide = layout.split && !posts.isEmpty
            HStack(spacing: 0) {
                page(posts, more: all.count > posts.count, side: side, wide: wide, size: proxy.size, topInset: proxy.safeAreaInsets.top)
                    .frame(maxWidth: .infinity)
                    // Writing a comment beside the feed must not push the feed about.
                    .ignoresSafeArea(wide ? .keyboard : [], edges: .bottom)
                if wide {
                    // Unfolded: the conversation about the post the feed rests on stands beside it.
                    Rectangle().fill(Color.hairline).frame(width: 1).ignoresSafeArea(.container, edges: .vertical)
                    ConversationPane(focus: focus, writes: writes).frame(width: layout.panel)
                }
            }
        }
        .overlay(alignment: .bottomTrailing) { sideLogo }
        .background(Color.canvas.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: friendsOnly) { _, _ in startOver() }
        .onChange(of: momentOnly) { _, _ in startOver() }
        .onChange(of: scene) { _, new in if new == .active { opened = Date() } }
        .onAppear {
            focus.onChange = { prefetch(around: $0) }
            focus.settle()
        }
        .onDisappear { focus.leave() }
        .onChange(of: homeTaps) { goHome() }
        .onChange(of: visible.first?.id, initial: true) { _, newest in
            guard let newest, newest != head else { return }
            // The posts kept on the phone come first and those from the server a moment later: right after the feed is
            // opened they are simply put in. Later on they wait for a refresh.
            if head == nil || (focus.index == 0 && !focus.motion.moving && Date().timeIntervalSince(opened) < 8) {
                head = newest
            }
        }
        .onChange(of: ids, initial: true) { _, current in
            focus.order = current
            focus.settle()
            prefetch(around: focus.index)
        }
        #if DEBUG
        .task {
            guard ScreenTour.screen == "swipe" else { return }
            for _ in 0..<60 where store.loading { try? await Task.sleep(for: .milliseconds(250)) }
            try? await Task.sleep(for: .seconds(3))
            await focus.probe()
        }
        #endif
    }

    @ViewBuilder private func page(_ posts: [Post], more: Bool, side: Bool, wide: Bool, size: CGSize, topInset: CGFloat) -> some View {
        Group {
            if let error = store.syncError {
                ContentUnavailableView {
                    Label("Nie udało się pobrać postów", systemImage: "icloud.slash")
                } description: {
                    Text(error)
                } actions: {
                    Button("Połącz ponownie") { store.reconnect() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.loading {
                FeedSkeleton()
            } else if posts.isEmpty {
                empty.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { proxy in
                    ScrollViewReader { reader in
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                Color.clear.frame(height: refreshing ? 62 : 0).id("start")
                                PostRows(posts: posts, focus: focus, width: proxy.size.width, room: size.height, wide: wide) { post in
                                    focus.settle()
                                    writes += 1
                                    if focus.current != post { reader.scrollTo(post, anchor: .top) }
                                }
                                foot(more: more)
                            }
                            #if DEBUG
                            .background { ScrollFinder(focus: focus) }
                            #endif
                        }
                        .scrollIndicators(.hidden)
                        .modifier(FeedTracking(focus: focus) { refresh() })
                        .overlay(alignment: .top) { PullHint(pull: focus.pull, refreshing: refreshing) }
                        .onChange(of: rises) {
                            // From far away only the last posts are run through: building all of them on the way would stumble.
                            if focus.index > 3, posts.count > 2 { reader.scrollTo(posts[2].id, anchor: .top) }
                            withAnimation(reduceMotion ? nil : .snappy(duration: 0.4)) { reader.scrollTo("start", anchor: .top) }
                        }
                    }
                }
            }
        }
        .softHeader { header(side: side, topInset: topInset) }
    }

    /// Under the last post: the loader while the next ones come, or the sign that this was all.
    private func foot(more: Bool) -> some View {
        VStack(spacing: 12) {
            if more {
                RaulsLoader(size: 46, glass: true)
                    .onAppear { loadMore() }
            } else {
                Wordmark().frame(width: 72, height: 18).foregroundStyle(Color.textSecondary)
                Text("Jesteś na bieżąco").font(.subheadline.weight(.semibold))
                Text("To wszystkie posty.").font(.footnote).foregroundStyle(Color.textSecondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    private func startOver() {
        shown = Timeline.batch
        head = visible.first?.id
        rises += 1
    }

    /// The house tapped again: first the feed runs back to its newest post, and only then new ones are fetched.
    private func goHome() {
        rises += 1
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            refresh(showIcon: false)
        }
    }

    /// Stands upright in the system column, just above the tab menu. It is anchored to the menu rather than to
    /// the top, so a media player or call in the strip above (which makes the strip taller) never runs into it.
    private var sideLogo: some View {
        GeometryReader { g in
            let inset = g.safeAreaInsets.trailing
            if prefersTrailingControls(g.safeAreaInsets, size: g.size) && inset >= 40 {
                // Standing on a capsule of glass like the menu's.
                Wordmark()
                    .frame(width: 72, height: 18)
                    .rotationEffect(.degrees(-90))
                    .frame(width: 18, height: 72)
                    .foregroundStyle(Color.textPrimary)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .liquidGlass(Capsule())
                    .position(x: g.size.width + inset * 0.41, y: g.size.height * 0.60 - 64)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// On Duo the wordmark leaves the top (which is cramped) and stands above the system menu.
    private func header(side: Bool, topInset: CGFloat) -> some View {
        HStack(spacing: 10) {
            if !side { Wordmark().frame(width: 72, height: 18).padding(.trailing, 4) }
            GlassTabs(items: [.init(value: false, title: "Dla Ciebie"), .init(value: true, title: "Znajomi")],
                      selected: momentOnly ? nil : friendsOnly) { new in
                momentOnly = false
                friendsOnly = new
            }
            momentButton
            Spacer(minLength: 0)
            HeaderIsland(store: store, notice: notice)
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
        .padding(.horizontal, 14)
        .padding(.top, topInset < 8 ? 14 : 2).padding(.bottom, 8)
    }

    /// Pull the feed down and let go: the newest posts are fetched from the server right away. `showIcon` is false for
    /// the house tapped in the menu: then only the short note says what came of it.
    private func refresh(showIcon: Bool = true) {
        guard !refreshing, !fetchingQuietly else { return }
        if showIcon { withAnimation(.snappy) { refreshing = true } } else { fetchingQuietly = true }
        Task {
            let ok = await store.refreshFeed()
            let newest = visible.first?.id
            let fresh = ok && newest != nil && newest != head
            withAnimation(.snappy) {
                refreshing = false
                if fresh { head = newest }
                notice = fresh ? String(localized: "Nowe posty") : ok ? String(localized: "Zaktualizowano") : String(localized: "Brak połączenia")
            }
            fetchingQuietly = false
            if fresh { rises += 1 }
            focus.settle()
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(.snappy) { notice = nil }
        }
    }

    /// The feed shows a batch of posts and adds the next one at its end, with a short turn of the loader in between: fewer
    /// posts are kept and drawn at a time, and their pictures are not all asked for at once.
    private func loadMore() {
        guard !loadingMore else { return }
        loadingMore = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            shown = min(listed.count, shown + Timeline.batch)
            loadingMore = false
        }
    }

    /// Pictures a few posts either side of the one in view are fetched ahead of the scroll.
    private func prefetch(around index: Int) {
        let list = listed
        guard list.indices.contains(index) else { return }
        let near = max(0, index - 1)...min(list.count - 1, index + 2)
        let far = max(0, index - 3)...min(list.count - 1, index + 6)
        MediaLoader.prefetch(list[near].compactMap { store.photo($0) })
        // The film the feed stops on is fetched by itself; the next one is fetched ahead, and no more of them.
        if list.indices.contains(index + 1), let film = store.filmFile(list[index + 1]) {
            Task {
                try? await Task.sleep(for: .seconds(1))
                if focus.index == index, !focus.motion.moving { MediaLoader.prefetch([film]) }
            }
        }
        MediaLoader.prefetch(far.filter { !near.contains($0) }.compactMap { store.preview(list[$0]) })
    }

    /// The moment of the day has its own button from the signal on, for as long as there is something to see or to add.
    @ViewBuilder private var momentButton: some View {
        if momentOnly || DailyMoment.end(ifOnAt: Date()) != nil || !store.momentPosts.isEmpty {
            Button {
                withAnimation(reduceMotion ? nil : .snappy) { momentOnly.toggle() }
            } label: {
                Image(systemName: "sun.max.fill").font(.subheadline.weight(.semibold))
                    .frame(width: 40, height: 40)
                    .foregroundStyle(momentOnly ? Color.brand : Color.textPrimary)
                    .liquidGlass(Circle(), interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Moment dnia")
            .accessibilityAddTraits(momentOnly ? .isSelected : [])
        }
    }

    @ViewBuilder private var empty: some View {
        if momentOnly {
            ContentUnavailableView {
                Label("Moment dnia", systemImage: "sun.max")
            } description: {
                Text("Raz dziennie wszyscy dostają sygnał w tej samej chwili. Zrób zdjęcie i zobacz, co robią znajomi.")
            } actions: {
                Button("Zrób zdjęcie") { store.openCamera() }
            }
            .buttonStyle(PrimaryButton())
        } else if friendsOnly {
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

/// Posts one under another, as the feed and the page of a post from a profile show them.
struct PostRows: View {
    @EnvironmentObject private var store: SocialStore
    let posts: [Post]
    let focus: FeedFocus
    let width: CGFloat
    /// The height of the screen the posts are read on.
    let room: CGFloat
    var wide = false
    /// The speech bubble was tapped where the conversation stands beside the posts.
    var onTalk: ((String) -> Void)?

    var body: some View {
        // Four to five, as the pictures are taken, but never so high that the person above and the picture do not fit on
        // the screen together: the folded Duo is nearly as wide as it is high.
        let picture = width - (wide ? 32 : 0)
        let media = max(240, min(picture * 1.25, room - (wide ? 172 : 118)))
        ForEach(posts) { post in
            PostContent(post: post, style: .feed, media: media, answer: store.library.answer(to: post), key: focus.key,
                        rounded: wide, talk: !wide, seen: { focus.see(post.id, $0) },
                        onTalk: wide ? { onTalk?(post.id) } : nil)
                .equatable()
                .environment(\.feedMotion, focus.motion)
                .id(post.id)
        }
    }
}

/// Beside the unfolded feed: the conversation about the post the feed rests on.
private struct ConversationPane: View {
    @EnvironmentObject private var store: SocialStore
    @ObservedObject var focus: FeedFocus
    let writes: Int

    var body: some View {
        ZStack {
            if let id = focus.current, let post = store.library.post(id) {
                DiscussionPanel(post: post, focusTick: writes) { EmptyView() }
                    .id(id)
                    .transition(.opacity)
                    .task {
                        store.showComments(id)
                    }
                    .onDisappear { store.hideComments(id) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeOut(duration: 0.2), value: focus.current)
    }
}

/// Films one under another, each on the whole screen: the one that was tapped first, then all the others from the newest.
struct FilmsView: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss
    let start: String
    @State private var focus = FeedFocus()
    @State private var writes = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Kept as it was on opening, so that nothing moves while somebody watches.
    @State private var ids: [String] = []

    var body: some View {
        GeometryReader { proxy in
            // Unfolded: the films on the left and the conversation about each beside it, as in the feed.
            let wide = proxy.size.width >= 630 && !typeSize.isAccessibilitySize
            let panel = wide ? min(400, proxy.size.width * 0.4) : 0
            let safe = proxy.safeAreaInsets
            let insets = EdgeInsets(top: safe.top, leading: safe.leading, bottom: safe.bottom, trailing: wide ? 0 : safe.trailing)
            let size = CGSize(width: proxy.size.width - panel + insets.leading + insets.trailing,
                              height: proxy.size.height + insets.top + insets.bottom)
            HStack(spacing: 0) {
                films(size, insets, wide: wide)
                    .frame(width: size.width - insets.leading - insets.trailing)
                if wide { ConversationPane(focus: focus, writes: writes).frame(width: panel) }
            }
        }
        .environment(\.colorScheme, .dark)
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .onAppear {
            if ids.isEmpty {
                ids = [start] + store.feedPosts.filter { $0.film != nil && $0.id != start }.map(\.id)
                focus.order = ids
                focus.onChange = { place in
                    guard ids.indices.contains(place + 1), let next = store.library.post(ids[place + 1]) else { return }
                    MediaLoader.prefetch([store.photo(next), store.filmFile(next)].compactMap { $0 })
                }
            }
            focus.settle()
        }
        .onDisappear { focus.leave() }
        .onChange(of: store.library.post(start) == nil) { _, gone in if gone { dismiss() } }
    }

    private func films(_ size: CGSize, _ insets: EdgeInsets, wide: Bool) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(ids.compactMap { store.library.post($0) }) { post in
                    PostContent(post: post, style: .film, media: size.height, answer: store.library.answer(to: post),
                                key: focus.key, insets: insets,
                                seen: { focus.see(post.id, $0) }, onTalk: wide ? { writes += 1 } : nil)
                        .equatable()
                        .environment(\.feedMotion, focus.motion)
                        .id(post.id)
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.paging)
        .modifier(FeedTracking(focus: focus))
        .ignoresSafeArea()
    }
}

/// A clearly labelled interactive example, separate from the Firestore timeline.
private struct FirstCapture: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var playing = false

    private func sample(_ index: Int) -> URL? { Bundle.main.url(forResource: "ridge\(index)", withExtension: "jpg") }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 630 && !typeSize.isAccessibilitySize
            let layout = wide ? AnyLayout(HStackLayout(spacing: 28)) : AnyLayout(VStackLayout(spacing: 20))
            ScrollView {
                layout {
                    Photo(url: sample(2))
                        .overlay {
                            if playing {
                                MomentPlayer(frames: [0, 1, 3, 4].compactMap(sample), main: sample(2), fill: true) { playing = false }
                            }
                        }
                        .onTapGesture { playing = true }
                        .holdToPlay { playing = true } ended: { playing = false }
                        .accessibilityLabel("Odtwórz moment")
                        .accessibilityAddTraits(.isButton)
                        .frame(height: max(160, min(470, proxy.size.height - (wide ? 48 : 300))))
                        .overlay(alignment: .bottomLeading) {
                            Label("Przytrzymaj zdjęcie, a ożyje", systemImage: "hand.tap.fill").font(.caption.weight(.medium))
                                .padding(10).glassPanel(radius: 12).padding(14)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 24))
                    VStack(spacing: 16) {
                        Text("Twoje pierwsze ujęcie").font(.title2.bold())
                        Text("Naciśnij migawkę raz. Zdjęcie zobaczą wszyscy, a chwilę sprzed i po nim tylko znajomi.")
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

/// The small island at the end of the row with the feed tabs: what the feed has to say ("Zaktualizowano", "Nowe posty")
/// and the progress of a post being published share it. When the feed speaks while a post is going up, the progress
/// pill shrinks to its ring with a short wobble, the words slide out of it, stay a moment and draw back in, and the
/// pill grows to its full size again.
private struct HeaderIsland: View {
    @ObservedObject var store: SocialStore
    let notice: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let speaking = notice != nil
        HStack(spacing: 6) {
            if let notice {
                Text(notice)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 40)
                    .liquidGlass(Capsule())
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.3, anchor: .trailing).combined(with: .opacity),
                        removal: .scale(scale: 0.3, anchor: .trailing).combined(with: .opacity)))
                    .accessibilityAddTraits(.updatesFrequently)
            }
            UploadPill(store: store, compact: speaking)
                .keyframeAnimator(initialValue: 1.0, trigger: speaking) { view, scale in
                    view.scaleEffect(reduceMotion ? 1 : scale)
                } keyframes: { _ in
                    KeyframeTrack {
                        SpringKeyframe(0.82, duration: 0.14)
                        SpringKeyframe(1.1, duration: 0.2, spring: .bouncy)
                        SpringKeyframe(1.0, duration: 0.22)
                    }
                }
        }
        .animation(reduceMotion ? nil : .bouncy(duration: 0.5, extraBounce: 0.18), value: speaking)
        .animation(reduceMotion ? nil : .snappy, value: notice)
        .sensoryFeedback(.success, trigger: notice) { _, new in new != nil }
    }
}

/// Progress of a post being published in the background, small enough to sit beside the feed tabs.
private struct UploadPill: View {
    @ObservedObject var store: SocialStore
    /// Only the sign (the ring, the tick, the warning) while the feed has something to say beside it.
    var compact = false

    var body: some View {
        if let upload = store.upload {
            HStack(spacing: 7) {
                if let failure = upload.failure {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    if !compact {
                        Button("Ponów") { store.retryUpload() }.font(.footnote.weight(.semibold))
                        Button { store.dismissUpload() } label: { Image(systemName: "xmark").font(.caption.weight(.bold)) }
                            .accessibilityLabel("Odrzuć")
                            .accessibilityHint(failure)
                    }
                } else if upload.finished {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    if !compact { Text("Gotowe").font(.footnote.weight(.semibold)) }
                } else {
                    Circle().stroke(Color.ink.opacity(0.18), lineWidth: 2.5)
                        .overlay {
                            Circle().trim(from: 0, to: max(0.03, upload.progress))
                                .stroke(Color.ink, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        .frame(width: 16, height: 16)
                    if !compact { Text("\(Int(upload.progress * 100))%").font(.footnote.weight(.semibold).monospacedDigit()) }
                }
            }
            .foregroundStyle(Color.textPrimary)
            .padding(.horizontal, compact ? 9 : 12)
            .frame(minHeight: 40)
            .liquidGlass(Capsule())
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
            .animation(.easeOut(duration: 0.2), value: upload)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(upload.failure != nil ? LocalizedStringKey("Nie udało się opublikować")
                                : upload.finished ? LocalizedStringKey("Opublikowano") : LocalizedStringKey("Publikowanie \(Int(upload.progress * 100)) procent"))
        }
    }
}
