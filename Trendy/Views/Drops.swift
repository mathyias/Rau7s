import SwiftUI

/// Whose Drops are watched, one person after another.
struct DropQueue: Identifiable {
    let id = UUID()
    let people: [Person]
}

/// The picture of a person in a ring that burns down with the day of their latest Drop: orange while there is something
/// new in it, violet when that is only for favourites, quiet once it has been seen.
private struct DropRing: View {
    let left: Double
    let fresh: Bool
    let picked: Bool
    let width: CGFloat

    var body: some View {
        Circle().inset(by: width / 2).stroke(Color.ink.opacity(0.14), lineWidth: width)
            .overlay {
                Circle().inset(by: width / 2).trim(from: 0, to: max(0.03, left))
                    .stroke(!fresh ? Color.textSecondary : picked ? Color.favourite : Color.brand, style: StrokeStyle(lineWidth: width, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .accessibilityHidden(true)
    }
}

/// A sign close to its word.
private struct NearLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon.imageScale(.small); configuration.title }
    }
}

/// The picture of a person on their profile. With a Drop it has a ring and opens it.
struct DropAvatar: View {
    @EnvironmentObject private var store: SocialStore
    let person: Person
    let size: CGFloat

    var body: some View {
        if let last = store.drops(of: person).last {
            Button { store.watch(person, row: false) } label: {
                Avatar(person: person, size: size - 12)
                    .padding(6)
                    .overlay { DropRing(left: last.remaining(), fresh: store.unseen(person), picked: store.pickedOut(person), width: 3) }
            }
            .buttonStyle(RailPress())
            .accessibilityLabel("Drop: \(store.nick(person))")
        } else {
            Avatar(person: person, size: size)
        }
    }
}

/// The Drops at the top of the feed, always one tap away: the viewer's own first, then everybody else's. The plus stays
/// where it is while the others go by.
struct DropRow: View {
    @EnvironmentObject private var store: SocialStore
    /// Something else speaks in this place.
    let quiet: Bool
    /// The top of the feed they stand in.
    let bar: FeedBar
    static let size: CGFloat = 50
    private var size: CGFloat { Self.size }

    var body: some View {
        TimelineView(.everyMinute) { _ in
            HStack(spacing: 6) {
                AddTile(store: store, size: size).modifier(LeavesInTurn(bar: bar, turn: 1))
                ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 6) {
                        if !store.drops(of: store.viewer).isEmpty {
                            Button { store.watch(store.viewer, row: false) } label: { face(store.viewer).shrinksAtEnds() }
                                .buttonStyle(RailPress())
                                .accessibilityLabel("Twój Drop")
                                .modifier(LeavesInTurn(bar: bar, turn: 2))
                        }
                        ForEach(Array(store.droppers.enumerated()), id: \.element.id) { place, person in
                            Button { store.watch(person, row: true) } label: { face(person).shrinksAtEnds() }
                                .buttonStyle(RailPress())
                                .accessibilityLabel("Drop: \(store.nick(person))")
                                .modifier(LeavesInTurn(bar: bar, turn: place + 3))
                        }
                    }
                    .animation(.snappy(duration: 0.35), value: store.droppers)
                }
                .scrollIndicators(.hidden)
                .modifier(ShrinkingRow())
                .opacity(quiet ? 0 : 1)
                .allowsHitTesting(!quiet)
                .accessibilityHidden(quiet)
                .animation(.easeOut(duration: 0.2), value: quiet)
                #if DEBUG
                .task {
                    guard ScreenTour.screen == "dropslide" else { return }
                    try? await Task.sleep(for: .seconds(2))
                    if store.droppers.count > 3 { withAnimation { reader.scrollTo(store.droppers[1].id, anchor: UnitPoint(x: 0.12, y: 0.5)) } }
                }
                #endif
                }
            }
        }
        .frame(height: size + 6)
    }

    private func face(_ person: Person) -> some View {
        // One that has been seen goes pale and to the end of the row; the viewer's own goes pale where it is.
        let fresh = store.unseen(person)
        return Avatar(person: person, size: size - 9)
            .padding(4.5)
            .overlay { DropRing(left: store.drops(of: person).last?.remaining() ?? 0, fresh: fresh, picked: store.pickedOut(person), width: 2.5) }
            .saturation(fresh ? 1 : 0).opacity(fresh ? 1 : 0.45)
            .contentShape(Circle())
    }
}

