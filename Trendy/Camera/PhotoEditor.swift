import SwiftUI

private enum StudioTool: String, CaseIterable, Identifiable {
    case text, stickers, draw, effects, music, look
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .look: "Filtry"
        case .effects: "Efekty"
        case .text: "Tekst"
        case .stickers: "Emoji"
        case .draw: "Rysuj"
        case .music: "Muzyka"
        }
    }

    var symbol: String {
        switch self {
        case .look: "camera.filters"
        case .effects: "wand.and.stars"
        case .text: "textformat"
        case .stickers: "face.smiling"
        case .draw: "scribble.variable"
        case .music: "music.note"
        }
    }

    /// How high its window is on the folded screen: enough for what is in it, so the photo is seen. The music sets its own.
    var height: CGFloat {
        switch self {
        case .look, .effects: 170
        case .draw: 210
        case .text, .stickers, .music: SongSheet.height
        }
    }
}

/// The studio, one page: the photo, what can be put on it, the caption and the way out to everybody.
@MainActor
struct PhotoEditor: View {
    let shot: CapturedShot
    /// The copy it is made from, when it was begun earlier.
    var draft: Draft?
    /// Chosen here, or already in the camera, and still there when the picture is taken again.
    @Binding var music: PostMusic?
    let retake: () -> Void
    /// Out of the studio and of the camera, without a post.
    let quit: () -> Void
    let publish: @MainActor (NewPhoto) -> Void

    @EnvironmentObject private var store: SocialStore
    /// Folded, nothing is open at first and the photo has the screen to itself.
    @State private var tool: StudioTool?
    /// Something is being drawn or moved on the photo: everything that lies over it gets out of the way.
    @State private var busy = false
    @State private var adjustments = PhotoAdjustments()
    @State private var preview: CGImage?
    @State private var effect: PhotoEffect?
    /// The photo or the film with the effect in it.
    @State private var made: EffectMaker.Made?
    /// How much of the effect is ready, while it is worked out.
    @State private var rendering: Double?
    /// Tells the news of this work from that of one given up.
    @State private var renderTurn = UUID()
    @State private var nobody: String?
    /// How far a finger has pushed the next filter over the photo: to the left it is less than nothing.
    @State private var slide: CGFloat = 0
    @State private var settling = false
    @State private var wipe = FilterWipe()
    /// The filters on both sides of the one in use, ready to come in.
    @State private var beside: [FilmLook: CGImage] = [:]
    /// The name of the filter that has just been pushed in.
    @State private var named: FilmLook?
    @State private var draftID = UUID()
    @State private var restored = false
    /// Nothing is kept any more.
    @State private var gone = false
    @State private var art = Artwork()
    @State private var selected: UUID?
    @State private var brush = Brush.pen
    @State private var ink = 2
    @State private var width = 0.014
    /// A sound of one's own is being made.
    @State private var making = false
    /// Folded, every tool opens in the same window of glass; unfolded there is room for it beside the picture.
    @State private var narrow = false
    @State private var windowOpen = false
    @ObservedObject private var clock = ClockColumn.shared
    /// What the window shows, also while it goes away.
    @State private var inWindow = StudioTool.look
    @State private var room = PresentationDetent.height(StudioTool.look.height)
    /// Only the head of the window: it gets out of the way of whatever is drawn or moved on the photo.
    private static let lowest = PresentationDetent.height(78)
    /// The words being written: a new sticker, or one that is on the photo already.
    @State private var composing: Sticker?
    /// The hour and the day that can be put on the picture.
    private let opened = Date()
    /// The frame of the words of the song is taken hold of.
    @State private var wordsChosen = false
    /// The sliders instead of the looks.
    @State private var tuning = false
    @State private var caption = ""
    @State private var writing = false
    /// The caption as it was when its page was opened.
    @State private var captionBefore = ""
    /// The place on the post itself; one on the picture is a sticker.
    @State private var place: String?
    /// Who sees a Drop for favourites, when nobody has been picked out yet, and whether it goes out after that.
    @State private var pickingFavourites = false
    @State private var favouritesPicked = false
    @State private var findingPlace = false
    @Environment(\.scenePhase) private var scene
    /// The sound the film was taken with. A song takes its place.
    @State private var keepsSound = true
    @State private var leaving = false
    @State private var quitting = false
    @State private var saving = false
    @State private var error: String?
    /// Where the person is in the photo or during the film, once it had to be known.
    @State private var looks: [(time: Double, grid: PersonGrid)]?

