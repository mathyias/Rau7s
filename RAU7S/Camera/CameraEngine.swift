import SwiftUI
import AVFoundation
import CoreImage
import Vision

enum CameraPhase {
    case starting
    case unavailable(String)
    /// The picture is there only when no live session draws it: in the simulator.
    case preview(CGImage?, ready: Bool, capturing: Bool)
    /// A film is being taken; `ending` while its last sound still arrives.
    case filming(CGImage?, ending: Bool)
    case review(CapturedShot)
}

@MainActor
final class CameraController: ObservableObject {
    @Published private(set) var phase: CameraPhase = .starting
    /// The live session. The preview layer draws it directly, so no frame goes through SwiftUI.
    @Published private(set) var previewSession: AVCaptureSession?
    private let worker = CameraEngine()
    private var activeID: UUID?
    private var position: AVCaptureDevice.Position = .back
    nonisolated static let maxZoom: CGFloat = 5
    @Published private(set) var zoom: CGFloat = 1
    /// The last thing the camera saw, small, for as long as it rests.
    @Published private(set) var frozen: CGImage?
    private var glimpse: CGImage?
    /// Films instead of photos. The microphone belongs to the session only then.
    @Published private(set) var takesFilms = false
    /// A film without the microphone has no sound; the person is told before the film, not after it.
    var silent: Bool {
        takesFilms && hears && [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .audio))
    }

    /// False when a song takes the place of the sound of the film: the microphone is then not needed.
    private var hears = true

    func hear(_ on: Bool) {
        guard on != hears else { return }
        hears = on
        guard takesFilms, activeID != nil else { return }
        // A film being taken or already in the studio must not be lost; the next start knows about the song.
        switch phase {
        case .filming, .review: break
        case .starting, .unavailable, .preview: restart()
        }
    }

    /// When the film ends by itself.
    private(set) var longest = FilmLimits.longest

    /// The person before the camera, looked for only while the words of a song have to know it.
    let room = WordRoom()

    func watch(_ place: WordPlace) {
        if place == .free { room.forget() }
        guard place != .free else { worker.watch(nil, cutout: false); return }
        let room = room
        worker.watch({ grid, cut in
            Task { @MainActor in room.see(grid, cut) }
            return
        }, cutout: place == .behind)
    }

    /// Where the picture of the post stands on a screen that the camera fills as a whole. Without it the photo is cut from
    /// the middle.
    func show(_ picture: CGRect?, of screen: CGSize) { worker.show(picture, of: screen) }

    func limit(_ seconds: Double) {
        longest = seconds
        worker.limit(seconds)
    }

    func take(films: Bool) {
        guard films != takesFilms else { return }
        takesFilms = films
        restart()
    }

    func zoom(to factor: CGFloat) {
        let value = min(max(1, factor), Self.maxZoom)
        guard value != zoom else { return }
        zoom = value
        worker.zoom(value)
    }

    func resume() {
        if case .review = phase { return }
        guard activeID == nil else { return }
        restart()
    }

    func pause() {
        activeID = nil
        if let glimpse { frozen = glimpse }
        previewSession = nil
        worker.stop()
        if case .review = phase { return }
        phase = .starting
    }

    func restart(flip: Bool = false) {
        if flip { position = position == .back ? .front : .back }
        if let glimpse, !flip { frozen = glimpse }
        if flip { frozen = nil; glimpse = nil }
        phase = .starting
        zoom = 1
        let id = UUID()
        activeID = id
        worker.start(position: position, films: takesFilms, sound: hears, onSession: { [weak self] session in
            guard let self, self.activeID == id else { return }
            self.previewSession = session
        }, onGlimpse: { [weak self] picture in
            guard let self, self.activeID == id else { return }
            self.glimpse = picture
        }, onEvent: { [weak self] event in
            guard let self, self.activeID == id else { return }
            self.phase = event
        })
    }

    /// What was chosen from the gallery goes into the studio like a take of the camera.
    func review(_ shot: CapturedShot) {
        pause()
        phase = .review(shot)
    }

    func shoot() {
        switch phase {
        case .preview(_, true, false), .filming(_, ending: false): worker.press()
        default: break
        }
    }
}

