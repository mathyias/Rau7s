import SwiftUI
import UIKit

enum Route: Hashable {
    case profile(Person)
    case post(String)
    /// A post as the card of the feed, on a page of its own: opened from a grid of pictures.
    case card(String)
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

    @State private var activeID: String?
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
                Timeline(friendsOnly: $friendsOnly, pageID: $activeID, homeTaps: homeTaps)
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
        .toolbarBackground(Color.surface, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .background(Color.canvas.ignoresSafeArea())
        .fullScreenCover(isPresented: $store.cameraPresented) {
            CameraView { main, film, caption, partner in
                // Publishing continues in the background: the camera closes at once and the feed stays usable.
                store.startPublish(main: main, film: film, caption: caption, partner: partner)
                friendsOnly = false
                homePath = []
                selected = .feed
            }
        }
        .onChange(of: store.lastPublished) { _, id in
            guard let id else { return }
            // The new post waits at the start of the feed. Whoever is in the middle of something else by now (writing a
            // message, reading comments) is left where they are.
            friendsOnly = false
            activeID = id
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
        case "post": if let busiest { homePath = [.post(busiest.id)] }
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
        case "camera": store.openCamera()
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
    @Binding var pageID: String?
    let homeTaps: Int
    @Environment(\.scenePhase) private var scene
    @Environment(\.horizontalSizeClass) private var horizontalClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var rebuild = 0
    /// How far the newest post has been pulled past the right edge, and what the last refresh said.
    @State private var pull: CGFloat = 0
    /// True while the feed is being scrolled (dragged or coasting).
    @State private var moving = false
    @State private var motion = FeedMotion()
    /// How many of the newest posts are in the feed, and whether the next batch is on its way.
    @State private var shown = Timeline.batch
    @State private var loadingMore = false
    @State private var refreshing = false
    @State private var fetchingQuietly = false
    @State private var notice: String?
    /// How far the scroll view is pulled past its end, not how far the finger moves: the rubber band gives about a third.
    private let pullThreshold: CGFloat = 32

    /// Today's moment of the day instead of the whole feed.
    @State private var momentOnly = false

    private var visible: [Post] {
        if momentOnly { return store.momentPosts }
        return friendsOnly ? store.feedPosts.filter { store.relation(to: $0.author) == .friend } : store.feedPosts
    }

    var body: some View {
        // Like Instagram, the feed shows a batch of posts and loads the next one when you come to its end, with a
        // short turn of the loader in between. Fewer pages at a time are kept and drawn, and the pictures of a
        // batch are not all asked for at once.
        let everything = visible
        let posts = Array(everything.prefix(shown))
        let ids = posts.map(\.id)
        GeometryReader { viewport in
            let side = prefersTrailingControls(viewport.safeAreaInsets, size: viewport.size)
            VStack(spacing: 0) {
                // On the split page the card sits `inset` in from the edge; the pills line up with it.
                let probe = FeedLayout(size: CGSize(width: viewport.size.width, height: max(0, viewport.size.height - 64)),
                                       regular: horizontalClass == .regular, accessibility: typeSize.isAccessibilitySize)
                header(side: side, topInset: viewport.safeAreaInsets.top, lead: probe.split ? probe.inset : 0)
                if let error = store.syncError {
                    ContentUnavailableView {
                        Label("Nie udało się pobrać postów", systemImage: "icloud.slash")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Połącz ponownie") { store.reconnect() }
                    }
                } else if store.loading {
                    FeedSkeleton()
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
                        // On Duo the page runs on to the bottom edge of the system menu (17 pt below the content box).
                        let height = max(0, proxy.size.height + (side ? 17 : -12))
                        // On the unfolded screen a post is a card of its own width (a picture three quarters high, a
                        // preview of the talk under it) and the posts lie close together, feed-like, scrolling freely.
                        let split = probe.split
                        let room = max(0, width - 2 * probe.inset)
                        let pictureHeight = max(0, height - 20) * 0.75
                        let cardWidth = split ? min(room, max(300, pictureHeight * 0.84)) : width
                        let pageGap: CGFloat = 8
                        let pageWidth = split ? cardWidth + pageGap : width
                        // The pictures run on across the whole width, under the system menu, whose own glass shows
                        // what slides beneath.
                        let viewportWidth = width
                        // The newest post rests at the right, just before the system menu, and cannot be pulled further
                        // than that (it only gives a little, as any scroll view does); older ones lie to its left.
                        let lead = split ? max(0, probe.inset - pageGap / 2) : 0
                        let tail = split ? lead : 0
                        let anchorX = min(1, max(0, (viewportWidth - tail - pageWidth / 2) / max(1, viewportWidth)))
                        ScrollView(.horizontal) {
                            LazyHStack(spacing: 0) {
                                ForEach(posts.reversed()) { post in
                                    PostContent(post: post, detail: false, cardWidth: split ? cardWidth : nil,
                                                answer: store.library.answer(to: post))
                                        .equatable()
                                        .environment(\.flushBottom, side)
                                        .environment(\.feedMotion, motion)
                                        .frame(width: pageWidth, height: height)
                                        .background {
                                            // How far the newest page has been drawn away from where it rests: that is the
                                            // pull, measured on the page itself, so it is the gap the finger really opened.
                                            if post.id == posts.first?.id {
                                                GeometryReader { geo in
                                                    let right = geo.frame(in: .named("feedViewport")).maxX
                                                    let opened = Int(max(0, (width - tail) - right) / 2)
                                                    Color.clear.onChange(of: opened, initial: true) { _, steps in
                                                        let value = CGFloat(steps) * 2
                                                        if value != pull { pull = value }
                                                    }
                                                }
                                            }
                                        }
                                        .id(post.id)
                                }
                            }
                            .scrollTargetLayout()
                        }
                        .scrollIndicators(.hidden)
                        // Coming back from the background can change the safe column while the scroll offset
                        // stays put; rebuilding at the real width puts the page exactly where pageID says.
                        .id("\(Int(width))/\(rebuild)")
                        .scrollPosition(id: $pageID, anchor: UnitPoint(x: anchorX, y: 0.5))
                        // Newest is at the right edge. Keep visual coordinates
                        // and accessibility hit testing in the same direction.
                        .defaultScrollAnchor(.trailing)
                        .contentMargins(.leading, lead, for: .scrollContent)
                        .contentMargins(.trailing, tail, for: .scrollContent)
                        // Pictures are drawn past the edge of the scroll view, under the system strip.
                        .scrollClipDisabled()
                        .frame(width: viewportWidth, height: height)
                        .coordinateSpace(.named("feedViewport"))
                        .modifier(TrailingPull(moving: $moving, armed: { pull >= pullThreshold }) { refresh() })
                        .frame(width: width, height: height, alignment: .leading)
                        .overlay(alignment: .leading) {
                            // The end of what is loaded: the dot turns for a moment while the next batch comes.
                            if loadingMore, let id = pageID, let index = everything.firstIndex(where: { $0.id == id }),
                               index >= shown - 2 {
                                LoadMoreDot()
                                    .padding(.leading, max(12, probe.split ? probe.inset : 12))
                                    .transition(.opacity)
                            }
                        }
                        .animation(.easeOut(duration: 0.2), value: loadingMore)
                        .overlay(alignment: .trailing) {
                            // The dot lies in the middle of the gap that opens after the newest post; while the feed
                            // loads it waits at the edge.
                            PullHint(pull: moving ? pull : 0, threshold: pullThreshold, refreshing: refreshing)
                                .padding(.trailing, refreshing ? 8 : max(0, tail + pull / 2 - 23))
                        }
                        .sensoryFeedback(.impact(weight: .medium), trigger: pull >= pullThreshold) { _, armed in armed }
                    }
                }
            }
        }
        .overlay(alignment: .bottomTrailing) { sideLogo }
        .background(NightBackdrop())
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: friendsOnly) { _, _ in
            shown = Timeline.batch
            pageID = visible.first?.id
        }
        .onChange(of: momentOnly) { _, _ in
            shown = Timeline.batch
            pageID = visible.first?.id
        }
        .onChange(of: scene) { _, new in if new == .active { rebuild += 1 } }
        .onChange(of: pageID) { _, id in
            prefetch(around: id)
            loadMoreIfNeeded(near: id)
        }
        .onChange(of: moving) { _, now in motion.moving = now }
        .onChange(of: homeTaps) {
            // The house tapped again: back to the newest post, and the feed is fetched anew.
            if let newest = visible.first?.id { withAnimation(.snappy) { pageID = newest } }
            refresh(showIcon: false)
        }
        .onChange(of: ids, initial: true) { previous, current in
            guard let pageID else { self.pageID = current.first; return }
            guard !current.contains(pageID) else { return }
            // Deletions and access changes can remove the open page.
            let index = previous.firstIndex(of: pageID) ?? 0
            self.pageID = current.isEmpty ? nil : current[min(index, current.count - 1)]
        }
    }

