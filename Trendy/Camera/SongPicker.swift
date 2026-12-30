import SwiftUI

/// Songs to choose from, and for the chosen one the fifteen seconds of it that go with the photo.
@MainActor
struct SongPicker: View {
    static let owner = "studio"

    @Binding var music: PostMusic?
    /// A sound is being recorded or tried out: everything else has to be quiet.
    @Binding var making: Bool
    /// The post is a film: its words can also stand behind somebody.
    let film: Bool
    /// Told whether the list is shown, which needs more room than one song.
    var listed: (Bool) -> Void = { _ in }
    /// Told how high the chosen song is with all that belongs to it; nil while its words are still looked for.
    var measured: (CGFloat?) -> Void = { _ in }
    @EnvironmentObject private var store: SocialStore
    @ObservedObject private var player = MusicPlayer.shared
    @State private var query = ""
    @State private var browsing = false
    /// The kind of songs shown; nil for all of them.
    @State private var kind: String?
    private enum Source { case net, people, app }
    /// Songs from the net, sounds people added, or the songs that come with the app.
    @State private var source = Source.net
    private var online: Bool { source == .net && store.appleMusic }
    @State private var order = SoundOrder.popular
    @State private var sounds: [Sound]?
    @State private var reported: Sound?
    @State private var genre: Int?
    /// All the words of the chosen song, with their times in the whole of it.
    @State private var lyrics: [SongLine]?
    @State private var wordless = false
    @State private var high: CGFloat?
    /// Putting the words right by ear: the song is stopped where a line begins, the line is chosen, and it is heard again.
    private enum Tuning { case listen, choose, check }
    /// Where the words stood before they were put earlier or later by steps, and the step that waits to be heard.
    @State private var fitted: Double?
    @State private var hearing: Task<Void, Never>?
    @State private var tuning: Tuning?
    /// Where in the song it was stopped.
    @State private var paused: Double?
    @State private var found: [Song]?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        Group {
            if let music, let song = SongBook.song(music), !browsing {
                ScrollView { fragment(song, music) }.scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden)
            } else {
                list
            }
        }
        .onChange(of: music == nil || browsing, initial: true) { listed(music == nil || browsing) }
    }

    private var list: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.76))
                TextField(online ? LocalizedStringKey("Tytuł lub wykonawca") : LocalizedStringKey("Tytuł, wykonawca albo słowa"), text: $query,
                          prompt: Text(online ? LocalizedStringKey("Tytuł lub wykonawca") : LocalizedStringKey("Tytuł, wykonawca albo słowa")).foregroundStyle(.white.opacity(0.7)))
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if music != nil {
                    Button { browsing = false } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.white.opacity(0.6))
                        .accessibilityLabel("Zamknij listę")
                }
            }
            .font(.subheadline)
            .padding(.horizontal, 14).frame(height: 38)
            .background(.white.opacity(0.1), in: Capsule())
            .padding(.horizontal, 16)
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    // Where the songs come from, then what kind they are.
                    if store.appleMusic { chip(Text("Muzyka"), online) { source = .net } }
                    chip(Text("Dźwięki"), source == .people) { source = .people }
                    chip(Text("Z aplikacji"), source == .app || (source == .net && !online)) { source = .app }
                    Rectangle().fill(.white.opacity(0.25)).frame(width: 1, height: 20).padding(.horizontal, 4)
                    if online {
                        chip(Text("Na topie"), genre == nil) { genre = nil }
                        ForEach(AppleMusic.genres, id: \.number) { item in
                            chip(Text(LocalizedStringKey(item.name)), genre == item.number) { genre = item.number }
                        }
                    } else if source == .people {
                        chip(Text("Na topie"), order == .popular) { order = .popular }
                        chip(Text("Najnowsze"), order == .newest) { order = .newest }
                        chip(Text("Moje"), order == .mine) { order = .mine }
                    } else {
                        chip(Text("Wszystkie"), kind == nil) { kind = nil }
                        ForEach(Song.kinds, id: \.self) { name in chip(Text(Self.mood(name)), kind == name) { kind = name } }
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            if source == .people || online, failed {
                VStack(spacing: 10) {
                    Text("Nie udało się wczytać muzyki. Sprawdź internet.")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
                    Button("Spróbuj ponownie") { attempt += 1 }.font(.subheadline.weight(.semibold))
                }
                .padding(.horizontal, 24).frame(maxHeight: .infinity)
            } else if online ? found == nil : source == .people && sounds == nil {
                TrendyLoader(size: 30, ink: .white).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if source == .people {
                shelf(sounds ?? [])
            } else {
                songs(online ? found ?? [] : SongBook.all.filter { (kind == nil || $0.mood == kind) && $0.matches(query) })
            }
        }
        .task(id: Search(online: online, words: query.trimmingCharacters(in: .whitespacesAndNewlines), genre: genre,
                         attempt: attempt)) { await search() }
        .task(id: Listing(shown: source == .people, order: order, attempt: attempt)) { await listSounds() }
        .choice("Dlaczego zgłaszasz ten dźwięk?", isPresented: Binding(get: { reported != nil }, set: { if !$0 { reported = nil } })) {
            if let sound = reported {
                for reason in ReportReason.allCases { Choice(reason.title, reason.symbol) { report(sound, reason) } }
            }
        }
        .sheet(isPresented: $making) { SoundMaker { sound in take(song(sound)); order = .mine; attempt += 1 } }
        #if DEBUG
        .onAppear { if ScreenTour.screen == "studio-sounds" || ScreenTour.screen == "studio-sound-maker" { source = .people } }
        #endif
    }

    private struct Listing: Equatable {
        let shown: Bool
        let order: SoundOrder
        let attempt: Int
    }

    private func listSounds() async {
        guard source == .people else { return }
        failed = false
        sounds = nil
        #if DEBUG
        if ScreenTour.screen == "studio-sounds" {
            sounds = [("Śmiech w windzie", 5312, 3.0), ("Kot mówi nie", 940, 6.0), ("Beat z garnków", 87, 15.0)].map {
                Sound(id: $0.0, author: store.viewer, name: $0.0, length: $0.2, uses: $0.1)
            }
            return
        }
        #endif
        do {
            var list = try await store.sounds(order)
            // Asked for without an order, which would need an index of its own.
            if order == .mine { list.sort { $0.uses > $1.uses } }
            if !Task.isCancelled { sounds = list }
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }

    private func song(_ sound: Sound) -> Song {
        Song(id: sound.id, sound: PersonSound(title: sound.name, artist: store.nick(sound.author), owner: sound.author.id,
                                              length: sound.length))
    }

    private func take(_ song: Song) {
        music = PostMusic(song)
        music?.place = WordPlace.last
        music?.style = WordStyle.last
        browsing = false
        player.play(song, from: song.start, for: Self.owner)
    }

    private func shelf(_ list: [Sound]) -> some View {
        let wanted = query.trimmingCharacters(in: .whitespaces)
        let shown = wanted.isEmpty ? list : list.filter {
            $0.name.localizedStandardContains(wanted) || store.nick($0.author).localizedStandardContains(wanted)
        }
        return ScrollView {
            LazyVStack(spacing: 2) {
                Button { player.stop(for: Self.owner); making = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "plus").font(.subheadline.weight(.semibold)).frame(width: 40, height: 40)
                            .background(Color.brand, in: Tile())
                        Text("Dodaj własny dźwięk").font(.subheadline.weight(.semibold))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 6).frame(height: 52).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                ForEach(shown) { sound in
                    HStack(spacing: 0) {
                        row(song(sound), uses: sound.uses)
                        ChoiceMenu {
                            if sound.author == store.viewer {
                                Choice("Usuń dźwięk", "trash", .destructive) { remove(sound) }
                            } else {
                                Choice("Zgłoś dźwięk", "flag", .destructive) { reported = sound }
                            }
                        } label: {
                            Image(systemName: "ellipsis").font(.subheadline.weight(.semibold))
                                .frame(width: 36, height: 44).contentShape(Rectangle())
                        }
                        .accessibilityLabel("Opcje dźwięku")
                    }
                }
                if shown.isEmpty {
                    Text(wanted.isEmpty ? LocalizedStringKey("Nie ma tu jeszcze dźwięków. Dodaj pierwszy.")
                         : LocalizedStringKey("Brak takiego dźwięku"))
                        .font(.subheadline).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.center).padding(.top, 14)
                }
            }
            .padding(.horizontal, 12)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func remove(_ sound: Sound) {
        Task {
            guard await store.removeSound(sound) else { return }
            sounds?.removeAll { $0.id == sound.id }
            player.stop(for: Self.owner)
            if music?.song == sound.id { music = nil }
        }
    }

    private func report(_ sound: Sound, _ reason: ReportReason) {
        Task { if await store.report(sound, reason: reason) { sounds?.removeAll { $0.id == sound.id } } }
    }

    private struct Search: Equatable {
        let online: Bool
        let words: String
        let genre: Int?
        let attempt: Int
    }

    private func search() async {
        guard online else { return }
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        // While somebody types nothing is asked for yet.
        if !words.isEmpty { try? await Task.sleep(for: .milliseconds(400)) }
        guard !Task.isCancelled else { return }
        failed = false
        found = nil
        do {
            let songs = try await AppleMusic.songs(words, genre: genre)
            if !Task.isCancelled { found = songs }
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }

    private func songs(_ list: [Song]) -> some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                ForEach(list) { row($0) }
                if list.isEmpty {
                    Text("Brak takiej piosenki").font(.subheadline).foregroundStyle(.white.opacity(0.76)).padding(.top, 20)
                }
            }
            .padding(.horizontal, 12)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func chip(_ title: Text, _ chosen: Bool, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            title.font(.footnote.weight(.semibold))
                .foregroundStyle(chosen ? .black : .white)
                .padding(.horizontal, 12).frame(height: 32)
                .background(.white.opacity(chosen ? 1 : 0.12), in: Tile())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func row(_ song: Song, uses: Int? = nil) -> some View {
        let playing = player.owner == Self.owner && player.song?.id == song.id
        return HStack(spacing: 12) {
            Button {
                if playing { player.stop(for: Self.owner) } else { player.play(song, from: song.start, for: Self.owner) }
            } label: {
                if song.cover != nil {
                    SongCover(song: song, size: 44)
                        .overlay {
                            // Dark enough for the sign to be seen on any picture.
                            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.black.opacity(playing ? 0.5 : 0.28))
                            Image(systemName: playing ? "pause.fill" : "play.fill").font(.subheadline)
                        }
                } else {
                    Image(systemName: playing ? "pause.fill" : "play.fill").font(.subheadline)
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(playing ? 0.26 : 0.12), in: Tile())
                }
            }
            .accessibilityLabel(playing ? LocalizedStringKey("Zatrzymaj muzykę") : LocalizedStringKey("Odtwórz muzykę"))
            Button {
                take(song)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: song.title).font(.subheadline.weight(.semibold))
                        Group {
                            if let uses, uses > 0 {
                                Text("\(song.artist) · posty: \(uses.formatted(.number.notation(.compactName)))")
                            } else {
                                Text(verbatim: song.artist)
                            }
                        }
                        .font(.caption).foregroundStyle(.white.opacity(0.76))
                    }
                    .lineLimit(1)
                    Spacer(minLength: 8)
                    if !song.lines.isEmpty {
                        Image(systemName: "quote.bubble").font(.caption).foregroundStyle(.white.opacity(0.76))
                            .accessibilityLabel("Z tekstem")
                    }
                    if !online, source != .people, kind == nil {
                        Text(Self.mood(song.mood)).font(.caption).foregroundStyle(.white.opacity(0.76))
                    }
                    Image(systemName: music?.song == song.id ? "checkmark.circle.fill" : "plus.circle").font(.title3)
                }
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 6).frame(height: 52)
    }

    static func mood(_ mood: String) -> LocalizedStringKey {
        switch mood {
        case "funny": "Śmieszne"
        case "hiphop": "Hip-hop"
        case "dance": "Elektronika"
        case "groove": "Funk i jazz"
        case "holiday": "Święta"
        case "happy": "Wesołe"
        case "strong": "Mocne"
        case "calm": "Spokojne"
        default: "Smutne"
        }
    }

    private func fragment(_ song: Song, _ music: PostMusic) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                if song.preview != nil { SongCover(song: song, size: 42) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: song.title).font(.subheadline.weight(.semibold))
                    HStack(spacing: 6) {
                        Text(verbatim: song.artist).foregroundStyle(.white.opacity(0.76))
                        if song.owner == nil { Text(verbatim: "\(Int(music.span.rounded())) s").fontWeight(.bold).monospacedDigit().layoutPriority(1) }
                    }
                    .font(.caption)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Button("Zmień") { browsing = true }.font(.subheadline.weight(.semibold))
                Button {
                    self.music = nil
                    player.stop(for: Self.owner)
                } label: {
                    Image(systemName: "trash").frame(width: 36, height: 36).contentShape(Rectangle())
                }
                .accessibilityLabel("Usuń muzykę")
            }
            .buttonStyle(.plain)
            // One thing at a time: while the words are put right, the song cannot be changed.
            .opacity(tuning == nil ? 1 : 0.5).disabled(tuning != nil)
            if song.owner != nil {
                Text("Cały dźwięk gra w kółko pod Twoim postem.").font(.caption).foregroundStyle(.white.opacity(0.76))
                Spacer(minLength: 0)
            } else {
                if let tuning {
                    tune(tuning, song, music)
                } else {
                    HStack(spacing: 10) {
                        playButton(song, music, size: 46)
                        FragmentPicker(song: song, start: music.start, span: music.span) { start, span, ended in
                            self.music?.start = start
                            self.music?.span = span
                            paused = nil
                            guard ended else { player.stop(for: Self.owner); return }
                            setWords()
                            player.play(song, from: start, for: Self.owner, span: span)
                        }
                    }
                    .frame(height: 46)
                    words(song, music)
                }
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 10)
        .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { high = $0 }
        .onChange(of: searching(song) ? nil : high, initial: true) { _, now in measured(now) }
        .task(id: "\(song.id) \(attempt)") { await findWords(song) }
    }

    /// The window does not close in on a song whose words may come in a moment.
    private func searching(_ song: Song) -> Bool { song.preview != nil && lyrics == nil && !wordless }

    /// Whether the words run over the picture, and how they look.
    private func styles(_ music: PostMusic) -> some View {
        ScrollView(.horizontal) { HStack(spacing: 6) {
            chip(Text("Bez tekstu"), !music.words) { self.music?.words = false }
            ForEach(WordStyle.offered, id: \.self) { style in
                chip(Text(style.title), music.words && music.style == style) {
                    self.music?.words = true
                    self.music?.style = style
                    WordStyle.last = style
                }
            }
        } }
        .scrollIndicators(.hidden)
        .lineLimit(1)
    }

    @ViewBuilder private func words(_ song: Song, _ music: PostMusic) -> some View {
        if song.preview != nil, lyrics == nil {
            HStack(spacing: 10) {
                if wordless { Text("Nie udało się wczytać tekstu.") } else { TrendyLoader(size: 22); Text("Szukam tekstu piosenki…") }
                if wordless { Button("Spróbuj ponownie") { attempt += 1 }.fontWeight(.semibold) }
            }
            .font(.footnote).foregroundStyle(.white.opacity(0.7)).buttonStyle(.plain)
        } else if song.preview != nil ? lyrics?.isEmpty == true : song.lines.isEmpty {
            Text("Przesuń ramkę albo jej brzegi. Ta piosenka nie ma tekstu.").font(.caption).foregroundStyle(.white.opacity(0.76))
        } else {
            stage(song, music)
            // Close to the words it is about, and on the folded screen seen without scrolling.
            if song.preview != nil {
                Button { begin(song, music) } label: {
                    Label("Dopasuj tekst do nuty", systemImage: "metronome")
                        .font(.footnote.weight(.semibold)).frame(maxWidth: .infinity).frame(height: 36)
                        .background(.white.opacity(0.12), in: Capsule()).contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            styles(music)
            HStack(spacing: 8) {
                PlaceSwitch(film: film, music: $music).padding(.horizontal, -10)
                Spacer(minLength: 0)
                // The letters, each tap the next ones. The words on the picture change with it.
                Button { self.music?.changeLetters(); self.music?.words = true } label: {
                    Text(verbatim: "Aa").font(music.lettering == .bold ? .display(17) : music.lettering.font(18))
                        .frame(width: 58, height: 36).background(.white.opacity(0.16), in: Tile()).contentShape(Tile())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Krój liter").accessibilityValue(music.lettering.title)
                .sensoryFeedback(.selection, trigger: music.font)
            }
        }
    }

    /// The line that is sung, over the one that comes next.
    private func stage(_ song: Song, _ music: PostMusic) -> some View {
        let lines = song.preview == nil ? song.lines(from: music.start, span: music.span)
            : SongLine.fragment(lyrics ?? [], shift: music.apple?.shift ?? 0, start: music.start, span: music.span)
        let sung = lines.filter { !$0.text.isEmpty }
        return TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            let now = player.owner == Self.owner ? player.time : paused ?? music.start
            let current = sung.lastIndex { $0.at <= now }
            VStack(spacing: 4) {
                if sung.isEmpty {
                    Text("W tym fragmencie nie ma słów.").font(.footnote).foregroundStyle(.white.opacity(0.76))
                } else {
                    Text(verbatim: current.map { sung[$0].text } ?? "♪").font(.heading(16))
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity, minHeight: 46)
                    beside(sung.indices.contains((current ?? -1) + 1) ? sung[(current ?? -1) + 1].text : nil)
                }
            }
        }
        .padding(.horizontal, 14).frame(maxWidth: .infinity).frame(height: 80)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func beside(_ text: String?) -> some View {
        Text(verbatim: text ?? " ").font(.footnote).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
    }

    private func playButton(_ song: Song, _ music: PostMusic, size: CGFloat) -> some View {
        let playing = player.owner == Self.owner
        return Button {
            if playing { pause() } else { player.play(song, from: music.start, for: Self.owner, span: music.span, at: paused) }
        } label: {
            Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: size * 0.38, weight: .semibold))
                .frame(width: size, height: size).background(.white.opacity(0.16), in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(playing ? LocalizedStringKey("Zatrzymaj muzykę") : LocalizedStringKey("Odtwórz muzykę"))
    }

    private func pause() {
        paused = player.sounds ? player.time : nil
        player.stop(for: Self.owner)
        // While the words are put right it only stands still for a moment.
        player.rested = tuning == nil
    }

    private func begin(_ song: Song, _ music: PostMusic) {
        paused = nil
        tuning = .listen
        player.play(song, from: music.start, for: Self.owner, span: music.span)
    }

    /// Three steps, each with one thing to do.
    private func tune(_ step: Tuning, _ song: Song, _ music: PostMusic) -> some View {
        VStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Group {
                    switch step {
                    case .listen: Text("Zatrzymaj, gdy zacznie się wers")
                    case .choose: Text("Który wers się zaczął?")
                    case .check: Text("Teraz trafia?")
                    }
                }
                .font(.headline).lineLimit(2).minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                Button("Anuluj") { tuning = nil }.font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
            }
            switch step {
            case .listen:
                Button {
                    if player.owner != Self.owner { begin(song, music); return }
                    // Not heard yet: there is nothing to stop at.
                    guard player.sounds else { return }
                    pause()
                    tuning = .choose
                } label: {
                    let playing = player.owner == Self.owner
                    Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 34, weight: .semibold))
                        .frame(width: 104, height: 104).background(Color.brand, in: Circle()).contentShape(Circle())
                }
                .frame(maxWidth: .infinity).padding(.vertical, 18)
                .accessibilityLabel(player.owner == Self.owner ? LocalizedStringKey("Zatrzymaj muzykę") : LocalizedStringKey("Odtwórz muzykę"))
            case .choose:
                choices(song, music)
                Button("Posłucham jeszcze raz") { begin(song, music) }
                    .font(.footnote.weight(.semibold)).frame(height: 36)
            case .check:
                stage(song, music)
                HStack(spacing: 10) {
                    WordTrack(lines: sung(music).map(\.at), now: { player.owner == Self.owner ? player.time : paused ?? music.start })
                    correction(music).frame(width: 104, alignment: .trailing)
                }
                HStack(spacing: 8) {
                    // Later words begin nearer to the start of the whole song.
                    nudge("Tekst się spóźnia", 0.2, song)
                    nudge("Tekst się spieszy", -0.2, song)
                }
                HStack(spacing: 8) {
                    wide(Text("Od nowa"), .white.opacity(0.12)) { begin(song, music) }
                    wide(Text("Pasuje"), Color.brand) { tuning = nil }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func nudge(_ title: LocalizedStringKey, _ step: Double, _ song: Song) -> some View {
        wide(Text(title), .white.opacity(0.12)) {
            withAnimation(.snappy(duration: 0.25)) { move(to: (music?.apple?.shift ?? 0) + step) }
            hearAgain(song)
        }
        .sensoryFeedback(.selection, trigger: music?.apple?.shift)
    }

    /// How far the words have been moved since the line was chosen.
    private func correction(_ music: PostMusic) -> some View {
        let steps = (music.apple?.shift ?? 0) - (fitted ?? music.apple?.shift ?? 0)
        let far = abs(steps).formatted(.number.precision(.fractionLength(1)))
        return Group {
            if abs(steps) < 0.05 { Text("bez zmian") } else if steps > 0 { Text("\(far) s wcześniej") } else { Text("\(far) s później") }
        }
        .font(.footnote.weight(.semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
        .foregroundStyle(abs(steps) < 0.05 ? .white.opacity(0.55) : Color.brand)
        .contentTransition(.numericText())
    }

    /// A moment after the last step the same line is sung once more: only the ear can tell whether it helped.
    private func hearAgain(_ song: Song) {
        hearing?.cancel()
        hearing = Task {
            try? await Task.sleep(for: .milliseconds(550))
            guard !Task.isCancelled, tuning == .check, let music, music.song == song.id else { return }
            let now = player.owner == Self.owner ? player.time : paused ?? music.start
            let line = sung(music).last { $0.at <= now + 0.3 }?.at ?? now
            player.stop(for: Self.owner)
            player.play(song, from: music.start, for: Self.owner, span: music.span, at: line - 1.6)
        }
    }

    private func sung(_ music: PostMusic) -> [SongLine] {
        SongLine.fragment(lyrics ?? [], shift: music.apple?.shift ?? 0, start: music.start, span: music.span).filter { !$0.text.isEmpty }
    }

    private func wide(_ title: Text, _ color: Color, act: @escaping () -> Void) -> some View {
        Button(action: act) {
            title.font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 10)
                .frame(maxWidth: .infinity).frame(height: 42).background(color, in: Capsule()).contentShape(Capsule())
        }
    }

    /// The lines near the one that should be sung there, in a window of its own.
    private func choices(_ song: Song, _ music: PostMusic) -> some View {
        let lines = (lyrics ?? []).filter { !$0.text.isEmpty }
        let now = (paused ?? music.start) + (music.apple?.shift ?? 0)
        let near = lines.indices.min { abs(lines[$0].at - now) < abs(lines[$1].at - now) }
        return ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(lines.indices, id: \.self) { index in
                        Button { choose(lines[index], song, music) } label: {
                            Text(verbatim: lines[index].text)
                                .font(.subheadline.weight(index == near ? .bold : .medium))
                                .foregroundStyle(.white.opacity(index == near ? 1 : 0.75))
                                .multilineTextAlignment(.leading).lineLimit(2)
                                .padding(.horizontal, 14).padding(.vertical, 6)
                                .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
                                .background(.white.opacity(index == near ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .contentShape(Rectangle())
                        }
                        .id(index)
                    }
                }
                .padding(6)
            }
            .frame(height: 172)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .onAppear { if let near { reader.scrollTo(near, anchor: .center) } }
        }
    }

    private func choose(_ line: SongLine, _ song: Song, _ music: PostMusic) {
        let place = paused ?? music.start
        // A finger comes a little after the ear.
        move(to: line.at - place + 0.3)
        fitted = self.music?.apple?.shift
        tuning = .check
        player.play(song, from: music.start, for: Self.owner, span: music.span, at: place - 2.5)
    }

    private func findWords(_ song: Song) async {
        paused = nil
        tuning = nil
        guard song.preview != nil, let track = music?.apple else { return }
        wordless = false
        lyrics = nil
        #if DEBUG
        if ScreenTour.screen?.contains("apple") == true {
            lyrics = (0..<30).map { SongLine(at: 30 + Double($0) * 3, text: ["Pierwszy wers tej piosenki", "Drugi, trochę dłuższy wers", "I trzeci"][$0 % 3]) }
            music?.words = true
            move(to: 45, heard: false)
            if ScreenTour.screen?.hasSuffix("listen") == true { tuning = .listen }
            if ScreenTour.screen?.hasSuffix("choose") == true { tuning = .choose; paused = 9.2 }
            if ScreenTour.screen?.hasSuffix("check") == true { tuning = .check; paused = 9.2; fitted = 44.6 }
            return
        }
        #endif
        var whole = track.whole
        if whole == nil { whole = await AppleMusic.whole(song.id) }
        do {
            let found = try await Lyrics.load(song.id, title: song.title, artist: song.artist, whole: whole)
            let shared = await store.shift(of: song.id)
            guard !Task.isCancelled, music?.song == song.id else { return }
            lyrics = found
            // Chosen just now, the words are on; a song that was here before stays as it was left.
            let first = music?.apple?.shift == nil
            if first { music?.words = !found.isEmpty }
            if !found.isEmpty { move(to: first ? shared ?? Song.likelyShift(whole) : music?.apple?.shift ?? 0, heard: false) }
        } catch {
            if !Task.isCancelled { wordless = true }
        }
    }

    /// Puts the words against the preview: the second of the whole song at which it begins.
    private func move(to shift: Double, heard: Bool = true) {
        music?.apple?.shift = (min(3000, max(0, shift)) * 100).rounded() / 100
        if heard { music?.apple?.heard = true }
        setWords()
    }

    private func setWords() {
        guard let lyrics, let music, let shift = music.apple?.shift else { return }
        self.music?.apple?.lyrics = SongLine.pack(SongLine.fragment(lyrics, shift: shift, start: music.start, span: music.span))
    }
}

/// The beginnings of the lines run towards a mark: where one meets it, that line should be sung. Words that are put
/// earlier or later are seen to move.
private struct WordTrack: View {
    let lines: [Double]
    let now: () -> Double
    private static let ahead = 5.0, past = 1.5

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { _ in
            let now = self.now()
            GeometryReader { proxy in
                let second = proxy.size.width / (Self.ahead + Self.past), mark = Self.past * second
                ZStack {
                    Capsule().fill(.white.opacity(0.12)).frame(height: 4).position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                    ForEach(lines, id: \.self) { at in
                        let far = at - now
                        if far > -Self.past, far < Self.ahead {
                            Capsule().fill(.white.opacity(far > 0 ? 0.9 : 0.35)).frame(width: 6, height: 18)
                                .position(x: mark + far * second, y: proxy.size.height / 2)
                        }
                    }
                    // It lights up while a line begins.
                    let hit = lines.contains { now >= $0 && now - $0 < 0.25 }
                    Circle().strokeBorder(Color.brand, lineWidth: 3).background(Circle().fill(Color.brand.opacity(hit ? 1 : 0)))
                        .frame(width: hit ? 26 : 20, height: hit ? 26 : 20)
                        .position(x: mark, y: proxy.size.height / 2)
                }
            }
        }
        .frame(height: 30).clipped().accessibilityHidden(true)
    }
}

