import SwiftUI

/// A page is drawn again only when its posts, its size or its place changed: without this every page that has been shown
/// was worked out again whenever anything moved.
extension PostPage: Equatable {
    static func == (a: PostPage, b: PostPage) -> Bool {
        a.posts == b.posts && a.size == b.size && a.beside == b.beside && a.zoom == b.zoom && a.chances == b.chances && a.first == b.first
    }
}

/// One page of the app: a post, or a whole trend. The picture stands on the left from edge to edge, and beside it the
/// spine: the places of the trend as a ladder of small pictures, and what can be done.
/// A sideways swipe, or a tap on the ladder, goes from one contender to the next while the spine stays where it is.
struct PostPage: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.feedMotion) private var motion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The posts of the trend, the leader first. An ordinary post is alone.
    let posts: [Post]
    let size: CGSize
    let focus: FeedFocus
    /// The conversation stands beside the page, on the unfolded screen.
    var beside = false
    /// Two fingers zoom the picture; the feed goes without, which saves it a recogniser and a scaled layer.
    var zoom = false
    /// It may open with a suggestion in place of the leader.
    var chances = false
    /// The contender the page opens with; the leader when nothing is said.
    var first: String?
    /// The speech bubble was tapped where the conversation stands beside.
    var onTalk: (() -> Void)?
    /// Opened for its comments: their window comes up with the page.
    var talks = false

    @State private var talking = false
    @Environment(\.railColumn) private var column
    @State private var chosen: String?
    /// The post whose conversation this page listens to.
    @State private var listening: String?
    @State private var editing = false
    @State private var deleting = false
    @State private var reporting = false
    @State private var pinch: CGFloat = 1
    @State private var pan: CGSize = .zero
    /// The caption is opened.
    @State private var reading = false

    private var post: Post { posts.first { $0.id == chosen } ?? posts[0] }
    private var root: String { store.library.root(of: posts[0].id) }
    private var trend: Bool { posts.count > 1 }
    /// How many there are, also those that have not been loaded.
    private var total: Int { max(posts.count, store.library.post(root)?.trendCount ?? 0) }
    private var place: Int { (posts.firstIndex { $0.id == post.id } ?? 0) + 1 }
    /// The place it has in the whole trend, which a suggested post from far down has before all above it are loaded.
    private var rank: Int { store.rank(place - 1, in: posts, of: root) }
    private var unseen: Bool {
        #if DEBUG
        if ScreenTour.screen == "chance" { return true }
        #endif
        return focus.current != root
    }
    private func caption(_ item: Post) -> String {
        #if DEBUG
        return ScreenTour.caption(item.caption)
        #else
        return item.caption
        #endif
    }
    private var mine: Bool { post.author == store.viewer }
    private var liked: Bool { post.liked(by: store.viewer) }
    private var saved: Bool { post.saved(by: store.viewer) }
    private var song: Song? { post.music.flatMap { SongBook.song($0) } }

    /// Room for the spine, a little more on the unfolded screen.
    private var spine: CGFloat { size.width >= 420 ? 76 : 66 }
    /// Only a trend has a ladder to show beside the picture. The picture of an ordinary post has the whole width.
    private var media: CGSize {
        let width = max(120, size.width - (trend ? spine : 0))
        // Four to five, as the pictures are taken; what stands under it always keeps its room.
        return CGSize(width: width, height: max(160, min(width * 1.25, size.height - names - (beside ? 6 : 62))))
    }
    /// How high the lines about the author are, under the picture.
    private var names: CGFloat { trend ? 68 : 54 }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                stage
                    .frame(width: media.width, height: media.height)
                    .overlay(alignment: .top) { sounds }
                    .clipped()
                    .modifier(InView { focus.see(root, $0) })
                if trend { about.frame(width: media.width, alignment: .topLeading).layoutPriority(1) } else { row }
                if !beside { foot }
                Spacer(minLength: 0)
            }
            if trend { side.frame(width: spine, height: size.height) }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
        .buttonStyle(.plain)
        .onAppear {
            if chosen == nil {
                let opening = (chances ? store.opening(root) : nil).flatMap { id in posts.contains { $0.id == id } ? id : nil }
                chosen = first ?? opening ?? posts[0].id
            }
            focus.choose(post.id, on: root)
        }
        .onChange(of: size) { reading = false }
        .onChange(of: focus.current) { _, now in if reading, now != root { reading = false } }
        .onChange(of: post.id) { _, id in
            reading = false
            MusicPlayer.shared.stop()
            focus.choose(id, on: root)
        }
        // The conversation is listened to as soon as the feed is still. Every listener that answers makes the whole
        // library publish again, so one started in the middle of a swipe costs a stutter.
        .task(id: post.id) {
            while motion.moving, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(80)) }
            guard !Task.isCancelled, listening != post.id else { return }
            if let listening { store.hideComments(listening) }
            listening = post.id
            store.showComments(post.id)
            // The next contender is ready before the swipe.
            if posts.indices.contains(place) { MediaLoader.prefetch([store.photo(posts[place])].compactMap { $0 }) }
        }
        // The places further down are there before the swipe comes to them.
        .task(id: "\(root) \(place)") {
            while motion.moving, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(80)) }
            guard !Task.isCancelled else { return }
            // Nobody has looked at this page yet: it begins with whoever leads, or with a suggestion from further down.
            let before = chosen
            if chances, unseen, let pick = await store.open(root), !Task.isCancelled, chosen == before, unseen {
                chosen = pick
                return
            }
            await store.climb(root, past: place, left: posts.count - place)
            if chances, unseen, chosen == before, store.opening(root) == nil, let best = store.trend(of: root).first?.id { chosen = best }
        }
        .onDisappear {
            if let listening { store.hideComments(listening) }
            listening = nil
            MusicPlayer.shared.stop(for: post.id)
        }
        .sensoryFeedback(.selection, trigger: chosen) { old, _ in old != nil }
        .modifier(CommentsOver(post: post, beside: beside, talks: talks, open: $talking))
        .fullScreenCover(isPresented: $editing) {
            EditCaptionView(caption: post.caption, place: post.place) { text, unplaced in try await store.edit(post.id, caption: text, unplaced: unplaced) }
        }
        .choice("Dlaczego zgłaszasz ten post?", message: "Zgłoszenie jest anonimowe. Ukryjemy ten post w Twoim feedzie.",
                isPresented: $reporting) {
            for reason in ReportReason.allCases {
                Choice(reason.title, reason.symbol) { Task { await store.report(post, reason: reason) } }
            }
        }
        .choice("Usunąć ten post?", message: "Usuniesz też komentarze i polubienia. Tej operacji nie można cofnąć.",
                isPresented: $deleting) {
            Choice("Usuń post", nil, .destructive) { store.remove(post.id) }
        }
        #if DEBUG
        .task {
            if ScreenTour.screen == "caption-long-open" { try? await Task.sleep(for: .seconds(2)); read(true) }
        }
        .task {
            guard let screen = ScreenTour.screen, ["report", "ask"].contains(screen), !ScreenTour.posed else { return }
            ScreenTour.posed = true
            try? await Task.sleep(for: .seconds(2))
            if screen == "report" { reporting = true } else { deleting = true }
        }
        #endif
    }

    // MARK: The picture

    @ViewBuilder private var stage: some View {
        if trend {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(posts) { item in
                        // Each caption is on its own page: a swipe that starts on it goes on to the next contender.
                        picture(item).frame(width: media.width, height: media.height)
                            .overlay(alignment: .bottomLeading) { said(item) }.clipped().id(item.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $chosen)
        } else {
            picture(post).frame(width: media.width, height: media.height).overlay(alignment: .bottomLeading) { said(post) }
        }
    }

    private func said(_ item: Post) -> some View {
        PictureCaption(text: caption(item), lines: beside ? 3 : 2, room: media.height * 0.6,
                       reading: Binding(get: { reading && item.id == post.id }, set: { read($0) }))
    }

    @ViewBuilder private func picture(_ item: Post) -> some View {
        let photo = Photo(url: store.photo(item), preview: store.preview(item))
        .overlay {
            if let film = item.film, let url = store.filmFile(item) {
                FilmPlayer(post: item, film: film, url: url, key: focus.key + item.id)
            } else if item.film == nil, let music = item.music {
                PhotoSong(post: item, music: music, key: focus.key + item.id)
            }
        }
        .overlay { if let music = item.music, music.words { SongWords(music: music, owner: item.id) } }
        .background(Color.surface)
        .contentShape(Rectangle())
        if zoom, !trend {
            // The empty tap lets a scroll that starts on the picture through.
            photo.scaleEffect(pinch).offset(pan)
                .background { PinchZoomLayer(scale: $pinch, offset: $pan) }
                .onTapGesture { sound(item) }
        } else if item.film != nil {
            photo.onTapGesture { sound(item) }
                .accessibilityElement(children: .contain)
        } else {
            photo.onTapGesture { sound(item) }
                .accessibilityElement(children: .ignore).accessibilityLabel(item.caption.isEmpty
                ? String(localized: "Zdjęcie: \(store.nick(item.author))") : item.caption)
        }
    }

    /// A tap on the picture turns the sound of the post on or off: that of the film, or the song of a photo.
    private func sound(_ item: Post) {
        if reading { read(false); return }
        let stage = FilmStage.shared, player = MusicPlayer.shared
        if item.film != nil { stage.loud.toggle(); return }
        guard let music = item.music, let song = SongBook.song(music) else { return }
        if player.owner == item.id {
            stage.loud = false
            player.stop(for: item.id)
        } else {
            stage.loud = true
            player.play(song, from: music.start, for: item.id, span: music.span)
        }
    }

    /// The song or the sound, at the top, where it is in nobody's way.
    private var sounds: some View {
        HStack(alignment: .top) {
            if let song, let music = post.music {
                MusicChip(song: song, music: music, owner: post.id)
            }
            Spacer(minLength: 0)
            if song == nil, post.film?.sound == true { FilmSoundButton() }
        }
        .padding(.horizontal, 10).padding(.top, 6)
        .environment(\.colorScheme, .dark)
    }

    /// The most liked comments under the post, one after another; an invitation while there are none. Unfolded, the whole
    /// conversation stands beside.
    private var foot: some View {
        Button { talking = true } label: {
            Group {
                if post.commentsCount == 0 {
                    Text(post.closed ? "Komentarze są wyłączone" : "Dodaj komentarz…").font(.footnote).foregroundStyle(Color.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                } else {
                    CommentStream(comments: post.previewSource, key: focus.key + post.id, roomy: size.height - media.height - names > 104)
                }
            }
            .padding(.leading, 14).padding(.trailing, 6).padding(.top, 8)
            .frame(width: media.width, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .clipped()
        .accessibilityLabel(post.commentsCount == 0 ? Text(post.closed ? "Komentarze są wyłączone" : "Dodaj komentarz") : Text("Komentarze, \(post.commentsCount)"))
    }

    // MARK: Under the picture of an ordinary post

    /// Who posted it, what can be done with it and the challenge, on one line.
    private var row: some View {
        HStack(spacing: 0) {
            NavigationLink(value: Route.profile(post.author)) {
                HStack(spacing: 9) {
                    Avatar(person: post.author, size: 36)
                    VStack(alignment: .leading, spacing: 0) {
                        PersonText(person: post.author).font(.subheadline.weight(.bold)).foregroundStyle(Color.textPrimary)
                        HStack(spacing: 4) {
                            if let published = post.published { AgeText(date: published, short: true) }
                            if post.friendsOnly { Image(systemName: "lock.fill").imageScale(.small).accessibilityLabel("Tylko dla znajomych") }
                            if let place = post.place { PlaceText(place) }
                        }
                        .font(.caption).foregroundStyle(Color.textSecondary)
                    }
                    .lineLimit(1)
                }
                .padding(.leading, 12).frame(height: 54).contentShape(Rectangle())
            }
            .accessibilityLabel("Profil \(store.name(post.author))")
            InviteTile(person: post.author, size: 28).padding(.leading, 8)
            Spacer(minLength: 0)
            // A long nick gives way, the numbers do not.
            tools.layoutPriority(1)
            Color.clear.frame(width: 6, height: 1)
        }
        .frame(width: media.width, height: 54)
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    // MARK: Under the picture of a trend

    /// Of a trend: who posted this one, and how the trend stands.
    private var about: some View {
        VStack(alignment: .leading, spacing: 5) {
            credit
            standings
        }
        .padding(.leading, 14).padding(.trailing, 6).padding(.top, 11)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func read(_ on: Bool) { withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) { reading = on } }

    /// Who posted it.
    private var credit: some View {
        HStack(spacing: 6) {
            NavigationLink(value: Route.profile(post.author)) {
                HStack(spacing: 6) {
                    Avatar(person: post.author, size: 20)
                    PersonText(person: post.author).font(.footnote.weight(.bold))
                        .foregroundStyle(Color.textPrimary)
                }
                .frame(minHeight: 24).contentShape(Rectangle())
            }
            .layoutPriority(1)
            InviteTile(person: post.author, size: 22)
            if let published = post.published { AgeText(date: published, short: true) }
            if let place = post.place { PlaceText(place) }
        }
        .font(.footnote).foregroundStyle(Color.textSecondary).lineLimit(1)
    }

    /// Who leads the trend and who began it: the same on every post of it. A tap goes to that post.
    private var standings: some View {
        HStack(spacing: 6) {
            // Why it is not the leader that stands here.
            let suggested = store.opening(root) == post.id && post.id != posts[0].id
            if suggested {
                Label("Dla Ciebie", systemImage: "sparkles").font(.caption2.weight(.semibold)).labelStyle(.titleAndIcon)
                    .foregroundStyle(Color.textPrimary).padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Color.ink.opacity(0.12), in: Tile())
            }
            sign("Prowadzi \(store.nick(posts[0].author))", filled: true, to: posts[0].id)
            if !suggested, let start = posts.first(where: { $0.id == root }) {
                sign("Start: \(store.nick(start.author))", filled: false, to: start.id)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    private func sign(_ text: LocalizedStringKey, filled: Bool, to id: String) -> some View {
        Button { withAnimation(reduceMotion ? nil : .snappy) { chosen = id } } label: {
            Text(text).font(.caption2.weight(.semibold)).lineLimit(1).truncationMode(.tail)
                .foregroundStyle(filled ? .white : Color.textPrimary)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(filled ? Color.brand : Color.ink.opacity(0.12), in: Tile())
                .padding(.vertical, 3).contentShape(Rectangle())
        }
    }

    // MARK: The spine

    private var side: some View {
        VStack(spacing: 0) {
            standing
            ladder.padding(.top, 6)
            Spacer(minLength: 4)
            tools
            Color.clear.frame(height: 8)
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    /// The place of the post that is looked at, large, and out of how many.
    private var standing: some View {
        VStack(spacing: 0) {
            Text(rank, format: .number).font(.heading(24)).monospacedDigit()
                .foregroundStyle(rank == 1 ? Color.brand : Color.textPrimary)
                .contentTransition(.numericText())
                .lineLimit(1).minimumScaleFactor(0.5)
            Text("z \(total)").font(.caption.weight(.semibold)).foregroundStyle(Color.textSecondary)
        }
        .animation(reduceMotion ? nil : .snappy, value: rank)
        .padding(.top, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Miejsce \(rank) z \(total)")
    }

    /// The places around this one, as small pictures; the ladder climbs along when somebody overtakes.
    private var ladder: some View {
        let open = store.offersTrend(post)
        // The free place at the foot takes one step of the ladder.
        let room = max(2, min(5, Int((size.height - (column == 0 ? 300 : 278)) / 46) - (open ? 1 : 0)))
        let start = max(0, min(place - 1 - room / 2, posts.count - room))
        return VStack(spacing: 5) {
            ForEach(Array(posts.dropFirst(start).prefix(room))) { item in
                let on = item.id == post.id
                Button { withAnimation(reduceMotion ? nil : .snappy) { chosen = item.id } } label: {
                    Photo(url: store.preview(item), maxSide: 160)
                        .frame(width: 34, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .opacity(on ? 1 : 0.55)
                        .overlay {
                            RoundedRectangle(cornerRadius: 9, style: .continuous).inset(by: -2.5)
                                .stroke(on ? Color.brand : .clear, lineWidth: 2)
                        }
                        .frame(width: spine).contentShape(Rectangle())
                }
                .accessibilityLabel("Pokaż post: \(store.nick(item.author))")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            if open { vacancy }
        }
        .animation(reduceMotion ? nil : .snappy, value: posts.map(\.id))
    }

    /// The next place of the trend, always the last of the ladder: here one's own picture could be. It does what the sign beside the heart
    /// does, so it is not read out a second time.
    private var vacancy: some View {
        Button { store.challenge(post) } label: {
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.ink.opacity(0.1))
                .overlay { Image(systemName: "plus").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.textPrimary) }
                .frame(width: 34, height: 40)
                .frame(width: spine).contentShape(Rectangle())
        }
        .buttonStyle(RailPress())
        .switchedOff(store.isPrivate)
        .accessibilityHidden(true)
    }

    private var tools: some View {
        // Down the spine of a trend, along the line of an ordinary post.
        let line = trend ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 0))
        return line {
            Button { store.toggleLike(post.id) } label: {
                tool(liked ? "heart.fill" : "heart", count: post.likeCount, tint: liked ? Color.liked : Color.textPrimary)
            }
            .symbolEffect(.bounce, value: liked)
            .sensoryFeedback(.impact(weight: .light), trigger: liked) { _, now in now }
            .accessibilityLabel(liked ? LocalizedStringKey("Cofnij polubienie") : LocalizedStringKey("Polub"))
            .accessibilityValue("\(post.likeCount)")
            .accessibilityIdentifier("like-\(post.id)")
            Button { if let onTalk { onTalk() } else { talking = true } } label: { tool("text.bubble", count: post.commentsCount) }
            .accessibilityLabel("Komentarze, \(post.commentsCount)")
            if store.offersTrend(post) { challenge }
            options
        }
        .buttonStyle(RailPress())
    }

    private func tool(_ symbol: String, count: Int, tint: Color = .textPrimary) -> some View {
        let pair = trend ? AnyLayout(VStackLayout(spacing: 1)) : AnyLayout(HStackLayout(spacing: 4))
        return pair {
            Image(systemName: symbol).font(.system(size: 22, weight: .semibold)).foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .frame(height: 27)
            // No zero: a number appears with the first one.
            if trend || count > 0 { Text(count, format: .number.notation(.compactName))
                .font(.caption.weight(.semibold)).monospacedDigit().lineLimit(1)
                .foregroundStyle(Color.textPrimary)
                .contentTransition(.numericText()).animation(.snappy, value: count)
                .fixedSize()
                .opacity(count > 0 ? 1 : 0) }
        }
        .padding(.horizontal, trend ? 0 : 5)
        .frame(minWidth: trend ? spine : 38).frame(height: 48)
        .contentShape(Rectangle())
    }

    /// Save and share for everybody, edit and delete for the author, report for the others.
    private var options: some View {
        ChoiceMenu(pose: "postmenu") {
            Choice(saved ? "Usuń z zapisanych" : "Zapisz post", saved ? "bookmark.fill" : "bookmark", quick: true) { store.toggleSave(post.id) }
            // The link opens the post in the app. Of what is for friends only, others pass nothing on.
            if !post.friendsOnly || mine {
                Choice("Udostępnij", "square.and.arrow.up", quick: true) { ShareSheet.show(AppLink.post(post.id).url) }
                Choice(post.film != nil ? "Wyślij film" : "Wyślij zdjęcie", post.film != nil ? "film" : "photo", quick: true) {
                    PhoneSaver.shared.send { try await PhoneCopy.of(post, store) }
                }
            }
            if mine {
                Choice("Zapisz na telefon", "square.and.arrow.down", quick: true) { PhoneSaver.shared.keep { try await PhoneCopy.of(post, store) } }
            }
            if let song, song.online, let page = URL(string: song.link) {
                Choice("Cały utwór", "arrow.up.right") { UIApplication.shared.open(page) }
            }
            if let music = post.music, song != nil {
                Choice("Użyj tego dźwięku", "music.note") { store.use(music) }
            }
            if mine {
                Choice("Edytuj opis", "pencil") { editing = true }
                Choice(post.closed ? "Włącz komentarze" : "Wyłącz komentarze", post.closed ? "text.bubble" : "bubble.left.and.exclamationmark.bubble.right") {
                    store.close(post, !post.closed)
                }
                Choice("Usuń post", "trash", .destructive) { deleting = true }
            } else {
                Choice("Zgłoś post", "flag", .destructive) { reporting = true }
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 19, weight: .semibold)).foregroundStyle(Color.textPrimary)
                .frame(width: trend ? spine : 34, height: trend ? 38 : 48).contentShape(Rectangle())
        }
        .accessibilityLabel("Opcje posta")
    }

    /// Answer this with a post of your own: one of the signs of the post, in the colour of the app.
    private var challenge: some View {
        Button { store.challenge(post) } label: {
            TrendMark(height: 20)
                .foregroundStyle(Color.brand)
                .frame(width: trend ? spine : 36, height: 48)
                .contentShape(Rectangle())
        }
        .switchedOff(store.isPrivate)
        .accessibilityLabel("Trenduj ten post")
        .accessibilityHint("Odpowiedz swoim zdjęciem albo filmem i powalcz o miejsce w trendzie")
        .accessibilityIdentifier("challenge-\(post.id)")
    }
}

/// Beside the author's name when they are not a friend: one tap invites them, or accepts when they have asked. A second
/// tap takes the invitation back.
struct InviteTile: View {
    @EnvironmentObject private var store: SocialStore
    let person: Person
    let size: CGFloat

    var body: some View {
        let relation = store.relation(to: person)
        if person != store.viewer, relation != .friend, relation != .stranger || store.acceptsInvites(person) {
            Button {
                store.setRelation(relation == .stranger ? .sent : relation == .incoming ? .friend : .stranger, to: person)
            } label: {
                Image(systemName: relation == .sent ? "checkmark" : "person.fill.badge.plus")
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(relation == .sent ? Color.textSecondary : Color.brand)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: size, height: size)
                    .background(Color.ink.opacity(0.1), in: Circle())
                    // Small beside the name, but easy to hit.
                    .padding(7).contentShape(Rectangle()).padding(-7)
            }
            .buttonStyle(RailPress())
            .accessibilityLabel(relation == .sent ? LocalizedStringKey("Cofnij zaproszenie")
                                : relation == .incoming ? LocalizedStringKey("Akceptuj") : LocalizedStringKey("Zaproś do znajomych"))
        }
    }
}

/// What the author wrote, on the soft foot of the picture. A long caption opens there.
private struct PictureCaption: View {
    let text: String
    let lines: Int
    /// How high it may be when it is open.
    let room: CGFloat
    @Binding var reading: Bool
    @State private var cut = false
    @State private var whole: CGFloat = 0

    var body: some View {
        if !text.isEmpty {
            Group {
                if reading {
                    WholeCaption(text: text, whole: whole, room: room) { reading = false }
                        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 2)
                        .clipped().modifier(SoftFoot(shade: 0.6))
                } else {
                    CaptionText(text: text, lines: lines, quiet: .white.opacity(0.85), cut: $cut, whole: $whole) { reading = true }
                        .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 11)
                        .modifier(SoftFoot(shade: 0.45))
                        // With nothing to tap in it, it leaves the tap to the picture.
                        .allowsHitTesting(cut || CaptionText.tappable(text))
                }
            }
            .font(.subheadline.weight(.medium)).foregroundStyle(.white)
            .environment(\.overPicture, true)
            .environment(\.colorScheme, .dark)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
    }
}

/// The foot of a picture turns soft and a little darker under words, without an edge anywhere: the blur begins at
/// nothing above them and is full where they stand.
struct SoftFoot: ViewModifier {
    /// How dark it is at the very bottom.
    let shade: Double
    private static let rise: CGFloat = 44

    func body(content: Content) -> some View {
        content.frame(maxWidth: .infinity, alignment: .leading).background {
            GeometryReader { place in
                // Where the words begin, as a part of the whole.
                let start = Self.rise / max(place.size.height, 1)
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.35), location: start * 0.55),
                                                     .init(color: .black, location: min(start * 1.15, 1))], startPoint: .top, endPoint: .bottom))
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(shade * 0.6), location: start),
                                           .init(color: .black.opacity(shade), location: 1)], startPoint: .top, endPoint: .bottom)
                }
            }
            .padding(.top, -Self.rise)
            .allowsHitTesting(false)
        }
    }
}

