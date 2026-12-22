import SwiftUI
import AVFoundation
import CoreImage

enum CameraPhase {
    case starting
    case unavailable(String)
    /// The picture is there only when no live session draws it: in the simulator.
    case preview(CGImage?, ready: Bool, capturing: Bool)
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
        previewSession = nil
        worker.stop()
        if case .review = phase { return }
        phase = .starting
    }

    func restart(flip: Bool = false) {
        if flip { position = position == .back ? .front : .back }
        phase = .starting
        zoom = 1
        let id = UUID()
        activeID = id
        worker.start(position: position, onSession: { [weak self] session in
            guard let self, self.activeID == id else { return }
            self.previewSession = session
        }, onEvent: { [weak self] event in
            guard let self, self.activeID == id else { return }
            self.phase = event
        })
    }

    func shoot() {
        guard case .preview(_, true, false) = phase else { return }
        worker.press()
    }
}

// Configuration, capture, sampling and session teardown all run on the same queue.
// Only copies leave it: a CGImage of the photo and small pixel buffers of the recording. Holding CMSampleBuffers
// would starve the camera.
private final class CameraEngine: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "pl.rauls.capture", qos: .userInitiated)
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var session: AVCaptureSession?
    private var output: AVCaptureVideoDataOutput?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?
    private var rotatedAt: Double?
    private var callback: (@MainActor @Sendable (CameraPhase) -> Void)?
    private var sessionCallback: (@MainActor @Sendable (AVCaptureSession?) -> Void)?
    private var lastPreview: (ready: Bool, capturing: Bool)?
    private var buffer = LiveBuffer<CVPixelBuffer>()
    /// Set by the shutter: the next frame is the photo.
    private var wantsPhoto = false
    private var photo: CGImage?
    private var pool: CVPixelBufferPool?
    private var latestTimestamp: Double?
    private var simulatorFrames: [CGImage] = []
    private var runID = UUID()

    func start(position: AVCaptureDevice.Position,
               onSession: @escaping @MainActor @Sendable (AVCaptureSession?) -> Void,
               onEvent: @escaping @MainActor @Sendable (CameraPhase) -> Void) {
        queue.async {
            self.cleanUp()
            self.callback = onEvent
            self.sessionCallback = onSession
            #if targetEnvironment(simulator)
            self.loadExample()
            #else
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                self.configure(position: position)
            case .notDetermined:
                let id = self.runID
                AVCaptureDevice.requestAccess(for: .video) { granted in
                    self.queue.async {
                        guard id == self.runID else { return }
                        if granted { self.configure(position: position) }
                        else { self.permissionDenied() }
                    }
                }
            default:
                self.permissionDenied()
            }
            #endif
        }
    }

    func stop() {
        queue.async { self.cleanUp() }
    }

    func press() {
        queue.async {
            if self.simulatorFrames.count == 5 {
                self.developExample()
            } else if self.buffer.press() {
                self.wantsPhoto = true
            }
        }
    }

    private func cleanUp() {
        runID = UUID()
        callback = nil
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
        session?.stopRunning()
        session = nil
        latestTimestamp = nil
        buffer = LiveBuffer()
        wantsPhoto = false
        photo = nil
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

    /// The take is complete: the camera is let go and the photo is there at once; the recording is written behind it.
    private func develop(_ photo: CGImage, _ take: LiveTake) {
        finish(.review(CapturedShot(photo: photo, recording: Task.detached(priority: .userInitiated) {
            try await LiveEncoder.encode(take)
        })))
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
        guard runID == id, callback != nil, !buffer.capturing,
              let connection = output?.connection(with: .video),
              connection.videoRotationAngle != angle else { return }
        guard connection.isVideoRotationAngleSupported(angle) else {
            finish(.unavailable(String(localized: "Nie można ustawić orientacji aparatu.")))
            return
        }
        connection.videoRotationAngle = angle
        // Old samples may still be in flight on the output queue. Discard both those
        // and the rolling history before enabling another shutter press.
        let clock = session?.synchronizationClock ?? CMClockGetHostTimeClock()
        rotatedAt = CMClockGetTime(clock).seconds
        buffer = LiveBuffer()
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
        guard output === self.output, callback != nil else { return }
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
        guard let frame = small(image) else { return }
        latestTimestamp = time
        if wantsPhoto {
            wantsPhoto = false
            photo = portrait(image)
        }
        let wasCapturing = buffer.capturing
        if let samples = buffer.append(frame, at: time) {
            if let photo { develop(photo, LiveTake(samples: samples)) }
            else { finish(.unavailable(String(localized: "Przerwano ujęcie. Zrób zdjęcie ponownie."))) }
        } else if wasCapturing && !buffer.capturing {
            finish(.unavailable(String(localized: "Przerwano ujęcie. Zrób zdjęcie ponownie.")))
        } else if lastPreview?.ready != buffer.ready || lastPreview?.capturing != buffer.capturing {
            // The live picture comes from the preview layer. SwiftUI only hears about state changes.
            lastPreview = (buffer.ready, buffer.capturing)
            show(.preview(nil, ready: buffer.ready, capturing: buffer.capturing))
        }
    }

    /// The same framing for the photo and for the recording, so that one runs into the other without a jump.
    private func framing(_ bounds: CGRect) -> CGRect? {
        let unit = floor(min(bounds.width / 4, bounds.height / 5))
        guard unit > 0 else { return nil }
        return CGRect(x: floor(bounds.midX - 2 * unit), y: floor(bounds.midY - 2.5 * unit),
                      width: 4 * unit, height: 5 * unit)
    }

    private func portrait(_ image: CIImage) -> CGImage? {
        guard let crop = framing(image.extent) else { return nil }
        return context.createCGImage(image, from: crop)
    }

    /// A copy in the size of the recording. About a megabyte each, so three seconds of them fit in memory easily.
    private func small(_ image: CIImage) -> CVPixelBuffer? {
        guard let crop = framing(image.extent) else { return nil }
        if self.pool == nil {
            let attributes: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                kCVPixelBufferWidthKey as String: LiveEncoder.width,
                kCVPixelBufferHeightKey as String: LiveEncoder.height,
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            ]
            CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &self.pool)
        }
        guard let source = self.pool else { return nil }
        var made: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, source, &made)
        guard let copy = made else { return nil }
        CVBufferSetAttachment(copy, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(copy, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(copy, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
        let scaled = image.cropped(to: crop)
            .transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
            .transformed(by: CGAffineTransform(scaleX: CGFloat(LiveEncoder.width) / crop.width,
                                               y: CGFloat(LiveEncoder.height) / crop.height))
        context.render(scaled, to: copy,
                       bounds: CGRect(x: 0, y: 0, width: LiveEncoder.width, height: LiveEncoder.height),
                       colorSpace: CGColorSpace(name: CGColorSpace.itur_709))
        return copy
    }

    /// The simulator has no camera: its take is made of five sample pictures, a while each.
    private func developExample() {
        let copies = simulatorFrames.compactMap { small(CIImage(cgImage: $0)) }
        guard copies.count == 5 else { return }
        let samples = (0..<45).map { LiveBuffer<CVPixelBuffer>.Sample(frame: copies[$0 / 9], time: Double($0) / 15) }
        develop(simulatorFrames[2], LiveTake(samples: samples))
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