/// The song as bars, a second each, and the frame of the fragment. The frame is dragged by its middle and made longer or
/// shorter by its edges. Half a minute lies there whole; a long song runs under the frame, which then stays in the middle.
private struct FragmentPicker: View {
    let song: Song
    let start: Double
    let span: Double
    /// The new start and length; true once the finger has let go.
    let change: (Double, Double, Bool) -> Void
    private enum Part { case first, middle, last }
    @State private var held: (part: Part, start: Double, span: Double, bars: CGFloat)?

    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let whole = song.length <= 45
            let second = width / (whole ? song.length : 40)
            let resting = whole ? 0 : (width - span * second) / 2 - start * second
            // While an edge is dragged the bars stand still under it.
            let bars = held.map { $0.part == .middle ? resting : $0.bars } ?? resting
            let left = bars + start * second, frame = span * second
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    // How loud an online song is nobody knows beforehand: its bars are all alike.
                    ForEach(0..<max(1, song.online ? Int(song.length) : song.levels.count), id: \.self) { index in
                        let inside = Double(index) >= start - 0.5 && Double(index) < start + span - 0.5
                        Capsule().fill(.white.opacity(inside ? 1 : 0.32))
                            .frame(width: second * 0.5, height: max(5, 32 * (song.levels.indices.contains(index) ? song.levels[index] : 0.45)))
                            .frame(width: second)
                    }
                }
                .fixedSize()
                .offset(x: bars)
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.brand, lineWidth: 3)
                    .overlay {
                        HStack {
                            grip
                            Spacer(minLength: 0)
                            grip
                        }
                    }
                    .frame(width: frame)
                    .offset(x: left)
            }
            .frame(width: width, height: proxy.size.height, alignment: .leading)
            .clipped()
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        let from = held ?? (part(at: value.startLocation.x, left, frame), start, span, bars)
                        if held == nil { held = from }
                        let moved = Double(value.translation.width / second), end = from.start + from.span
                        switch from.part {
                        case .middle:
                            change(song.clamped(from.start + (whole ? moved : -moved), span: from.span), from.span, false)
                        case .first:
                            let new = min(end - Song.shortest, max(0, end - Song.longest, from.start + moved))
                            change(new, end - new, false)
                        case .last:
                            let new = max(from.start + Song.shortest, min(song.length, from.start + Song.longest, end + moved))
                            change(from.start, new - from.start, false)
                        }
                    }
                    .onEnded { _ in
                        withAnimation(.snappy(duration: 0.25)) { held = nil }
                        let length = song.fitting((span * 10).rounded() / 10)
                        change(song.clamped((start * 10).rounded() / 10, span: length), length, true)
                    }
            )
        }
        .sensoryFeedback(.selection, trigger: Int(span.rounded()))
        .accessibilityElement()
        .accessibilityLabel("Początek fragmentu")
        .accessibilityValue(Text(verbatim: "\(Int(start)) s"))
        .accessibilityAdjustableAction { direction in
            change(song.clamped(start + (direction == .increment ? 5 : -5), span: span), span, true)
        }
    }

    private var grip: some View {
        ZStack {
            Rectangle().fill(Color.brand).frame(width: 11)
            Capsule().fill(.white).frame(width: 2.5, height: 16)
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    /// The edges are wider for the finger than for the eye, but the middle of a short frame stays free.
    private func part(at x: CGFloat, _ left: CGFloat, _ frame: CGFloat) -> Part {
        let inner = min(18, frame / 3)
        if abs(x - left) < 26, x < left + inner { return .first }
        if abs(x - left - frame) < 26, x > left + frame - inner { return .last }
        return .middle
    }
}

/// The music chosen before the film is taken, over the camera.
struct SongSheet: View {
    @Binding var music: PostMusic?
    let film: Bool
    @Binding var making: Bool
    /// The song goes on when the window closes, as it lies under the picture.
    var plays = false
    /// One song needs half the screen and leaves the camera to be seen; the list needs more.
    @State private var tall = true
    @ObservedObject private var clock = ClockColumn.shared
    @State private var content: CGFloat?
    /// The most one song takes. Without words to set it is less, and more of the picture is seen.
    static let height: CGFloat = 376
    /// The name of the window and what is between it and the song.
    private static let head: CGFloat = 72
    private var low: PresentationDetent { .height(clock.fitting(min(Self.height, content.map { max(150, $0 + Self.head) } ?? Self.height))) }
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            SheetHead(title: Text("Muzyka")) { dismiss() }
            SongPicker(music: $music, making: $making, film: film) { tall = $0 } measured: { content = $0 }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white).tint(.white)
        .presentationDetents([low, OptionSheet.tall], selection: Binding(get: { tall ? OptionSheet.tall : low }, set: { tall = $0 != low }))
        // Under the studio's window the picture stays bright: the words run there while they are set.
        .presentationBackgroundInteraction(plays ? .enabled : .automatic)
        .optionSheet(.dark)
        .onDisappear { if !plays { MusicPlayer.shared.stop(for: SongPicker.owner) } }
    }
}

