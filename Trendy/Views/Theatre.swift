import AVFoundation
import SwiftUI

/// The pictures and films of a list, opened on the whole screen at one of them.
struct Show: Identifiable {
    let id = UUID()
    /// Posts, in the order of the list they were opened from.
    let posts: [String]
    let first: String
    /// Where the film of the first one was.
    var moment: CMTime?
    /// The list goes on: more is fetched towards its end.
    var endless = false
}

/// What was posted and little else, one after another. A tap turns the sound on or off, two quick ones are a heart, and a
/// finger to the side closes it.
struct Theatre: View {
    let show: Show

    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.railColumn) private var column
    @Environment(\.openURL) private var openURL
    @ObservedObject private var stage = FilmStage.shared
    @State private var posts: [String] = []
    @State private var current: String?
    @State private var since = Date()
    @State private var bringing = false
    /// The post whose conversation is listened to.
    @State private var listening: String?
    private static let key = "full:"

    private var shown: [Post] { posts.compactMap { store.library.post($0) }.filter { !store.isHidden($0) } }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let edge = proxy.safeAreaInsets.trailing
                let plan = ShowPlan(proxy, column: column > 0 ? column : edge >= 40 ? edge : 0)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(shown) { post in
                            ShowPage(post: post, plan: plan, key: Self.key + post.id,
                                     moment: post.id == show.first ? show.moment : nil, seen: post.id == current)
                                .frame(width: plan.screen.width, height: plan.screen.height, alignment: .topLeading)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
                .scrollPosition(id: $current)
                .scrollIndicators(.hidden)
                .frame(width: plan.screen.width, height: plan.screen.height)
                .ignoresSafeArea()
                .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { value in
                    if value.translation.width > 90, abs(value.translation.height) < value.translation.width * 0.5 { dismiss() }
                })
            }
            .background(Color.black.ignoresSafeArea())
            .toolbarBackground(.hidden, for: .navigationBar)
            .rail {
                if let post = current.flatMap({ store.library.post($0) }), post.music != nil || post.film?.sound == true {
                    Button { stage.loud.toggle() } label: {
                        Image(systemName: stage.loud ? "speaker.wave.2.fill" : "speaker.slash.fill").contentTransition(.symbolEffect(.replace))
                    }
                    .accessibilityLabel(stage.loud ? LocalizedStringKey("Wycisz film") : LocalizedStringKey("Włącz dźwięk filmu"))
                }
            }
            .backTile()
            .environment(\.railShade, true)
        }
        // Names and tags lead to pages under this one.
        .environment(\.openURL, OpenURLAction { url in
            store.leaveShow { openURL(url) }
            return .handled
        })
        .notice("Zgłoszenie wysłane", $store.notice)
        .modifier(SocialError(over: true))
        .savesToPhone()
        .environment(\.colorScheme, .dark)
        .onAppear {
            guard posts.isEmpty else { return }
            posts = show.posts
            current = show.first
            stage.take(Self.key)
            stage.show(Self.key + show.first)
            since = Date()
            ahead(of: show.first)
        }
        .onDisappear {
            if let current { store.watched(current, seconds: Date().timeIntervalSince(since)) }
            listen(to: nil)
            MusicPlayer.shared.stop()
            stage.giveBack()
        }
        .onChange(of: current) { old, now in
            guard let now, now != old else { return }
            if let old { store.watched(old, seconds: Date().timeIntervalSince(since)) }
            since = Date()
            stage.show(Self.key + now)
            ahead(of: now)
        }
        // Once it rests: whoever goes past does not read it.
        .task(id: current) {
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { listen(to: current) }
        }
        // Reported or deleted, it gives its place to the next one.
        .onChange(of: shown.map(\.id)) { old, now in
            guard let current, !now.contains(current) else { return }
            guard !now.isEmpty else { return dismiss() }
            self.current = now[min(old.firstIndex(of: current) ?? 0, now.count - 1)]
        }
        // What lies under a cover may not hear of a link before the cover is gone.
        .onReceive(PushCenter.shared.$link) { if $0 != nil { dismiss() } }
    }

    private func listen(to id: String?) {
        guard listening != id else { return }
        if let listening { store.hideComments(listening) }
        listening = id
        if let id { store.showComments(id) }
    }

    /// The next pictures are there before the finger, and the list grows before it ends.
    private func ahead(of id: String) {
        guard let place = posts.firstIndex(of: id) else { return }
        MediaLoader.prefetch(posts.dropFirst(place + 1).prefix(2).compactMap { store.library.post($0) }.compactMap { store.photo($0) })
        guard show.endless, !bringing, posts.count - place < 6 else { return }
        bringing = true
        Task {
            _ = await store.older()
            let there = Set(posts.map { store.library.root(of: $0) })
            posts += store.feedPosts.filter { !there.contains(store.library.root(of: $0.id)) }.map(\.id)
            bringing = false
        }
    }
}

