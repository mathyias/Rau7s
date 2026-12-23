import SwiftUI

/// A page is drawn again only when its post, its mode or its width changed: the feed keeps every page it has shown,
/// and without this each of them was worked out again whenever the feed moved on by a page.
extension PostContent: Equatable {
    static func == (a: PostContent, b: PostContent) -> Bool {
        a.post == b.post && a.detail == b.detail && a.cardWidth == b.cardWidth && a.answer == b.answer
    }
}

struct PostContent: View {
    @EnvironmentObject private var store: SocialStore
    /// True while this page has the listener for the talk of its post running.
    @State private var listening = false
    @Environment(\.feedMotion) private var motion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.flushBottom) private var flushBottom
    let post: Post
    let detail: Bool
    /// The width of the post card on a page of the unfolded feed; the narrow feed uses the width of the page.
    var cardWidth: CGFloat?
    /// The friend's photo, when the post is a shared moment that has been answered.
    var answer: Post?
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
            if detail {
                // The same card as in the feed, the whole height of its pane: the person above, the icons beside it,
                // the caption on it.
                let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
                photoCard
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(shape)
                    .overlay { shape.strokeBorder(Color.hairline).allowsHitTesting(false) }
                    .padding(.horizontal, 12).padding(.vertical, 8)
            } else {
                GeometryReader { proxy in
                    page(size: proxy.size)
                }
            }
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

    @Environment(\.horizontalSizeClass) private var horizontalClass

    @ViewBuilder private func page(size: CGSize) -> some View {
        if let cardWidth {
            // Unfolded: a card of its own width, centred on a narrow page, so the posts lie close together.
            postCard(width: min(cardWidth, size.width), size: size)
        } else {
            let layout = FeedLayout(size: size, regular: horizontalClass == .regular,
                                    accessibility: typeSize.isAccessibilitySize)
            if layout.scrollDetails {
                VStack(spacing: 0) {
                    byline
                    hero(fill: false).layoutPriority(-1)
                    ScrollView {
                        discussionPreview()
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: max(0, size.height - 70) * 0.54)
                }
                .modifier(PagePanel(enabled: true, inset: layout.inset))
                .frame(width: size.width, height: size.height)
            } else {
                // A margin on the left, so the card does not stand against the edge of the screen, and a thin one on
                // the right, towards the system menu; the posts then lie 8 pt apart, as on the unfolded screen.
                postCard(width: max(0, size.width - 8), size: size, leading: 6)
            }
        }
    }

    /// A post as one capsule: the picture takes three quarters of its height, and joined to it, on a background of its
    /// own, a preview of the talk about it takes the last quarter. The same on the narrow and on the unfolded screen.
    private func postCard(width: CGFloat, size: CGSize, leading: CGFloat? = nil) -> some View {
        let top: CGFloat = 4
        let bottom: CGFloat = flushBottom ? 0 : 8
        let room = max(0, size.height - top - bottom)
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return VStack(spacing: 0) {
            photoCard
                .frame(height: room * 0.75)
                .clipped()
            commentPreview(height: room * 0.25)
                .frame(height: room * 0.25)
                .background(Color.surface)
        }
        .frame(width: width)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Color.hairline).allowsHitTesting(false) }
        .padding(.top, top).padding(.bottom, bottom)
        .padding(.leading, leading ?? 0)
        .frame(width: size.width, height: size.height, alignment: leading == nil ? .center : .leading)
    }

    /// The picture with who posted it above, the icons beside it and, at the bottom, the caption on the picture; a long
    /// one opens over the whole picture, where it scrolls. The capsule around it does the rounding.
    private var photoCard: some View {
        mainImage(fill: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.surface)
            .overlay(alignment: .top) {
                byline
                    .padding(.bottom, 30)
                    .background(LinearGradient(colors: [.black.opacity(0.72), .clear],
                                               startPoint: .top, endPoint: .bottom))
                    .environment(\.colorScheme, .dark)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    if post.music?.words == true {
                        RunningWords(owner: post.id).padding(.leading, 16)
                    }
                    if let song, let music = post.music {
                        MusicChip(song: song, start: music.start, owner: post.id, film: post.film != nil).padding(.leading, 14)
                    } else if post.film?.sound == true {
                        FilmSoundButton().padding(.leading, 11)
                    }
                    likedByRow
                    if !post.caption.isEmpty { captionOnPhoto }
                }
                .padding(.top, 48).padding(.bottom, 14).padding(.trailing, 64)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    if post.likeCount > 0 || !post.caption.isEmpty || song != nil || post.film != nil {
                        LinearGradient(colors: [.clear, .black.opacity(0.74)], startPoint: .top, endPoint: .bottom)
                    }
                }
                .environment(\.colorScheme, .dark)
            }
            .overlay(alignment: .bottomTrailing) {
                rail.padding(.trailing, 8).padding(.bottom, 14)
            }
            .overlay { momentNotes }
            .overlay {
                if captionOpen { openCaption.transition(.opacity) }
            }
    }

    /// The song of the post, when this version of the app has it.
    private var song: Song? { post.music.flatMap { SongBook.song($0.song) } }

    private var longCaption: Bool { post.caption.count > 60 || post.caption.contains("\n") }

    /// Two lines of the caption in white on the picture, and "więcej" when there is more.
    private var captionOnPhoto: some View {
        VStack(alignment: .leading, spacing: 3) {
            MentionText(post.caption)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .shadow(color: .black.opacity(0.45), radius: 2)
            if longCaption {
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { captionOpen = true }
                } label: {
                    Text("więcej").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.78))
                        .frame(minHeight: 28, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Pokaż cały opis")
            }
        }
        .padding(.horizontal, 16)
    }

    /// The whole caption over the whole picture, with a scroll bar when it is long.
    private var openCaption: some View {
        ZStack(alignment: .bottomTrailing) {
            Rectangle().fill(.black.opacity(0.76)).background(.ultraThinMaterial)
            ScrollView {
                MentionText(post.caption)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.top, 84).padding(.bottom, 76)
            }
            .scrollIndicators(.visible)
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { captionOpen = false }
            } label: {
                Text("mniej").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 16).frame(minHeight: 40)
                    .liquidGlass(Capsule(), interactive: true)
            }
            .padding(.trailing, 14).padding(.bottom, 14)
            .accessibilityLabel("Zwiń opis")
        }
        .environment(\.colorScheme, .dark)
    }

    /// The last quarter of the card, on a background of its own: who wrote what, with the likes each comment has, in the
    /// order chosen (the newest or the most liked), and at the foot a field in the style of the comment box, which is
    /// the way into all of them. On a short card fewer comments are shown rather than cutting one off.
    private func commentPreview(height: CGFloat) -> some View {
        Group {
            if typeSize > .large {
                ViewThatFits(in: .vertical) {
                    previewContent(rows: 2)
                    previewContent(rows: 1)
                    previewContent(rows: 0)
                }
            } else {
                // At the usual text sizes the height of a row is known, so the three layouts need not be tried out on
                // every page that comes into the feed.
                previewContent(rows: min(2, max(0, Int((height - 87) / 30))))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("comments-\(post.id)")
    }

    private func previewContent(rows: Int) -> some View {
        let order = CommentOrder(rawValue: orderRaw) ?? .newest
        let shown = Array(order.sorted(post.previewSource).prefix(rows))
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                NavigationLink(value: Route.comments(post.id)) {
                    HStack(spacing: 6) {
                        Text("Komentarze").font(.subheadline.weight(.semibold))
                        Text(post.commentsCount, format: .number)
                            .font(.subheadline.monospacedDigit()).foregroundStyle(Color.textSecondary)
                    }
                    .contentShape(Rectangle())
                }
                Spacer(minLength: 0)
                // Nothing to put in order while there is one comment or none.
                if post.commentsCount > 1 { CommentOrderChips(raw: $orderRaw) }
            }
            .frame(minHeight: 28)
            ForEach(shown) { item in previewRow(item) }
            if post.commentsCount == 0 && rows > 0 {
                Text("Jeszcze nikt nie skomentował")
                    .font(.footnote).foregroundStyle(Color.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 2)
            NavigationLink(value: Route.comments(post.id)) {
                HStack(spacing: 10) {
                    Avatar(person: store.viewer, size: 26)
                    Text(post.commentsCount == 0
                         ? LocalizedStringKey("Dodaj komentarz")
                         : LocalizedStringKey("Zobacz wszystkie komentarze (\(post.commentsCount))"))
                        .font(.subheadline)
                        .foregroundStyle(Color.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                }
                .padding(.horizontal, 10)
                .frame(height: 34)
                .background(Color.ink.opacity(0.07), in: Capsule())
                .contentShape(Capsule())
            }
        }
        .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 8)
    }

    /// One comment of the preview: the picture of the person, the nickname and the text, and the heart with the likes.
    private func previewRow(_ item: Comment) -> some View {
        HStack(alignment: .center, spacing: 4) {
            NavigationLink(value: Route.comments(post.id)) {
                // On one line, so that two comments fit on the card.
                HStack(spacing: 7) {
                    Avatar(person: item.author, size: 22)
                    Text(store.nick(item.author))
                        .font(.footnote.weight(.semibold)).foregroundStyle(Color.textPrimary).lineLimit(1)
                        .layoutPriority(1)
                    MentionText(item.text, linked: false)
                        .font(.footnote).foregroundStyle(Color.textSecondary).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            CommentLikeButton(comment: item, postID: post.id, compact: true)
        }
    }

    private var rail: some View {
        railColumn
    }

    private var railColumn: some View {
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
                NavigationLink(value: Route.comments(post.id)) {
                    railIcon("bubble.left", count: post.commentsCount)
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

    @ViewBuilder private var likedByRow: some View {
        let likers = Array((post.likedBy ?? []).sorted { $0.rawValue < $1.rawValue }.prefix(3))
        if post.likeCount > 0 {
            HStack(spacing: 8) {
                HStack(spacing: -8) {
                    ForEach(likers, id: \.self) { person in
                        Avatar(person: person, size: 22)
                            .overlay { Circle().strokeBorder(Color.black, lineWidth: 1.5) }
                    }
                }
                Text(likedText(likers)).font(.caption).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
            }
            .padding(.horizontal, 16)
        }
    }

    private func likedText(_ likers: [Person]) -> String {
        guard let first = likers.first else { return String(localized: "\(post.likeCount) polubień") }
        let others = post.likeCount - 1
        return others > 0 ? String(localized: "Lubi to \(store.nick(first)) i jeszcze \(others)") : String(localized: "Lubi to \(store.nick(first))")
    }

    private func hero(fill: Bool, navigates: Bool = true) -> some View {
        mainImage(fill: fill, navigates: navigates)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.surface)
            .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .strokeBorder(Color.hairline).allowsHitTesting(false)
            }
    }

    private func discussionPreview() -> some View {
        VStack(alignment: .leading, spacing: 0) {
            actions
            if !post.caption.isEmpty { caption }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var byline: some View {
        HStack(spacing: 6) {
            NavigationLink(value: Route.profile(post.author)) {
                HStack(spacing: 10) {
                    Avatar(person: post.author, size: 38)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(store.name(post.author)).font(.headline)
                        Text(authors).font(.caption).foregroundStyle(.white.opacity(0.85))
                    }
                    .multilineTextAlignment(.leading)
                    .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if post.moment != nil {
                Image(systemName: "sun.max.fill").font(.caption).foregroundStyle(.secondary)
                    .accessibilityLabel("Moment dnia")
            }
            if playable {
                Button { play() } label: {
                    RaulsBadge(height: 8).frame(height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Odtwórz moment")
            }
            if let published = post.published, !typeSize.isAccessibilitySize {
                AgeText(date: published, short: true)
                    .lineLimit(1).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.85))
            }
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
                Image(systemName: "ellipsis").font(.body.weight(.semibold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Opcje posta")
        }
        .shadow(color: .black.opacity(0.4), radius: 2)
        .padding(.leading, 16).padding(.trailing, 5)
        .padding(.vertical, 9)
    }

    @ViewBuilder private func mainImage(fill: Bool, navigates: Bool = true) -> some View {
        let photo = VStack(spacing: 2) {
            picture(post, fill: fill)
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
        // Like on Instagram: two fingers zoom the picture inside its card and the same fingers move it around;
        // letting go springs it back. One finger is left to the feed, so the page still turns from the photo.
        // Only on the post opened from the comments: a feed card has no zoom, which saves it a recogniser and the
        // scaled layer while the pages go by.
        let zoomable = ZStack {
            if navigates && !detail {
                photo
            } else {
                photo
                    .scaleEffect(pinch)
                    .offset(pan)
            }
        }
        .background { if !navigates || detail { PinchZoomLayer(scale: $pinch, offset: $pan) } }
        if detail {
            // In the post opened from the comments the picture only zooms with two fingers; a tap does not open it.
            zoomable.aspectRatio(4/5, contentMode: .fit)
                // The empty tap lets a scroll that starts on the picture through; without it the hold would keep it.
                .onTapGesture {}
                .holdToPlay(began: hold, ended: release)
                .accessibilityElement(children: .contain)
        } else if !navigates {
            zoomable
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("photo-\(post.id)")
        } else {
            NavigationLink(value: Route.post(post.id)) {
                zoomable.contentShape(Rectangle())
            }
            .buttonStyle(TapOrHold(hold: hold, release: release))
            .accessibilityLabel("Otwórz zdjęcie i dyskusję")
            .accessibilityValue(fill ? post.caption : "")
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
                FilmPlayer(post: item, film: film, url: url, fill: fill, card: post.id, alone: detail, held: playing)
            }
        }
        .overlay {
            if playing, films.contains(where: { $0.id == item.id }) {
                // The first one ends it for both.
                let done: () -> Void = { if item.id == films.first?.id { withAnimation(.easeOut(duration: 0.2)) { playing = false } } }
                // One bar is enough for both, below the name on its picture.
                let bar: MomentBar.Place? = item.id == films.first?.id ? .top(item.id == post.id ? 66 : 48) : nil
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
                    .offset(y: post.film == nil ? 0 : 62)
            }
        }
        .padding(.horizontal, 24)
        .environment(\.colorScheme, .dark)
    }

    private var actions: some View {
        GeometryReader { proxy in
            actionList(compact: proxy.size.width < 310 || typeSize.isAccessibilitySize)
        }
        .frame(height: 52)
    }

    private func actionList(compact: Bool) -> some View {
        HStack(spacing: compact ? 2 : 9) {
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
                NavigationLink(value: Route.comments(post.id)) {
                    HStack(spacing: 6) {
                        Image(systemName: "bubble.left")
                        if !compact { count(post.commentsCount) }
                    }.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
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
        .font(.system(size: 21, weight: .regular))
        .padding(.leading, 16).padding(.trailing, 4)
        .padding(.vertical, 4)
    }

    private func count(_ value: Int) -> some View {
        Text(value, format: .number.notation(.compactName))
            .font(.subheadline.weight(.medium))
            .monospacedDigit().contentTransition(.numericText()).lineLimit(1)
    }

    @ViewBuilder private var caption: some View {
        let content = MentionText(post.caption)
            .font(.body.weight(.medium)).lineSpacing(2)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.bottom, 4)
        if detail {
            content.textSelection(.enabled)
        } else {
            NavigationLink(value: Route.post(post.id)) { content.lineLimit(3) }
                .accessibilityIdentifier("caption-\(post.id)")
        }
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
                    MomentBar(parts: [.init(title: nil, length: Double(Self.steps.count) * pace)], place: bar) { Date().timeIntervalSince(began) }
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

/// Large-text and very short pages keep the inset glass panel; the normal page is full-bleed.
private struct PagePanel: ViewModifier {
    let enabled: Bool
    let inset: CGFloat

    func body(content: Content) -> some View {
        if enabled {
            content
                .glassPanel(radius: 24)
                .padding(.horizontal, inset)
                .padding(.top, 6)
                .frame(maxWidth: 590)
        } else {
            content.clipped()
        }
    }
}
