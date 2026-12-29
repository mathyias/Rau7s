import SwiftUI
import AVFoundation
import PhotosUI

/// Everything that goes out with a new post.
/// Who sees a Drop.
enum DropAudience: Sendable { case friends, everyone }

struct NewPhoto {
    let main: Data
    let caption: String
    let music: PostMusic?
    var place: String?
    /// Set when the post is a film: `main` is then its first picture, and the film itself is made on the way up.
    var film: FilmRecipe?
    /// Set when it goes out as a Drop, for a day.
    var drop: DropAudience?
    /// Its copy on this phone, thrown away once it is out.
    var draft: UUID?
}

@MainActor
struct CameraView: View {
    let onPublish: @MainActor (NewPhoto) -> Void

    @EnvironmentObject private var store: SocialStore
    @StateObject private var camera = CameraController()
    @AppStorage("showCameraGrid") private var showsGrid = false
    @AppStorage("cameraTimer") private var timer = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    /// The seconds left before the self-timer takes the photo.
    @State private var countdown: Int?
    @State private var counting: Task<Void, Never>?
    /// 0...1: how much of the longest film is taken. It runs round the shutter.
    @State private var recorded: CGFloat = 0
    @State private var flash = false
    @State private var pinchStart: CGFloat?
    @State private var filmStart = Date()
    @State private var pickerItem: PhotosPickerItem?
    /// Chosen from the gallery; its frame is being set.
    @State private var picked: GalleryPick?
    /// Reading from the gallery: a film can still be on its way from iCloud.
    @State private var fetching: Task<Void, Never>?
    @State private var galleryError: String?
    /// The song the post will have. A film is taken while it plays, with its words on the screen.
    @State private var music: PostMusic?
    @State private var choosingMusic = false
    @State private var makingSound = false
    /// The song is here whole and can begin together with the film.
    @State private var tuned = true
    @State private var musicError: String?
    /// The words of the song are being looked for.
    @State private var seeking = false
    /// Whether the words ran while the film was taken: so it is again when it is taken once more.
    @State private var prompted: Bool?
    @ObservedObject private var drafts = Drafts.shared
    @State private var showingDrafts = false
    /// The one that is open again.
    @State private var draft: Draft?

