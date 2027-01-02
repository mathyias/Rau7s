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

/// Nothing but what was posted, one after another. A tap turns the sound on or off, two quick ones are a heart, and a
/// finger to the side closes it.
struct Theatre: View {
    let show: Show

    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.railColumn) private var column
    @ObservedObject private var stage = FilmStage.shared
    @State private var posts: [String] = []
    @State private var current: String?
    @State private var since = Date()
    @State private var bringing = false
    private static let key = "full:"

    private var shown: [Post] { posts.compactMap { store.library.post($0) } }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let edge = proxy.safeAreaInsets.trailing
                let plan = ShowPlan(proxy, column: column > 0 ? column : edge >= 40 ? edge : 0)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(shown) { post in
                            ShowPage(post: post, plan: plan, key: Self.key + post.id,
                                     moment: post.id == show.first ? show.moment : nil) { visit(post.author) }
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
            MusicPlayer.shared.stop()
            stage.giveBack()
        }
        .onChange(of: current) { old, now in
            guard let now else { return }
            if let old { store.watched(old, seconds: Date().timeIntervalSince(since)) }
            since = Date()
            stage.show(Self.key + now)
            ahead(of: now)
        }
        // What lies under a cover may not hear of a link before the cover is gone.
        .onReceive(PushCenter.shared.$link) { if $0 != nil { dismiss() } }
    }

    private func visit(_ person: Person) {
        PushCenter.shared.link = .person(String(store.handle(person).dropFirst()).lowercased())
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
/// large as it goes. Who posted it stands below, never on it.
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
    let visit: () -> Void

    var body: some View {
        let liked = post.liked(by: store.viewer)
        ZStack(alignment: .topLeading) {
            Color.black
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
                .modifier(PictureTaps(like: { store.like(post) }) { FilmStage.shared.loud.toggle() })
                .frame(width: plan.picture.width, height: plan.picture.height)
                .clipShape(RoundedRectangle(cornerRadius: plan.over ? 0 : 18, style: .continuous))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(post.caption.isEmpty ? String(localized: "Zdjęcie: \(store.nick(post.author))") : post.caption)
                .accessibilityIdentifier("full-picture")
                .placed(plan.picture)
            HStack(spacing: 9) {
                Button(action: visit) {
                    HStack(spacing: 9) {
                        Avatar(person: post.author, size: 32)
                        PersonText(person: post.author).font(.subheadline.weight(.bold)).lineLimit(1)
                    }
                    .frame(height: 50).contentShape(Rectangle())
                }
                .accessibilityLabel("Profil \(store.name(post.author))")
                Spacer(minLength: 8)
                Button { store.toggleLike(post.id) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: liked ? "heart.fill" : "heart").font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(liked ? Color.liked : .white).contentTransition(.symbolEffect(.replace))
                        if post.likeCount > 0 {
                            Text(post.likeCount, format: .number.notation(.compactName)).font(.caption.weight(.semibold)).monospacedDigit()
                                .contentTransition(.numericText())
                        }
                    }
                    .frame(minWidth: 44, minHeight: 50).contentShape(Rectangle())
                }
                .symbolEffect(.bounce, value: liked)
                .accessibilityLabel(liked ? LocalizedStringKey("Cofnij polubienie") : LocalizedStringKey("Polub"))
                .accessibilityValue("\(post.likeCount)")
            }
            .buttonStyle(RailPress()).foregroundStyle(.white)
            .dynamicTypeSize(...DynamicTypeSize.large)
            .placed(plan.foot)
        }
    }
}

/// A tap on a picture, and two quick ones, which give it a heart where the finger was.
struct PictureTaps: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
                like()
                let heart = Heart(place: place)
                hearts.append(heart)
                Task {
                    try? await Task.sleep(for: .milliseconds(900))
                    hearts.removeAll { $0.id == heart.id }
                }
            }
            .onTapGesture { tap() }
            .sensoryFeedback(.impact(weight: .medium), trigger: hearts.count) { old, now in now > old }
            .accessibilityAction(named: "Polub") { like() }
    }
}

/// It springs up under the finger, stands for a moment and rises away.
private struct BigHeart: View {
    let still: Bool
    private enum Step { case hidden, large, rest, gone }
    @State private var step = Step.hidden

    var body: some View {
        heart.task {
            withAnimation(.spring(duration: 0.22, bounce: 0.45)) { step = .large }
            try? await Task.sleep(for: .milliseconds(220))
            withAnimation(.easeOut(duration: 0.28)) { step = .rest }
            try? await Task.sleep(for: .milliseconds(360))
            withAnimation(.easeIn(duration: 0.24)) { step = .gone }
        }
    }

    private var heart: some View {
        Image(systemName: "heart.fill").font(.system(size: 92, weight: .bold))
            .foregroundStyle(Color.liked)
            .shadow(color: .black.opacity(0.28), radius: 10, y: 3)
            .scaleEffect(still ? 1 : step == .hidden ? 0.3 : step == .large ? 1.12 : step == .rest ? 1 : 0.9)
            .offset(y: !still && step == .gone ? -46 : 0)
            .opacity(step == .hidden || step == .gone ? 0 : 1)
    }
}
