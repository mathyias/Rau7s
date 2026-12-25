import SwiftUI

/// Songs to choose from, and for the chosen one the fifteen seconds of it that go with the photo.
@MainActor
struct SongPicker: View {
    static let owner = "studio"

    @Binding var music: PostMusic?
    /// A sound is being recorded or tried out: everything else has to be quiet.
    @Binding var making: Bool
    @EnvironmentObject private var store: SocialStore
    @ObservedObject private var player = MusicPlayer.shared
    @State private var query = ""
    @State private var browsing = false
    /// The kind of songs shown; nil for all of them.
    @State private var kind: String?
    private enum Source { case net, people, app }
    /// Songs from the net, sounds people added, or the songs that come with the app.
    @State private var source = Source.net
    private var online: Bool { source == .net }
    @State private var order = SoundOrder.popular
    @State private var sounds: [Sound]?
    @State private var reported: Sound?
    @State private var genre: String?
    @State private var found: [Song]?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        if let music, let song = SongBook.song(music), !browsing {
            fragment(song, music)
        } else {
            list
        }
    }

    private var list: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.6))
                TextField("Tytuł, wykonawca albo słowa", text: $query)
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
                    chip(Text("Muzyka"), online) { source = .net }
                    chip(Text("Dźwięki"), source == .people) { source = .people }
                    chip(Text("Z aplikacji"), source == .app) { source = .app }
                    Rectangle().fill(.white.opacity(0.25)).frame(width: 1, height: 20).padding(.horizontal, 4)
                    if online {
                        chip(Text("Na topie"), genre == nil) { genre = nil }
                        ForEach(Audius.genres, id: \.self) { name in
                            chip(Self.genre(name), genre == name) { genre = name }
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
            if source != .app, failed {
                VStack(spacing: 10) {
                    Text("Nie udało się wczytać muzyki. Sprawdź internet.")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
                    Button("Spróbuj ponownie") { attempt += 1 }.font(.subheadline.weight(.semibold))
                }
                .padding(.horizontal, 24).frame(maxHeight: .infinity)
            } else if online ? found == nil : source == .people && sounds == nil {
                RaulsLoader(size: 30, ink: .white).frame(maxWidth: .infinity, maxHeight: .infinity)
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
                for reason in ReportReason.allCases { Choice(reason.title) { report(sound, reason) } }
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
                        Image(systemName: "plus").font(.subheadline.weight(.bold)).frame(width: 40, height: 40)
                            .background(Color.brand, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
        let genre: String?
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
            let songs = try await Audius.songs(words, genre: genre)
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
                    Text("Brak takiej piosenki").font(.subheadline).foregroundStyle(.white.opacity(0.6)).padding(.top, 20)
                }
            }
            .padding(.horizontal, 12)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private static func genre(_ name: String) -> Text {
        switch name {
        case "Hip-Hop/Rap": Text(verbatim: "Hip-hop")
        case "R&B/Soul": Text(verbatim: "R&B")
        case "Electronic": Text("Elektronika")
        default: Text(verbatim: name)
        }
    }

    private func chip(_ title: Text, _ chosen: Bool, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            title.font(.footnote.weight(.semibold))
                .foregroundStyle(chosen ? .black : .white)
                .padding(.horizontal, 12).frame(height: 32)
                .background(.white.opacity(chosen ? 1 : 0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func row(_ song: Song, uses: Int? = nil) -> some View {
        let playing = player.owner == Self.owner && player.song == song
        return HStack(spacing: 12) {
            Button {
                if playing { player.stop(for: Self.owner) } else { player.play(song, from: song.start, for: Self.owner) }
            } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill").font(.subheadline)
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(playing ? 0.26 : 0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
                        .font(.caption).foregroundStyle(.white.opacity(0.6))
                    }
                    .lineLimit(1)
                    Spacer(minLength: 8)
                    if !song.lines.isEmpty {
                        Image(systemName: "quote.bubble").font(.caption).foregroundStyle(.white.opacity(0.6))
                            .accessibilityLabel("Z tekstem")
                    }
                    if source == .app, kind == nil {
                        Text(Self.mood(song.mood)).font(.caption).foregroundStyle(.white.opacity(0.6))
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
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: song.title).font(.subheadline.weight(.semibold))
                    Text(verbatim: song.artist).font(.caption).foregroundStyle(.white.opacity(0.6))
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
            if song.owner != nil {
                Text("Cały dźwięk gra w kółko pod Twoim postem.").font(.caption).foregroundStyle(.white.opacity(0.7))
                Spacer(minLength: 0)
            } else {
            Text("Przesuń, żeby wybrać 15 sekund. Od \(Self.clock(music.start)) do \(Self.clock(music.start + Song.clip))")
                .font(.caption).foregroundStyle(.white.opacity(0.7)).monospacedDigit()
            FragmentPicker(song: song, start: music.start) { start, ended in
                self.music?.start = start
                if ended { player.play(song, from: start, for: Self.owner) }
                else { player.stop(for: Self.owner) }
            }
            .frame(height: 54)
            if song.lines.isEmpty {
                if let page = URL(string: song.link) {
                    Link(destination: page) {
                        Label(song.online ? LocalizedStringKey("Cały utwór") : LocalizedStringKey("Strona autora"),
                              systemImage: "arrow.up.right")
                            .font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                    }
                }
                Spacer(minLength: 0)
            } else {
                Toggle("Tekst piosenki na zdjęciu", isOn: Binding(
                    get: { self.music?.words ?? true }, set: { self.music?.words = $0 }
                ))
                .font(.subheadline).tint(Color.brand)
                // The words of the fragment, to find the right place without listening to all of it.
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(song.lines(from: music.start), id: \.at) { line in
                            Text(verbatim: line.text).font(.footnote).foregroundStyle(.white.opacity(0.75))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            }
        }
        .padding(.horizontal, 16)
    }

    private static func clock(_ seconds: Double) -> String {
        String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }
}

/// The whole song as bars, one a second, sliding under a frame that is fifteen of them wide.
private struct FragmentPicker: View {
    let song: Song
    let start: Double
    /// The new start; true once the finger has let go.
    let change: (Double, Bool) -> Void
    @State private var origin: Double?

    var body: some View {
        GeometryReader { proxy in
            let frame = min(210, proxy.size.width * 0.62)
            let second = frame / Song.clip
            let edge = (proxy.size.width - frame) / 2
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    // How loud an online song is nobody knows beforehand: its bars are all alike.
                    ForEach(0..<max(1, song.online ? Int(song.length) : song.levels.count), id: \.self) { index in
                        let inside = Double(index) >= start - 0.5 && Double(index) < start + Song.clip - 0.5
                        Capsule().fill(.white.opacity(inside ? 1 : 0.32))
                            .frame(width: second * 0.5, height: max(5, 36 * (song.levels.indices.contains(index) ? song.levels[index] : 0.45)))
                            .frame(width: second)
                    }
                }
                .fixedSize()
                .offset(x: edge - start * second)
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.brand, lineWidth: 3)
                    .frame(width: frame)
                    .offset(x: edge)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
            .clipped()
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        let from = origin ?? start
                        origin = from
                        change(song.clamped(from - value.translation.width / second), false)
                    }
                    .onEnded { _ in
                        origin = nil
                        change((start * 10).rounded() / 10, true)
                    }
            )
        }
        .accessibilityElement()
        .accessibilityLabel("Początek fragmentu")
        .accessibilityValue(Text(verbatim: "\(Int(start)) s"))
        .accessibilityAdjustableAction { direction in
            change(song.clamped(start + (direction == .increment ? 5 : -5)), true)
        }
    }
}
