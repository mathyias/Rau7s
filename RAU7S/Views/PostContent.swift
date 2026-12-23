import SwiftUI

/// How a post is shown.
enum PostStyle { case feed, detail, film }

/// A post is drawn again only when it, its look or its size changed: the feed keeps every post it has shown, and
/// without this each of them was worked out again whenever anything moved.
extension PostContent: Equatable {
    static func == (a: PostContent, b: PostContent) -> Bool {
        a.post == b.post && a.style == b.style && a.media == b.media && a.answer == b.answer && a.rounded == b.rounded
            && a.talk == b.talk && a.key == b.key && a.insets == b.insets
    }
}

/// One post. In the feed and on its own page it lies flat on the background: who posted it, the picture from edge to
/// edge, what can be done with it, the words and the beginning of the conversation. A film can also fill the screen.
struct PostContent: View {
    @EnvironmentObject private var store: SocialStore
    /// True while this page has the listener for the talk of its post running.
    @State private var listening = false
    @Environment(\.feedMotion) private var motion
    @Environment(\.dynamicTypeSize) private var typeSize
    let post: Post
    let style: PostStyle
    /// The height of the picture (of the whole page for a film that fills the screen).
    let media: CGFloat
    /// The friend's photo, when the post is a shared moment that has been answered.
    var answer: Post?
    /// The page the post is on, see FeedFocus.
    var key = ""
    /// Beside something else, on the unfolded screen, the picture has soft corners; from edge to edge it has none.
    var rounded = false
    /// The beginning of the conversation under the post; left out where the whole of it stands beside it.
    var talk = true
    /// What the system keeps for itself around a film that fills the screen.
    var insets = EdgeInsets()
    /// Told when most of the picture comes into view or leaves it.
    var seen: ((Bool) -> Void)?
    /// Where the conversation stands beside the feed, the speech bubble goes there instead of opening a page.
    var onTalk: (() -> Void)?
    private var detail: Bool { style == .detail }
    /// True while the frames around the shutter are being played on the card.
    @State private var playing = false
    /// Every play is a player of its own: started again while the last one still fades out, it would otherwise get that
    /// finished one back, and nothing would move.
    @State private var run = 0
    /// The moment plays because a finger holds the photo, and stops with it.
    @State private var holding = false
    @State private var holdStartedSong = false
    @State private var locked = false
    @AppStorage("momentHintSeen") private var hintSeen = false
    @State private var shareImage: (url: URL, image: Image)?
    @State private var editing = false
    @State private var deleting = false
    @State private var reporting = false
    @State private var pinch: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var captionOpen = false
    @AppStorage("commentOrder") private var orderRaw = CommentOrder.newest.rawValue

    private var mine: Bool { post.author == store.viewer }
    private var liked: Bool { post.liked(by: store.viewer) }
    private var saved: Bool { post.saved(by: store.viewer) }

    var body: some View {
        Group {
            if style == .film { filmPage } else { flat }
        }
        .buttonStyle(.plain)
        // The talk of a post is listened to as soon as the feed is still. Every listener that answers makes the whole
        // library publish again and the whole feed draw again, so one started in the middle of a swipe, by a page
        // that is only passing by, costs a stutter; the page the feed stops on gets its listener at once.
        #if DEBUG
        .onAppear { if ScreenTour.screen == "locked" { locked = true } }
        .task {
            // Held for good, for the picture of the bar.
            while ScreenTour.screen == "hold", !Task.isCancelled {
                play()
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        #endif
        .task(id: post.id) {
            while motion.moving, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(80)) }
            guard !Task.isCancelled, !listening else { return }
            listening = true
            store.showComments(post.id)
            // The recording of a post that is being looked at is fetched ahead, so a held photo moves at once.
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled, !motion.moving { MediaLoader.prefetch(films.compactMap { store.live($0) }) }
        }
        .onDisappear {
            if listening {
                listening = false
                store.hideComments(post.id)
            }
            MusicPlayer.shared.stop(for: post.id)
            shareImage = nil
        }
        .fullScreenCover(isPresented: $editing) {
            EditCaptionView(caption: post.caption) { text in
                try await store.edit(post.id, caption: text)
            }
        }
        .confirmationDialog("Dlaczego zgłaszasz ten post?", isPresented: $reporting, titleVisibility: .visible) {
            ForEach(ReportReason.allCases) { reason in
                Button(reason.title) { Task { await store.report(post, reason: reason) } }
            }
            Button("Anuluj", role: .cancel) {}
        } message: {
            Text("Zgłoszenie jest anonimowe. Ukryjemy ten post w Twoim feedzie.")
        }
        .confirmationDialog(post.film == nil ? LocalizedStringKey("Usunąć zdjęcie razem z jego nagraniem RAULS?")
                            : LocalizedStringKey("Usunąć film razem z jego nagraniem RAULS?"), isPresented: $deleting, titleVisibility: .visible) {
            Button("Usuń post", role: .destructive) { store.remove(post.id) }
            Button("Anuluj", role: .cancel) {}
        } message: { Text("Usuniesz też komentarze i polubienia. Tej operacji nie można cofnąć.") }
    }

