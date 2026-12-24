import SwiftUI
import AVFoundation
import PhotosUI

/// Everything that goes out with a new post.
struct NewPhoto {
    let main: Data
    let caption: String
    let music: PostMusic?
    /// Set when the post is a film: `main` is then its first picture, and the film itself is made on the way up.
    var film: FilmRecipe?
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

    var body: some View {
        Group {
            if case .review(let shot) = camera.phase {
                PhotoEditor(shot: shot, retake: { camera.restart() }) { photo in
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
                Group {
                    if case .unavailable(let message) = camera.phase {
                        unavailable(message)
                    } else {
                        finder
                    }
                }
                .rail(clear: Rail.low, always: true) { tiles }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(.white)
        .background(Color.black.ignoresSafeArea())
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
                withAnimation(.linear(duration: FilmLimits.longest)) { recorded = 1 }
            case .after, nil: break
            }
        }
        .onChange(of: isCapturing) { _, now in
            guard now else { return }
            flash = true
            withAnimation(.easeOut(duration: 0.3)) { flash = false }
        }
        #if DEBUG
        .onChange(of: canShoot, initial: true) { _, ready in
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
        .alert("Nie udało się wczytać z galerii", isPresented: Binding(
            get: { galleryError != nil }, set: { if !$0 { galleryError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(galleryError ?? "")
        }
        #if DEBUG
        .task { await tourGallery() }
        #endif
    }

    private func leaveGallery() {
        picked?.discard()
        picked = nil
    }

    /// Everything but the shutter, under the thumb. The way out is the lowest, as on every page.
    @ViewBuilder private var tiles: some View {
        Button { showsGrid.toggle() } label: {
            Image(systemName: "grid").foregroundStyle(showsGrid ? Color.brand : Color.white)
        }
        .accessibilityLabel(showsGrid ? LocalizedStringKey("Ukryj siatkę") : LocalizedStringKey("Pokaż siatkę"))
        Button { timer = timer == 0 ? 3 : timer == 3 ? 10 : 0 } label: {
            Image(systemName: timer == 0 ? "timer" : timer == 3 ? "3.circle.fill" : "10.circle.fill")
                .foregroundStyle(timer == 0 ? Color.white : Color.brand)
        }
        .accessibilityLabel("Samowyzwalacz")
        .accessibilityValue(timer == 0 ? LocalizedStringKey("Wył.") : LocalizedStringKey("\(timer) s"))
        Button { camera.restart(flip: true) } label: { Image(systemName: "arrow.triangle.2.circlepath.camera") }
            .accessibilityLabel("Zmień obiektyw")
            .disabled(!resting)
        if fetching != nil {
            RailBusy()
        } else {
            PhotosPicker(selection: $pickerItem, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current) {
                Image(systemName: "photo.on.rectangle.angled")
            }
            .accessibilityLabel("Wybierz z galerii")
            .disabled(!resting)
        }
        Button { dismiss() } label: { Image(systemName: "xmark") }
            .accessibilityLabel("Zamknij aparat")
    }

    #if DEBUG
    /// A sample from "the gallery", for the pictures of tools/screens.sh.
    private func tourGallery() async {
        guard let screen = ScreenTour.screen, screen == "camera-frame" || screen.hasPrefix("camera-film-") else { return }
        try? await Task.sleep(for: .seconds(2))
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

    /// The camera's picture fills the whole screen, right under the clock and the controls. The part that becomes the photo
    /// (4:5, the whole width or the whole height) is bright, the rest a little darker.
    private var finder: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width > proxy.size.height * 1.1
            controls
                .frame(width: wide ? 132 : nil)
                .padding(.bottom, wide ? 0 : 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: wide ? .trailing : .bottom)
                .ignoresSafeArea(.container, edges: wide ? [] : .horizontal)
        }
        .background { viewfinder.ignoresSafeArea() }
    }

    private var controls: some View {
        VStack(spacing: 18) {
            #if !targetEnvironment(simulator)
            zoomRow
            #endif
            shutter
            modes
        }
    }

    /// Photo or film. Out of the way while something is being taken.
    private var modes: some View {
        HStack(spacing: 2) {
            mode("Zdjęcie", films: false)
            mode("Film", films: true)
        }
        .padding(4)
        .liquidGlass(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .opacity(resting ? 1 : 0)
        .allowsHitTesting(resting)
        .animation(.easeOut(duration: 0.15), value: resting)
        .sensoryFeedback(.selection, trigger: camera.takesFilms)
    }

    private func mode(_ title: LocalizedStringKey, films: Bool) -> some View {
        let on = camera.takesFilms == films
        return Button { withAnimation(.snappy(duration: 0.2)) { camera.take(films: films) } } label: {
            Text(title).font(.display(12)).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(.white)
                .padding(.horizontal, 8).frame(minWidth: 58).frame(height: 34)
                .background(on ? Color.brand : .clear, in: Tile())
                .contentShape(Tile())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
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
            let seconds = min(FilmLimits.longest, max(0, context.date.timeIntervalSince(filmStart)).rounded())
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color.brand).frame(width: 10, height: 10)
                Text(verbatim: Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond)))
                    .monospacedDigit()
            }
            .font(.display(15))
            .padding(.horizontal, 13).frame(height: 36)
            .liquidGlass(Tile())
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
        .liquidGlass(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// Whom the post will challenge, when it is an answer.
    @ViewBuilder private var occasion: some View {
        if let target = store.challengeTarget {
            occasionLabel(Text("Trenduj z \(store.nick(target.author))"), "arrow.up.forward")
        }
    }

    private func occasionLabel(_ text: Text, _ icon: String) -> some View {
        Label { text } icon: { Image(systemName: icon) }
            .font(.subheadline.weight(.semibold)).lineLimit(1)
            .padding(.horizontal, 14).frame(minHeight: 36)
            .liquidGlass(Tile())
            .padding(12)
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
        GeometryReader { proxy in
            let photo = Self.photoSize(in: proxy.size)
            ZStack {
                Color(white: 0.06)
                if let session = camera.previewSession {
                    // Live picture straight from the capture session: smooth, no per-frame SwiftUI work.
                    CameraPreview(session: session)
                } else if let frame = sample {
                    Color.clear.overlay {
                        Image(decorative: frame, scale: 1).resizable().scaledToFill()
                    }
                    .clipped()
                } else {
                    PatientLoader()
                }
                PhotoFrame(size: photo).fill(.black.opacity(0.42), style: FillStyle(eoFill: true)).allowsHitTesting(false)
                Color.clear
                    .overlay { if showsGrid { grid } }
                    .overlay(alignment: .top) {
                        // Under the buttons at the top of an ordinary iPhone.
                        if filming == .film {
                            clock.padding(.top, 56)
                        } else if resting, camera.silent {
                            occasionLabel(Text("Bez mikrofonu film będzie niemy"), "mic.slash.fill").padding(.top, 44)
                        } else if resting {
                            occasion.padding(.top, 44)
                        }
                    }
                    .overlay {
                        if let countdown {
                            Text(countdown, format: .number)
                                .font(.display(120)).monospacedDigit()
                                .contentTransition(.numericText(countsDown: true))
                                .shadow(color: .black.opacity(0.5), radius: 12)
                        }
                    }
                    .frame(width: photo.width, height: photo.height)
                Color.black.opacity(flash ? 0.7 : 0).allowsHitTesting(false)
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
    }

    /// Where the photo lies in the picture of the camera when that fills the screen: the camera's own picture is longer
    /// than any screen, so the cut takes the whole width of an upright screen and the whole height of a wide one.
    private static func photoSize(in screen: CGSize) -> CGSize {
        let width = min(screen.width, screen.height * 0.8)
        return CGSize(width: width, height: width * 1.25)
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
        if case .preview(_, true, false) = camera.phase { return true }
        return false
    }

    private var isCapturing: Bool {
        if case .preview(_, _, true) = camera.phase { return true }
        return false
    }
}

/// Everything but the photo in the middle.
private struct PhotoFrame: Shape {
    let size: CGSize

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        path.addRect(CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2,
                            width: size.width, height: size.height))
        return path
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

/// A frame with a square inside, the shape of everything in the app; the square gives a little under the finger. While the moment after the shutter is recorded,
/// the frame fills up, so it is clear that the phone should stay where it is for a breath longer.
private struct ShutterStyle: ButtonStyle {
    let enabled: Bool
    let counting: Bool
    let recorded: CGFloat
    var films = false
    var filming = false

    func makeBody(configuration: Configuration) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(.white.opacity(recorded > 0 ? 0.3 : enabled ? 0.95 : 0.4), lineWidth: 4)
            RoundedRectangle(cornerRadius: 24, style: .continuous).inset(by: 2)
                .trim(from: 0, to: recorded)
                .stroke(Color.brand, style: StrokeStyle(lineWidth: 4, lineCap: .round))
            RoundedRectangle(cornerRadius: counting || filming ? 8 : 18, style: .continuous)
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