/// Where the picture stands: on the folded Duo as wide as the screen and at its very top, elsewhere in the middle, as
/// large as it goes. Who posted it and the signs of the post stand below, never on it.
private struct ShowPlan {
    let screen: CGSize
    let picture: CGRect
    let foot: CGRect
    /// The corners are the screen's own.
    let over: Bool

    init(_ proxy: GeometryProxy, column: CGFloat) {
        let plan = StagePlan(proxy, column: column), inset = proxy.safeAreaInsets
        screen = plan.screen
        over = plan.over
        if over {
            picture = plan.picture
            foot = CGRect(x: 14, y: picture.maxY, width: screen.width - column - 18, height: max(54, screen.height - picture.maxY - 12))
        } else {
            let under: CGFloat = 58
            let room = CGSize(width: max(1, proxy.size.width), height: max(1, proxy.size.height - 10))
            let width = max(1, min(room.width, (room.height - under) * 0.8)), high = width * 1.25
            let middle = inset.leading + proxy.size.width / 2
            let y = inset.top + 5 + max(0, (room.height - high - under) / 2)
            picture = CGRect(x: middle - width / 2, y: y, width: width, height: high)
            foot = CGRect(x: picture.minX + 10, y: picture.maxY, width: width - 20, height: under)
        }
    }
}

private struct ShowPage: View {
    @EnvironmentObject private var store: SocialStore
    let post: Post
    let plan: ShowPlan
    let key: String
    let moment: CMTime?
    /// It is the one on the screen.
    let seen: Bool
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reading = false
    @State private var talking = false

    private var caption: String {
        #if DEBUG
        return ScreenTour.caption(post.caption)
        #else
        return post.caption
        #endif
    }
    private func read(_ on: Bool) { withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) { reading = on } }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black
            picture
                .overlay(alignment: .bottomLeading) {
                    PictureCaption(text: caption, lines: 2, room: plan.picture.height * 0.6,
                                   reading: Binding(get: { reading }, set: { read($0) }))
                }
                .clipShape(RoundedRectangle(cornerRadius: plan.over ? 0 : 18, style: .continuous))
                .placed(plan.picture)
            HStack(spacing: 0) {
                Button { if let page = store.link(to: post.author) { openURL(page) } } label: {
                    HStack(spacing: 9) {
                        Avatar(person: post.author, size: 32)
                        PersonText(person: post.author).font(.subheadline.weight(.bold)).lineLimit(1)
                    }
                    .frame(height: 50).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Profil \(store.name(post.author))")
                Spacer(minLength: 8)
                PostTools(post: post, pose: seen ? "theatremenu" : "") { talking = true }.layoutPriority(1)
            }
            .foregroundStyle(.white)
            .dynamicTypeSize(...DynamicTypeSize.large)
            .placed(plan.foot)
        }
        .modifier(CommentsOver(post: post, beside: false, talks: false, open: $talking))
        .onChange(of: seen) { _, on in if !on { reading = false } }
        #if DEBUG
        .task {
            guard seen, ScreenTour.screen == "theatretalk", !ScreenTour.posed else { return }
            ScreenTour.posed = true
            try? await Task.sleep(for: .seconds(2))
            talking = true
        }
        #endif
    }

    private var picture: some View {
        Photo(url: store.photo(post), preview: store.preview(post))
            .overlay {
                if let film = post.film, let url = store.filmFile(post) {
                    FilmPlayer(post: post, film: film, url: url, key: key, owner: key, from: moment)
                } else if let music = post.music {
                    PhotoSong(post: post, music: music, key: key, owner: key)
                }
            }
            .overlay { if let music = post.music, music.words { SongWords(music: music, owner: key) } }
            .contentShape(Rectangle())
            .modifier(PictureTaps(liked: post.liked(by: store.viewer), like: { store.like(post) }) { if reading { read(false) } else { FilmStage.shared.loud.toggle() } })
            .frame(width: plan.picture.width, height: plan.picture.height)
            .clipped()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(post.caption.isEmpty ? String(localized: "Zdjęcie: \(store.nick(post.author))") : post.caption)
            .accessibilityIdentifier("full-picture")
    }
}