    var body: some View {
        Group {
            if case .review(let shot) = camera.phase {
                PhotoEditor(shot: shot, draft: draft, music: $music, retake: {
                    draft = nil
                    if let prompted { music?.words = prompted }
                    prompted = nil
                    camera.restart()
                }, quit: { dismiss() }) { photo in
                    onPublish(photo)
                    dismiss()
                }
            } else if let picked {
                GalleryFrame(pick: picked) {
                    leaveGallery()
                    camera.restart()
                } done: { shot in
                    leaveGallery()
                    camera.review(shot)
                }
            } else {
                finder
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(.white)
        .background(Color.canvas.ignoresSafeArea())
        .tint(.white)
        .preferredColorScheme(.dark)
        .onChange(of: scene, initial: true) { _, scene in
            if scene == .active { if picked == nil { camera.resume() } }
            else { stopCounting(); camera.pause() }
        }
        .onChange(of: filming) { _, now in
            recorded = 0
            switch now {
            case .film:
                filmStart = Date()
                withAnimation(.linear(duration: camera.longest)) { recorded = 1 }
                if let music, let song = SongBook.song(music) {
                    MusicPlayer.shared.play(song, from: music.start, for: SongPicker.owner, span: music.span, turns: false)
                }
            case .after: MusicPlayer.shared.stop(for: SongPicker.owner)
            case nil:
                // In the studio it plays on.
                if case .review(let shot) = camera.phase {
                    // They were there to sing along. Whether the post shows them is said in the studio.
                    if shot.film != nil, let music { prompted = music.words; self.music?.words = false }
                    break
                }
                MusicPlayer.shared.stop(for: SongPicker.owner)
            }
        }
        .onChange(of: isCapturing) { _, now in
            guard now else { return }
            flash = true
            withAnimation(.easeOut(duration: 0.3)) { flash = false }
        }
        #if DEBUG
        .onChange(of: canShoot, initial: true) { _, ready in
            if ready, ScreenTour.screen == "film-song", music == nil {
                music = SongBook.all.first.map { PostMusic($0) }
                music?.span = 30
                music?.words = true
                camera.take(films: true)
                return
            }
            if ready, ScreenTour.screen == "film-song", camera.takesFilms { camera.shoot() }
            if ScreenTour.screen?.hasPrefix("film") == true { camera.take(films: true) }
            if ready, ScreenTour.screen?.hasPrefix("studio") == true
                || (ScreenTour.screen?.hasPrefix("film-studio") == true && camera.takesFilms) { camera.shoot() }
        }
        #endif
        .onDisappear {
            stopCounting()
            fetching?.cancel()
            picked?.discard()
            camera.pause()
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            pickerItem = nil
            stopCounting()
            fetching?.cancel()
            fetching = Task {
                do {
                    let pick = try await GalleryImport.load(item)
                    if Task.isCancelled { pick.discard(); return }
                    camera.pause()
                    picked = pick
                } catch {
                    if !Task.isCancelled { galleryError = error.localizedDescription }
                }
                fetching = nil
            }
        }
        .onAppear { drafts.open(store.viewer) }
        .sheet(isPresented: $showingDrafts) {
            DraftList { chosen in
                guard let shot = drafts.shot(chosen) else { galleryError = String(localized: "Tej kopii nie da się otworzyć."); return }
                store.resume(chosen)
                music = chosen.music
                draft = chosen
                camera.review(shot)
            }
        }
        .notice("Nie udało się wczytać z galerii", $galleryError)
        .notice("Nie udało się wczytać muzyki", $musicError)
        .onAppear {
            // Somebody came here to use this sound.
            if store.challengeTarget == nil, music == nil, let offered = store.offeredMusic { music = offered }
        }
        .onChange(of: music == nil, initial: true) { _, none in camera.hear(none && !choosingMusic) }
        .onChange(of: music?.sound == nil ? music?.span : nil, initial: true) { _, span in camera.limit(span ?? FilmLimits.longest) }
        .task(id: music?.song) {
            guard let music, let song = SongBook.song(music) else { tuned = true; return }
            tuned = false
            do {
                try await MusicPlayer.fetch(song)
                if !Task.isCancelled { tuned = true }
            } catch {
                guard !Task.isCancelled else { return }
                tuned = true
                if finding { self.music = nil; musicError = String(localized: "Sprawdź internet i wybierz ją jeszcze raz.") }
            }
        }
        .onChange(of: wordPlace, initial: true) { _, place in
            camera.watch(place)
            #if DEBUG
            if ScreenTour.screen?.hasPrefix("camera-words") == true { camera.room.pose() }
            #endif
        }
        .task(id: "\(music?.song ?? "") \(choosingMusic)") {
            guard !choosingMusic, finding, let song = music?.song else { return }
            seeking = true
            let words = await music?.withWords(store)
            guard !Task.isCancelled else { return }
            seeking = false
            guard var found = words, music?.song == song else { return }
            found.words = finding
            music = found
        }
        .sheet(isPresented: $choosingMusic, onDismiss: { camera.hear(music == nil); if finding { camera.resume() } }) {
            SongSheet(music: $music, film: camera.takesFilms, making: $makingSound).environmentObject(store)
        }
        #if DEBUG
        .task { await tourGallery() }
        #endif
    }

    /// Where the words go on the picture now; without words nobody has to be looked for.
    private var wordPlace: WordPlace {
        guard let music, music.words, music.hasWords else { return .free }
        return music.fitting(film: camera.takesFilms).place
    }

    /// The camera is on the screen, not the studio or the gallery.
    private var finding: Bool {
        if case .review = camera.phase { return false }
        return picked == nil
    }

    /// The camera goes on under the window, only without the microphone: that and the player would fight over the sound.
    private func chooseMusic() {
        stopCounting()
        choosingMusic = true
        camera.hear(false)
    }

    private func leaveGallery() {
        picked?.discard()
        picked = nil
    }

    /// Everything but the shutter, in the column of the menu. The way out is the lowest, as on every page.
    @ViewBuilder private var tiles: some View {
        Button(action: chooseMusic) { StageIcon(symbol: "music.note", on: music != nil) }
            .accessibilityLabel("Muzyka")
            .disabled(!resting)
        Button { showsGrid.toggle() } label: { StageIcon(symbol: "grid", on: showsGrid) }
            .accessibilityLabel(showsGrid ? LocalizedStringKey("Ukryj siatkę") : LocalizedStringKey("Pokaż siatkę"))
        Button { timer = timer == 0 ? 3 : timer == 3 ? 10 : 0 } label: {
            StageIcon(symbol: "timer", word: timer == 0 ? nil : "\(timer) s", on: timer > 0)
        }
        .accessibilityLabel("Samowyzwalacz")
        .accessibilityValue(timer == 0 ? LocalizedStringKey("Wył.") : LocalizedStringKey("\(timer) s"))
        Button { camera.restart(flip: true) } label: { StageIcon(symbol: "arrow.triangle.2.circlepath") }
            .accessibilityLabel("Zmień obiektyw")
            .disabled(!resting)
        if !drafts.list.isEmpty {
            Button { stopCounting(); showingDrafts = true } label: { StageIcon(symbol: "folder", dot: true) }
                .accessibilityLabel("Kopie robocze")
                .disabled(!resting)
        }
        if fetching != nil {
            RaulsLoader(size: 26).frame(width: 44, height: 44)
        } else {
            PhotosPicker(selection: $pickerItem, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current) {
                StageIcon(symbol: "photo.on.rectangle.angled")
            }
            .accessibilityLabel("Wybierz z galerii")
            .disabled(!resting)
        }
        Button { dismiss() } label: { StageIcon(symbol: "xmark") }
            .accessibilityLabel("Zamknij aparat")
    }

    #if DEBUG
    /// A sample from "the gallery", for the pictures of tools/screens.sh.
    private func tourGallery() async {
        guard let screen = ScreenTour.screen, screen == "camera-frame" || screen == "camera-music" || screen == "camera-wordless" || screen == "camera-window" || screen == "camera-drafts" || screen.hasPrefix("camera-words") || screen.hasPrefix("camera-film-") else { return }
        try? await Task.sleep(for: .seconds(2))
        if screen.hasPrefix("camera-words") {
            var song = SongBook.all.first.map { PostMusic($0) }
            song?.words = true
            song?.style = .beat
            song?.place = screen.hasSuffix("behind") ? .behind : .avoid
            if screen.hasSuffix("behind") { song?.y = 0.32 }
            camera.take(films: true)
            music = song
            return
        }
        if screen == "camera-wordless" { music = SongBook.all.first { $0.lines.isEmpty }.map { PostMusic($0) }; return }
        if screen == "camera-drafts" {
            for name in ["coast2", "coast1", "coast3"] {
                guard let url = Bundle.main.url(forResource: name, withExtension: "jpg"), let data = try? Data(contentsOf: url),
                      let image = GalleryImport.photo(from: data) else { continue }
                drafts.keep(Draft(id: UUID()), shot: CapturedShot(photo: image, film: nil, imported: true))
            }
            showingDrafts = true
            return
        }
        if screen == "camera-window" { music = SongBook.all.first.map { PostMusic($0) }; choosingMusic = true; return }
        if screen == "camera-music" { music = SongBook.all.first.map { PostMusic($0) }; music?.words = true; camera.take(films: true); return }
        if screen == "camera-frame", let url = Bundle.main.url(forResource: "coast2", withExtension: "jpg"),
           let data = try? Data(contentsOf: url), let image = GalleryImport.photo(from: data) {
            camera.pause()
            picked = .photo(image)
        } else if screen.hasPrefix("camera-film-"), let film = try? await ScreenTour.film() {
            let url = FilmFile.newURL()
            try? film.write(to: url)
            do {
                var pick = try await GalleryImport.film(url)
                // A film long enough to show the choice of its part.
                if screen == "camera-film-frame", case .film(let short) = pick {
                    pick = .film(GalleryFilm(url: short.url, length: 42, size: short.size))
                }
                camera.pause()
                picked = pick
            } catch { galleryError = error.localizedDescription }
        }
    }
    #endif

    /// The picture stands where a post has it in the feed, and it is all of the photo: nothing outside it is shown.
    private var finder: some View {
        Stage(covered: choosingMusic) { plan, _ in
            Group {
                if case .unavailable(let message) = camera.phase { unavailable(message) } else { viewfinder }
            }
            .frame(width: plan.picture.width, height: plan.picture.height).clipped()
            .placed(plan.picture)
            if plan.wide {
                VStack(spacing: 0) {
                    heading.padding(.top, 18)
                    Spacer(minLength: 12)
                    shutter
                    Spacer(minLength: 12)
                    // As much as the heading takes, so the shutter is in the middle.
                    Color.clear.frame(height: StagePlan.line)
                }
                .padding(.horizontal, 16).padding(.bottom, 18)
                .placed(plan.panel)
            } else {
                heading.padding(.horizontal, 14).placed(plan.header)
                shutter.placed(CGRect(origin: plan.panel.origin, size: CGSize(width: plan.row ? plan.panel.width : plan.picture.width, height: plan.panel.height)))
                    // Its white would shine through the glass of the music.
                    .opacity(choosingMusic ? 0 : 1)
                    .animation(.easeOut(duration: 0.2), value: choosingMusic)
            }
        } buttons: { _ in tiles }
    }

    /// Photo or film, in the words of the feed; while a film is taken, how long it is already.
    private var heading: some View {
        ZStack(alignment: .leading) {
            if filming == .film {
                clock
            } else {
                GlassTabs(items: [.init(value: false, title: "Zdjęcie"), .init(value: true, title: "Film")],
                          selected: camera.takesFilms) { camera.take(films: $0) }
                    .opacity(resting ? 1 : 0)
                    .allowsHitTesting(resting)
                    .animation(.easeOut(duration: 0.15), value: resting)
            }
        }
        .frame(maxWidth: .infinity, minHeight: StagePlan.line, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .sensoryFeedback(.selection, trigger: camera.takesFilms)
    }

    private var resting: Bool { !isCapturing && filming == nil && countdown == nil }

    private enum Filming { case film, after }

    private var filming: Filming? {
        if case .filming(_, let ending) = camera.phase { return ending ? .after : .film }
        return nil
    }

    /// How long the film is already.
    private var clock: some View {
        TimelineView(.periodic(from: filmStart, by: 1)) { context in
            let seconds = min(camera.longest, max(0, context.date.timeIntervalSince(filmStart)).rounded())
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color.brand).frame(width: 10, height: 10)
                Text(verbatim: Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond)))
                    .monospacedDigit()
            }
            .font(.display(18))
        }
    }

    /// The picture of the simulator, which has no session to draw.
    private var sample: CGImage? {
        switch camera.phase {
        case .preview(let frame, _, _), .filming(let frame, _): frame
        default: nil
        }
    }

    private var zoomRow: some View {
        HStack(spacing: 2) {
            ForEach([1, 2, 3], id: \.self) { step in
                let on = Int(camera.zoom) == step || (step == 3 && camera.zoom >= 3)
                Button { withAnimation(.snappy) { camera.zoom(to: CGFloat(step)) } } label: {
                    // The chosen one says exactly how close it is, also after a pinch.
                    Text(verbatim: on ? "\(Double(camera.zoom).formatted(.number.precision(.fractionLength(0...1))))×" : "\(step)")
                        .font(.footnote.weight(.bold)).monospacedDigit()
                        .frame(width: 40, height: 32)
                        .background(on ? Color.brand : .clear, in: Tile())
                        .contentShape(Tile())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Zbliżenie \(step)×")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .liquidGlass(Tile())
    }

    private func unavailable(_ message: String) -> some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "camera").font(.largeTitle)
                Text(message).multilineTextAlignment(.center)
                Button("Spróbuj ponownie") { camera.restart() }
                    .buttonStyle(PrimaryButton())
            }
            .padding(24)
            .frame(maxWidth: 380)
            .containerRelativeFrame(.vertical) { height, _ in max(240, height) }
            .frame(maxWidth: .infinity)
        }
    }

    private var viewfinder: some View {
        ZStack {
            Color.surface
            if let session = camera.previewSession {
                // Live picture straight from the capture session: smooth, no per-frame SwiftUI work. The layer fills the
                // frame from the middle, as the photo is cut.
                CameraPreview(session: session)
            } else if let frame = sample {
                Color.clear.overlay {
                    Image(decorative: frame, scale: 1).resizable().scaledToFill()
                }
                .clipped()
            } else {
                // Never an empty grey page: what the camera saw last, out of focus, until it sees again.
                if let frozen = camera.frozen {
                    Color.clear.overlay { Image(decorative: frozen, scale: 1).resizable().scaledToFill().blur(radius: 14, opaque: true) }
                        .overlay(Color.black.opacity(0.25)).clipped()
                }
                if !choosingMusic { PatientLoader() }
            }
            if showsGrid { grid }
            if let countdown {
                Text(countdown, format: .number)
                    .font(.display(120)).monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .shadow(color: .black.opacity(0.5), radius: 12)
            }
            Color.black.opacity(flash ? 0.7 : 0).allowsHitTesting(false)
        }
        .overlay {
            // Shown where they will run, and dragged there; during the film they are sung along.
            if let music = music?.fitting(film: camera.takesFilms), music.words {
                SongWords(music: music, owner: SongPicker.owner, place: resting ? $music : nil, room: music.place == .free ? nil : camera.room)
            }
        }
        .overlay(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: -4) {
                if resting, camera.silent, music == nil {
                    StageNote(text: Text("Bez mikrofonu film będzie niemy"), symbol: "mic.slash.fill")
                }
                if let target = store.challengeTarget, resting {
                    StageNote(text: Text("Trenduj z \(store.nick(target.author))"), symbol: "arrow.up.forward")
                    if let offered = store.offeredMusic, let song = SongBook.song(offered) {
                        SameSong(offered: offered, song: song, music: $music, plays: false)
                    }
                }
                if let music, music.song != store.offeredMusic?.song || store.challengeTarget == nil, let song = SongBook.song(music) {
                    StageNote(text: Text(verbatim: "\(song.title) · \(song.artist)"), symbol: tuned ? "music.note" : "arrow.down")
                }
                if resting, music?.hasWords == true {
                    WordsSwitch(title: camera.takesFilms ? "Tekst podczas nagrywania" : "Tekst w poście", music: $music)
                    PlaceSwitch(film: camera.takesFilms, music: $music)
                } else if resting, let music, music.sound == nil {
                    // Said aloud, or somebody looks for the switch of the words in vain.
                    StageNote(text: seeking ? Text("Szukam tekstu piosenki…") : music.apple?.shift != nil ? Text("W tym fragmencie nie ma słów.")
                        : Text("Ta piosenka nie ma tekstu"), symbol: seeking ? "magnifyingglass" : "text.bubble")
                }
            }
        }
        .overlay(alignment: .bottom) {
            #if !targetEnvironment(simulator)
            zoomRow.padding(.bottom, 12)
            #endif
        }
        .contentShape(Rectangle())
        .gesture(
            MagnifyGesture()
                .onChanged { value in
                    let start = pinchStart ?? camera.zoom
                    pinchStart = start
                    camera.zoom(to: start * value.magnification)
                }
                .onEnded { _ in pinchStart = nil }
        )
    }

    private var grid: some View {
        GeometryReader { proxy in
            Path { path in
                for divisor: CGFloat in [1.0 / 3.0, 2.0 / 3.0] {
                    let x = proxy.size.width * divisor
                    let y = proxy.size.height * divisor
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: proxy.size.height))
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: proxy.size.width, y: y))
                }
            }
            .stroke(.white.opacity(0.4), lineWidth: 0.6)
        }
        .allowsHitTesting(false)
    }

    private var shutter: some View {
        Button(action: press) { Color.clear }
            .buttonStyle(ShutterStyle(enabled: canShoot || isCapturing || filming != nil, counting: countdown != nil,
                                      recorded: recorded, films: camera.takesFilms, filming: filming == .film))
            .accessibilityLabel(shutterLabel)
            .disabled(!canShoot && filming != .film)
            .sensoryFeedback(.impact(weight: .medium), trigger: isCapturing) { _, capturing in capturing }
            .sensoryFeedback(.impact(weight: .medium), trigger: filming)
            .sensoryFeedback(.impact(weight: .light), trigger: countdown) { _, now in now != nil }
    }

    private var shutterLabel: LocalizedStringKey {
        if countdown != nil { return "Zatrzymaj odliczanie" }
        if filming == .film { return "Zakończ film" }
        return camera.takesFilms ? "Nagraj film" : "Zrób zdjęcie"
    }

    private func press() {
        if filming != nil { camera.shoot(); return }
        if counting != nil { stopCounting(); return }
        guard timer > 0 else { camera.shoot(); return }
        counting = Task {
            for left in stride(from: timer, to: 0, by: -1) {
                withAnimation(.snappy) { countdown = left }
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            countdown = nil
            counting = nil
            camera.shoot()
        }
    }

    private func stopCounting() {
        counting?.cancel()
        counting = nil
        countdown = nil
    }

    private var canShoot: Bool {
        if case .preview(_, true, false) = camera.phase { return tuned || !camera.takesFilms }
        return false
    }

    private var isCapturing: Bool {
        if case .preview(_, _, true) = camera.phase { return true }
        return false
    }
}

