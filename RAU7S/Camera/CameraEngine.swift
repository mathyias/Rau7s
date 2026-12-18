import SwiftUI
import AVFoundation
import CoreImage

enum CameraPhase {
    case starting
    case unavailable(String)
    case preview(CGImage, ready: Bool, capturing: Bool)
    case review([CGImage])
}

@MainActor
final class CameraController: ObservableObject {
    @Published private(set) var phase: CameraPhase = .starting
    /// The live session. The preview layer draws it directly, so no frame goes through SwiftUI.
    @Published private(set) var previewSession: AVCaptureSession?
    private let worker = CameraEngine()
    private var activeID: UUID?
    private var position: AVCaptureDevice.Position = .back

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
// Only standalone CGImages leave it. Holding CMSampleBuffers would starve the camera.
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
    private var buffer = ShutterBuffer<CGImage>()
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
                self.finish(.review(self.simulatorFrames))
            } else {
                _ = self.buffer.press()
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
        buffer = ShutterBuffer()
        simulatorFrames.removeAll()
    }

    private func show(_ event: CameraPhase) {
        guard let callback else { return }
        DispatchQueue.main.async { callback(event) }
    }

    private func finish(_ event: CameraPhase) {
        show(event)
        callback = nil
        let id = runID
        // Leave the delegate callback before waiting on stopRunning().
        queue.async {
            guard self.runID == id else { return }
            self.cleanUp()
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
        // Once the shutter fires, keep the same orientation until all five frames arrive.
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
        buffer = ShutterBuffer()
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
        if let latestTimestamp, time >= latestTimestamp, time - latestTimestamp < 0.08 { return }
        guard let pixels = CMSampleBufferGetImageBuffer(sampleBuffer),
              let frame = portrait(CIImage(cvPixelBuffer: pixels)) else { return }

        latestTimestamp = time
        let wasCapturing = buffer.capturing
        if let frames = buffer.append(frame, at: time) {
            finish(.review(frames))
        } else if wasCapturing && !buffer.capturing {
            finish(.unavailable(String(localized: "Przerwano ujęcie. Zrób zdjęcie ponownie.")))
        } else if lastPreview?.ready != buffer.ready || lastPreview?.capturing != buffer.capturing {
            // The live picture comes from the preview layer. SwiftUI only hears about state changes.
            lastPreview = (buffer.ready, buffer.capturing)
            show(.preview(frame, ready: buffer.ready, capturing: buffer.capturing))
        }
    }

    private func portrait(_ image: CIImage) -> CGImage? {
        // Same optical framing for the live preview, main image and all five originals.
        let bounds = image.extent
        let unit = floor(min(bounds.width / 4, bounds.height / 5))
        guard unit > 0 else { return nil }
        let crop = CGRect(x: floor(bounds.midX - 2 * unit), y: floor(bounds.midY - 2.5 * unit),
                          width: 4 * unit, height: 5 * unit)
        return context.createCGImage(image, from: crop)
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