/// Comments that rise one after another, like under a live stream: the most liked first, a few at a time, and only on
/// the page that is being watched.
struct CommentStream: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var stage = FilmStage.shared
    let comments: [Comment]
    let key: String
    /// Room for three at a time instead of two.
    var roomy = false
    @State private var shown: [Comment] = []

    private struct Run: Equatable {
        let on: Bool
        let ids: [UUID]
    }

    private var order: [Comment] {
        comments.sorted { (a: Comment, b: Comment) -> Bool in
            if a.likeCount != b.likeCount { return a.likeCount > b.likeCount }
            let first: Date = a.created ?? .distantPast, second: Date = b.created ?? .distantPast
            return first > second
        }
    }

    /// The nick that a line begins with, and the sign of a checked account.
    private func who(_ person: Person) -> Text {
        let nick = Text(verbatim: store.nick(person)).bold()
        guard store.verified(person) != nil else { return nick + Text(verbatim: "  ") }
        return nick + Text(verbatim: " ") + Text(Image(systemName: "checkmark.square.fill")).foregroundStyle(Color.brand) + Text(verbatim: "  ")
    }

    var body: some View {
        let order = order
        let most = roomy ? 3 : 2
        // The first ones are there from the start; nobody waits for them to come one by one.
        let rows = shown.isEmpty ? Array(order.prefix(most)) : shown
        VStack(alignment: .leading, spacing: 7) {
            ForEach(rows) { item in
                HStack(spacing: 7) {
                    Avatar(person: item.author, size: 22)
                    (who(item.author) + Text(Mentions.attributed(item.text, linked: false) { store.person(handle: $0) != nil }))
                        .font(.footnote).lineLimit(1).multilineTextAlignment(.leading)
                    if item.likeCount > 0 {
                        Label("\(item.likeCount)", systemImage: "heart.fill").labelStyle(.titleAndIcon)
                            .font(.caption.weight(.medium)).foregroundStyle(Color.textSecondary)
                    }
                }
                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
            }
        }
        .foregroundStyle(Color.textPrimary)
        .frame(maxWidth: .infinity, minHeight: 1, alignment: .leading)
        .contentShape(Rectangle())
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .task(id: Run(on: stage.current == key, ids: order.map(\.id))) {
            shown = Array(order.prefix(most))
            // As many as fit, or fewer, stay; more of them go round.
            guard stage.current == key, order.count > most, !reduceMotion else { return }
            var next = most
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.4))
                guard !Task.isCancelled else { return }
                let item = order[next % order.count]
                next += 1
                withAnimation(.spring(response: 0.6, dampingFraction: 0.9)) {
                    shown.removeAll { $0.id == item.id }
                    shown.append(item)
                    if shown.count > most { shown.removeFirst() }
                }
            }
        }
    }
}
