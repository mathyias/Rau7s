import SwiftUI
import UIKit

enum Route: Hashable {
    case profile(Person)
    /// A post with its trend, as it stands in the feed, and the others of the same person under it.
    case post(String)
    case comments(String)
    /// Everything that uses one of our tags.
    case tag(String)
    case chat(Person)
    case newMessage
    /// Everything that leads on to a person or a post is a route itself: a page pushed in the other way does not take them.
    case friends(Person)
    case notifications
    case security
    case verification
    case settings
    case activity(ActivityPart)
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

/// The picture of the account, small, for the profile item of the tab bar: one plain, one with a ring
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
                // The picture fills the square, centred.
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

/// The menu of the Duo, under the thumb: one capsule of glass like the buttons of the app, with the chosen place on the
/// colour of the sign. In the feed the name stands on top of it.
private struct SideMenu: View {
    static let width: CGFloat = 54
    @EnvironmentObject private var store: SocialStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var selected: SectionTab
    let logo: Bool
    @Namespace private var place

    var body: some View {
        VStack(spacing: 4) {
            if logo {
                Wordmark()
                    .frame(width: 72, height: 18)
                    .rotationEffect(.degrees(-90))
                    .frame(width: 18, height: 72)
                    .foregroundStyle(Color.textPrimary)
                    .padding(.top, 8).padding(.bottom, 4)
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }
            item(.feed, "house.fill", "Feed")
            item(.discover, "magnifyingglass", "Odkrywaj")
            item(.create, "plus", "Utwórz")
            item(.messages, "bubble.left.fill", "Wiadomości", count: store.unreadMessages)
            item(.profile, nil, "Profil", count: selected == .profile ? 0 : store.notifications.newCount)
        }
        .padding(5)
        .frame(width: Self.width)
        .liquidGlass(Capsule())
        .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: selected)
        .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: logo)
        .sensoryFeedback(.selection, trigger: selected)
    }

    private func item(_ tab: SectionTab, _ symbol: String?, _ title: LocalizedStringKey, count: Int = 0) -> some View {
        let on = selected == tab
        return Button { selected = tab } label: {
            ZStack {
                if on {
                    Circle().fill(Color.brand)
                        .matchedGeometryEffect(id: "place", in: place)
                }
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(on ? Color.white : Color.textPrimary)
                } else {
                    Avatar(person: store.viewer, size: on ? 40 : 32)
                }
            }
            .frame(width: 44, height: 44)
            .overlay(alignment: .topTrailing) {
                if count > 0 {
                    Text(min(count, 99), format: .number).font(.system(size: 11, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(on ? Color.brand : .white)
                        .padding(.horizontal, 5).frame(minWidth: 17, minHeight: 17)
                        .background(on ? Color.white : Color.brand, in: Tile())
                        .offset(x: 3, y: -3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(RailPress())
        .accessibilityLabel(title)
        .accessibilityValue(count > 0 ? "\(count)" : "")
        .accessibilityAddTraits(on ? .isSelected : [])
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

    /// How wide the column of the system at the trailing edge is, where the Duo has its clock. The menu stands in it.
    @State private var column: CGFloat = 0
    /// Why a link leads nowhere.
    @State private var deadLink: String?

    var body: some View {
        // On the Duo the menu is our own (SideMenu); other iPhones have the tab bar of the system.
        let bar: Visibility = column > 0 ? .hidden : .automatic
        TabView(selection: tabSelection) {
            NavigationStack(path: $homePath) {
                Timeline(friendsOnly: $friendsOnly, homeTaps: homeTaps)
                    .id(timelineID)
                    .navigationDestination(for: Route.self, destination: destination)
            }
            .toolbar(bar, for: .tabBar)
            .tabItem { Label("Feed", systemImage: "house") }
            .tag(SectionTab.feed)

            NavigationStack(path: $discoverPath) {
                FriendsView().navigationDestination(for: Route.self, destination: destination)
            }
            .toolbar(bar, for: .tabBar)
            .tabItem { Label("Odkrywaj", systemImage: "magnifyingglass") }
            .tag(SectionTab.discover)

            Color.canvas
                .tabItem { Label("Utwórz", systemImage: "plus.app.fill") }
                .tag(SectionTab.create)

            NavigationStack(path: $messagesPath) {
                MessagesView { messagesPath.append(.chat($0)) }.navigationDestination(for: Route.self, destination: destination)
            }
            .toolbar(bar, for: .tabBar)
            .tabItem { Label("Wiadomości", systemImage: "bubble.left") }
            .badge(store.unreadMessages)
            .tag(SectionTab.messages)

            NavigationStack(path: $profilePath) {
                ProfileView(person: store.viewer)
                    .navigationDestination(for: Route.self, destination: destination)
            }
            .toolbar(bar, for: .tabBar)
            .tabItem {
                if let profileIcon {
                    Label { Text("Profil") } icon: { Image(uiImage: selected == .profile ? profileIcon.ring : profileIcon.plain) }
                } else {
                    Label("Profil", systemImage: "person")
                }
            }
            .badge(selected == .profile ? 0 : store.notifications.newCount)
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
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.trailing } action: { column = $0 >= 40 ? $0 : 0 }
        .overlay {
            if column > 0 {
                SideMenu(selected: tabSelection, logo: selected == .feed && homePath.isEmpty)
                    // In the middle of the clock above it.
                    .padding(.trailing, Rail.middle(column) - SideMenu.width / 2).padding(.bottom, Rail.low)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .ignoresSafeArea()
            }
        }
        .background { IslandReader(column: column) }
        .background(Color.canvas.ignoresSafeArea())
        .environment(\.railColumn, column)
        .fullScreenCover(isPresented: $store.cameraPresented) {
            CameraView { photo in
                // Publishing continues in the background: the camera closes at once and the feed stays usable.
                store.startPublish(photo)
                friendsOnly = false
                homePath = []
                selected = .feed
            }
            .measuresRail()
        }
        .onChange(of: store.cameraPresented) { _, open in
            if open { MusicPlayer.shared.stop() }
            FilmStage.shared.cover(open)
        }
        .fullScreenCover(item: $store.watching) { queue in
            DropViewer(queue: queue).measuresRail()
        }
        .fullScreenCover(item: $store.show, onDismiss: { store.showGone() }) { Theatre(show: $0).measuresRail() }
        .onChange(of: store.lastPublished) { _, id in
            guard id != nil else { return }
            // The new post waits at the start of the feed. Whoever is in the middle of something else by now (writing a
            // message, reading comments) is left where they are.
            friendsOnly = false
            timelineID = UUID()
        }

        .modifier(SocialError())
        .notice("Zgłoszenie wysłane", store.show == nil ? $store.notice : .constant(nil))
        .notice("Nie można otworzyć linku", $deadLink)
        // A tagged @handle anywhere in the app opens that person's profile in the tab being used.
        .environment(\.openURL, OpenURLAction { url in
            if url.scheme == "trendy-text", url.host == "t" {
                open(.tag(url.lastPathComponent.lowercased()))
                return .handled
            }
            if url.scheme == "trendy-text", url.host == "settings" {
                open(.settings)
                return .handled
            }
            if let link = AppLink(url) {
                follow(link)
                return .handled
            }
            // A page on the web: a song, a licence.
            guard url.scheme == "trendy-text" else { return .systemAction }
            guard url.host == "u" else { return .handled }
            Task { if let person = await store.find(nick: url.lastPathComponent) { open(.profile(person)) } }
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
        .choice("Włączyć powiadomienia?",
                message: "Dostaniesz wiadomość, gdy ktoś do Ciebie napisze, zaprosi Cię, skomentuje lub polubi Twoje zdjęcie. Zmienisz to w Ustawieniach.",
                isPresented: $askingPush, close: "Nie teraz", closed: { pushAsked = true }) {
            Choice("Włącz") {
                pushAsked = true
                Task { await push.enable() }
            }
        }
        .onChange(of: push.target, initial: true) { _, target in
            guard let target else { return }
            push.target = nil
            Task {
                // A tap can start the app: the page of a post closes itself when the post is not there, so it waits
                // for the posts, and for one that has only just been published.
                for _ in 0..<150 where store.loading { try? await Task.sleep(for: .milliseconds(100)) }
                if let id = target.post {
                    for _ in 0..<4 where store.library.post(id) == nil {
                        await store.fetch(post: id)
                        if store.library.post(id) == nil { try? await Task.sleep(for: .milliseconds(700)) }
                    }
                }
                open(target)
            }
        }
        .onChange(of: push.link, initial: true) { _, link in
            guard let link else { return }
            push.link = nil
            Task {
                for _ in 0..<150 where store.loading { try? await Task.sleep(for: .milliseconds(100)) }
                store.cameraPresented = false
                store.watching = nil
                // One that was published a moment ago may still be on its way.
                switch link {
                case .post(let id):
                    for _ in 0..<3 where store.library.post(id) == nil {
                        await store.fetch(post: id)
                        if store.library.post(id) == nil { try? await Task.sleep(for: .milliseconds(700)) }
                    }
                case .person(let nick): _ = await store.find(nick: nick)
                }
                follow(link)
            }
        }
        // Opening the profile takes the number off the menu, also for what comes in while it is open.
        .onChange(of: selected == .profile ? store.notifications.newCount : 0) { _, count in
            if count > 0 { store.notifications.notice() }
        }
        .onChange(of: store.unreadMessages, initial: true) { _, count in push.setBadge(count) }
    }

    #if DEBUG
    private func tour() async {
        guard let screen = ScreenTour.screen else { return }
        if screen == "uploading" { store.poseUpload() }
        for _ in 0..<60 where store.loading { try? await Task.sleep(for: .milliseconds(250)) }
        let busiest = store.posts.max { $0.commentsCount < $1.commentsCount }
        let friend = store.people.first { store.relation(to: $0) == .friend }
            ?? store.posts.first { $0.author != store.viewer }?.author
        // On the website stands somebody with a lot to show.
        let shown = ScreenTour.clean
            ? Dictionary(grouping: store.posts.filter { $0.author != store.viewer }, by: \.author)
                .max { ($0.value.count, $0.key.id) < ($1.value.count, $1.key.id) }?.key ?? friend
            : friend
        if ScreenTour.clean {
            // The authors of the posts are known at once; the other people come later.
            var met = Set([store.viewer])
            store.messaging.pose(with: Array(store.posts.map(\.author).filter { met.insert($0).inserted }.prefix(6)))
        }
        switch screen {
        case "song":
            try? await Task.sleep(for: .seconds(1))
            if let post = store.posts.first, let song = SongBook.all.first {
                MusicPlayer.shared.play(song, from: song.start, for: post.id)
            }
        case "trendpost": if let root = store.trends.first { homePath = [.post(store.trend(of: root.id)[1].id)] }
        case "challenge": if let root = store.trends.first { store.challenge(root) }
        case "post": if let busiest { homePath = [.post(busiest.id)] }
        case "comments", "muted": if let busiest { homePath = [.comments(busiest.id)] }
        case "discover", "discover-wall": selected = .discover
        case "tags":
            selected = .discover
        case "tagpage":
            let tags = store.posts.flatMap { Tags.tags(in: $0.caption) }
            selected = .discover
            if let tag = tags.first(where: { $0 == "dance" }) ?? tags.first { discoverPath = [.tag(tag)] }
        case "messages", "messageswipe": selected = .messages
        case "newmessage":
            selected = .messages
            messagesPath = [.newMessage]
        case "chat", "chatmenu", "gifs":
            selected = .messages
            if let person = store.messaging.conversations.first?.other ?? friend { messagesPath = [.chat(person)] }
        case "profile": selected = .profile
        case "activity": selected = .profile; profilePath = [.settings, .activity(.all)]
        case "activity-hearts": selected = .profile; profilePath = [.settings, .activity(.all), .activity(.hearts)]
        case "activity-comments": selected = .profile; profilePath = [.settings, .activity(.all), .activity(.comments)]
        case "activity-watched": selected = .profile; profilePath = [.settings, .activity(.all), .activity(.watched)]
        case "theatre", "theatremenu", "theatretalk":
            let posts = store.feedPosts.prefix(8).map(\.id)
            if let first = posts.first { store.show = Show(posts: posts, first: first) }
        case "friendopen":
            selected = .profile
            if let friend { profilePath = [.friends(store.viewer), .profile(friend)] }
        case "link": if let busiest { push.link = AppLink(AppLink.post(busiest.id).url) }
        case "drop", "drop-caption-long", "drop-caption-long-open", "drophold", "dropown", "dropvisit", "dropagain", "dropmenu":
            if let person = screen != "dropown" ? store.droppers.first : store.viewer { store.watch(person, row: true) }
        case "personphoto":
            selected = .discover
            Task {
                // The people come a little after their posts.
                for _ in 0..<16 {
                    let pictured = store.posts.map(\.author).first { $0 != store.viewer && store.avatar($0) != nil }
                        ?? store.people.first { $0 != store.viewer && store.avatar($0) != nil }
                    if let pictured { discoverPath = [.profile(pictured)]; return }
                    try? await Task.sleep(for: .milliseconds(300))
                }
            }
        case "person", "closed":
            selected = .discover
            if let shown { discoverPath = [.profile(shown)] }
        case let name where name.hasPrefix("camera") || name.hasPrefix("film-") || name.hasPrefix("studio"): store.openCamera()
        default: break
        }
    }
    #endif

    /// On top of what is open in the tab being used, so that the way back leads there.
    private func open(_ route: Route) {
        switch selected {
        case .feed: homePath.append(route)
        case .discover: discoverPath.append(route)
        case .messages: messagesPath.append(route)
        default: profilePath.append(route)
        }
    }

    /// A link to a post or a person, from another app or from a message.
    private func follow(_ link: AppLink) {
        switch link {
        case .post(let id):
            guard store.library.post(id) != nil else {
                deadLink = String(localized: "Tego posta nie ma albo widzą go tylko znajomi autora.")
                return
            }
            open(.post(id))
        case .person(let nick):
            guard let person = store.person(handle: nick) else {
                deadLink = String(localized: "Nie ma takiego profilu.")
                return
            }
            if person == store.viewer {
                selected = .profile
                profilePath = []
            } else if currentPath.last != .profile(person) {
                open(.profile(person))
            }
        }
    }

    private var currentPath: [Route] {
        switch selected {
        case .feed: homePath
        case .discover: discoverPath
        case .messages: messagesPath
        default: profilePath
        }
    }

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
        case "like", "mention", "stamp", "joint", "joined", "challenge", "takeover", "friendpost", "held", "restored":
            guard let post = target.post else { return }
            selected = .feed
            homePath = [.post(post)]
        case "login", "sign":
            selected = .profile
            profilePath = [.security]
        case "verified", "verifyno", "verifyend":
            selected = .profile
            profilePath = [.verification]
        case "removed", "reportheld", "reportdone":
            selected = .profile
            profilePath = [.notifications]
        default:
            break
        }
    }

    @ViewBuilder private func destination(_ route: Route) -> some View {
        Group {
            switch route {
            case .profile(let person): ProfileView(person: person)
            case .post(let id): PostCardPage(id: id)
            case .comments(let id): PostCardPage(id: id, talks: true)
            case .tag(let name): TagPage(tag: name)
            case .chat(let person): ChatView(person: person)
            case .newMessage: NewMessageView()
            case .friends(let person): FriendsPage(person: person)
            case .notifications: NotificationsView()
            case .security: SecuritySettings()
            case .verification: VerificationPage()
            case .settings: SettingsView()
            case .activity(let part): ActivityPage(part: part)
            }
        }
        .backTile()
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
    /// The order of the pages: "Dla Ciebie" as it suits the viewer, of the friends the newest first. It is made when the feed is opened or refreshed and then stands, so
    /// that nothing changes places while it is looked at.
    @State private var arranged: [String] = []
    /// How many of the newest posts are in the feed.
    @State private var shown = Timeline.batch
    @State private var loadingMore = false
    /// There are no older posts on the server.
    @State private var exhausted = false
    @State private var refreshing = false
    @State private var fetchingQuietly = false
    @State private var notice: String?
    /// The people on the first post are here, so the feed can be shown.
    @State private var met = false
    /// Counted up to take the feed back to its newest post.
    @State private var rises = 0
    /// Counted up to put the cursor in the comment field beside the feed.
    @State private var writes = 0
    /// The list of the feeds is open.
    @State private var picking = false
    @ObservedObject private var ads = AdShelf.shared
    @ObservedObject private var plus = TrendyPlus.shared

    static let batch = 10

    private var visible: [Post] {
        guard friendsOnly else { return store.feedPosts }
        return store.feedPosts.filter { root in store.trend(of: root.id).contains { store.relation(to: $0.author) == .friend } }
    }

    /// What the feed is made of: "Dla Ciebie" as it was arranged, of the friends everything from the head on.
    private var listed: [Post] {
        let list = visible
        if !arranged.isEmpty {
            let pages = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
            var there = Set<String>()
            // An answer whose first post has come since gives its place to the page of the trend.
            let kept = arranged.compactMap { pages[$0] ?? pages[store.library.root(of: $0)] }.filter { there.insert($0.id).inserted }
            if !kept.isEmpty { return kept }
        }
        guard let head, let first = list.firstIndex(where: { $0.id == head }) else { return list }
        return Array(list[first...])
    }

    var body: some View {
        let all = listed
        let posts = Array(all.prefix(shown))
        let ids = AdPlaces.weave(posts.map(\.id), every: ads.every, on: ads.on && !plus.active)
        GeometryReader { proxy in
            let side = prefersTrailingControls(proxy.safeAreaInsets, size: proxy.size)
            let layout = FeedLayout(size: proxy.size, regular: horizontalClass == .regular, accessibility: typeSize.isAccessibilitySize)
            let wide = layout.split && !posts.isEmpty
            HStack(spacing: 0) {
                page(posts, ids, more: all.count > posts.count || !exhausted, side: side, wide: wide, topInset: proxy.safeAreaInsets.top)
                    .frame(maxWidth: .infinity)
                    // Writing a comment beside the feed must not push the feed about.
                    .ignoresSafeArea(wide ? .keyboard : [], edges: .bottom)
                if wide {
                    // Unfolded: the conversation about the post the feed rests on stands beside it.
                    Rectangle().fill(Color.hairline).frame(width: 1).ignoresSafeArea(.container, edges: .vertical)
                    ConversationPane(focus: focus, writes: writes).frame(width: layout.panel)
                }
            }
            .overlay(alignment: .topLeading) { choices(topInset: proxy.safeAreaInsets.top, column: proxy.size.width - (wide ? layout.panel + 1 : 0)) }
            #if DEBUG
            .overlay(alignment: .bottomLeading) { if ScreenTour.screen?.hasPrefix("scroll") == true { ScrollReport(focus: focus) } }
            #endif
        }
        .background(Color.canvas.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: friendsOnly) { _, _ in startOver() }
        .onChange(of: scene) { _, new in
            if new == .active { opened = Date(); focus.settle() } else { focus.look(at: nil) }
        }
        .onChange(of: store.suited) { startOver() }
        .onAppear {
            focus.onChange = { prefetch(around: $0) }
            focus.passing = { ahead(of: $0) }
            focus.watched = { store.watched($0, seconds: $1) }
            focus.settle()
        }
        .onDisappear { focus.leave(); picking = false }
        .task(id: posts.isEmpty) {
            guard !met, !posts.isEmpty else { return }
            // Somebody who has left Trendy never comes, so it does not wait for long.
            for turn in 0..<20 {
                let first = listed
                if turn == 0 { store.meet(Array(first.prefix(6))) }
                if store.meet(Array(first.prefix(1))) { break }
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled { return }
            }
            met = true
        }
        .onChange(of: homeTaps) { goHome() }
        .onChange(of: arrival, initial: true) {
            guard let newest = visible.first?.id, newest != head || arranged.count != visible.count else { return }
            // The posts kept on the phone come first and those from the server a moment later: right after the feed is
            // opened they are simply put in. Later on they wait for a refresh.
            if head == nil || (focus.index == 0 && !focus.motion.moving && Date().timeIntervalSince(opened) < 8) {
                head = newest
                arrange()
            } else if Date().timeIntervalSince(opened) < 8 {
                // Already on the way down: they go under the others, and nothing above moves.
                append()
            }
        }
        .onChange(of: ids, initial: true) { _, current in
            focus.order = current
            focus.settle()
            prefetch(around: focus.index)
        }
        #if DEBUG
        .task(id: posts.isEmpty) {
            guard ScreenTour.screen == "ad", let first = posts.first else { return }
            ads.pose(store.photo(first))
            try? await Task.sleep(for: .seconds(2))
            rises += 1
        }
        .task {
            guard ScreenTour.screen == "feedmenu" else { return }
            try? await Task.sleep(for: .seconds(2))
            choosing(true)
        }
        .task {
            guard let screen = ScreenTour.screen, ["feedway", "feeddown", "feedup", "feedupmenu"].contains(screen) else { return }
            for _ in 0..<60 where store.loading || !met { try? await Task.sleep(for: .milliseconds(250)) }
            try? await Task.sleep(for: .seconds(2))
            guard let view = focus.view else { return }
            // Gliding, as under a finger: the pages of a list that is simply put somewhere else are not told of changes.
            func glide(_ way: CGFloat) async {
                view.setContentOffset(CGPoint(x: 0, y: view.contentOffset.y + way), animated: true)
                try? await Task.sleep(for: .seconds(1))
            }
            if screen == "feedway" { await glide(focus.bar.header * 0.55); return }
            await glide(view.bounds.height * 1.6)
            if screen != "feeddown" { await glide(-90) }
            focus.settle()
            if screen == "feedupmenu" { try? await Task.sleep(for: .seconds(1)); choosing(true) }
        }
        .task {
            guard ScreenTour.screen == "swipe" else { return }
            for _ in 0..<60 where store.loading { try? await Task.sleep(for: .milliseconds(250)) }
            try? await Task.sleep(for: .seconds(3))
            await focus.probe()
        }
        #endif
    }

    private func page(_ posts: [Post], _ pages: [String], more: Bool, side: Bool, wide: Bool, topInset: CGFloat) -> some View {
        VStack(spacing: 0) {
            // Over the posts it belongs to the first page and goes away with it.
            if store.syncError != nil || store.loading || !met || posts.isEmpty { header(topInset: topInset) }
            if let error = store.syncError {
                ContentUnavailableView {
                    Label("Nie udało się pobrać postów", systemImage: "icloud.slash")
                } description: {
                    Text(error)
                } actions: {
                    Button("Połącz ponownie") { store.reconnect() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.loading || (!met && !posts.isEmpty) {
                FeedSkeleton()
            } else if posts.isEmpty {
                empty.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { proxy in
                    ScrollViewReader { reader in
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                PostPages(posts: posts, pages: pages, focus: focus, size: proxy.size, beside: wide, chances: !friendsOnly,
                                          top: AnyView(header(topInset: topInset, over: true))) { writes += 1 }
                                foot(more: more)
                            }
                            .padding(.top, refreshing ? 62 : 0)
                            .background { ScrollFinder(focus: focus) }
                        }
                        .scrollIndicators(.hidden)
                        .modifier(SoftEdge())
                        .modifier(FeedTracking(focus: focus, bar: focus.bar) { refresh() })
                        .overlay(alignment: .top) {
                            BarOnTheWay(bar: focus.bar, focus: focus, name: friendsOnly ? String(localized: "Znajomi") : String(localized: "Dla Ciebie"),
                                        label: friendsOnly ? String(localized: "Feed: Znajomi") : String(localized: "Feed: Dla Ciebie"),
                                        open: picking) { choosing(!picking) }
                        }
                        .overlay(alignment: .top) { PullHint(pull: focus.pull, refreshing: refreshing) }
                        .onChange(of: rises) {
                            // From far away only the last posts are run through: building all of them on the way would stumble.
                            if focus.index > 3, posts.count > 2 { reader.scrollTo(posts[2].id, anchor: .top) }
                            #if DEBUG
                            if ScreenTour.screen == "ad" { withAnimation(.snappy(duration: 0.4)) { reader.scrollTo(AdPlaces.mark + "0", anchor: .top) }; return }
                            #endif
                            if let first = posts.first?.id {
                                withAnimation(reduceMotion ? nil : .snappy(duration: 0.4)) { reader.scrollTo(first, anchor: .top) }
                            }
                        }
                    }
                }
            }
        }
    }

    /// Under the last post: the loader while the next ones come, or the sign that this was all.
    private func foot(more: Bool) -> some View {
        VStack(spacing: 12) {
            if more {
                TrendyLoader(size: 46, glass: true)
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

    /// Changes when posts come or go.
    private var arrival: String { let list = visible; return "\(list.count) \(list.first?.id ?? "")" }

    private func arrange() {
        // The post on the screen has been looked at too.
        focus.look(at: nil)
        arranged = friendsOnly ? visible.map(\.id) : store.arranged(anew: true)
    }

    /// Older posts go under those that are there already, which keep their places.
    private func append() {
        let there = Set(arranged)
        arranged += (friendsOnly ? visible.map(\.id) : store.arranged()).filter { !there.contains($0) }
    }

    private func startOver() {
        shown = Timeline.batch
        opened = Date()
        exhausted = false
        arrange()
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

    /// Which feed it is, and the list to change it. One button, so that the rest of the line belongs to the Drops.
    private func feedPicker() -> some View {
        Button { choosing(!picking) } label: {
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(friendsOnly ? "Znajomi" : "Dla Ciebie").font(.heading(20)).lineLimit(1).fixedSize()
                Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.textPrimary)
                    .rotationEffect(.degrees(picking ? 180 : 0))
            }
            .foregroundStyle(Color.textPrimary)
            .frame(height: DropRow.size).padding(.trailing, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(RailPress())
        .accessibilityLabel(friendsOnly ? "Feed: Znajomi" : "Feed: Dla Ciebie")
    }

    private func choosing(_ on: Bool) { withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { picking = on } }

    /// The small list right under the name it hangs from. A tap beside it closes it.
    @ViewBuilder private func choices(topInset: CGFloat, column: CGFloat) -> some View {
        if picking {
            // Under the name wherever that stands: at the left beside the Drops, or in the middle over the pictures.
            let middle = focus.bar.middle
            ZStack(alignment: .topLeading) {
                Color.clear.contentShape(Rectangle()).ignoresSafeArea()
                    .onTapGesture { choosing(false) }
                    .accessibilityHidden(true)
                VStack(spacing: 0) {
                    feed("Dla Ciebie", "sparkles", chosen: !friendsOnly) { friendsOnly = false }
                    Rectangle().fill(Color.hairline).frame(height: 0.5).padding(.leading, 48)
                    feed("Znajomi", "person.2.fill", chosen: friendsOnly) { friendsOnly = true }
                }
                .frame(width: 208)
                .menuGlass()
                .padding(.leading, middle ? max(10, (column - 208) / 2) : 10)
                .padding(.top, middle ? 56 : (topInset < 8 ? 10 : 0) + DropRow.size + 2)
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) { choosing(false) }
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .transition(.scale(scale: 0.86, anchor: .topLeading).combined(with: .opacity))
        }
    }

    private func feed(_ title: LocalizedStringKey, _ symbol: String, chosen: Bool, choose: @escaping () -> Void) -> some View {
        Button {
            choosing(false)
            choose()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(width: 24).accessibilityHidden(true)
                Text(title).font(.subheadline.weight(chosen ? .semibold : .medium)).lineLimit(1)
                Spacer(minLength: 6)
                if chosen { Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(Color.brand).accessibilityHidden(true) }
            }
            .foregroundStyle(Color.textPrimary)
            .padding(.horizontal, 14).frame(height: 48).contentShape(Rectangle())
        }
        .buttonStyle(RailPress())
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    /// What the feed shows and the Drops. The name of the app stands above the menu of the Duo; here it would only take
    /// their room.
    /// `over`: it goes away with the list, and the name comes again in the middle (BarOnTheWay).
    private func header(topInset: CGFloat, over: Bool = false) -> some View {
        HStack(spacing: 6) {
            if over { feedPicker().modifier(LeavesInTurn(bar: focus.bar, turn: 0)) } else { feedPicker() }
            DropRow(quiet: notice != nil, bar: focus.bar)
                .overlay(alignment: .trailing) { HeaderIsland(notice: notice) }
        }
        .onAppear { focus.bar.header = Self.header(topInset) }
        .dynamicTypeSize(...DynamicTypeSize.large)
        .padding(.horizontal, 14)
        .padding(.top, topInset < 8 ? 10 : 0).padding(.bottom, 6)
        .frame(height: Self.header(topInset), alignment: .bottom)
    }

    private static func header(_ topInset: CGFloat) -> CGFloat { DropRow.size + 12 + (topInset < 8 ? 10 : 0) }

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
                if ok {
                    shown = Timeline.batch
                    arrange()
                }
                notice = fresh ? String(localized: "Nowe posty") : ok ? String(localized: "Zaktualizowano") : String(localized: "Brak połączenia")
            }
            fetchingQuietly = false
            if fresh || ok { rises += 1 }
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
            // At the end of what is here the next older posts are fetched and put in under the others. The feed of the
            // friends has pages of its own.
            for _ in 0..<12 where listed.count <= shown && !exhausted {
                exhausted = await !store.older(ofFriends: friendsOnly)
                append()
            }
            if listed.count <= shown { exhausted = true }
            shown = min(listed.count, shown + Timeline.batch)
            loadingMore = false
        }
    }

    /// While the feed runs, the pictures that come next. The rest waits until it is still.
    private func ahead(of id: String) {
        guard let place = focus.order.firstIndex(of: id) else { return }
        MediaLoader.prefetch(focus.order.dropFirst(place + 1).prefix(3).compactMap { store.library.post($0) }.compactMap { store.photo($0) })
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
        store.prepare(Array(list[index...min(list.count - 1, index + 5)].dropFirst()), chances: !friendsOnly)
        // What is said about the next posts is there before they are.
        store.warmComments((index + 1...index + 3).filter { list.indices.contains($0) }.map { list[$0].id })
        store.meet(Array(list[far]))
        MediaLoader.prefetch(far.filter { !near.contains($0) }.compactMap { store.preview(list[$0]) })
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

/// Pages one under another, as the feed and the page of a post show them.
struct PostPages: View {
    @EnvironmentObject private var store: SocialStore
    /// The first post of each page.
    let posts: [Post]
    /// The order of the pages where there are others among the posts (advertisements).
    var pages: [String]?
    let focus: FeedFocus
    let size: CGSize
    var beside = false
    var zoom = false
    /// A trend may open with a suggestion in place of its leader.
    var chances = false
    /// The contender the first page opens with.
    var first: String?
    /// The first page opens with the window of its comments.
    var talks = false
    /// What stands above the first post and scrolls away with it.
    var top: AnyView?
    var onTalk: (() -> Void)?

    var body: some View {
        // One list whether there are advertisements or not: a page that was built anew when they come would never say that
        // it has left the screen.
        let known = Dictionary(uniqueKeysWithValues: posts.map { ($0.id, $0) })
        ForEach(pages ?? posts.map(\.id), id: \.self) { id in
            if let root = known[id] {
                VStack(spacing: 0) {
                    if let top, id == (pages?.first ?? posts.first?.id) { top }
                    page(root, size)
                }
                .frame(width: size.width, alignment: .top)
                .id(id)
            } else if AdPlaces.number(id) != nil {
                AdPage(page: id, size: size, focus: focus).id(id)
            }
        }
    }

    private func page(_ root: Post, _ size: CGSize) -> some View {
        let trend = store.trend(of: root.id)
        return PostPage(posts: trend.isEmpty ? [root] : trend, size: size, focus: focus, beside: beside, zoom: zoom,
                        chances: chances,
                        first: root.id == posts.first?.id ? first : nil, onTalk: beside ? onTalk : nil,
                        talks: talks && root.id == posts.first?.id)
            .equatable()
            .environment(\.feedMotion, focus.motion)
    }
}

/// Beside the unfolded feed: the conversation about the post that is looked at.
struct ConversationPane: View {
    @EnvironmentObject private var store: SocialStore
    @ObservedObject var focus: FeedFocus
    let writes: Int

    var body: some View {
        ZStack {
            if let id = focus.active, let post = store.library.post(id) {
                DiscussionPanel(post: post, focusTick: writes)
                    .id(id)
                    .transition(.opacity)
                    .task {
                        store.showComments(id)
                    }
                    .onDisappear { store.hideComments(id) }
            } else if focus.active.flatMap(AdPlaces.number) != nil {
                Text("To jest reklama. Rozmowa wróci przy następnym poście.")
                    .font(.subheadline).foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center).frame(maxWidth: 240)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeOut(duration: 0.2), value: focus.active)
    }
}

/// The feed before anybody has posted anything.
private struct FirstCapture: View {
    @EnvironmentObject private var store: SocialStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TrendMark(height: 64).foregroundStyle(Color.brand)
            Text("Tu zaczynają się trendy").font(.heading(22))
            Text("Wrzuć zdjęcie albo film. Gdy ktoś odpowie swoim, z posta zrobi się trend.")
                .foregroundStyle(Color.textSecondary)
            Button { store.openCamera() } label: { Label("Otwórz aparat", systemImage: "camera.fill") }
                .buttonStyle(PrimaryButton()).padding(.top, 6)
        }
        .frame(maxWidth: 420, alignment: .leading)
        .padding(24)
    }
}

/// What the feed has to say ("Zaktualizowano", "Nowe posty"), at the end of the row with the Drops, for a moment.
private struct HeaderIsland: View {
    let notice: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let notice {
                Text(notice)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 40)
                    .liquidGlass(Tile())
                    .transition(.scale(scale: 0.3, anchor: .trailing).combined(with: .opacity))
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .animation(reduceMotion ? nil : .bouncy(duration: 0.5, extraBounce: 0.18), value: notice)
        .sensoryFeedback(.success, trigger: notice) { _, new in new != nil }
    }
}