/// The plus before the Drops. While something goes out it shows how far that is, so the row beside it stays as it was.
private struct AddTile: View {
    @ObservedObject var store: SocialStore
    let size: CGFloat
    @State private var failing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let upload = store.upload, going = upload != nil && upload?.failure == nil
        Button { if upload?.failure != nil { failing = true } else { store.openCameraForDrop() } } label: {
            Group {
                if let upload {
                    if upload.failure != nil { Image(systemName: "exclamationmark").foregroundStyle(Color.brand) }
                    else if upload.finished { Image(systemName: "checkmark").foregroundStyle(Color.brand) }
                    else {
                        Text(verbatim: "\(Int(upload.progress * 100))").font(.system(size: 16, weight: .semibold).monospacedDigit())
                            .contentTransition(.numericText(value: upload.progress))
                    }
                } else { Image(systemName: "plus") }
            }
            .font(.system(size: 19, weight: .semibold)).foregroundStyle(Color.textPrimary)
            .frame(width: size, height: size)
            .background(Color.ink.opacity(0.1), in: Circle())
            .overlay {
                if let upload, upload.failure == nil {
                    Circle().inset(by: 1.5).trim(from: 0, to: upload.finished ? 1 : max(0.03, upload.progress))
                        .stroke(Color.brand, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }
            .contentShape(Circle())
            .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: upload)
        }
        .buttonStyle(RailPress())
        .allowsHitTesting(!going)
        .accessibilityLabel(upload == nil ? LocalizedStringKey("Dodaj Drop")
                            : upload?.failure != nil ? LocalizedStringKey("Nie udało się opublikować")
                            : upload?.finished == true ? LocalizedStringKey("Opublikowano")
                            : LocalizedStringKey("Publikowanie \(Int((upload?.progress ?? 0) * 100)) procent"))
        .choice("Nie udało się opublikować", message: LocalizedStringKey(upload?.failure ?? ""), isPresented: $failing) {
            Choice("Ponów", "arrow.clockwise") { store.retryUpload() }
            Choice("Odrzuć", "trash", .destructive) { store.dismissUpload() }
        }
    }
}

/// How far the Drop on the screen has run. Only the bars watch it, so that the picture is not drawn again all the time.
@MainActor
private final class DropClock: ObservableObject {
    @Published var part = 0.0
    /// A finger lies on the Drop. Asked at every frame, so that the bar stops with the touch itself and not only when
    /// the page has been drawn anew.
    var still = false
}

/// One beat for every frame of the screen, for as long as somebody listens.
@MainActor
private final class Frames: NSObject {
    private let beat: AsyncStream<Void>.Continuation

    private init(_ beat: AsyncStream<Void>.Continuation) { self.beat = beat }

    @objc private func tick() { beat.yield() }

    static func beats() -> AsyncStream<Void> {
        let (stream, beat) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let link = CADisplayLink(target: Frames(beat), selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        beat.onTermination = { _ in Task { @MainActor in link.invalidate() } }
        return stream
    }
}

private struct DropBars: View {
    @ObservedObject var clock: DropClock
    let count: Int
    let place: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<count, id: \.self) { index in
                Capsule().fill(.white.opacity(0.32))
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            // It slides in and keeps its size, which is less work at every frame than a new layout.
                            Capsule().fill(.white)
                                .offset(x: proxy.size.width * ((index < place ? 1 : index == place ? clock.part : 0) - 1))
                        }
                    }
                    .clipShape(Capsule())
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