    var body: some View {
        NavigationStack {
            Stage(covered: windowOpen) { plan, _ in
                if plan.over { backdrop(plan.screen) }
                canvas(wide: plan.wide)
                    .environment(\.stageTop, plan.over ? plan.header.maxY : 0)
                    .onChange(of: plan.wide, initial: true) { _, now in narrow = !now }
                    .clipped()
                    .placed(plan.picture)
                if plan.wide {
                    sidePanel.placed(plan.panel, alignment: .top)
                } else {
                    if plan.over { StageShade() }
                    title.padding(.horizontal, 14).placed(plan.header, alignment: .leading)
                    below(plan)
                        .frame(width: plan.panel.width, height: plan.screen.height - plan.foot, alignment: .bottom)
                        .allowsHitTesting(!busy)
                }
            } buttons: { wide in bar(wide) }
            .animation(.snappy(duration: 0.28), value: tool)
            .animation(.easeOut(duration: 0.2), value: windowOpen)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $findingPlace) { PlacePicker(chosen: place) { place = $0 } }
        }
        .overlay {
            if writing {
                CaptionWriter(caption: $caption, place: place, picking: $findingPlace, picture: preview ?? picture,
                              title: answers ? "Opublikuj" : "Dalej", question: store.dropping ? "Kto zobaczy Dropa?" : "Gdzie to wrzucić?",
                              ways: ways) {
                    withAnimation(.easeOut(duration: 0.18)) { writing = false }
                } next: { save() }
                .transition(.opacity)
            }
        }
        .overlay {
            if let sticker = composing { composer(sticker).transition(.opacity) }
        }
        .foregroundStyle(.white)
        .tint(.white)
        .sheet(isPresented: $pickingFavourites, onDismiss: {
            if favouritesPicked { favouritesPicked = false; save(as: .favourites) }
        }) {
            FavouritesWindow { chosen in favouritesPicked = chosen; pickingFavourites = false }.environmentObject(store).optionSheet(.dark)
        }
        .savesToPhone()
        .preferredColorScheme(.dark)
        .disabled(saving)
        .interactiveDismissDisabled()
        .task(id: Tone(adjustments: adjustments, made: made?.id)) { await tone() }
        .task(id: render) { await work() }
        .task(id: named) {
            guard named != nil else { return }
            try? await Task.sleep(for: .seconds(0.9))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.3)) { named = nil } }
        }
        // The app can be closed at any moment after this, and then nobody is asked.
        .onChange(of: scene) { _, now in
            // Nothing has been written there: the picture is what one comes back to.
            if now == .background, writing, !findingPlace, caption == captionBefore { writing = false }
            if now != .active { keep() }
        }
        .task(id: note) {
            guard !untouched else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { keep() }
        }
        .task(id: narrow && tool != nil) {
            let wanted = narrow && tool != nil
            // Not before the page knows whether it is folded: a window that has just been opened cannot be closed again.
            if wanted { try? await Task.sleep(for: .milliseconds(120)) }
            if !Task.isCancelled { windowOpen = wanted }
        }
        .sheet(isPresented: $windowOpen, onDismiss: {
            // The words of a song that has just been chosen can be put right at once.
            if inWindow == .music, music?.words == true { wordsChosen = true }
            if narrow { tool = nil }
        }) {
            window.environmentObject(store)
        }
        .onChange(of: tool, initial: true) { _, now in
            guard let now else { return }
            inWindow = now
            room = fullRoom
        }
        .onChange(of: fullRoom) { _, now in if room != Self.lowest { room = now } }
        .onChange(of: busy) { _, now in if now, windowOpen { room = Self.lowest } }
        // The words are written over the whole page.
        .onChange(of: composing == nil) { _, closed in if !closed, narrow { tool = nil } }
        .onDisappear { MusicPlayer.shared.stop(for: SongPicker.owner) }
        .task(id: "\(music?.song ?? "") \(tool == .music) \(scene == .active) \(making) \(saving)") { await playOn() }
        .task(id: spotsKey) { await findSpots() }
        .task(id: "\(music?.song ?? "") \(tool == .music)") {
            guard tool != .music, let song = music?.song, var found = await music?.withWords(store),
                  !Task.isCancelled, music?.song == song else { return }
            found.words = false
            music = found
        }
        .onAppear {
            restore()
            if let music, let song = SongBook.song(music) { MusicPlayer.shared.play(song, from: music.start, for: SongPicker.owner, span: music.span) }
        }
        #if DEBUG
        .onAppear(perform: pose)
        #endif
        .choice(shot.imported ? "Wrócić do aparatu?" : shot.film == nil ? "Zrobić zdjęcie od nowa?" : "Nagrać film od nowa?",
                message: shot.imported ? "To, co dodasz do tego posta, zniknie. Oryginał zostaje w galerii."
                    : shot.film == nil ? "To, co dodasz do tego zdjęcia, zniknie razem z nim." : "Film i to, co do niego dodasz, zniknie.",
                isPresented: $leaving) {
            Choice(shot.imported ? "Odrzuć zmiany" : "Od nowa", nil, .destructive, action: leave)
        }
        .choice("Wyjść bez publikowania?", message: shot.imported ? "To, co dodasz do tego posta, zniknie. Oryginał zostaje w galerii."
                    : shot.film == nil ? "To, co dodasz do tego zdjęcia, zniknie razem z nim." : "Film i to, co do niego dodasz, zniknie.",
                isPresented: $quitting) {
            Choice("Zapisz kopię roboczą", "folder") {
                keep()
                clear(forgets: false)
                quit()
            }
            Choice("Wyjdź", "rectangle.portrait.and.arrow.right", .destructive) { clear(); quit() }
        }
        .notice("Nie udało się zapisać zmian", $error)
        .notice("Efekt się nie udał", $nobody)
    }

    /// The picture itself goes on under the button, out of focus, so that no black strip is left under it.
    private func backdrop(_ screen: CGSize) -> some View {
        Image(decorative: preview ?? picture, scale: 1).resizable().scaledToFill()
            .frame(width: screen.width, height: screen.height)
            .blur(radius: 26, opaque: true).overlay(.black.opacity(0.3)).clipped()
            .allowsHitTesting(false)
    }

    private var answers: Bool { store.challengeTarget != nil }

    /// What this page is, and beside it the song that has been chosen: a tap leads back to it.
    private var title: some View {
        HStack(spacing: 14) {
            name
            Spacer(minLength: 0)
            if let music, let song = SongBook.song(music) {
                Button { selected = nil; wordsChosen = false; writing = false; tool = .music } label: {
                    HStack(spacing: 7) {
                        SongCover(song: song, size: 24)
                        HStack(spacing: 6) {
                            Text(verbatim: song.title).fontWeight(.semibold).layoutPriority(1)
                            Text(verbatim: song.artist).foregroundStyle(.white.opacity(0.76))
                        }
                        .font(.footnote).lineLimit(1)
                    }
                    .padding(.leading, 6).padding(.trailing, 13).frame(height: 36)
                    .liquidGlass(Tile())
                    // Smaller to the eye than to the finger.
                    .frame(height: StagePlan.line).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Muzyka"))
                .accessibilityValue(Text(verbatim: "\(song.title), \(song.artist)"))
                .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.25), value: music?.song)
    }

    private var name: some View {
        // What it will be is asked at the end, unless that is known already.
        Text(store.dropping ? "Nowy Drop" : answers ? "Nowy post" : "Podgląd").font(.heading(17)).lineLimit(1).fixedSize().frame(minHeight: StagePlan.line).accessibilityAddTraits(.isHeader)
    }

    /// Unfolded: the caption, the open tool and the way out, one under another beside the picture.
    private var sidePanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            title.padding(.horizontal, 16)
            Rectangle().fill(Color.hairline).frame(height: 1)
            panel(tool ?? .look, wide: true).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).clipped()
            HStack(spacing: 10) {
                phoneButton(glass: false)
                StageButton(title: "Dalej", busy: saving || rendering != nil, action: describe)
            }
            .padding(.horizontal, 16)
        }
        .padding(.vertical, 18)
    }

    /// The tools in the column of the menu; beside the picture the open one is lit, and tapped again it closes.
    @ViewBuilder private func bar(_ wide: Bool) -> some View {
        // Beside the picture there is always room for one of them, so one is always open.
        let current = wide ? tool ?? .look : tool
        // Folded, a chosen song stands at the top and leads to its window: one way there is enough.
        ForEach(StudioTool.allCases.filter { wide || $0 != .music || music == nil }) { item in
            Button { open(item) } label: {
                // Folded, the window itself says what is open: a circle would only flash up as the window comes and goes.
                // Signs alone, as in the menu: with a word under it the sign did not fit its circle.
                StageIcon(symbol: item.symbol, on: wide && current == item, dot: marked(item))
            }
            .accessibilityLabel(item.title)
            .accessibilityAddTraits(current == item ? .isSelected : [])
        }
        Button {
            if untouched { leave() } else { leaving = true }
        } label: { StageIcon(symbol: shot.imported ? "camera" : "arrow.counterclockwise") }
        .accessibilityLabel(shot.imported ? LocalizedStringKey("Wróć do aparatu") : shot.film == nil
                            ? LocalizedStringKey("Powtórz zdjęcie") : LocalizedStringKey("Nagraj od nowa"))
        // The way out is the lowest, as on every page. A film cannot be taken again, so it is asked about.
        Button {
            if untouched, shot.imported || shot.film == nil { clear(); quit() } else { quitting = true }
        } label: { StageIcon(symbol: "xmark") }
        .accessibilityLabel("Wyjdź")
    }

    private var fullRoom: PresentationDetent {
        // There is no end to these: up to the clock.
        inWindow == .stickers ? OptionSheet.tall : .height(clock.fitting(inWindow == .look && tuning ? SongSheet.height : inWindow.height))
    }

    /// The open tool, folded: the same window for each of them.
    @ViewBuilder private var window: some View {
        if inWindow == .music {
            SongSheet(music: $music, film: shot.film != nil, making: $making, plays: true)
        } else {
            VStack(spacing: 12) {
                SheetHead(title: inWindow == .look ? Text("Kolory") : Text(inWindow.title)) { tool = nil } middle: {
                    if inWindow == .look { lookSwitch }
                    if inWindow == .draw { undoing }
                }
                panel(inWindow, wide: false)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .clipped()
            .foregroundStyle(.white).tint(.white)
            .presentationDetents([Self.lowest, fullRoom, room], selection: $room)
            .presentationBackgroundInteraction(.enabled)
            .optionSheet(.dark)
        }
    }

    /// Folded: under the picture is only the way on. What is written about it comes after the picture is done.
    @ViewBuilder private func below(_ plan: StagePlan) -> some View {
        if composing == nil {
            HStack(spacing: 10) {
                phoneButton(glass: plan.over)
                StageButton(title: "Dalej", busy: saving || rendering != nil, glass: plan.over, action: describe)
            }
            .padding(.horizontal, 14)
            .frame(height: plan.panel.height)
            // It would shine through the glass of the window.
            .opacity(windowOpen ? 0 : 1)
            .animation(.easeOut(duration: 0.2), value: windowOpen)
        }
    }

    private func phoneButton(glass: Bool) -> some View {
        Button { keepOnPhone(.shared) } label: {
            Image(systemName: "square.and.arrow.down").font(.system(size: 19, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background { if !glass { Circle().fill(Color.ink.opacity(0.12)) } }
                .modifier(OnPicture(on: glass))
                .contentShape(Circle())
        }
        .buttonStyle(RailPress())
        .disabled(saving || rendering != nil)
        .accessibilityLabel("Zapisz na telefon")
    }

    private func open(_ item: StudioTool) {
        selected = nil
        wordsChosen = false
        if item == .text {
            composing = Sticker(content: .text("", .bold, ink: 0, plate: false))
            return
        }
        // The open one tapped again folds away.
        tool = tool == item ? nil : item
    }

    /// Ready looks, or the photo set by hand.
    private var lookSwitch: some View {
        HStack(spacing: 6) {
            ForEach([false, true], id: \.self) { hand in
                Button { withAnimation(.snappy(duration: 0.2)) { tuning = hand } } label: {
                    Text(hand ? LocalizedStringKey("Dopracuj") : LocalizedStringKey("Filtry"))
                        .font(.footnote.weight(.semibold)).lineLimit(1)
                        .foregroundStyle(tuning == hand ? .black : .white)
                        .padding(.horizontal, 14).frame(height: 34)
                        .background(.white.opacity(tuning == hand ? 1 : 0.12), in: Tile())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tuning == hand ? .isSelected : [])
            }
        }
    }

    /// The words are a part of the film then.
    private var behind: Bool { shot.film != nil && music?.words == true && music?.place == .behind }

    /// Everything on which the places of the words depend.
    private var spotsKey: String {
        guard let music, music.words, music.fitting(film: shot.film != nil).place == .avoid else { return "" }
        return "\(music.song) \(music.start) \(music.span) \(music.style) \(music.x) \(music.y) \(music.apple?.lyrics.hashValue ?? 0)"
    }

    /// The chosen song plays for as long as the picture is worked on. Another window, another app or a song that was
    /// only tried out may stop it, but only a hand may keep it stopped. In the window of the music it goes by its buttons.
    private func playOn() async {
        var tries = 0
        while !Task.isCancelled, tool != .music, scene == .active, !making, !saving {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            let player = MusicPlayer.shared
            guard let music, let song = SongBook.song(music) else { player.stop(for: SongPicker.owner); return }
            if player.sounds { tries = 0 }
            if player.rested || player.owner == SongPicker.owner && player.song?.id == song.id { continue }
            // Without the net it would ask for ever.
            tries += 1
            guard tries < 6 else { return }
            player.play(song, from: music.start, for: SongPicker.owner, span: music.span)
        }
    }

    private func findSpots() async {
        guard !spotsKey.isEmpty, let song = music?.song else { return }
        music?.place = .avoid
        // They may come from the post that is answered.
        music?.spots = []
        if looks == nil {
            let found = await PersonFinder.looks(shot)
            guard !Task.isCancelled else { return }
            looks = found
        }
        guard let music, music.song == song else { return }
        self.music?.spots = WordPlacer.spots(music.lines, start: music.start,
                                             music: (music.style, music.x, music.y), looks: looks ?? [], length: shot.film?.length)
    }

    private var untouched: Bool { caption.isEmpty && art.isEmpty && adjustments == PhotoAdjustments() && effect == nil && place == nil }

    private func clear(forgets: Bool = true) {
        gone = true
        if forgets { Drafts.shared.remove(draftID) }
        made?.film?.discard()
        shot.film?.discard()
        MusicPlayer.shared.stop(for: SongPicker.owner)
    }

    private func leave() {
        clear()
        retake()
    }

    // MARK: The photo

    private func canvas(wide: Bool) -> some View {
        let covered = !wide && tool != nil
        return StudioCanvas(image: preview ?? picture, art: $art, selected: $selected, busy: $busy,
                     pen: tool == .draw ? (brush: brush, ink: ink, width: CGFloat(width)) : nil,
                     editable: !writing && composing == nil, slid: { if tool != .effects { push($0) } }, slidEnd: { if tool == .effects { turn($0) } else { settle($0) } }, moving: {
            if let film {
                StudioFilm(film: film, adjustments: adjustments,
                           heard: keepsSound && music == nil && composing == nil && !making,
                           paused: saving, words: behind ? music : nil,
                           wipe: wipe, sliding: slide != 0)
                    .id(film.url)
            } else if slide != 0, let next = beside[neighbour(slide)] {
                GeometryReader { proxy in
                    let part = FilterWipe.part(slide, of: CGRect(origin: .zero, size: proxy.size))
                    Image(decorative: next, scale: 1).resizable()
                        .mask(alignment: .topLeading) { Rectangle().frame(width: part.width, height: part.height).offset(x: part.minX) }
                }
                .allowsHitTesting(false)
            }
        }, sung: music.flatMap { music in
            guard music.words, rendering == nil else { return nil }
            let box = music.place == .free ? music.box : CGSize(width: 0.9, height: 0.3)
            return (CGRect(x: music.x - box.width / 2, y: music.y - box.height / 2, width: box.width, height: box.height), music.grown)
        }, wordsChosen: $wordsChosen, resize: { music?.resize(to: $0) }, carry: { music?.move(by: $0) }, words: {
            // Dragged to where they should run; not while something is drawn or a sticker is moved.
            if let music, music.words, rendering == nil {
                SongWords(music: music, owner: SongPicker.owner, place: $music, chosen: $wordsChosen, inFilm: behind)
                    .allowsHitTesting(!busy && tool != .draw)
            }
        }) { sticker in
            if case .text = sticker.content { composing = sticker }
            // A clock, a date or a place shows its next face.
            else if let next = sticker.content.restyled, let index = art.stickers.firstIndex(where: { $0.id == sticker.id }) {
                withAnimation(.snappy(duration: 0.2)) { art.stickers[index].content = next }
            }
        }
        .overlay(alignment: .bottomLeading) {
            if let film, film.sound, music == nil, !busy, !covered, tool != .draw {
                Button { keepsSound.toggle() } label: {
                    Image(systemName: keepsSound ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.footnote.weight(.semibold))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 36, height: 32)
                        .background(.black.opacity(0.5), in: Tile())
                        .overlay { Tile().strokeBorder(.white.opacity(0.25), lineWidth: 0.8) }
                        .padding(12)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(keepsSound ? LocalizedStringKey("Usuń dźwięk z filmu") : LocalizedStringKey("Zostaw dźwięk filmu"))
            }
        }
        .overlay(alignment: .topLeading) {
            if !busy, !covered {
                StageNotes {
                    if let target = store.challengeTarget {
                        StageNote(text: Text("Trenduj z \(store.nick(target.author))"), symbol: "arrow.up.forward")
                        if let offered = store.offeredMusic, let song = SongBook.song(offered) { SameSong(offered: offered, song: song, music: $music) }
                    }
                }
            }
        }
        .overlay {
            if let named {
                Text(LocalizedStringKey(named.rawValue)).font(.heading(22)).shadow(color: .black.opacity(0.55), radius: 10)
                    .allowsHitTesting(false).transition(.opacity)
            }
        }
        .overlay { if let rendering { progress(rendering) } }
        .clipped()
        .sensoryFeedback(.selection, trigger: named)
    }

    /// The photo or the film as it is worked on.
    private var picture: CGImage { made?.photo ?? shot.photo }
    private var film: FilmFile? { made?.film ?? shot.film }

    /// The effect is being worked out: how much of it is ready, and a way to do without it.
    private func progress(_ part: Double) -> some View {
        ZStack {
            Color.black.opacity(0.5)
            VStack(spacing: 14) {
                ZStack {
                    Circle().stroke(.white.opacity(0.2), lineWidth: 5)
                    Circle().trim(from: 0, to: part).stroke(Color.brand, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text(part, format: .percent.precision(.fractionLength(0))).font(.heading(17)).monospacedDigit()
                        .contentTransition(.numericText())
                }
                .frame(width: 92, height: 92)
                .animation(.linear(duration: 0.2), value: part)
                if let effect { Text(effect.title).font(.subheadline.weight(.semibold)) }
                Button { effect = made?.effect } label: {
                    Text("Anuluj").font(.footnote.weight(.semibold)).padding(.horizontal, 18).frame(height: 36)
                        .background(.white.opacity(0.16), in: Capsule()).frame(height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .transition(.opacity)
    }

    // MARK: Filters and effects

    private struct Tone: Equatable {
        let adjustments: PhotoAdjustments
        let made: UUID?
    }

    private struct Render: Equatable {
        let effect: PhotoEffect?
        let length: Double
    }

    /// A photo that moves goes on for as long as its song; it is worked out again only once the song is settled.
    private var render: Render {
        guard shot.film == nil, effect?.moves == true else { return Render(effect: effect, length: 0) }
        return Render(effect: effect, length: tool == .music ? made?.length ?? 6 : music?.span ?? 6)
    }

    private func work() async {
        let wanted = render
        guard let effect = wanted.effect else {
            rendering = nil
            made?.film?.discard()
            made = nil
            return
        }
        if let made, made.effect == effect, made.length == wanted.length { rendering = nil; return }
        rendering = 0
        let turn = UUID()
        renderTurn = turn
        do {
            let new = try await EffectMaker.make(effect, shot: shot, length: wanted.length) { part in
                Task { @MainActor in if renderTurn == turn, let now = rendering { rendering = max(now, min(1, part)) } }
            }
            guard !Task.isCancelled, !gone else { new.film?.discard(); return }
            made?.film?.discard()
            made = new
        } catch {
            guard !Task.isCancelled else { return }
            nobody = error is EffectProblem ? String(localized: "Nie widać tu nikogo, a ten efekt potrzebuje osoby.")
                : String(localized: "Spróbuj jeszcze raz albo wybierz inny.")
            self.effect = made?.effect
        }
        withAnimation(.easeOut(duration: 0.2)) { rendering = nil }
    }

    /// The photo with the filter in use, and then the ones beside it, so that they are there when a finger pushes.
    private func tone() async {
        let photo = picture, settings = adjustments
        if settings == PhotoAdjustments() { preview = nil }
        else {
            let image = await PhotoProcessor.shared.preview(photo, settings: settings)
            guard !Task.isCancelled else { return }
            preview = image
        }
        guard film == nil else { return }
        var ready: [FilmLook: CGImage] = [:]
        for side in [CGFloat(-1), 1] {
            var next = settings
            next.look = neighbour(side)
            guard let image = await PhotoProcessor.shared.preview(photo, settings: next), !Task.isCancelled else { return }
            ready[next.look] = image
        }
        beside = ready
    }

    /// Pushed to the left, the next one comes in from the right.
    private func neighbour(_ side: CGFloat) -> FilmLook {
        let all = FilmLook.allCases, now = all.firstIndex(of: adjustments.look) ?? 0
        return all[(now + (side < 0 ? 1 : all.count - 1)) % all.count]
    }

    private func push(_ part: CGFloat) {
        guard !settling, rendering == nil, part != 0 else { return }
        slide = min(1, max(-1, part))
        wipe.value = (neighbour(slide), slide)
    }

    /// With the effects open the finger goes through them instead of the filters.
    private func turn(_ predicted: CGFloat) {
        let all: [PhotoEffect?] = [nil] + PhotoEffect.allCases
        guard abs(predicted) > 0.35, let now = all.firstIndex(of: effect) else { return }
        effect = all[min(all.count - 1, max(0, now + (predicted < 0 ? 1 : -1)))]
    }

    private func settle(_ predicted: CGFloat) {
        guard !settling, slide != 0 else { return }
        settling = true
        let from = slide, enough = abs(predicted) > 0.35 && predicted * from > 0
        let to: CGFloat = enough ? (from < 0 ? -1 : 1) : 0, next = neighbour(from)
        if enough { withAnimation(.easeOut(duration: 0.15)) { named = next } }
        Task {
            for step in 1...10 {
                try? await Task.sleep(for: .milliseconds(15))
                let part = CGFloat(step) / 10
                slide = from + (to - from) * (1 - (1 - part) * (1 - part))
                wipe.value = (next, slide)
            }
            if enough {
                if film == nil, let image = beside[next] { preview = image }
                wipe.value = (next, to)
                adjustments.look = next
            }
            slide = 0
            settling = false
        }
    }

    // MARK: The copy that outlives the app

    /// Everything that is on the post now; the date is only set when it is written down.
    private var note: Draft {
        Draft(id: draftID, saved: .distantPast, film: shot.film.map { Draft.Film(length: $0.length, sound: $0.sound) }, imported: shot.imported,
              adjustments: adjustments, art: art, music: music, caption: caption, place: place, effect: effect, keepsSound: keepsSound,
              dropping: store.dropping, challenge: store.challengeTarget?.id)
    }

    private func keep() {
        guard !gone, !saving, restored else { return }
        var draft = note
        draft.saved = Date()
        Drafts.shared.keep(draft, shot: shot)
    }

    private func restore() {
        guard !restored else { return }
        restored = true
        guard let draft else { return }
        draftID = draft.id
        adjustments = draft.adjustments
        art = draft.art
        caption = draft.caption
        place = draft.place
        effect = draft.effect
        keepsSound = draft.keepsSound
    }

    // MARK: Tools

    /// A dot says which tools have left something on the photo.
    private func marked(_ item: StudioTool) -> Bool {
        switch item {
        case .look: return adjustments != PhotoAdjustments()
        case .effects: return effect != nil
        case .text: return art.stickers.contains { if case .text = $0.content { return true } else { return false } }
        case .stickers: return art.stickers.contains { if case .text = $0.content { return false } else { return true } }
        case .draw: return !art.strokes.isEmpty
        case .music: return music != nil
        }
    }

    @ViewBuilder private func panel(_ tool: StudioTool, wide: Bool) -> some View {
        switch tool {
        case .look:
            VStack(spacing: 10) {
                if wide { lookSwitch.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16) }
                if tuning { sliders } else { filterWheel }
            }
        case .stickers: StickerShelf(opened: opened, add: add)
        case .effects: effectWheel
        case .draw: pens(wide: wide)
        case .music: SongPicker(music: $music, making: $making, film: shot.film != nil).padding(.top, 6)
        case .text: EmptyView()
        }
    }

    private var filterWheel: some View {
        Wheel(items: FilmLook.allCases, selected: adjustments.look, wait: .milliseconds(60), title: { LocalizedStringKey($0.rawValue) }) {
            adjustments.look = $0
        } face: { LookThumb(look: $0, original: picture) }
    }

    /// Those that look for the person or move. The first place is for none.
    private var effectWheel: some View {
        Wheel(items: [nil] + PhotoEffect.allCases, selected: effect, wait: .milliseconds(450), title: { $0?.title ?? "Bez efektu" }) { item in
            withAnimation(.easeOut(duration: 0.15)) { effect = item }
        } face: { item in
            if let item { EffectThumb(effect: item, original: shot.photo) }
            else { Image(systemName: "circle.slash").font(.system(size: 22, weight: .semibold)).frame(maxWidth: .infinity, maxHeight: .infinity).background(.white.opacity(0.12)) }
        }
    }

    /// Something is set by hand.
    private var tuned: Bool {
        var plain = PhotoAdjustments()
        plain.look = adjustments.look
        return adjustments != plain
    }

    private var sliders: some View {
        ScrollView {
            VStack(spacing: 6) {
                slider("Jasność", "sun.max", \.light, -1...1)
                slider("Kontrast", "circle.lefthalf.filled", \.contrast, -1...1)
                slider("Kolory", "drop.halffull", \.color, -1...1)
                slider("Ciepło", "thermometer.medium", \.warmth, -1...1)
                slider("Poświata", "sparkles", \.glow, 0...1)
                slider("Winieta", "circle.dashed", \.vignette, 0...1)
                slider("Ziarno", "circle.grid.3x3", \.grain, 0...1)
                if tuned {
                    Button("Przywróć") {
                        var plain = PhotoAdjustments()
                        plain.look = adjustments.look
                        adjustments = plain
                    }
                    .font(.subheadline.weight(.semibold)).buttonStyle(.plain).frame(minHeight: 40)
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func slider(_ title: LocalizedStringKey, _ icon: String, _ path: WritableKeyPath<PhotoAdjustments, Double>,
                        _ range: ClosedRange<Double>) -> some View {
        let value = adjustments[keyPath: path]
        return HStack(spacing: 10) {
            Image(systemName: icon).frame(width: 22)
            Text(title).frame(width: 74, alignment: .leading).lineLimit(1).minimumScaleFactor(0.7)
            Slider(value: Binding(
                get: { adjustments[keyPath: path] },
                // Close to the middle it rests there, so it is easy to put back.
                set: { adjustments[keyPath: path] = abs($0) < 0.05 ? 0 : $0 }
            ), in: range)
            .tint(Color.brand)
            .accessibilityLabel(title)
            Text(value, format: .percent.precision(.fractionLength(0)))
                .monospacedDigit().foregroundStyle(.white.opacity(value == 0 ? 0.4 : 0.9))
                .frame(width: 50, alignment: .trailing)
        }
        .font(.footnote.weight(.medium))
        .frame(minHeight: 40)
    }

    private func add(_ content: Sticker.Content) {
        // Each next one lands a little aside, so they do not hide one another.
        let place = Double(art.stickers.count % 5) - 2
        let sticker = Sticker(content: content, center: CGPoint(x: 0.5 + place * 0.06, y: 0.42 + place * 0.05))
        withAnimation(.bouncy(duration: 0.3)) { art.stickers.append(sticker) }
        selected = sticker.id
    }

    /// Takes back the last line, or all of them. In the head of the window, so also while it is low.
    private var undoing: some View {
        HStack(spacing: 8) {
            Button { _ = art.strokes.popLast() } label: {
                Image(systemName: "arrow.uturn.backward").frame(width: 40, height: 38).contentShape(Rectangle())
            }
            .accessibilityLabel("Cofnij")
            Button { art.strokes = [] } label: {
                Image(systemName: "trash").frame(width: 40, height: 38).contentShape(Rectangle())
            }
            .accessibilityLabel("Usuń rysunek")
        }
        .buttonStyle(.plain)
        .disabled(art.strokes.isEmpty).opacity(art.strokes.isEmpty ? 0.35 : 1)
    }

    private func pens(wide: Bool) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach(Brush.allCases) { item in
                    Button { brush = item } label: {
                        Image(systemName: item.symbol).font(.body.weight(.semibold))
                            .foregroundStyle(brush == item ? .black : .white)
                            .frame(maxWidth: .infinity).frame(height: 38)
                            .background(.white.opacity(brush == item ? 1 : 0.12), in: Tile())
                    }
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(brush == item ? .isSelected : [])
                }
                if wide { undoing }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14)
            InkRow(ink: $ink)
            HStack(spacing: 12) {
                Circle().frame(width: 5, height: 5)
                Slider(value: $width, in: 0.004...0.05).tint(Ink.color(ink == 1 ? 0 : ink)).accessibilityLabel("Grubość")
                Circle().frame(width: 16, height: 16)
            }
            .padding(.horizontal, 18)
        }
        .padding(.top, 4)
    }

    private func composer(_ sticker: Sticker) -> some View {
        var words = "", lettering = Lettering.bold, ink = 0, plate = false
        if case .text(let text, let face, let color, let back) = sticker.content {
            (words, lettering, ink, plate) = (text, face, color, back)
        }
        return TextComposer(words: words, lettering: lettering, ink: ink, plate: plate,
                            cancel: { withAnimation { composing = nil } }) { text, face, color, back in
            var new = sticker
            new.content = .text(text, face, ink: color, plate: back)
            withAnimation {
                if let index = art.stickers.firstIndex(where: { $0.id == sticker.id }) { art.stickers[index] = new }
                else { art.stickers.append(new) }
                composing = nil
            }
            selected = new.id
        }
        .id(sticker.id)
    }

    // MARK: The way out

    /// The picture is done: now the words about it.
    private func describe() {
        guard !saving, rendering == nil else { return }
        selected = nil
        if narrow { tool = nil }
        captionBefore = caption
        withAnimation(.easeOut(duration: 0.18)) { writing = true }
    }

    /// Where it can go. An answer to a trend is always a post; anything else can be a Drop as well.
    private var ways: [Choice] {
        guard !answers else { return [] }
        let friends = Choice(store.dropping ? "Znajomi" : "Drop dla znajomych", "person.2.fill", detail: "Znika po 24 godzinach") { save(as: .friends) }
        let favourites = Choice(store.dropping ? "Ulubieni" : "Drop dla ulubionych", "star.fill", detail: "Tylko wybrani znajomi, na 24 godziny") {
            // The first time they have to be picked out.
            if store.favourites.isEmpty { pickingFavourites = true } else { save(as: .favourites) }
        }
        let post = Choice("Post", "square.grid.2x2.fill", detail: "Zostaje na profilu") { save() }
        return (store.dropping ? [] : [post]) + [friends, favourites]
    }

    /// The picture and, when something in it moves, the film, with everything that was put on them.
    private func assemble() async throws -> (main: Data, song: PostMusic?, film: FilmRecipe?) {
        let photo = picture, film = self.film
        let overlay = art.rendered(over: photo)
        let main = try await PhotoProcessor.shared.encode(photo, settings: adjustments, overlay: overlay)
        let sprites = await MovingSprite.make(art), still = sprites.isEmpty ? overlay : art.still.rendered(over: photo)
        if !spotsKey.isEmpty, music?.spots.isEmpty != false { await findSpots() }
        var song = music
        let words = behind ? music.flatMap { WordsBehind($0, finest: true) } : nil
        if behind { song?.words = false }
        // A photo on which something moves goes out as a short film, as long as its song.
        var standing: FilmRecipe?
        if film == nil, !sprites.isEmpty {
            let base = try await PhotoProcessor.shared.encode(photo, settings: adjustments, overlay: still)
            guard let ground = UIImage(data: base)?.cgImage else { throw LibraryError.incomplete }
            standing = FilmRecipe(film: try await StillFilm.make(ground, length: song?.span ?? 6), adjustments: PhotoAdjustments(),
                                  overlay: nil, keepsSound: false, sprites: sprites)
        }
        return (main, song, film.map {
            FilmRecipe(film: $0, adjustments: adjustments, overlay: still, keepsSound: keepsSound && music == nil, words: words, sprites: sprites)
        } ?? standing)
    }

    /// The post as it is now, into the photos of the phone.
    private func keepOnPhone(_ saver: PhoneSaver) {
        guard !saving, rendering == nil, !saver.busy else { return }
        selected = nil
        wordsChosen = false
        if narrow { tool = nil }
        saver.keep {
            let done = try await assemble()
            return PhoneCopy(ground: done.film.map { .film($0) } ?? .photo(done.main), music: done.song, nick: PhoneCopy.nick(store, author: store.viewer),
                             spare: done.film.flatMap { $0.film.url == film?.url ? nil : [$0.film.url] } ?? [])
        }
    }

    private func save(as drop: DropAudience? = nil) {
        guard !saving else { return }
        writing = false
        // Kept until it is out: whatever happens on the way, it is not lost.
        keep()
        saving = true
        MusicPlayer.shared.stop(for: SongPicker.owner)
        Task {
            do {
                let done = try await assemble()
                gone = true
                if made?.film != nil { shot.film?.discard() }
                publish(NewPhoto(main: done.main, caption: caption.trimmingCharacters(in: .whitespacesAndNewlines), music: done.song, place: place,
                                 film: done.film, drop: drop, draft: draftID))
            } catch {
                saving = false
                self.error = error.localizedDescription
            }
        }
    }

    #if DEBUG
    /// Something of everything on the photo, for the pictures of tools/screens.sh.
    private func pose() {
        guard let screen = ScreenTour.screen,
              screen.hasPrefix("studio") || screen.hasPrefix("film-studio") else { return }
        art.stickers = [
            Sticker(content: .text("Najlepszy dzień", .bold, ink: 0, plate: false), center: CGPoint(x: 0.5, y: 0.2)),
            Sticker(content: .text("lato", .hand, ink: 1, plate: true), center: CGPoint(x: 0.24, y: 0.36), angle: .degrees(-9)),
            Sticker(content: .emoji("🔥"), center: CGPoint(x: 0.8, y: 0.36), scale: 1.2, angle: .degrees(12)),
            Sticker(content: .logo, center: CGPoint(x: 0.72, y: 0.9), scale: 0.8),
            Sticker(content: .date(Date(timeIntervalSince1970: 1_797_933_600), 0), center: CGPoint(x: 0.76, y: 0.08)),
        ]
        art.strokes = Brush.allCases.enumerated().map { row, brush in
            PenStroke(brush: brush, ink: 2 + row, width: 0.016, points: (0...30).map {
                let x = Double($0) / 30
                return CGPoint(x: 0.15 + 0.7 * x, y: 0.5 + 0.08 * Double(row) + 0.025 * sin(x * 12))
            })
        }
        if shot.film == nil, let song = SongBook.all.first { music = PostMusic(song: song.id, start: song.start) }
        switch screen {
        case "studio-adjust": tool = .look; tuning = true; adjustments.light = 0.3; adjustments.warmth = 0.5; adjustments.grain = 0.4
        case "studio-stickers": tool = .stickers
        case "studio-draw": tool = .draw
        case "film-studio-look": tool = .look; adjustments.look = .noir
        case "film-studio-caption": writing = true
        case "film-studio-behind":
            art = Artwork()
            music = SongBook.all.first.map { PostMusic($0) }
            music?.place = .behind
            music?.style = .beat
            music?.y = 0.32
        case "film-studio-song":
            art = Artwork()
            music = SongBook.all.first.map { PostMusic($0) }
            music?.words = false
        case "studio-look": tool = .look
        case "studio-look-b":
            adjustments.look = FilmLook.allCases[4]
            tool = .look
        case "studio-frame", "studio-frame-b", "studio-frame-c", "studio-typed":
            music = SongBook.all.first.map { PostMusic($0) }
            music?.style = screen.hasSuffix("b") ? .single : screen.hasSuffix("c") ? .rise : .line
            if screen.hasSuffix("b") { music?.resize(to: 0.7); music?.y = 0.4 }
            if screen.hasSuffix("c") { music?.resize(to: 1.4) }
            if screen == "studio-frame" || screen == "studio-typed" { art = Artwork(); music?.style = screen == "studio-typed" ? .typed : .beat }
            Task { try? await Task.sleep(for: .seconds(1)); wordsChosen = true }
        case "studio-places":
            art.strokes = []
            music = nil
            art.stickers = (0..<Sticker.Content.placeLooks).map {
                Sticker(content: .place("Rynek Główny", $0), center: CGPoint(x: 0.4, y: 0.16 + Double($0) * 0.14))
            }
        case "studio-letters", "studio-letters-b":
            art = Artwork()
            music = SongBook.all.first.map { PostMusic($0) }
            music?.style = .beat
            if screen == "studio-letters-b" { music?.font = 2; music?.size = 1.3; music?.y = 0.4 }
        case "studio-effects": tool = .effects
        case "studio-effect": art = Artwork(); effect = .glitch
        case "studio-effect-half": art = Artwork(); Task { try? await Task.sleep(for: .seconds(2)); rendering = 0.64 }
        case "studio-effect-all":
            art = Artwork()
            music = nil
            Task { try? await Task.sleep(for: .seconds(1)); preview = EffectMaker.sheet(shot.photo) }
        case "studio-slide":
            art = Artwork()
            Task {
                try? await Task.sleep(for: .seconds(3))
                push(-0.45)
                named = neighbour(-1)
            }
        case "studio-saving": PhoneSaver.shared.pose(.working(0.42))
        case "studio-songs", "studio-sounds": tool = .music; music = nil
        // The island grows while the window is open: it has to go lower by itself.
        case "studio-squeeze":
            tool = .music
            music = nil
            Task { try? await Task.sleep(for: .seconds(3)); ClockColumn.shared.grows() }
        case "studio-sound-maker": tool = .music; music = nil; making = true
        case "studio-offer":
            if let song = SongBook.all.first {
                let offered = PostMusic(song)
                store.poseOffer(offered)
                music = offered
            }
        case "studio-music":
            tool = .music
            if let song = SongBook.all.first { MusicPlayer.shared.play(song, from: song.start, for: SongPicker.owner) }
        case "studio-wordless":
            tool = .music
            music = SongBook.all.first { $0.lines.isEmpty }.map { PostMusic($0) }
        case "studio-caption": place = "Kraków"; caption = "Najlepszy dzień tego lata"; writing = true
        case "studio-town": place = "Kraków"; caption = "Najlepszy dzień tego lata"
        case "studio-where": findingPlace = true
        case "studio-stars": pickingFavourites = true
        case "studio-marks":
            let time = Date(timeIntervalSince1970: 1_797_933_600)
            art.strokes = []
            art.stickers = (0..<3).flatMap { look -> [Sticker] in
                let y = 0.18 + Double(look) * 0.27
                return [Sticker(content: .time(time, look), center: CGPoint(x: 0.25, y: y)),
                        Sticker(content: .date(time, look), center: CGPoint(x: 0.72, y: y)),
                        Sticker(content: .place("Rynek Główny", look), center: CGPoint(x: 0.5, y: y + 0.13), scale: 0.9)]
            }
        case "studio-moving", "studio-moving-b", "studio-moving-c", "studio-moving-d", "studio-moving-e":
            // All of them, a fifth on each picture.
            music = nil
            let turn = ["b": 1, "c": 2, "d": 3, "e": 4][String(screen.suffix(1))] ?? 0
            let some = MovingSticker.all.dropFirst(turn * 20).prefix(20)
            art.strokes = []
            art.stickers = some.enumerated().map { index, one in
                Sticker(content: .moving(one.id), center: CGPoint(x: 0.14 + Double(index % 4) * 0.24, y: 0.11 + Double(index / 4) * 0.195), scale: 0.55)
            }
        case "studio-leave": leaving = true
        case "studio-quit": quitting = true
        case "studio-place": writing = true
        case "studio-apple", "film-studio-apple", "studio-apple-listen", "studio-apple-choose", "studio-apple-check":
            tool = .music
            music = ScreenTour.apple
        case "studio-text": composing = art.stickers[1]
        default: break
        }
    }
    #endif
}

private struct LookThumb: View {
    let look: FilmLook
    let original: CGImage
    @State private var thumbnail: CGImage?

    var body: some View {
        Color.clear.overlay { Image(decorative: thumbnail ?? original, scale: 1).resizable().scaledToFill() }.clipped()
        .task(id: ObjectIdentifier(original)) {
            thumbnail = await PhotoProcessor.shared.preview(original, settings: PhotoAdjustments(look: look), thumbnail: true)
        }
    }
}

private struct EffectThumb: View {
    let effect: PhotoEffect
    let original: CGImage
    @State private var thumbnail: CGImage?

    var body: some View {
        Color.clear.overlay { Image(decorative: thumbnail ?? original, scale: 1).resizable().scaledToFill() }.clipped()
        .task(id: ObjectIdentifier(original)) { thumbnail = await EffectThumbs.shared.picture(effect, of: original) }
    }
}

/// Everything that can be put on the picture. A view of its own, so that nothing that goes on in the studio draws it anew.
private struct StickerShelf: View {
    let opened: Date
    let add: (Sticker.Content) -> Void
    @State private var markingPlace = false
    /// How the place that is looked for will look.
    @State private var placeLook = 0
    /// The moving ones stand still while a finger scrolls: twenty of them at once made it stutter.
    @State private var settled = false
    @State private var scrolled = false
    @State private var slid = false
    private static let rows = Dictionary(grouping: MovingSticker.all, by: \.theme)

    private static let emoji = ["❤️", "🔥", "😂", "😍", "🥹", "😎", "🤩", "🥳", "😭", "😮", "🤯", "🫶", "👏", "🙌", "💪", "✌️",
                                "🤘", "👀", "💯", "✨", "⚡️", "🌈", "☀️", "🌙", "⭐️", "🌊", "🏔️", "🌸", "🍀", "🍕", "🍔", "🍦",
                                "☕️", "🍻", "🎂", "🎉", "🎁", "🎈", "🎵", "🎧", "🎮", "⚽️", "🏀", "🚗", "✈️", "🏝️", "🐶", "🐱",
                                "🦋", "🥂", "🍿", "🍓", "🥑", "🍣", "🌮", "🍩", "🧋", "🍷", "🌴", "🌻", "🌹", "🍁", "❄️", "☔️", "🌍", "🏖️", "🏙️", "🗽", "🗼", "🚲", "🏍️", "🚀", "⛵️",
                                "🏋️", "🏃", "🧘", "🏄", "🎾", "🏐", "🏆", "🥇", "🎬", "📸", "🎤", "🎸", "🪩", "💃", "🕺", "🤝", "🙏", "🤞", "🤙", "👊", "🫡", "🤔",
                                "😅", "😇", "🥰", "😘", "😜", "🤭", "😴", "🥶", "🥵", "😱", "😤", "🤡", "👻", "💀", "👽", "🤖", "🦊", "🐻", "🐼", "🦁", "🐸", "🦄", "👑", "💎", "🕶️", "💋", "💥", "💙", "💚", "💛", "🖤", "🤍", "💔"]

    var body: some View {
        ScrollView {
            // Only the rows on the screen move.
            LazyVStack(spacing: 12) {
                // Where it was, already as it will look; the place itself is chosen after that.
                VStack(alignment: .leading, spacing: 6) {
                    Text("Miejsce").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.76)).accessibilityAddTraits(.isHeader)
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(0..<Sticker.Content.placeLooks, id: \.self) { look in
                                face(.place(String(localized: "Miejsce"), look), "Miejsce") { placeLook = look; markingPlace = true }
                            }
                            face(.logo, "Trendy")
                        }
                        .padding(.horizontal, 14)
                    }
                    .scrollIndicators(.hidden)
                    .padding(.horizontal, -14)
                }
                ForEach(MovingSticker.Theme.allCases) { movingRow($0) }
                // As they will look on the picture.
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(0..<Sticker.Content.looks, id: \.self) { look in face(.time(opened, look), "Godzina") }
                        ForEach(0..<Sticker.Content.looks, id: \.self) { look in face(.date(opened, look), "Data") }
                    }
                    .padding(.horizontal, 14)
                }
                .scrollIndicators(.hidden)
                .padding(.horizontal, -14)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 4)], spacing: 4) {
                    ForEach(Self.emoji, id: \.self) { sign in
                        Button { add(.emoji(sign)) } label: {
                            Text(verbatim: sign).font(.system(size: 32)).frame(height: 46).frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14).padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
        .restsWhileScrolled($scrolled)
        .task {
            // Not while the window is still coming in.
            try? await Task.sleep(for: .milliseconds(450))
            settled = true
        }
        .sheet(isPresented: $markingPlace) { PlacePicker(chosen: nil) { if let name = $0 { add(.place(name, placeLook)) } } }
    }

    /// The moving ones of one theme, moving already here.
    private func movingRow(_ theme: MovingSticker.Theme) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(theme.title).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.76)).accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    ForEach(Self.rows[theme] ?? []) { sticker in
                        Button { add(.moving(sticker.id)) } label: {
                            LiveMovingFace(id: sticker.id, side: 70, rate: 12, resting: !settled || scrolled || slid).padding(6)
                                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(theme.title).accessibilityValue(Text(verbatim: sticker.id))
                    }
                }
                .padding(.horizontal, 14)
            }
            .frame(height: 82)
            .scrollIndicators(.hidden)
            .restsWhileScrolled($slid)
            .padding(.horizontal, -14)
        }
    }

    private func face(_ content: Sticker.Content, _ name: LocalizedStringKey, action: (() -> Void)? = nil) -> some View {
        Button { if let action { action() } else { add(content) } } label: {
            StickerFace(sticker: Sticker(content: content), unit: 215)
                .padding(.horizontal, 12)
                .frame(minWidth: 84).frame(height: 78)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contentShape(Rectangle())
        }
        .accessibilityLabel(name)
    }
}