extension PostMusic {
    /// There is something to sing in the chosen fragment.
    @MainActor var hasWords: Bool {
        SongBook.song(self)?.lines(from: start, span: span).contains { !$0.text.isEmpty } == true
    }

    /// The words nobody has looked for yet, because the list of songs was closed first. Nil when there are none.
    @MainActor func withWords(_ store: SocialStore) async -> PostMusic? {
        guard let track = apple, track.shift == nil, !hasWords else { return nil }
        var whole = track.whole
        if whole == nil { whole = await AppleMusic.whole(song) }
        guard let found = try? await Lyrics.load(song, title: track.title, artist: track.artist, whole: whole), !found.isEmpty else { return nil }
        let shift = await store.shift(of: song) ?? Song.likelyShift(whole)
        var music = self
        music.apple?.shift = shift
        music.apple?.lyrics = SongLine.pack(SongLine.fragment(found, shift: shift, start: start, span: span))
        return music
    }
}

extension WordStyle {
    /// As it was chosen the last time.
    static var last: WordStyle {
        get { (UserDefaults.standard.object(forKey: "wordStyle") as? Int).flatMap(WordStyle.init(rawValue:)) ?? .beat }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "wordStyle") }
    }
}

extension WordPlace {
    /// As it was chosen the last time.
    static var last: WordPlace {
        get { (UserDefaults.standard.object(forKey: "wordStands") as? Int).flatMap(WordPlace.init(rawValue:)) ?? .free }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "wordStands") }
    }
}

