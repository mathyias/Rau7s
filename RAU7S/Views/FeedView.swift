import SwiftUI

enum Route: Hashable {
    case profile(Person)
    case post(String)
    case comments(String)
    case chat(Person)
    case newMessage
}

private enum SectionTab: Hashable { case feed, discover, create, messages, profile }

struct FeedView: View {
    @EnvironmentObject private var store: SocialStore
    @State private var selected = SectionTab.feed
    @State private var homePath: [Route] = []
    @State private var friendsOnly = false
    @State private var timelineID = UUID()
    @ObservedObject private var push = PushCenter.shared
    @AppStorage("pushAsked") private var pushAsked = false
    @State private var askingPush = false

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
                Timeline(friendsOnly: $friendsOnly, pageID: $activeID)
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
            .badge(store.messaging.unreadCount)
            .tag(SectionTab.messages)

            NavigationStack(path: $profilePath) {
                ProfileView(person: store.viewer)
                    .navigationDestination(for: Route.self, destination: destination)
            }
            .tabItem { Label("Profil", systemImage: "person") }
            .tag(SectionTab.profile)
        }
        .tint(Color.ink)
        .toolbarBackground(Color.surface, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .background(Color.canvas.ignoresSafeArea())
        .fullScreenCover(isPresented: $store.cameraPresented) {
            CameraView { main, film, caption in
                // Publishing continues in the background: the camera closes at once and the feed stays usable.
                store.startPublish(main: main, film: film, caption: caption)
                friendsOnly = false
                homePath = []
                selected = .feed
            }
        }
        .onChange(of: store.lastPublished) { _, id in
            guard let id else { return }
            friendsOnly = false
            homePath = []
            activeID = id
            timelineID = UUID()
            selected = .feed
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
            open(target)
        }
        .onChange(of: store.messaging.unreadCount, initial: true) { _, count in push.setBadge(count) }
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
        case "like", "mention":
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
    @Environment(\.scenePhase) private var scene
    @Environment(\.horizontalSizeClass) private var horizontalClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var rebuild = 0
    @State private var tints: [String: Color] = [:]
    /// How far the newest post has been pulled past the right edge, and what the last refresh said.
    @State private var pull: CGFloat = 0
    /// True while the feed is being scrolled (dragged or coasting).
    @State private var moving = false
    /// The unfolded screen can put the discussion away; the same switch the speech bubble on the photo flips.
    @AppStorage("feed.discussion") private var showDiscussion = true
    @State private var refreshing = false
    @State private var notice: String?
    private let pullThreshold: CGFloat = 72

    private var visible: [Post] {
        friendsOnly ? store.posts.filter { store.relation(to: $0.author) == .friend } : store.posts
    }

    var body: some View {
        let posts = visible
        let ids = posts.map(\.id)
        GeometryReader { viewport in
            let side = prefersTrailingControls(viewport.safeAreaInsets, size: viewport.size)
            // The strip of the system menu: pictures are not cut off at its edge but slide under it.
            let under: CGFloat = side && viewport.safeAreaInsets.trailing >= 40 ? viewport.safeAreaInsets.trailing : 0
            // Something is under the strip while the feed moves, and whenever a newer post waits beyond the page.
            let blurOn = under > 0 && !(prefersTrailingControls(viewport.safeAreaInsets, size: viewport.size) && showDiscussion && viewport.size.width >= 630)
                && (moving || (pageID != nil && pageID != posts.first?.id))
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
                        // The unfolded screen keeps the discussion still, in a panel of its own on the right: only the
                        // pictures scroll, freely like a feed, in a panel of their own beside it.
                        let split = probe.split
                        let discussion = split && showDiscussion
                        let room = max(0, width - 2 * probe.inset)
                        let region = discussion ? max(0, room - probe.panel - probe.gap) : room
                        let alone = min(room, max(280, (height - 20) * 0.8))
                        let cardWidth = split ? (discussion ? region : alone) : width
                        let pageWidth = split ? cardWidth + probe.gap : width
                        // The pictures always run on across the whole width: under the system menu, whose own glass
                        // shows what slides beneath, and under the comments panel, which is solid.
                        let viewportWidth = width
                        // Where the newest post rests: before the comments when they are open, else before the menu.
                        let restEdge = discussion ? probe.inset + region + probe.gap / 2 : width
                        // The newest post rests at the right, just before the system menu, and cannot be pulled further
                        // than that (it only gives a little, as any scroll view does); older ones lie to its left.
                        let lead = split ? max(0, probe.inset - probe.gap / 2) : 0
                        let tail = split ? (discussion ? width - restEdge : lead) : 0
                        let anchorX = min(1, max(0, (viewportWidth - tail - pageWidth / 2) / max(1, viewportWidth)))
                        // Where the pictures run into the comments they go under the same kind of glass as at the menu.
                        // Only while the pictures move: at rest nothing may glow over a picture.
                        let discussionGlass = discussion && moving
                        let current = pageID.flatMap { id in posts.first { $0.id == id } } ?? posts.first
                        ScrollView(.horizontal) {
                            LazyHStack(spacing: 0) {
                                ForEach(posts.reversed()) { post in
                                    PostContent(post: post, detail: false, role: split ? .photo : .full, cardWidth: cardWidth)
                                        .environment(\.flushBottom, side)
                                        .environment(\.reportTint, { id, color in tints[id] = color })
                                        .frame(width: pageWidth, height: height)
                                        .id(post.id)
                                }
                            }
                            .scrollTargetLayout()
                        }
                        .scrollIndicators(.hidden)
                        // Coming back from the background can change the safe column while the scroll offset
                        // stays put; rebuilding at the real width puts the page exactly where pageID says.
                        .id("\(Int(width))/\(rebuild)/\(discussion)")
                        .scrollPosition(id: $pageID, anchor: UnitPoint(x: anchorX, y: 0.5))
                        // Newest is at the right edge. Keep visual coordinates
                        // and accessibility hit testing in the same direction.
                        .defaultScrollAnchor(.trailing)
                        .contentMargins(.leading, lead, for: .scrollContent)
                        .contentMargins(.trailing, tail, for: .scrollContent)
                        // Pictures are drawn past the edge of the scroll view, under the system strip.
                        .scrollClipDisabled()
                        .frame(width: viewportWidth, height: height)
                        .modifier(TrailingPull(pull: $pull, moving: $moving, threshold: pullThreshold) { refresh() })
                        // Pictures slide under the comments panel and vanish there: they end at its right edge, with its
                        // rounded corners, so nothing shows past it. Under the panel, and reaching a little out to its
                        // left, lies a sheet of glass the same height and shape as the panel, strongest at the panel
                        // and melting away towards the pictures.
                        .modifier(UnderPanelClip(on: discussion, edge: width - probe.inset))
                        .overlay(alignment: .trailing) {
                            if discussion {
                                // 143 pt wide as the strip at the menu is (70 beside it, 73 under it), of which 70 show.
                                GlassUnderPanel(active: discussionGlass)
                                    .frame(width: 143)
                                    .padding(.trailing, max(0, probe.inset + probe.panel - 73))
                                    .allowsHitTesting(false)
                            }
                        }
                        .frame(width: width, height: height, alignment: .leading)
                        .overlay(alignment: .trailing) {
                            if discussion, let current {
                                PostContent(post: current, detail: false, role: .discussion)
                                    .id(current.id)
                                    .frame(width: probe.panel, height: height)
                                    .padding(.trailing, probe.inset)
                                    .transition(.opacity)
                                    .animation(.easeOut(duration: 0.18), value: current.id)
                            }
                        }
                        .animation(.smooth(duration: 0.3), value: discussion)
                        .overlay(alignment: .trailing) {
                            PullHint(pull: pull, threshold: pullThreshold, refreshing: refreshing)
                        }
                        .overlay(alignment: .top) {
                            if let notice {
                                Text(notice)
                                    .font(.footnote.weight(.semibold))
                                    .padding(.horizontal, 14).padding(.vertical, 8)
                                    .liquidGlass(Capsule())
                                    .padding(.top, 10)
                                    .transition(.move(edge: .top).combined(with: .opacity))
                                    .accessibilityAddTraits(.updatesFrequently)
                            }
                        }
                        .sensoryFeedback(.impact(weight: .medium), trigger: pull >= pullThreshold) { _, armed in armed }
                        .sensoryFeedback(.success, trigger: notice) { _, new in new != nil }
                    }
                }
            }
            // Under the system menu: a strip of glass the whole height of the screen, melting away towards the pictures.
            .overlay(alignment: .trailing) {
                if under > 0 {
                    GlassStrip(active: blurOn)
                        .frame(width: under + 70)
                        .offset(x: under)
                        .ignoresSafeArea(.container, edges: .vertical)
                        .allowsHitTesting(false)
                }
            }
        }
        .overlay(alignment: .bottomTrailing) { sideLogo }
        .background(NightBackdrop())
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: friendsOnly) { _, _ in pageID = visible.first?.id }
        .onChange(of: scene) { _, new in if new == .active { rebuild += 1 } }
        .onChange(of: pageID) { _, id in prefetch(around: id) }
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
                Spacer(minLength: 4)
                UploadPill(store: store)
            }
            .padding(.bottom, 4)
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
        .padding(.horizontal, 12 + lead)
        .padding(.top, topInset < 8 ? 18 : 4)
    }

    /// Pull the newest post to the left and let go: the newest posts are fetched from the server right away.
    private func refresh() {
        guard !refreshing else { return }
        refreshing = true
        let before = visible.first?.id
        Task {
            let ok = await store.refreshFeed()
            refreshing = false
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
    private func prefetch(around id: String?) {
        let list = visible
        guard let id, let index = list.firstIndex(where: { $0.id == id }) else { return }
        let near = max(0, index - 1)...min(list.count - 1, index + 1)
        let far = max(0, index - 4)...min(list.count - 1, index + 4)
        MediaLoader.prefetch(list[near].compactMap { store.photo($0) })
        MediaLoader.prefetch(far.filter { !near.contains($0) }.compactMap { store.preview(list[$0]) })
    }

    private func scopeButton(_ title: String, friends: Bool) -> some View {
        let on = friendsOnly == friends
        return Button {
            withAnimation(reduceMotion ? nil : .snappy) { friendsOnly = friends }
        } label: {
            Text(title).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).frame(minHeight: 34)
                .foregroundStyle(on ? Color.canvas : Color.textPrimary)
                .glassChip(selected: on)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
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

/// Progress of a post being published in the background, small enough to sit beside the feed tabs.
private struct UploadPill: View {
    @ObservedObject var store: SocialStore

    var body: some View {
        if let upload = store.upload {
            HStack(spacing: 7) {
                if let failure = upload.failure {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Button("Ponów") { store.retryUpload() }.font(.footnote.weight(.semibold))
                    Button { store.dismissUpload() } label: { Image(systemName: "xmark").font(.caption.weight(.bold)) }
                        .accessibilityLabel("Odrzuć")
                        .accessibilityHint(failure)
                } else if upload.finished {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text("Gotowe").font(.footnote.weight(.semibold))
                } else {
                    Circle().stroke(Color.ink.opacity(0.18), lineWidth: 2.5)
                        .overlay {
                            Circle().trim(from: 0, to: max(0.03, upload.progress))
                                .stroke(Color.ink, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        .frame(width: 16, height: 16)
                    Text("\(Int(upload.progress * 100))%").font(.footnote.weight(.semibold).monospacedDigit())
                }
            }
            .foregroundStyle(Color.textPrimary)
            .padding(.horizontal, 12)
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
/// Needs the scroll phase and geometry readers of iOS 18; before that the feed simply has no pull.
private struct TrailingPull: ViewModifier {
    @Binding var pull: CGFloat
    @Binding var moving: Bool
    let threshold: CGFloat
    let onRelease: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    // Past the end of the content and of the room left after it (content insets included).
                    max(0, geometry.contentOffset.x + geometry.containerSize.width - geometry.contentSize.width - geometry.contentInsets.trailing)
                } action: { _, new in
                    // In steps of 2 pt: the page is not rebuilt on every frame of the pull.
                    let step = (new / 2).rounded() * 2
                    if step != pull { pull = step }
                }
                .onScrollPhaseChange { old, new in
                    let scrolling = new != .idle
                    if scrolling != moving { moving = scrolling }
                    if old == .interacting, new != .interacting, pull >= threshold { onRelease() }
                }
        } else {
            content
        }
    }
}

/// A glass capsule in the gap that opens on the right as the newest post is pulled to the left. The name of the app
/// writes itself as the pull grows, the L turns into the 7 at the threshold, and while the feed refreshes the 7
/// keeps turning over and back.
private struct PullHint: View {
    let pull: CGFloat
    let threshold: CGFloat
    let refreshing: Bool
    /// While it loads the capsule keeps its size and the letters come in one after another, again and again.
    @State private var loop: CGFloat = 0
    @State private var flip = false

    var body: some View {
        let progress = min(1, pull / threshold)
        let armed = progress >= 1
        LogoLoader(reveal: refreshing ? loop : progress, turned: refreshing ? flip : armed, width: 76)
            .foregroundStyle(Color.textPrimary)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .liquidGlass(Capsule())
            .offset(x: 130 - min(130, refreshing ? 130 : pull * 1.6))
            .frame(width: 130, alignment: .trailing)
            .clipped()
            .opacity(refreshing ? 1 : min(1, pull / 24))
            .task(id: refreshing) {
                var quiet = Transaction()
                quiet.disablesAnimations = true
                guard refreshing else {
                    withTransaction(quiet) { loop = 0; flip = false }
                    return
                }
                while !Task.isCancelled {
                    withTransaction(quiet) { loop = 0; flip = false }
                    withAnimation(.linear(duration: 1.0)) { loop = 1 }
                    try? await Task.sleep(for: .milliseconds(1100))
                    flip = true
                    try? await Task.sleep(for: .milliseconds(650))
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