    /// Stands upright in the system column, just above the tab menu. It is anchored to the menu rather than to
    /// the top, so a media player or call in the strip above (which makes the strip taller) never runs into it.
    private var sideLogo: some View {
        GeometryReader { g in
            let inset = g.safeAreaInsets.trailing
            if prefersTrailingControls(g.safeAreaInsets, size: g.size) && inset >= 40 {
                // Standing on a capsule of glass like the menu's, so it reads on any picture.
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
    private func header(side: Bool, topInset: CGFloat, lead: CGFloat) -> some View {
        VStack(spacing: 2) {
            if !side {
                HStack(spacing: 4) {
                    Wordmark().frame(width: 72, height: 18)
                    Spacer(minLength: 8)
                }
            }
            HStack(spacing: 6) {
                scopeButton("Dla Ciebie", friends: false)
                scopeButton("Znajomi", friends: true)
                momentButton
                Spacer(minLength: 4)
                HeaderIsland(store: store, notice: notice)
            }
            .padding(.bottom, 4)
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
        .padding(.horizontal, 12 + lead)
        .padding(.top, topInset < 8 ? 18 : 4)
    }

    /// Pull the newest post to the left and let go: the newest posts are fetched from the server right away.
    /// `showIcon` is false for the house tapped in the menu: the posts are fetched without the loader dot, and only
    /// the short note says what came of it.
    private func refresh(showIcon: Bool = true) {
        guard !refreshing, !fetchingQuietly else { return }
        if showIcon { refreshing = true } else { fetchingQuietly = true }
        let before = visible.first?.id
        Task {
            let ok = await store.refreshFeed()
            refreshing = false
            fetchingQuietly = false
            let now = visible.first?.id
            if ok, let now, now != before {
                withAnimation(.snappy) { pageID = now }
                withAnimation(.snappy) { notice = String(localized: "Nowe posty") }
            } else {
                withAnimation(.snappy) {
                    notice = ok ? String(localized: "Zaktualizowano") : String(localized: "Brak połączenia")
                }
            }
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(.snappy) { notice = nil }
        }
    }

    /// Pictures a few pages either side of the open one are fetched ahead of the swipe.
    static let batch = 10

    /// Near the end of the posts that are in the feed, the next batch is added after a short turn of the loader.
    private func loadMoreIfNeeded(near id: String?) {
        let list = visible
        guard !loadingMore, shown < list.count, let id, let index = list.firstIndex(where: { $0.id == id }),
              index >= shown - 3 else { return }
        loadingMore = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(650))
            // Older posts are added at the left, in front of the page being looked at. Doing that while the feed
            // still coasts made the page jump to the left, so the batch waits until it has come to rest, and the
            // page that was on screen is put back at its place at once, without an animation.
            var waited = 0
            while moving, waited < 40, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                waited += 1
            }
            let keep = pageID
            var plain = Transaction(animation: nil)
            plain.disablesAnimations = true
            withTransaction(plain) {
                shown = min(visible.count, shown + Timeline.batch)
                if let keep { pageID = keep }
            }
            loadingMore = false
        }
    }

    private func prefetch(around id: String?) {
        let list = visible
        guard let id, let index = list.firstIndex(where: { $0.id == id }) else { return }
        let near = max(0, index - 1)...min(list.count - 1, index + 1)
        let far = max(0, index - 4)...min(list.count - 1, index + 4)
        MediaLoader.prefetch(list[near].compactMap { store.photo($0) })
        MediaLoader.prefetch(far.filter { !near.contains($0) }.compactMap { store.preview(list[$0]) })
    }

    private func scopeButton(_ title: String, friends: Bool) -> some View {
        let on = !momentOnly && friendsOnly == friends
        return Button {
            withAnimation(reduceMotion ? nil : .snappy) { momentOnly = false; friendsOnly = friends }
        } label: {
            Text(LocalizedStringKey(title)).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).frame(minHeight: 34)
                .foregroundStyle(on ? Color.canvas : Color.textPrimary)
                .glassChip(selected: on)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// The moment of the day has its own pill from the signal on, for as long as there is something to see or to add.
    @ViewBuilder private var momentButton: some View {
        if momentOnly || DailyMoment.end(ifOnAt: Date()) != nil || !store.momentPosts.isEmpty {
            Button {
                withAnimation(reduceMotion ? nil : .snappy) { momentOnly.toggle() }
            } label: {
                Image(systemName: "sun.max.fill").font(.subheadline.weight(.semibold))
                    .frame(width: 40, height: 34)
                    .foregroundStyle(momentOnly ? Color.canvas : Color.textPrimary)
                    .glassChip(selected: momentOnly)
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
                                                    .strokeBorder(i == offset ? Color.ink : .clear, lineWidth: 2)
                                            }
                                            .opacity(i == offset ? 1 : 0.6)
                                        Text(i > 0 ? "+\(i)" : i == 0 ? "0" : "\(i)")
                                            .font(.caption.monospacedDigit().weight(.semibold))
                                            .foregroundStyle(i == offset ? Color.ink : Color.textSecondary)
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
                    .frame(minHeight: 34)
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
            .frame(minHeight: 34)
            .liquidGlass(Capsule())
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
            .animation(.easeOut(duration: 0.2), value: upload)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(upload.failure != nil ? LocalizedStringKey("Nie udało się opublikować")
                                : upload.finished ? LocalizedStringKey("Opublikowano") : LocalizedStringKey("Publikowanie \(Int(upload.progress * 100)) procent"))
        }
    }
}


/// Listens for the newest post being pulled past the right edge: past the threshold, letting go asks for a refresh.
/// Needs the scroll phase reader of iOS 18; before that the feed simply has no pull.
private struct TrailingPull: ViewModifier {
    @Binding var moving: Bool
    /// Whether the pull has reached the threshold; asked at the moment the finger lets go.
    let armed: () -> Bool
    let onRelease: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .onScrollPhaseChange { old, new in
                    let scrolling = new != .idle
                    if scrolling != moving { moving = scrolling }
                    if old == .interacting, new != .interacting, armed() { onRelease() }
                }
        } else {
            content
        }
    }
}

/// The loader of the feed at the end of what is loaded: the letters of the name come one after another in a dot of
/// glass, as in the pull to refresh.
private struct LoadMoreDot: View {
    @State private var step = 0

    var body: some View {
        LetterDot(index: step)
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(380))
                    step = (step + 1) % 5
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A dot of glass in the gap that opens on the right as the newest post is pulled to the left. The letters of the name
/// come in it one at a time, round and round, while the pull is held and while the feed refreshes.
private struct PullHint: View {
    let pull: CGFloat
    let threshold: CGFloat
    let refreshing: Bool
    /// The letters of the name come one after another in the dot, again and again, from the moment it shows:
    /// while the pull is held and while the feed loads, not only at the ends of the pull.
    @State private var step = 0

    var body: some View {
        let progress = min(1, pull / threshold)
        let active = refreshing || pull > 8
        LetterDot(index: step)
            .scaleEffect(refreshing ? 1 : 0.6 + 0.4 * progress)
            // It shows once the gap is wide enough for it, and is whole by the time the pull reaches the threshold.
            .opacity(refreshing ? 1 : min(1, max(0, (pull - 8) / 16)))
            .task(id: active) {
                guard active else { step = 0; return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(380))
                    step = (step + 1) % 5
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