/// Draws the capture session with the system preview layer, filling the screen.
private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.attach(session)
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {
        if view.previewLayer.session !== session { view.attach(session) }
    }
}

private final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    private var coordinator: AVCaptureDevice.RotationCoordinator?
    private var observation: NSKeyValueObservation?

    func attach(_ session: AVCaptureSession) {
        previewLayer.session = session
        previewLayer.videoGravity = .resizeAspectFill
        observation = nil
        coordinator = nil
        guard let device = (session.inputs.first as? AVCaptureDeviceInput)?.device else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        self.coordinator = coordinator
        apply(coordinator.videoRotationAngleForHorizonLevelPreview)
        observation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak self] _, change in
            guard let angle = change.newValue else { return }
            DispatchQueue.main.async { self?.apply(angle) }
        }
    }

    private func apply(_ angle: CGFloat) {
        guard let connection = previewLayer.connection, connection.isVideoRotationAngleSupported(angle) else { return }
        connection.videoRotationAngle = angle
    }
}

/// A ring with a circle inside, which gives a little under the finger. While the moment after the shutter is recorded, the
/// ring fills up, so it is clear that the phone should stay where it is for a breath longer.
private struct ShutterStyle: ButtonStyle {
    let enabled: Bool
    let counting: Bool
    let recorded: CGFloat
    var films = false
    var filming = false

    func makeBody(configuration: Configuration) -> some View {
        ZStack {
            Circle()
                .strokeBorder(.white.opacity(recorded > 0 ? 0.3 : enabled ? 0.95 : 0.4), lineWidth: 4)
            Circle().inset(by: 2)
                .trim(from: 0, to: recorded)
                .stroke(Color.brand, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            RoundedRectangle(cornerRadius: counting || filming ? 8 : 33, style: .circular)
                .fill((films ? Color.brand : Color.white).opacity(enabled ? 1 : 0.3))
                .padding(counting || filming ? 26 : 9)
                .scaleEffect(configuration.isPressed || recorded > 0 ? 0.88 : 1)
        }
        .frame(width: 84, height: 84)
        .contentShape(Rectangle())
        .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        .animation(.snappy, value: counting)
        .animation(.snappy, value: filming)
    }
}