/// Drops on the whole screen. A tap goes on, one at the left edge begins it anew and a second one goes
/// back, a held finger stops it, and pulled down it closes.
struct DropViewer: View {
    let queue: DropQueue

    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var stage = FilmStage.shared
    @ObservedObject private var saver = PhoneSaver.shared
    @StateObject private var clock = DropClock()
    @State private var turn = 0
    @State private var place = 0
    /// The Drops of the person being watched, as they were when their turn came: one that is deleted leaves by itself.
    @State private var drops: [Post] = []
    /// Counts every time a Drop begins, also the same one anew: its picture, film, song and bar all start with it.
    @State private var visit = 0
    /// The Drops whose pictures have come. One seen again has its picture at once, sooner than this page knows that it
    /// began anew, so it is told by the Drop and not by the visit.
    @State private var pictured: Set<String> = []
    /// When the viewer last tapped back.
    @State private var rewound: Date?
    @State private var held = false
    @State private var touched: Date?
    /// The finger has been there for longer than a tap takes.
    @State private var lasting = false
    @GestureState private var touching = false
    @State private var pull: CGFloat = 0
    @Environment(\.railColumn) private var column
    @State private var answer = ""
    @FocusState private var typing: Bool
    /// Its caption: longer than its lines, opened, and as high as this. An opened one stops the Drop.
    @State private var cut = false
    @State private var reading = false
    @State private var whole: CGFloat = 0
    @State private var sending = false
    @State private var sent = false
    @State private var seers: [Person] = []
    @State private var listing = false
    @State private var asking = false
    @State private var resting: String?
    @State private var open = false