private extension View {
    @ViewBuilder func restsWhileScrolled(_ on: Binding<Bool>) -> some View {
        if #available(iOS 18.0, *) {
            onScrollPhaseChange { _, now in on.wrappedValue = now != .idle }
        } else { self }
    }
}

/// Pictures in a row that is pushed to the side: whatever comes to rest in the ring is chosen.
private struct Wheel<Item: Hashable, Face: View>: View {
    let items: [Item]
    let selected: Item
    /// How long it has to rest there.
    let wait: Duration
    let title: (Item) -> LocalizedStringKey
    let choose: (Item) -> Void
    let face: (Item) -> Face
    @State private var at: Int?
    /// The row stands at the chosen one. Before that it stands at its beginning, which nobody has chosen.
    @State private var ready = false
    private static var side: CGFloat { 62 }

    init(items: [Item], selected: Item, wait: Duration, title: @escaping (Item) -> LocalizedStringKey, choose: @escaping (Item) -> Void,
         @ViewBuilder face: @escaping (Item) -> Face) {
        self.items = items
        self.selected = selected
        self.wait = wait
        self.title = title
        self.choose = choose
        self.face = face
    }

    var body: some View {
        VStack(spacing: 8) {
            Text(title(ready ? at.flatMap { items.indices.contains($0) ? items[$0] : nil } ?? selected : selected))
                .font(.subheadline.weight(.semibold)).lineLimit(1).contentTransition(.opacity)
            GeometryReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 14) {
                        ForEach(items.indices, id: \.self) { index in
                            Button { withAnimation(.snappy(duration: 0.3)) { at = index } } label: {
                                face(items[index]).frame(width: Self.side, height: Self.side).clipShape(Circle())
                                    .scaleEffect(at == index ? 1 : 0.86)
                                    .contentShape(Circle())
                                    .shrinksAtEnds()
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(title(items[index])))
                            .accessibilityAddTraits(selected == items[index] ? .isSelected : [])
                        }
                    }
                    .animation(.snappy(duration: 0.2), value: at)
                    .frame(height: proxy.size.height)
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .contentMargins(.horizontal, max(0, (proxy.size.width - Self.side) / 2), for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $at, anchor: .center)
                .modifier(ShrinkingRow())
                .overlay { Circle().strokeBorder(.white, lineWidth: 3).frame(width: 74, height: 74).allowsHitTesting(false) }
            }
            .frame(height: 78)
        }
        .sensoryFeedback(.selection, trigger: at) { _, _ in ready }
        .task {
            // The row knows how wide it is only once its window stands.
            for pause in [60, 260] {
                try? await Task.sleep(for: .milliseconds(pause))
                at = items.firstIndex(of: selected)
            }
            ready = true
        }
        .onChange(of: selected) { _, now in
            guard let index = items.firstIndex(of: now), index != at else { return }
            withAnimation(.snappy(duration: 0.3)) { at = index }
        }
        .task(id: at) {
            guard ready, let at, items.indices.contains(at), items[at] != selected else { return }
            try? await Task.sleep(for: wait)
            if !Task.isCancelled { choose(items[at]) }
        }
    }
}
