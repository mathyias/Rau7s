import SwiftUI
import AVFoundation

@MainActor
struct CameraView: View {
    let onPublish: @MainActor (_ main: Data, _ film: [Data], _ caption: String, _ partner: Person?) async throws -> Void

    @EnvironmentObject private var store: SocialStore
    @StateObject private var camera = CameraController()
    @AppStorage("showCameraGrid") private var showsGrid = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene

    var body: some View {
        Group {
            if case .review(let frames) = camera.phase {
                PhotoEditor(frames: frames, retake: { camera.restart() }) { main, originals, caption, partner in
                    try await onPublish(main, originals, caption, partner)
                    dismiss()
                }
            } else {
                NavigationStack {
                    Group {
                        if case .unavailable(let message) = camera.phase {
                            unavailable(message)
                        } else {
                            finder
                        }
                    }
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbarBackground(.hidden, for: .navigationBar)
                    .toolbarColorScheme(.dark, for: .navigationBar)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button { dismiss() } label: { Image(systemName: "xmark") }
                                .accessibilityLabel("Zamknij aparat")
                        }
                        ToolbarItemGroup(placement: .topBarTrailing) {
                            Button { showsGrid.toggle() } label: {
                                Image(systemName: "grid")
                                    .foregroundStyle(showsGrid ? Color.yellow : Color.white)
                            }
                            .accessibilityLabel(showsGrid ? LocalizedStringKey("Ukryj siatkę") : LocalizedStringKey("Pokaż siatkę"))
                            #if !targetEnvironment(simulator)
                            Button { camera.restart(flip: true) } label: {
                                Image(systemName: "arrow.triangle.2.circlepath.camera")
                            }
                            .accessibilityLabel("Zmień obiektyw")
                            .disabled(isCapturing)
                            #endif
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(.white)
        .background(Color.black.ignoresSafeArea())
        .tint(.white)
        .preferredColorScheme(.dark)
        .onChange(of: scene, initial: true) { _, scene in
            if scene == .active { camera.resume() }
            else { camera.pause() }
        }
        .onDisappear { camera.pause() }
    }

    // The picture fills the whole screen. Tools are the system toolbar; the shutter is centred at the bottom
    // of the free area (on Duo that is the area left of the system strip).
    private var finder: some View {
        GeometryReader { proxy in
            let side = prefersTrailingControls(proxy.safeAreaInsets, size: proxy.size)
            ZStack {
                viewfinder.ignoresSafeArea()
                VStack(spacing: 0) {
                    occasion.padding(.top, 8)
                    Spacer(minLength: 0)
                    // Centred in the free area; on Duo the system column is already outside this reader.
                    shutter
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, side ? 30 : 22)
                }
            }
        }
    }

    /// What the photo is for, when it is for something: a friend's shared moment, or the moment of the day.
    @ViewBuilder private var occasion: some View {
        if let target = store.jointTarget {
            occasionLabel(Text("Wspólny moment: \(store.nick(target.author))"), "person.2.fill")
        } else if let end = DailyMoment.end(ifOnAt: Date()) {
            occasionLabel(Text("Moment dnia, do \(end.formatted(date: .omitted, time: .shortened))"), "sun.max.fill")
        }
    }

    private func occasionLabel(_ text: Text, _ icon: String) -> some View {
        Label { text } icon: { Image(systemName: icon) }
            .font(.subheadline.weight(.semibold)).lineLimit(1)
            .padding(.horizontal, 14).frame(minHeight: 36)
            .liquidGlass(Capsule())
            .padding(.horizontal, 16)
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
        Color.black
            .overlay {
                if let session = camera.previewSession {
                    // Live picture straight from the capture session: smooth, no per-frame SwiftUI work.
                    CameraPreview(session: session)
                } else if case .preview(let frame, _, _) = camera.phase {
                    Image(decorative: frame, scale: 1)
                        .resizable()
                        .scaledToFit()
                } else {
                    ProgressView().tint(.white)
                }
            }
            .overlay { if showsGrid { grid } }
            .overlay {
                if case .starting = camera.phase, camera.previewSession != nil {
                    ProgressView().tint(.white)
                } else if isCapturing {
                    ProgressView()
                        .tint(.white)
                        .frame(width: 56, height: 56)
                        .liquidGlass(Circle())
                        .accessibilityLabel("Zapisywanie ujęcia")
                }
            }
            .overlay(alignment: .topLeading) {
                #if targetEnvironment(simulator)
                Text("Symulator")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .liquidGlass(Capsule())
                    .padding(14)
                #endif
            }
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
            .stroke(.white.opacity(0.5), lineWidth: 0.6)
        }
        .allowsHitTesting(false)
    }

    private var shutter: some View {
        Button { camera.shoot() } label: { Color.clear }
        .buttonStyle(ShutterStyle(enabled: canShoot))
        .accessibilityLabel("Zrób zdjęcie")
        .disabled(!canShoot)
        .sensoryFeedback(.impact(weight: .medium), trigger: isCapturing) { _, capturing in capturing }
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

/// Draws the capture session with the system preview layer, cropped to fill the 4:5 frame.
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

/// A ring with a disc inside; the disc gives a little under the finger.
private struct ShutterStyle: ButtonStyle {
    let enabled: Bool

    func makeBody(configuration: Configuration) -> some View {
        ZStack {
            Circle().fill(.black.opacity(0.22))
            Circle().strokeBorder(.white.opacity(enabled ? 0.95 : 0.4), lineWidth: 3.5)
            Circle().fill(.white.opacity(enabled ? 1 : 0.3))
                .padding(8)
                .scaleEffect(configuration.isPressed ? 0.86 : 1)
        }
        .frame(width: 80, height: 80)
        .shadow(color: .black.opacity(0.3), radius: 8, y: 2)
        .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