    private var person: Person? { queue.people.indices.contains(turn) ? queue.people[turn] : nil }
    private var drop: Post? { drops.indices.contains(place) ? drops[place] : nil }
    private var ready: Bool { drop.map { pictured.contains($0.id) } ?? false }
    private var caption: String {
        #if DEBUG
        return ScreenTour.caption(drop?.caption ?? "")
        #else
        return drop?.caption ?? ""
        #endif
    }
    private func read(_ on: Bool) { withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) { reading = on } }
    private var mine: Bool { person == store.viewer }
    private var bare: Bool { held && lasting }
    private var paused: Bool { held || waiting }
    private var waiting: Bool { typing || reading || sending || listing || asking || saver.busy || scene != .active }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let edge = proxy.safeAreaInsets.trailing
                let plan = DropPlan(proxy, column: column > 0 ? column : edge >= 40 ? edge : 0, captioned: !caption.isEmpty)
                ZStack(alignment: .topLeading) {
                    if let drop, let person {
                        card(drop, person, plan).placed(plan.picture)
                        VStack(alignment: .leading, spacing: 6) {
                            // Under the picture and in quiet letters: over it, it ran into the words of the song.
                            if !caption.isEmpty, !(plan.over && typing) {
                                Group {
                                    if reading {
                                        WholeCaption(text: caption, whole: whole, room: plan.picture.height * 0.6) { read(false) }
                                            .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 2)
                                            .background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                                            .padding(.horizontal, -6)
                                    } else {
                                        // Folded, two lines would touch the picture.
                                        CaptionText(text: caption, lines: plan.over ? 1 : 2, linked: false, cut: $cut, whole: $whole) { read(true) }
                                    }
                                }
                                .font(.subheadline).foregroundStyle(.white).padding(.horizontal, 6)
                            }
                            foot(drop, person)
                        }
                        .placed(plan.foot, alignment: plan.over || reading ? .bottom : .top)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .ignoresSafeArea()
            }
            .background(Color.black.ignoresSafeArea())
            .offset(y: pull)
            .toolbarBackground(.hidden, for: .navigationBar)
            .rail { if let drop { tools(drop) } }
            .backTile()
            .environment(\.railShade, true)
        }
        .savesToPhone()
        .environment(\.colorScheme, .dark)
        .onAppear {
            open = true
            resting = stage.current
            stage.enterDrops()
            begin(from: 0)
            #if DEBUG
            if ScreenTour.screen == "drop-caption-long-open" { Task { try? await Task.sleep(for: .seconds(3)); read(true) } }
            if ScreenTour.screen == "drophold" { held = true }
            // Begun anew it has to run again: the picture shows the bar on its way.
            if ScreenTour.screen == "dropagain" {
                stage.loud = true
                Task {
                    // Only once it plays.
                    for _ in 0..<60 where MusicPlayer.shared.owner == nil || !ready { try? await Task.sleep(for: .milliseconds(200)) }
                    try? await Task.sleep(for: .seconds(2))
                    pull = 1
                    withAnimation(.snappy) { pull = 0 }
                    back()
                }
            }
            if ScreenTour.screen == "dropvisit", let person = queue.people.first { Task { try? await Task.sleep(for: .seconds(2)); visit(person) } }
            #endif
        }
        .onDisappear {
            open = false
            stage.hold(false)
            MusicPlayer.shared.stop()
            stage.show(nil)
            stage.leaveDrops()
            stage.show(resting)
        }
        // What lies under a cover may not hear of a link before the cover is gone, so the Drop closes by itself.
        .onReceive(PushCenter.shared.$link) { if $0 != nil { dismiss() } }
        .onChange(of: column) { reading = false }
        .onChange(of: visit) { _, _ in arrive() }
        // The system can take a touch away without its end. The Drop would then wait for ever, bare and without sound.
        .onChange(of: touching) { _, on in
            guard !on else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(80))
                guard !touching, touched != nil else { return }
                touched = nil
                still(false)
                withAnimation(reduceMotion ? nil : .snappy) { pull = 0 }
            }
        }
        .task(id: paused) {
            // Picture and sound stop under the finger at once. Only the names wait, or they would blink at every tap.
            stage.hold(paused)
            guard paused else { lasting = false; return }
            try? await Task.sleep(for: .milliseconds(180))
            if !Task.isCancelled { lasting = true }
        }
        .task(id: "\(visit) \(paused) \(ready)") { await run() }
    }

    // MARK: The picture

    private func card(_ drop: Post, _ person: Person, _ plan: DropPlan) -> some View {
        let round = visit, key = showing(drop)
        return Color.black
            .overlay {
                Photo(url: store.photo(drop), preview: store.preview(drop), onReady: { _, _ in pictured.insert(drop.id) })
                    .overlay {
                        if let film = drop.film, let url = store.filmFile(drop) {
                            FilmPlayer(post: drop, film: film, url: url, key: key, owner: key)
                        } else if let music = drop.music {
                            PhotoSong(post: drop, music: music, key: key, owner: key)
                        }
                    }
                    .overlay { if let music = drop.music, music.words { SongWords(music: music, owner: key) } }
                    .id(round)
            }
            // Held, only the picture is there.
            .overlay(alignment: .top) { head(drop, person, plan).opacity(bare ? 0 : 1) }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: bare)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: plan.over ? 0 : 24, bottomLeadingRadius: 24, bottomTrailingRadius: 24,
                                              topTrailingRadius: plan.over ? 0 : 24, style: .continuous))
            .overlay {
                GeometryReader { proxy in
                    Color.clear.contentShape(Rectangle()).gesture(touch(proxy.size.width))
                        // The line with the person has buttons of its own.
                        .padding(.top, 64 + plan.top)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: "Następny") { next() }
            .accessibilityAction(named: "Poprzedni") { back() }
    }

    private func head(_ drop: Post, _ person: Person, _ plan: DropPlan) -> some View {
        VStack(spacing: 8) {
            DropBars(clock: clock, count: drops.count, place: place)
            HStack(spacing: 8) {
                Button { visit(person) } label: {
                    HStack(spacing: 8) {
                        Avatar(person: person, size: 32)
                        VStack(alignment: .leading, spacing: 0) {
                            PersonText(person: person).font(.subheadline.weight(.bold))
                            HStack(spacing: 4) {
                                if let published = drop.published { AgeText(date: published, short: true) }
                                if drop.favouritesOnly {
                                    Label("Ulubieni", systemImage: "star.fill").labelStyle(NearLabel()).fontWeight(.semibold)
                                        .foregroundStyle(Color(red: 0.80, green: 0.70, blue: 1))
                                } else if drop.friendsOnly {
                                    Image(systemName: "person.2.fill").imageScale(.small).accessibilityLabel("Tylko dla znajomych")
                                }
                                if let place = drop.place { PlaceText(place) }
                            }
                            .font(.caption).opacity(0.85)
                        }
                        .lineLimit(1)
                    }
                    .padding(.vertical, 6).padding(.trailing, 14).contentShape(Rectangle()).padding(.vertical, -6)
                }
                .buttonStyle(RailPress())
                .accessibilityLabel("Profil \(store.name(person))")
                Spacer(minLength: 0)
                if drop.film?.sound == true || drop.music != nil { FilmSoundButton() }
            }
            .foregroundStyle(.white)
        }
        .padding(.horizontal, 12).padding(.top, 10 + plan.top).padding(.bottom, 26)
        // The clock and the signs beside it lie on the picture there.
        .padding(.trailing, plan.clock)
        .background(LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom))
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    /// Closes the Drop and opens the person's profile where the viewer was, the same way a link to it does.
    private func visit(_ person: Person) {
        PushCenter.shared.link = .person(String(store.handle(person).dropFirst()).lowercased())
    }

    /// Bar, film and song stop, or go on, with the finger itself; the page follows.
    private func still(_ on: Bool) {
        clock.still = on
        stage.hold(on || waiting)
        held = on
    }

    private func touch(_ width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, on, _ in on = true }
            .onChanged { value in
                if touched == nil { touched = Date() }
                if typing || reading { return }
                if !held { still(true) }
                if value.translation.height > 12 { pull = value.translation.height * 0.6 }
            }
            .onEnded { value in
                let short = touched.map { Date().timeIntervalSince($0) < 0.28 } ?? false
                touched = nil
                still(false)
                if typing { typing = false; return }
                if reading { read(false); return }
                if value.translation.height > 110 { dismiss(); return }
                withAnimation(reduceMotion ? nil : .snappy) { pull = 0 }
                guard short, abs(value.translation.width) < 14, abs(value.translation.height) < 14 else {
                    if value.translation.width < -60 { nextPerson() } else if value.translation.width > 60 { previousPerson() }
                    return
                }
                if value.location.x < width * 0.3 { back() } else { next() }
            }
    }

    // MARK: Under the picture

    @ViewBuilder private func foot(_ drop: Post, _ person: Person) -> some View {
        if mine {
            Button { listing = true } label: {
                HStack(spacing: 8) {
                    Image(systemName: "eye.fill")
                    Text("Obejrzało: \(seers.count)").font(.subheadline.weight(.semibold))
                    HStack(spacing: -7) { ForEach(seers.prefix(4)) { Avatar(person: $0, size: 24) } }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.white).frame(height: 46).padding(.horizontal, 6).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .task(id: drop.id) { seers = drop.isDrop ? await store.watchers(of: drop) : [] }
            .sheet(isPresented: $listing) { SeenList(people: seers, open: { person in
                    listing = false
                    // The list has to be gone before what it lies on can go.
                    Task { try? await Task.sleep(for: .milliseconds(450)); visit(person) }
                }, close: { listing = false }).optionSheet(.dark) }
        } else if store.canMessage(person) || store.messaging.thread(with: person) != nil {
            HStack(spacing: 8) {
                TextField("Odpowiedz…", text: $answer, prompt: Text("Odpowiedz…").foregroundStyle(Color.textHint), axis: .vertical).lineLimit(1...3).focused($typing)
                    .padding(.leading, 16).padding(.vertical, 11)
                if sent {
                    Image(systemName: "checkmark").font(.subheadline.weight(.semibold)).foregroundStyle(Color.brand)
                        .frame(width: 44, height: 44).accessibilityLabel("Wysłano")
                } else {
                    Button { send(drop) } label: {
                        Group { if sending { TrendyLoader(size: 22) } else { Image(systemName: "arrow.up").font(.subheadline.weight(.semibold)) } }
                            .frame(width: 34, height: 34)
                            .background(blank ? Color.white.opacity(0.14) : Color.brand, in: Circle())
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(blank || sending)
                    .accessibilityLabel("Wyślij")
                }
            }
            .foregroundStyle(.white)
            .liquidGlass(RoundedRectangle(cornerRadius: 23, style: .continuous))
        }
    }

    private var blank: Bool { answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func send(_ drop: Post) {
        let text = String(answer.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1900))
        guard !text.isEmpty, !sending else { return }
        sending = true
        Task {
            let done = await store.answer(drop, text)
            sending = false
            guard done else { return }
            answer = ""
            typing = false
            sent = true
            try? await Task.sleep(for: .seconds(1.6))
            sent = false
        }
    }

    @ViewBuilder private func tools(_ drop: Post) -> some View {
        if mine {
            ChoiceMenu(pose: "dropmenu", opened: { asking = $0 }) {
                Choice("Zrób z tego post", "square.grid.2x2.fill", detail: "Zostaje na profilu") {
                    store.keepAsPost(drop)
                    dismiss()
                }
                Choice("Zapisz na telefon", "square.and.arrow.down") { saver.keep { try await PhoneCopy.of(drop, store) } }
                Choice("Usuń Drop", "trash", .destructive) {
                    Task { if await store.removeDrop(drop) { leave(drop) } }
                }
            } label: { Image(systemName: "ellipsis") }
                .accessibilityLabel("Opcje Dropa")
        } else {
            ChoiceMenu(title: "Dlaczego zgłaszasz ten Drop?", pose: "dropmenu", opened: { asking = $0 }) {
                for choice in ReportReason.choices({ reason in
                    Task { await store.report(drop, reason: reason) }
                    dismiss()
                }) { choice }
            } label: { Image(systemName: "flag") }
                .accessibilityLabel("Zgłoś Drop")
        }
    }

    // MARK: The way through

    private func begin(from index: Int, last: Bool = false) {
        guard queue.people.indices.contains(index) else { dismiss(); return }
        let all = store.drops(of: queue.people[index])
        guard !all.isEmpty else {
            if last { begin(from: index - 1, last: true) } else { begin(from: index + 1) }
            return
        }
        turn = index
        drops = all
        // It begins with the first one that is new.
        place = last ? all.count - 1 : all.firstIndex { !store.seenDrops.contains($0.id) } ?? 0
        start()
    }

    /// One showing of a Drop. The same one anew is another: what is left of the showing before cannot touch its sound.
    private func showing(_ drop: Post) -> String { "drop/\(drop.id)#\(visit)" }

    private func start() {
        clock.part = 0
        reading = false
        MusicPlayer.shared.stop()
        // The film of the visit before is of no use any more, even if it is the same one.
        stage.plays(nil, as: nil)
        visit += 1
    }

    private func next() {
        rewound = nil
        if place + 1 < drops.count { place += 1; start() } else { nextPerson() }
    }

    /// As in a music player: one tap begins the Drop anew, another one soon after it goes to the one before, and so on.
    private func back() {
        let again = rewound.map { Date().timeIntervalSince($0) < 1.5 } ?? false
        rewound = Date()
        guard again else { start(); return }
        if place > 0 { place -= 1; start() } else { previousPerson() }
    }

    private func nextPerson() { begin(from: turn + 1) }
    private func previousPerson() { if turn > 0 { begin(from: turn - 1, last: true) } else { start() } }

    private func leave(_ drop: Post) {
        drops.removeAll { $0.id == drop.id }
        if drops.isEmpty { dismiss() } else { place = min(place, drops.count - 1); start() }
    }

    private func arrive() {
        guard let drop else { return }
        if open { stage.show(showing(drop)) }
        store.sawDrop(drop)
        // The song is brought ahead, so that it is heard at once when the sound is turned on.
        if let music = drop.music, let song = SongBook.song(music) { Task { try? await MusicPlayer.fetch(song) } }
        if drops.indices.contains(place + 1) {
            MediaLoader.prefetch([store.photo(drops[place + 1]), store.filmFile(drops[place + 1])].compactMap { $0 })
        }
    }

    /// Time runs while the picture is there and nothing holds it. With a film the bar goes by the film itself.
    private func run() async {
        guard let drop, !paused else { return }
        guard ready else {
            // A picture that does not come must not stop the rest.
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { pictured.insert(drop.id) }
            return
        }
        #if DEBUG
        let again = ScreenTour.screen == "dropagain"
        if ScreenTour.screen?.hasPrefix("drop") == true, !again { clock.part = 0.4; return }
        #endif
        let usual = drop.film?.length ?? min(15, max(6, drop.music?.span ?? 6))
        #if DEBUG
        let length = again ? 40 : usual
        #else
        let length = usual
        #endif
        let key = showing(drop)
        var before = Date(), waited = 0.0, reached = 0.0
        for await _ in Frames.beats() {
            guard !Task.isCancelled else { return }
            let now = Date()
            let passed = now.timeIntervalSince(before)
            before = now
            if clock.still { continue }
            if drop.film != nil, let player = stage.reel(of: key) {
                // Something of the system may have stopped it.
                if player.rate == 0, !stage.held { player.play() }
                let time = player.currentTime().seconds
                guard time.isFinite else { continue }
                // Films go round: back at the beginning, it has been seen.
                if time >= length - 0.05 || time + 0.5 < reached { next(); return }
                reached = time
                clock.part = max(0, time / length)
                continue
            }
            // The film is on its way. If it does not come, its first picture is shown for as long.
            if drop.film != nil, waited < 10 { waited += passed; continue }
            clock.part = min(1, clock.part + passed / length)
            if clock.part >= 1 { next(); return }
        }
    }
}

/// Where the parts of a Drop stand. Folded, the picture is as wide as the screen, as in the camera, and what is over it keeps
/// clear of the clock; elsewhere it is as large as the room over the answer allows.
private struct DropPlan {
    let over: Bool
    let picture: CGRect
    let foot: CGRect
    /// How far the names are pushed down and away from the edge.
    let top: CGFloat
    let clock: CGFloat

    @MainActor init(_ proxy: GeometryProxy, column: CGFloat, captioned: Bool) {
        let plan = StagePlan(proxy, column: column), inset = proxy.safeAreaInsets
        over = plan.over
        if over {
            picture = plan.picture
            top = max(0, inset.top - 4)
            clock = max(0, picture.maxX - (plan.screen.width - column))
            // The keyboard is a part of the inset: the answer rises over the picture.
            foot = CGRect(x: 10, y: 0, width: plan.screen.width - column - 14, height: plan.screen.height - (inset.bottom > 100 ? inset.bottom + 8 : 10))
        } else {
            top = 0
            clock = 0
            let under: CGFloat = captioned ? 102 : 58
            let room = CGSize(width: max(1, proxy.size.width - 20), height: max(1, proxy.size.height - 16))
            let width = max(1, min(room.width, (room.height - under) * 0.8)), high = width * 1.25
            let middle = inset.leading + proxy.size.width / 2
            let y = inset.top + 8 + max(0, (room.height - high - under) / 2)
            picture = CGRect(x: middle - width / 2, y: y, width: width, height: high)
            // As wide as the picture, but never too narrow to write in.
            let wide = min(room.width, max(320, width))
            foot = CGRect(x: middle - wide / 2, y: y + high + 12, width: wide, height: under - 12)
        }
    }
}

/// Who has seen a Drop of the viewer.
private struct SeenList: View {
    @ObservedObject private var clock = ClockColumn.shared
    @EnvironmentObject private var store: SocialStore
    let people: [Person]
    let open: (Person) -> Void
    let close: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            SheetHead(title: Text("Obejrzało: \(people.count)"), symbol: "xmark", label: "Zamknij", close: close)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(people) { person in
                        Button { open(person) } label: {
                            HStack(spacing: 12) {
                                Avatar(person: person, size: 42)
                                VStack(alignment: .leading, spacing: 1) {
                                    PersonText(person: person).font(.subheadline.weight(.bold))
                                    Text(store.name(person)).font(.footnote).foregroundStyle(Color.textSecondary)
                                }
                                .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 7).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Profil \(store.name(person))")
                    }
                    if people.isEmpty {
                        Text("Jeszcze nikt nie obejrzał.").font(.subheadline).foregroundStyle(Color.textSecondary)
                            .frame(maxWidth: .infinity).padding(.top, 40)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .foregroundStyle(Color.textPrimary)
        .sheetHeights([.medium, OptionSheet.tall])
    }
}