    private var flat: some View {
        VStack(alignment: .leading, spacing: 0) {
            byline
            mainImage
                .frame(maxWidth: .infinity)
                .frame(height: media)
                .background(Color.surface)
                .overlay(alignment: .bottom) { sounds }
                .overlay { momentNotes }
                .clipShape(RoundedRectangle(cornerRadius: rounded ? 18 : 0, style: .continuous))
                .modifier(InView(report: seen))
                .padding(.horizontal, rounded ? 16 : 0)
            actions
            VStack(alignment: .leading, spacing: 7) {
                likedByRow(on: Color.canvas)
                if !post.caption.isEmpty { caption }
                if style == .feed, talk { conversation }
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, detail ? 6 : 22)
    }

    /// On the picture itself lies only what belongs to it: its song or sound, and the sign that it moves.
    private var sounds: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                if post.music?.words == true { RunningWords(owner: post.id).padding(.leading, 2) }
                if let song, let music = post.music {
                    MusicChip(song: song, start: music.start, owner: post.id, film: post.film != nil)
                }
            }
            Spacer(minLength: 0)
            if song == nil, post.film?.sound == true { FilmSoundButton() }
            if playable {
                Button { play() } label: {
                    RaulsBadge(height: 9).frame(height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Odtwórz moment")
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 4)
        .opacity(playing ? 0 : 1)
        .allowsHitTesting(!playing)
        .environment(\.colorScheme, .dark)
    }

    /// A film on the whole screen: who and what at the foot, the actions beside it, in reach of the thumb.
    private var filmPage: some View {
        mainImage
            .frame(maxWidth: .infinity)
            .frame(height: media)
            .background(.black)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 10) {
                    if post.music?.words == true { RunningWords(owner: post.id) }
                    HStack(spacing: 10) {
                        NavigationLink(value: Route.profile(post.author)) {
                            HStack(spacing: 10) {
                                Avatar(person: post.author, size: 38)
                                Text(store.nick(post.author)).font(.subheadline.weight(.bold)).lineLimit(1)
                            }
                        }
                        if !mine, store.relation(to: post.author) == .stranger, store.acceptsInvites(post.author) {
                            Button { store.setRelation(.sent, to: post.author) } label: {
                                Text("Zaproś").font(.footnote.weight(.semibold))
                                    .padding(.horizontal, 12).frame(height: 30)
                                    .overlay { Capsule().strokeBorder(.white.opacity(0.7)) }
                                    .contentShape(Capsule())
                            }
                            .accessibilityLabel("Zaproś do znajomych")
                        }
                    }
                    if !post.caption.isEmpty {
                        Button { withAnimation(.snappy) { captionOpen.toggle() } } label: {
                            MentionText(post.caption, linked: false).font(.subheadline)
                                .lineLimit(captionOpen ? 12 : 2).multilineTextAlignment(.leading)
                        }
                    }
                    HStack(spacing: 4) {
                        if let song, let music = post.music {
                            MusicChip(song: song, start: music.start, owner: post.id, film: true)
                        } else if post.film?.sound == true {
                            FilmSoundButton().padding(.leading, -5)
                        }
                        if playable {
                            Button { play() } label: { RaulsBadge(height: 9).frame(height: 44).contentShape(Rectangle()) }
                                .accessibilityLabel("Odtwórz moment")
                        }
                    }
                    // Beside the menu of the system a second column of buttons would only crowd the edge.
                    if !column { row.padding(.leading, -16).padding(.bottom, -8) }
                }
                .foregroundStyle(.white)
                .padding(.leading, 16 + insets.leading).padding(.trailing, (column ? 76 : 12) + insets.trailing)
                .padding(.top, 90).padding(.bottom, 10 + max(8, insets.bottom))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))
                .environment(\.colorScheme, .dark)
            }
            .overlay(alignment: .bottomTrailing) {
                if column { rail.padding(.trailing, 10).padding(.bottom, 16 + max(8, insets.bottom)) }
            }
            .overlay { momentNotes }
            .clipped()
            .modifier(InView(report: seen))
    }

    private var column: Bool { insets.trailing < 40 }

    private var row: some View {
        HStack(spacing: 0) {
            actions
            options { Image(systemName: "ellipsis").font(.system(size: 22)) }
        }
    }

    /// The song of the post, when this version of the app has it.
    private var song: Song? { post.music.flatMap { SongBook.song($0.song) } }

    /// The words of the post; a long text opens where it stands.
    private var caption: some View {
        let long = !detail && (post.caption.count > 110 || post.caption.filter(\.isNewline).count > 1)
        return VStack(alignment: .leading, spacing: 2) {
            MentionText(post.caption)
                .font(.subheadline).lineSpacing(2)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(long && !captionOpen ? 2 : nil)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if long {
                Button { captionOpen.toggle() } label: {
                    Text(captionOpen ? LocalizedStringKey("mniej") : LocalizedStringKey("więcej"))
                        .font(.subheadline).foregroundStyle(Color.textSecondary)
                        .frame(minHeight: 26, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(captionOpen ? LocalizedStringKey("Zwiń opis") : LocalizedStringKey("Pokaż cały opis"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Two comments under the post, in the order chosen on its page, and the way to all of them.
    private var conversation: some View {
        let order = CommentOrder(rawValue: orderRaw) ?? .newest
        let shown = Array(order.sorted(post.previewSource).prefix(2))
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(shown) { previewRow($0) }
            if post.commentsCount == 0 || post.commentsCount > shown.count {
                NavigationLink(value: Route.comments(post.id)) {
                    Text(post.commentsCount == 0
                         ? LocalizedStringKey("Dodaj komentarz")
                         : LocalizedStringKey("Zobacz wszystkie komentarze (\(post.commentsCount))"))
                        .font(.subheadline).foregroundStyle(Color.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                        .contentShape(Rectangle())
                }
            }
        }
        .accessibilityIdentifier("comments-\(post.id)")
    }

    /// One comment of the preview: the picture of the person, the nickname and the text, and the heart with the likes.
    private func previewRow(_ item: Comment) -> some View {
        HStack(alignment: .center, spacing: 4) {
            NavigationLink(value: Route.comments(post.id)) {
                HStack(spacing: 7) {
                    Text(store.nick(item.author))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.textPrimary).lineLimit(1)
                        .layoutPriority(1)
                    MentionText(item.text, linked: false)
                        .font(.subheadline).foregroundStyle(Color.textPrimary).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            CommentLikeButton(comment: item, postID: post.id, compact: true)
        }
    }

    private var rail: some View {
        VStack(spacing: 14) {
            Button { store.toggleLike(post.id) } label: {
                railIcon(liked ? "heart.fill" : "heart", count: post.likeCount,
                         tint: liked ? Color.liked : .white)
            }
            .accessibilityLabel(liked ? LocalizedStringKey("Cofnij polubienie") : LocalizedStringKey("Polub"))
            .accessibilityValue("\(post.likeCount)")
            .accessibilityIdentifier("like-\(post.id)")
            // A light tap in the hand and a small jump of the heart answer a like, not taking one back.
            .symbolEffect(.bounce, value: liked)
            .sensoryFeedback(.impact(weight: .light), trigger: liked) { _, now in now }
            if !detail {
                Group {
                    if let onTalk { Button(action: onTalk) { railIcon("bubble.left", count: post.commentsCount) } }
                    else { NavigationLink(value: Route.comments(post.id)) { railIcon("bubble.left", count: post.commentsCount) } }
                }
                .accessibilityLabel("Komentarze, \(post.commentsCount)")
            }
            Button { store.toggleSave(post.id) } label: {
                railIcon(saved ? "bookmark.fill" : "bookmark", count: nil)
            }
            .accessibilityLabel(saved ? LocalizedStringKey("Usuń z zapisanych") : LocalizedStringKey("Zapisz post"))
            if let film = store.filmFile(post) {
                ShareLink(item: SharedFilm(url: film), preview: SharePreview("Film RAULS")) {
                    Image(systemName: "square.and.arrow.up").frame(width: 48, height: 48)
                }
                .lightGlass(Circle())
                .accessibilityLabel("Udostępnij film")
            } else if let url = store.photo(post) {
                PhotoShareButton(url: url, rendered: shareImage)
                    .frame(width: 48, height: 48)
                    .lightGlass(Circle())
                    .accessibilityLabel("Udostępnij zdjęcie główne")
            }
            options { Image(systemName: "ellipsis").font(.system(size: 20, weight: .medium)).foregroundStyle(.white) }
        }
        .foregroundStyle(.white)
        .buttonStyle(RailPress())
    }

    private func railIcon(_ symbol: String, count: Int?, tint: Color = .white) -> some View {
        VStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 20, weight: .medium))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 48, height: 48)
                .lightGlass(Circle())
            // No zero: a number appears with the first one.
            if let count, count > 0 {
                Text(count, format: .number.notation(.compactName))
                    .font(.caption.weight(.semibold).monospacedDigit()).lineLimit(1)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: count)
                    .shadow(color: .black.opacity(0.55), radius: 3)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private func likedByRow(on ground: Color) -> some View {
        let likers = Array((post.likedBy ?? []).sorted { $0.rawValue < $1.rawValue }.prefix(3))
        if post.likeCount > 0 {
            HStack(spacing: 8) {
                HStack(spacing: -8) {
                    ForEach(likers, id: \.self) { person in
                        Avatar(person: person, size: 20)
                            .overlay { Circle().strokeBorder(ground, lineWidth: 1.5) }
                    }
                }
                Text(likedText(likers)).font(.subheadline.weight(.medium)).foregroundStyle(Color.textPrimary).lineLimit(1)
            }
        }
    }

    private func likedText(_ likers: [Person]) -> String {
        guard let first = likers.first else { return String(localized: "\(post.likeCount) polubień") }
        let others = post.likeCount - 1
        return others > 0 ? String(localized: "Lubi to \(store.nick(first)) i jeszcze \(others)") : String(localized: "Lubi to \(store.nick(first))")
    }

    private var byline: some View {
        HStack(spacing: 6) {
            NavigationLink(value: Route.profile(post.author)) {
                HStack(spacing: 10) {
                    Avatar(person: post.author, size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(authors).font(.subheadline.weight(.semibold)).foregroundStyle(Color.textPrimary)
                        HStack(spacing: 5) {
                            if let published = post.published { AgeText(date: published, short: true) }
                            if post.moment != nil {
                                Image(systemName: "sun.max.fill").imageScale(.small)
                                    .accessibilityLabel("Moment dnia")
                            }
                        }
                        .font(.caption).foregroundStyle(Color.textSecondary)
                    }
                    .multilineTextAlignment(.leading)
                    .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            options { Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(Color.textSecondary) }
        }
        .padding(.leading, 16).padding(.trailing, 5)
        .padding(.vertical, 8)
    }

    /// Edit and delete for the author, report for everybody else.
    private func options<Sign: View>(@ViewBuilder _ sign: @escaping () -> Sign) -> some View {
        Menu {
            if mine {
                Button { editing = true } label: { Label("Edytuj post", systemImage: "pencil") }
                Divider()
                Button(role: .destructive) { deleting = true } label: { Label("Usuń post", systemImage: "trash") }
            } else {
                if let answer, answer.author == store.viewer {
                    Button(role: .destructive) { store.remove(answer.id) } label: {
                        Label("Usuń moje zdjęcie", systemImage: "trash")
                    }
                }
                Button(role: .destructive) { reporting = true } label: { Label("Zgłoś post", systemImage: "flag") }
            }
        } label: {
            sign().frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Opcje posta")
    }

    @ViewBuilder private var mainImage: some View {
        let photo = VStack(spacing: 2) {
            picture(post, fill: true)
            // A shared moment: the friend's photo stands under the first one.
            if let answer {
                picture(answer, fill: true)
                    .overlay(alignment: .topLeading) {
                        Text(store.nick(answer.author)).font(.caption.weight(.semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(.black.opacity(0.5), in: Capsule()).padding(10)
                    }
            }
        }
        .contentShape(Rectangle())
        if detail {
            // On the page of the post two fingers zoom the picture and move it around; letting go springs it back. The
            // feed has no zoom, which saves it a recogniser and a scaled layer while the posts go by. A tap opens nothing.
            photo
                .scaleEffect(pinch)
                .offset(pan)
                .background { PinchZoomLayer(scale: $pinch, offset: $pan) }
                // The empty tap lets a scroll that starts on the picture through; without it the hold would keep it.
                .onTapGesture {}
                .holdToPlay(began: hold, ended: release)
                .accessibilityElement(children: .contain)
        } else if style == .film {
            photo
                .onTapGesture { FilmStage.shared.loud.toggle() }
                .holdToPlay(began: hold, ended: release)
                .accessibilityElement(children: .contain)
        } else {
            Group {
                if let onTalk, post.film == nil {
                    Button(action: onTalk) { photo }
                } else {
                    NavigationLink(value: post.film == nil ? Route.post(post.id) : Route.films(post.id)) { photo }
                }
            }
            .buttonStyle(TapOrHold(hold: hold, release: release))
            .accessibilityLabel(post.film == nil ? LocalizedStringKey("Otwórz zdjęcie i dyskusję") : LocalizedStringKey("Otwórz film na całym ekranie"))
            .accessibilityValue(post.caption)
            .accessibilityIdentifier("photo-\(post.id)")
        }
    }

    private var authors: String {
        guard let answer else { return store.nick(post.author) }
        return store.nick(post.author) + " + " + store.nick(answer.author)
    }

    /// The posts of the card whose frames the viewer may see.
    private var films: [Post] {
        ([post] + (answer.map { [$0] } ?? [])).filter { store.library.canViewFilm(of: $0.id) }
    }
    private var playable: Bool { !films.isEmpty }

    /// One photo, and over it the moment around it while it plays.
    private func picture(_ item: Post, fill: Bool) -> some View {
        Photo(url: store.photo(item), fill: fill, preview: store.preview(item), onReady: { url, bitmap in
            if item.id == post.id { shareImage = (url, Image(decorative: bitmap, scale: 1)) }
        })
        .overlay {
            if let film = item.film, let url = store.filmFile(item) {
                FilmPlayer(post: item, film: film, url: url, fill: fill, card: post.id, key: key + post.id, alone: detail, held: playing)
            }
        }
        .overlay {
            if playing, films.contains(where: { $0.id == item.id }) {
                // The first one ends it for both.
                let done: () -> Void = { if item.id == films.first?.id { withAnimation(.easeOut(duration: 0.2)) { playing = false } } }
                // One bar is enough for both.
                let bar: MomentBar.Place? = item.id == films.first?.id ? (style == .film ? .top(insets.top + 56) : .bottom) : nil
                if let live = store.live(item) {
                    LivePlayer(source: .remote(live), fill: fill, film: middle(item), bar: bar, end: done).id(run)
                } else {
                    MomentPlayer(frames: store.film(item), main: store.photo(item), fill: fill, bar: bar, end: done).id(run)
                }
            }
        }
    }

    /// The film between its two raw ends. Of two in one card only the first is heard.
    private func middle(_ item: Post) -> LivePlayer.Middle? {
        guard let film = item.film, let url = store.filmFile(item) else { return nil }
        return .init(url: url, sound: film.sound && item.music == nil && item.id == post.id)
    }

    private func play() {
        guard playable, !playing else { return }
        hintSeen = true
        run += 1
        playing = true
        // A film brings its own sound, or its song when films are heard.
        if post.film == nil, let song, let music = post.music { MusicPlayer.shared.play(song, from: music.start, for: post.id) }
    }

    /// A held picture comes alive for friends. Anybody else is told, for a moment, what it takes.
    private func hold() {
        if playable {
            guard !playing else { return }
            holding = true
            holdStartedSong = post.film == nil && song != nil && MusicPlayer.shared.owner != post.id
            play()
            return
        }
        guard !locked else { return }
        withAnimation(.snappy) { locked = true }
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            withAnimation(.snappy) { locked = false }
        }
    }

    /// The finger is lifted: the moment stops there and then, and so does the song that it started.
    private func release() {
        guard holding else { return }
        holding = false
        withAnimation(.easeOut(duration: 0.2)) { playing = false }
        if holdStartedSong { MusicPlayer.shared.stop(for: post.id) }
    }

    /// What a stranger sees after holding a photo: a way in, not a refusal.
    @ViewBuilder private var invitation: some View {
        let relation = store.relation(to: post.author)
        HStack(spacing: 12) {
            Avatar(person: post.author, size: 30)
            switch relation {
            case .sent:
                Text("Zaproszenie wysłane").font(.subheadline.weight(.semibold))
            case .incoming:
                Text("\(store.nick(post.author)) już Cię zaprasza").font(.subheadline.weight(.semibold)).lineLimit(1)
                inviteButton("Przyjmij", to: .friend)
            default:
                Text(post.film == nil ? LocalizedStringKey("Ten kadr się rusza") : LocalizedStringKey("Zobacz dłuższą wersję")).font(.subheadline.weight(.semibold))
                if store.acceptsInvites(post.author) { inviteButton("Zaproś", to: .sent) }
            }
        }
        .foregroundStyle(.white)
        .padding(.leading, 8).padding(.trailing, relation == .sent ? 16 : 8).padding(.vertical, 8)
        .background(.black.opacity(0.62), in: Capsule())
        .transition(.scale(scale: 0.9).combined(with: .opacity))
    }

    private func inviteButton(_ title: LocalizedStringKey, to relation: Relation) -> some View {
        Button {
            withAnimation(.snappy) { store.setRelation(relation, to: post.author) }
        } label: {
            Text(title).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).frame(height: 34)
                .background(Color.brand, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    /// Short notes in the middle of the picture: how to see the moment, the way in for a stranger, and a shared moment that
    /// waits for its other half.
    private var momentNotes: some View {
        VStack(spacing: 10) {
            if locked {
                invitation
            } else if answer == nil, let partner = post.partner, let deadline = post.jointDeadline {
                TimelineView(.periodic(from: .now, by: 5)) { context in
                    if context.date < deadline {
                        if partner == store.viewer {
                            VStack(spacing: 10) {
                                Text("Wspólny moment").font(.headline)
                                Text("Zostało \(Text(timerInterval: context.date...deadline))")
                                    .font(.subheadline).monospacedDigit()
                                Button("Dodaj swoje zdjęcie") { store.answerJoint(post) }
                                    .buttonStyle(PrimaryButton())
                            }
                            .noteBackground()
                        } else if mine {
                            Label("Czeka na zdjęcie: \(store.nick(partner))", systemImage: "person.2.fill")
                                .font(.footnote.weight(.semibold)).noteBackground().allowsHitTesting(false)
                        }
                    }
                }
            } else if !hintSeen, playable, !playing, post.id == store.posts.first(where: { store.library.canViewFilm(of: $0.id) })?.id {
                // Said once, on the newest of them, not over every picture.
                Label(post.film == nil ? LocalizedStringKey("Przytrzymaj zdjęcie, a ożyje")
                      : LocalizedStringKey("Przytrzymaj film: dłuższa wersja"), systemImage: "hand.tap.fill")
                    .font(.footnote.weight(.semibold)).noteBackground().allowsHitTesting(false)
                    // In the middle a film shows that it is still loading.
                    .offset(y: post.film == nil ? 0 : style == .film ? -90 : 62)
            }
        }
        .padding(.horizontal, 24)
        .environment(\.colorScheme, .dark)
    }

    private var actions: some View {
        let compact = typeSize.isAccessibilitySize
        return HStack(spacing: compact ? 2 : 10) {
            Button {
                store.toggleLike(post.id)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: liked ? "heart.fill" : "heart")
                        .foregroundStyle(liked ? Color.liked : Color.primary)
                        .symbolEffect(.bounce, value: liked)
                    if !compact { count(post.likeCount) }
                }
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(liked ? LocalizedStringKey("Cofnij polubienie") : LocalizedStringKey("Polub"))
            .accessibilityValue("\(post.likeCount)")
            .accessibilityIdentifier("like-\(post.id)")
            if !detail {
                let bubble = HStack(spacing: 6) {
                    Image(systemName: "bubble.left")
                    if !compact { count(post.commentsCount) }
                }
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                Group {
                    if let onTalk { Button(action: onTalk) { bubble } }
                    else { NavigationLink(value: Route.comments(post.id)) { bubble } }
                }
                .accessibilityLabel("Komentarze, \(post.commentsCount)")
            }
            if let film = store.filmFile(post) {
                ShareLink(item: SharedFilm(url: film), preview: SharePreview("Film RAULS")) {
                    Image(systemName: "square.and.arrow.up").frame(width: 48, height: 48)
                }
                .accessibilityLabel("Udostępnij film")
            } else if let url = store.photo(post) {
                PhotoShareButton(url: url, rendered: shareImage)
                    .accessibilityLabel("Udostępnij zdjęcie główne")
            }
            Spacer(minLength: 0)
            Button { store.toggleSave(post.id) } label: {
                Image(systemName: saved ? "bookmark.fill" : "bookmark")
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(saved ? LocalizedStringKey("Usuń z zapisanych") : LocalizedStringKey("Zapisz post"))
        }
        .font(.system(size: 22, weight: .regular))
        .foregroundStyle(Color.textPrimary)
        .sensoryFeedback(.impact(weight: .light), trigger: liked) { _, now in now }
        .padding(.leading, 16).padding(.trailing, 6)
        .padding(.top, 3)
    }

    private func count(_ value: Int) -> some View {
        Text(value, format: .number.notation(.compactName))
            .opacity(value > 0 ? 1 : 0)
            .font(.subheadline.weight(.semibold))
            .monospacedDigit().contentTransition(.numericText()).lineLimit(1)
    }
}

private extension View {
    /// A dark, plain plate: readable on any picture, and nothing for the feed to work out while it moves.
    func noteBackground() -> some View {
        self.foregroundStyle(.white)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .transition(.opacity)
    }
}

/// A tap opens the post, a hold plays the moment. The tap stands first, so that the hold does not take the finger
/// away from the feed that should scroll.
private struct TapOrHold: PrimitiveButtonStyle {
    let hold: () -> Void
    let release: () -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onTapGesture { configuration.trigger() }
            .holdToPlay(began: hold, ended: release)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { configuration.trigger() }
    }
}

/// The moment of a post from before the recordings, played over the photo: −2, −1, the photo, +1, +2, back, and to the photo again.
struct MomentPlayer: View {
    let frames: [URL]
    let main: URL?
    let fill: Bool
    var bar: MomentBar.Place? = .bottom
    let end: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var images: [CGImage] = []
    @State private var index = 0
    @State private var began = Date()

    private static let steps = [0, 1, 2, 3, 4, 3, 2, 1, 0, 1, 2]
    private var pace: Double { reduceMotion ? 0.6 : 0.19 }

    var body: some View {
        ZStack {
            if images.isEmpty {
                PatientLoader()
            } else {
                // One frame melts into the next, so that five of them look like a movement and not like slides.
                ForEach(images.indices, id: \.self) { place in
                    Color.clear.overlay {
                        Image(decorative: images[place], scale: 1).resizable()
                            .aspectRatio(contentMode: fill ? .fill : .fit)
                    }
                    .clipped()
                    .opacity(place <= index ? 1 : 0)
                }
                .animation(.easeInOut(duration: 0.16), value: index)
                if let bar {
                    MomentBar(length: Double(Self.steps.count) * pace, place: bar) { Date().timeIntervalSince(began) }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .sensoryFeedback(.impact(weight: .light), trigger: images.count)
        .task {
            guard frames.count == 4, let main else { end(); return }
            let order = [frames[0], frames[1], main, frames[2], frames[3]]
            do {
                let loaded = try await withThrowingTaskGroup(of: (Int, CGImage).self) { group in
                    for (place, url) in order.enumerated() {
                        group.addTask { (place, try await MediaLoader.image(url, maxSide: 1100)) }
                    }
                    var result: [Int: CGImage] = [:]
                    for try await (place, image) in group { result[place] = image }
                    return result
                }
                began = Date()
                images = order.indices.compactMap { loaded[$0] }
                for place in Self.steps {
                    index = place
                    try await Task.sleep(for: .seconds(pace))
                }
            } catch {}
            // Let go before the end: whoever holds the photo again must not be stopped by this one.
            if !Task.isCancelled { end() }
        }
    }
}