/// A tap on a picture, and two quick ones, which give it a heart where the finger was.
struct PictureTaps: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// It has a heart already: two taps do nothing until that one is taken back.
    let liked: Bool
    let like: () -> Void
    let tap: () -> Void
    @State private var hearts: [Heart] = []

    private struct Heart: Identifiable {
        let id = UUID()
        let place: CGPoint
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                ZStack {
                    ForEach(hearts) { heart in BigHeart(still: reduceMotion).position(heart.place) }
                }
                .allowsHitTesting(false).accessibilityHidden(true)
            }
            .onTapGesture(count: 2) { place in
                guard !liked else { return }
                like()
                let heart = Heart(place: place)
                hearts.append(heart)
                Task {
                    try? await Task.sleep(for: .milliseconds(1100))
                    hearts.removeAll { $0.id == heart.id }
                }
            }
            .onTapGesture { tap() }
            .sensoryFeedback(.impact(weight: .medium), trigger: hearts.count) { old, now in now > old }
            .accessibilityAction(named: "Polub") { like() }
    }
}

/// It springs up under the finger a little aslant, throws off a ring and some small ones, beats once and flies away.
private struct BigHeart: View {
    let still: Bool
    private enum Step { case hidden, large, rest, beat, gone }
    @State private var step = Step.hidden
    @State private var burst = false
    @State private var lean = Double.random(in: -16...16)
    private static let sparks: [(angle: Double, far: CGFloat, size: CGFloat)] =
        [(-100, 92, 15), (-58, 78, 11), (-18, 94, 14), (28, 76, 10), (152, 76, 11), (198, 94, 14), (238, 80, 10)]

    var body: some View {
        ZStack {
            if !still {
                Circle().strokeBorder(Color.liked, lineWidth: burst ? 0.5 : 9)
                    .frame(width: 170, height: 170).scaleEffect(burst ? 1 : 0.25).opacity(burst ? 0 : 0.8)
                ForEach(Self.sparks.indices, id: \.self) { index in
                    let spark = Self.sparks[index], angle = spark.angle * .pi / 180
                    Image(systemName: "heart.fill").font(.system(size: spark.size, weight: .bold))
                        .foregroundStyle(index.isMultiple(of: 2) ? Color.liked : .white)
                        .scaleEffect(burst ? 0.35 : 1).opacity(burst ? 0 : 1)
                        .offset(x: burst ? cos(angle) * spark.far : 0, y: burst ? sin(angle) * spark.far : 0)
                }
                .opacity(step == .hidden ? 0 : 1)
            }
            heart
        }
        .frame(width: 200, height: 200)
        .task {
            withAnimation(.spring(duration: 0.3, bounce: 0.5)) { step = .large }
            withAnimation(.easeOut(duration: 0.6).delay(0.05)) { burst = true }
            try? await Task.sleep(for: .milliseconds(260))
            withAnimation(.easeInOut(duration: 0.14)) { step = .rest }
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation(.spring(duration: 0.22, bounce: 0.4)) { step = .beat }
            try? await Task.sleep(for: .milliseconds(270))
            withAnimation(.easeIn(duration: 0.28)) { step = .gone }
        }
    }

    private var size: CGFloat {
        switch step {
        case .hidden: 0.2
        case .large: 1.1
        case .rest: 0.96
        case .beat: 1.06
        case .gone: 0.7
        }
    }

    private var heart: some View {
        Image(systemName: "heart.fill").font(.system(size: 88, weight: .bold))
            .foregroundStyle(Color.liked)
            .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
            .scaleEffect(still ? 1 : size)
            .rotationEffect(.degrees(still ? 0 : step == .gone ? -lean : step == .hidden ? lean * 2.4 : lean))
            .offset(y: !still && step == .gone ? -90 : 0)
            .opacity(step == .hidden || step == .gone ? 0 : 1)
    }
}