// Configuration, capture, sampling and session teardown all run on the same queue.
// Only copies leave it: a CGImage of the photo, or the file of a film. Holding CMSampleBuffers would starve the camera.
private final class CameraEngine: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate,
                                  AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "pl.rauls.capture", qos: .userInitiated)
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var session: AVCaptureSession?
    private var output: AVCaptureVideoDataOutput?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?
    private var rotatedAt: Double?
    private var callback: (@MainActor @Sendable (CameraPhase) -> Void)?
    private var sessionCallback: (@MainActor @Sendable (AVCaptureSession?) -> Void)?
    private var glimpseCallback: (@MainActor @Sendable (CGImage) -> Void)?
    private var lastGlimpse = 0.0
    private var lastPreview: (ready: Bool, capturing: Bool)?
    /// The camera has run for a breath, so its light is right and the button may be pressed.
    private var ready = false
    private var firstFrame: Double?
    /// Set by the shutter: the next frame is the photo.
    private var wantsPhoto = false
    private lazy var masters = FramePool(.master)
    private var films = false
    private var longest = FilmLimits.longest
    private var sound = true
    private var soundOutput: AVCaptureAudioDataOutput?
    /// Made ready before the button is pressed.
    private var writer: FilmWriter?
    private var window: (picture: CGRect, screen: CGSize)?
    private var wantsFilm = false
    private var film: FilmTake?
    private var latestTimestamp: Double?
    private var simulatorFrames: [CGImage] = []
    private var runID = UUID()
    private var seen: (@Sendable (PersonGrid, CGImage?) -> Void)?
    private var wantsCutout = false
    /// One look at a time, on small copies: the camera needs its own frames back at once.
    private let looking = DispatchQueue(label: "pl.rauls.person", qos: .userInitiated)
    private var isLooking = false
    private var lastLook = 0.0
    private lazy var finder = PersonFinder(.fast)
    private lazy var cutter = PersonFinder(.balanced)

    /// A film on its way.
    private struct FilmTake {
        let poster: CGImage
        let start: Double
        var stop: Double?
        /// The button was pressed again.
        var enough = false
        var closing = false
    }

    func start(position: AVCaptureDevice.Position, films: Bool, sound: Bool,
               onSession: @escaping @MainActor @Sendable (AVCaptureSession?) -> Void,
               onGlimpse: @escaping @MainActor @Sendable (CGImage) -> Void,
               onEvent: @escaping @MainActor @Sendable (CameraPhase) -> Void) {
        queue.async {
            self.cleanUp()
            self.callback = onEvent
            self.sessionCallback = onSession
            self.glimpseCallback = onGlimpse
            self.films = films
            self.sound = sound
            #if targetEnvironment(simulator)
            self.loadExample()
            #else
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                self.askForSound(position: position)
            case .notDetermined:
                let id = self.runID
                AVCaptureDevice.requestAccess(for: .video) { granted in
                    self.queue.async {
                        guard id == self.runID else { return }
                        if granted { self.askForSound(position: position) }
                        else { self.permissionDenied() }
                    }
                }
            default:
                self.permissionDenied()
            }
            #endif
        }
    }

    /// Only for films, and the film goes on without sound when the answer is no.
    private func askForSound(position: AVCaptureDevice.Position) {
        guard films, sound, AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined else {
            configure(position: position)
            return
        }
        let id = runID
        AVCaptureDevice.requestAccess(for: .audio) { _ in
            self.queue.async {
                guard id == self.runID else { return }
                self.configure(position: position)
            }
        }
    }

    func show(_ picture: CGRect?, of screen: CGSize) {
        queue.async { self.window = picture.flatMap { screen.width > 0 && screen.height > 0 ? ($0, screen) : nil } }
    }

    func limit(_ seconds: Double) {
        queue.async { self.longest = seconds }
    }

    func watch(_ seen: (@Sendable (PersonGrid, CGImage?) -> Void)?, cutout: Bool) {
        queue.async {
            self.seen = seen
            self.wantsCutout = cutout
        }
    }

    /// Four looks a second are enough to go round somebody; standing before the words has to be quicker. A hot phone rests.
    private func look(_ image: CIImage, at time: Double) {
        guard let seen, !isLooking else { return }
        let hot = [.serious, .critical].contains(ProcessInfo.processInfo.thermalState)
        guard abs(time - lastLook) >= (wantsCutout ? 0.045 : 0.25) * (hot ? 3 : 1), let crop = framing(image.extent) else { return }
        lastLook = time
        let size = wantsCutout ? CGSize(width: 432, height: 540) : CGSize(width: 288, height: 360)
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary, &made)
        guard let small = made else { return }
        context.render(image.cropped(to: crop).transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
            .transformed(by: CGAffineTransform(scaleX: size.width / crop.width, y: size.height / crop.height)), to: small)
        isLooking = true
        let cutout = wantsCutout, finder = cutout ? cutter : self.finder
        looking.async {
            let found = finder.look(VNImageRequestHandler(cvPixelBuffer: small), cutout: cutout)
            if let found { seen(found.grid, found.cut) }
            self.queue.async { self.isLooking = false }
        }
    }

    func stop() {
        queue.async { self.cleanUp() }
    }

    func press() {
        queue.async {
            if self.simulatorFrames.count == 5 {
                if self.films { self.filmExample() } else { self.developExample() }
            } else if self.film != nil {
                self.film?.enough = true
            } else if self.films {
                // The next frame is the first one of the film.
                if self.ready { self.wantsFilm = true }
            } else if self.ready, !self.wantsPhoto {
                self.wantsPhoto = true
                self.show(.preview(nil, ready: false, capturing: true))
            }
        }
    }

    private func cleanUp() {
        runID = UUID()
        callback = nil
        glimpseCallback = nil
        lastGlimpse = 0
        lastPreview = nil
        if let detach = sessionCallback {
            sessionCallback = nil
            DispatchQueue.main.async { detach(nil) }
        }
        rotationObservation?.invalidate()
        rotationObservation = nil
        rotationCoordinator = nil
        rotatedAt = nil
        output?.setSampleBufferDelegate(nil, queue: nil)
        output = nil
        soundOutput?.setSampleBufferDelegate(nil, queue: nil)
        soundOutput = nil
        session?.stopRunning()
        session = nil
        latestTimestamp = nil
        ready = false
        firstFrame = nil
        wantsPhoto = false
        writer?.cancel()
        writer = nil
        wantsFilm = false
        film = nil
        simulatorFrames.removeAll()
    }

    private func show(_ event: CameraPhase) {
        guard let callback else { return }
        DispatchQueue.main.async { callback(event) }
    }

    private func finish(_ event: CameraPhase) {
        show(event)
        close()
    }

    private func close() {
        callback = nil
        let id = runID
        // Leave the delegate callback before waiting on stopRunning().
        queue.async {
            guard self.runID == id else { return }
            self.cleanUp()
        }
    }

    /// The take is complete: the camera is let go and the photo is there at once.
    private func develop(_ photo: CGImage, film: FilmFile? = nil) {
        finish(.review(CapturedShot(photo: photo, film: film)))
    }

    /// How close the picture is: 1 is the lens as it is.
    func zoom(_ factor: CGFloat) {
        queue.async {
            guard let device = (self.session?.inputs.first as? AVCaptureDeviceInput)?.device,
                  (try? device.lockForConfiguration()) != nil else { return }
            device.videoZoomFactor = min(max(1, factor), min(CameraController.maxZoom, device.activeFormat.videoMaxZoomFactor))
            device.unlockForConfiguration()
        }
    }

    private func permissionDenied() {
        finish(.unavailable(String(localized: "Włącz dostęp do aparatu w ustawieniach prywatności i spróbuj ponownie.")))
    }

    private func configure(position: AVCaptureDevice.Position) {
        let session = AVCaptureSession()
        let output = AVCaptureVideoDataOutput()
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            finish(.unavailable(String(localized: "Nie można uruchomić obiektywu.")))
            return
        }
        session.addInput(input)
        if session.canSetSessionPreset(.hd1920x1080) { session.sessionPreset = .hd1920x1080 }
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        guard session.canAddOutput(output) else {
            finish(.unavailable(String(localized: "Aparat nie może przekazać obrazu.")))
            return
        }
        session.addOutput(output)
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        let angle = coordinator.videoRotationAngleForHorizonLevelCapture
        guard let connection = output.connection(with: .video),
              connection.isVideoRotationAngleSupported(angle) else {
            finish(.unavailable(String(localized: "Nie można ustawić orientacji aparatu.")))
            return
        }
        connection.videoRotationAngle = angle
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = position == .front
        }
        if films {
            if sound, let microphone = AVCaptureDevice.default(for: .audio),
               AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
               let sound = try? AVCaptureDeviceInput(device: microphone), session.canAddInput(sound) {
                let heard = AVCaptureAudioDataOutput()
                session.addInput(sound)
                if session.canAddOutput(heard) {
                    session.addOutput(heard)
                    heard.setSampleBufferDelegate(self, queue: queue)
                    soundOutput = heard
                }
            }
            writer = try? FilmWriter(sound: soundOutput != nil)
            guard writer != nil else {
                finish(.unavailable(String(localized: "Nie udało się przygotować filmu. Spróbuj ponownie.")))
                return
            }
        }
        self.session = session
        self.output = output
        rotationCoordinator = coordinator
        let id = runID
        rotationObservation = coordinator.observe(
            \.videoRotationAngleForHorizonLevelCapture, options: [.initial, .new]
        ) { [weak self] _, change in
            guard let self, let angle = change.newValue else { return }
            self.queue.async { self.rotate(to: angle, for: id) }
        }
        output.setSampleBufferDelegate(self, queue: queue)
        session.startRunning()
        if let attach = sessionCallback {
            DispatchQueue.main.async { attach(session) }
        }
        monitor(runID, previous: nil)
    }

    private func rotate(to angle: CGFloat, for id: UUID) {
        // Once the shutter fires, keep the same orientation until the take is complete.
        guard runID == id, callback != nil, !wantsPhoto, film == nil,
              let connection = output?.connection(with: .video),
              connection.videoRotationAngle != angle else { return }
        guard connection.isVideoRotationAngleSupported(angle) else {
            finish(.unavailable(String(localized: "Nie można ustawić orientacji aparatu.")))
            return
        }
        connection.videoRotationAngle = angle
        // Old samples may still be in flight on the output queue: they are left out before the button works again.
        let clock = session?.synchronizationClock ?? CMClockGetHostTimeClock()
        rotatedAt = CMClockGetTime(clock).seconds
        ready = false
        firstFrame = nil
        lastPreview = nil
        show(.starting)
    }

    private func monitor(_ id: UUID, previous: Double?) {
        queue.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, self.runID == id, self.callback != nil else { return }
            guard self.latestTimestamp != previous else {
                self.finish(.unavailable(String(localized: "Aparat przestał przesyłać obraz. Spróbuj ponownie.")))
                return
            }
            self.monitor(id, previous: self.latestTimestamp)
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard callback != nil else { return }
        if output === soundOutput {
            hear(sampleBuffer)
            return
        }
        guard output === self.output else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard time.isFinite else { return }
        if let rotatedAt {
            guard time > rotatedAt else { return }
            self.rotatedAt = nil
        }
        // About thirty frames a second; a camera that runs faster has some left out.
        if let latestTimestamp, time >= latestTimestamp, time - latestTimestamp < 0.025 { return }
        guard let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let image = CIImage(cvPixelBuffer: pixels)
        look(image, at: time)
        if film != nil || wantsFilm {
            let previous = latestTimestamp
            latestTimestamp = time
            roll(image, at: time, after: previous)
            return
        }
        latestTimestamp = time
        if wantsPhoto {
            wantsPhoto = false
            if let photo = portrait(image) { develop(photo) }
            else { finish(.unavailable(String(localized: "Przerwano ujęcie. Zrób zdjęcie ponownie."))) }
            return
        }
        let first = firstFrame ?? time
        firstFrame = first
        ready = time - first >= 0.3
        if ready, time - lastGlimpse > 0.8, let glimpseCallback, let crop = framing(image.extent) {
            lastGlimpse = time
            let ratio = 270 / crop.width
            let small = image.cropped(to: crop).transformed(by: CGAffineTransform(scaleX: ratio, y: ratio))
            if let picture = context.createCGImage(small, from: small.extent) {
                Task { @MainActor in glimpseCallback(picture) }
            }
        }
        if lastPreview?.ready != ready || lastPreview?.capturing != false {
            // The live picture comes from the preview layer. SwiftUI only hears about state changes.
            lastPreview = (ready, false)
            show(.preview(nil, ready: ready, capturing: false))
        }
    }

    // MARK: Films

    private func hear(_ sample: CMSampleBuffer) {
        guard let film, !film.closing else { return }
        // The sound comes a little later than the picture, so the end of it is waited for.
        if let stop = film.stop, CMSampleBufferGetPresentationTimeStamp(sample).seconds >= stop { return }
        writer?.append(sound: sample)
    }

    /// One frame of a film.
    private func roll(_ image: CIImage, at time: Double, after previous: Double?) {
        func interrupted() { finish(.unavailable(String(localized: "Przerwano film. Nagraj go ponownie."))) }
        guard let writer else { interrupted(); return }
        if wantsFilm {
            wantsFilm = false
            guard let poster = portrait(image), let frame = large(image) else { interrupted(); return }
            writer.begin(at: time)
            guard writer.append(frame, at: time) else { interrupted(); return }
            film = FilmTake(poster: poster, start: time)
            show(.filming(nil, ending: false))
            return
        }
        guard var take = film, !take.closing else { return }
        guard let previous, time > previous, time - previous < 1 else { interrupted(); return }
        if let stop = take.stop {
            take.closing = time - stop >= 0.25
        } else if time - take.start >= longest || (take.enough && time - take.start >= FilmLimits.shortest) {
            take.stop = time
            show(.filming(nil, ending: true))
        } else {
            guard let frame = large(image), writer.append(frame, at: time) else { interrupted(); return }
        }
        film = take
        if take.closing, let stop = take.stop { close(take, at: stop, writer) }
    }

    private func close(_ take: FilmTake, at stop: Double, _ writer: FilmWriter) {
        let id = runID
        writer.finish(at: stop) { written in
            self.queue.async {
                guard self.runID == id else { return }
                guard written else {
                    self.finish(.unavailable(String(localized: "Przerwano film. Nagraj go ponownie.")))
                    return
                }
                // The file belongs to the studio now.
                self.writer = nil
                self.develop(take.poster, film: FilmFile(url: writer.url, length: stop - take.start, sound: writer.heard))
            }
        }
    }

    /// Four to five: exactly what stood in its place on the screen, or the middle of what the camera sees.
    private func framing(_ bounds: CGRect) -> CGRect? {
        if let window, bounds.height > bounds.width {
            // The preview fills the screen from the middle; here up is up, on the screen it is down.
            let scale = min(bounds.width / window.screen.width, bounds.height / window.screen.height)
            let left = bounds.midX - window.screen.width * scale / 2, top = bounds.midY + window.screen.height * scale / 2
            let unit = floor(window.picture.width * scale / 4)
            guard unit > 0 else { return nil }
            let crop = CGRect(x: floor(left + window.picture.minX * scale), y: floor(top - window.picture.minY * scale - 5 * unit), width: 4 * unit, height: 5 * unit)
            if bounds.contains(crop) { return crop }
        }
        let unit = floor(min(bounds.width / 4, bounds.height / 5))
        guard unit > 0 else { return nil }
        return CGRect(x: floor(bounds.midX - 2 * unit), y: floor(bounds.midY - 2.5 * unit),
                      width: 4 * unit, height: 5 * unit)
    }

    private func portrait(_ image: CIImage) -> CGImage? {
        guard let crop = framing(image.extent) else { return nil }
        return context.createCGImage(image, from: crop)
    }

    private func large(_ image: CIImage) -> CVPixelBuffer? {
        framing(image.extent).flatMap { masters.draw(image, crop: $0, with: context) }
    }

    /// The simulator has no camera: a sample picture stands in for the photo.
    private func developExample() { develop(simulatorFrames[2]) }

    /// Three seconds of the same pictures, going round.
    private func filmExample() {
        guard film == nil else { return }
        let pictures = simulatorFrames
        let large = pictures.compactMap { picture -> CVPixelBuffer? in
            let image = CIImage(cgImage: picture)
            return masters.draw(image, crop: image.extent, with: context)
        }
        guard large.count == 5 else { return }
        film = FilmTake(poster: pictures[0], start: 0)
        show(.filming(pictures[2], ending: false))
        let taken = LiveTake(samples: (0..<90).map { .init(frame: large[($0 / 9) % 5], time: Double($0) / 30) })
        let id = runID
        Task.detached {
            let url = FilmFile.newURL()
            let data = try? await LiveEncoder.encode(taken, as: .master)
            #if DEBUG
            // Long enough for a picture of the words while the film is taken.
            if ScreenTour.screen == "film-song" { try? await Task.sleep(for: .seconds(40)) }
            #endif
            let written = data.map { (try? $0.write(to: url)) != nil } ?? false
            self.queue.async {
                guard self.runID == id else { return }
                guard written else {
                    self.finish(.unavailable(String(localized: "Przerwano film. Nagraj go ponownie.")))
                    return
                }
                self.develop(pictures[0], film: FilmFile(url: url, length: 3, sound: true))
            }
        }
    }

    #if targetEnvironment(simulator)
    private func loadExample() {
        simulatorFrames = (0...4).compactMap { index -> CGImage? in
            guard let url = Bundle.main.url(forResource: "coast\(index)", withExtension: "jpg"),
                  let image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true])
            else { return nil }
            return portrait(image)
        }
        guard simulatorFrames.count == 5 else {
            finish(.unavailable(String(localized: "Nie udało się odczytać przykładowego ujęcia.")))
            return
        }
        show(.preview(simulatorFrames[2], ready: true, capturing: false))
    }
    #endif
}