extension PostMusic {
    /// Only a film can have its words behind somebody.
    func fitting(film: Bool) -> PostMusic {
        var music = self
        if !film, place == .behind { music.place = .avoid }
        return music
    }
}

/// Where the words go when there is somebody in the picture.
struct PlaceSwitch: View {
    let film: Bool
    @Binding var music: PostMusic?

    var body: some View {
        // Without words none of them is chosen; a tap on one brings the words along.
        let chosen = music?.words == true ? music?.fitting(film: film).place : nil
        HStack(spacing: 4) {
            ForEach(film ? [WordPlace.free, .avoid, .behind] : [.free, .avoid], id: \.self) { place in
                Button {
                    // Behind somebody they stand high, where the head is; coming back they go to their usual place.
                    let before = music?.fitting(film: film).place
                    if place == .behind, before != .behind { music?.x = 0.5; music?.y = 0.32 }
                    if place != .behind, before == .behind { music?.x = 0.5; music?.y = 0.62 }
                    music?.place = place
                    music?.words = true
                    WordPlace.last = place
                } label: {
                    Text(Self.name(place)).font(.caption.weight(.semibold)).lineLimit(1).foregroundStyle(chosen == place ? .black : .white)
                        .padding(.horizontal, 10).frame(height: 30)
                        .background(chosen == place ? .white : .clear, in: Tile())
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(chosen == place ? .isSelected : [])
            }
        }
        .padding(3).background(.black.opacity(0.5), in: Tile())
        .overlay { Tile().strokeBorder(.white.opacity(0.3), lineWidth: 0.8) }
        .padding(.horizontal, 10)
        .sensoryFeedback(.selection, trigger: chosen)
    }

    private static func name(_ place: WordPlace) -> LocalizedStringKey {
        switch place {
        case .free: "Tu, gdzie dam"
        case .avoid: "Omija mnie"
        case .behind: "Za mną"
        }
    }
}

/// A choice lying on the picture, ticked or not.
struct TickLabel: View {
    let text: Text
    let on: Bool

    var body: some View {
        Label { text } icon: { Image(systemName: on ? "checkmark.square.fill" : "square") }
            .font(.caption.weight(.semibold)).lineLimit(1).foregroundStyle(.white)
            .padding(.horizontal, 11).frame(height: 32)
            .background(on ? Color.brand : .black.opacity(0.5), in: Tile())
            .overlay { Tile().strokeBorder(.white.opacity(on ? 0 : 0.3), lineWidth: 0.8) }
            .padding(.horizontal, 10).padding(.vertical, 10)
            .contentShape(Rectangle())
    }
}

/// The music of the post being answered, to take along or to leave.
struct SameSong: View {
    let offered: PostMusic
    let song: Song
    @Binding var music: PostMusic?
    /// Heard at once when it is taken.
    var plays = true

    var body: some View {
        let taken = music?.song == offered.song
        Button {
            if taken {
                music = nil
                MusicPlayer.shared.stop(for: SongPicker.owner)
            } else {
                music = offered
                if plays { MusicPlayer.shared.play(song, from: offered.start, for: SongPicker.owner, span: offered.span) }
            }
        } label: {
            TickLabel(text: Text("Do tej nuty: \(song.title)"), on: taken)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(taken ? .isSelected : [])
    }
}
