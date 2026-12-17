import SwiftUI
import AVFoundation

@MainActor
struct CameraView: View {
    let onPublish: @MainActor (_ main: Data, _ film: [Data], _ caption: String) async throws -> Void

    @StateObject private var camera = CameraController()
    @AppStorage("showCameraGrid") private var showsGrid = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene

    var body: some View {
        Group {
            if case .review(let frames) = camera.phase {
                PhotoEditor(frames: frames, retake: { camera.restart() }) { main, originals, caption in
                    try await onPublish(main, originals, caption)
                    dismiss()
                }
            } else {
                if case .unavailable(let message) = camera.phase {
                    VStack(spacing: 8) {
                        header.padding(.horizontal, 12)
                        unavailable(message)
                    }
                } else {
                    fullScreenFinder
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

    // The picture fills the whole screen. Controls float over it; the saved frame is a 4:5 centre crop.
    private var fullScreenFinder: some View {
        GeometryReader { proxy in
            let side = prefersTrailingControls(proxy.safeAreaInsets, size: proxy.size)
            ZStack {
                viewfinder.ignoresSafeArea()
                if side {
                    VStack(spacing: 14) {
                        Spacer(minLength: 0)
                        closeButton
                        gridButton
                        flipButton
                        shutter(compact: proxy.size.height < 420)
                            .frame(width: 88, height: 88)
                    }
                    .padding(.bottom, 12)
                    .padding(.trailing, 8)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                } else {
                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            closeButton
                            Spacer()
                            gridButton
                            flipButton
                        }
                        .padding(.horizontal, 12)
                        Spacer(minLength: 0)
                        Label("Aparat zapisuje też klatki przed i po zdjęciu.", systemImage: "lock")
                            .font(.footnote)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(.ultraThinMaterial, in: Capsule())
                            .multilineTextAlignment(.center)
                        shutter(compact: false).frame(height: 100)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var closeButton: some View {
        Button { dismiss() } label: {
            Image(systemName: "xmark").font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
        }
        .accessibilityLabel("Zamknij aparat")
    }

    private var gridButton: some View {
        Button { showsGrid.toggle() } label: {
            Image(systemName: "grid").font(.body.weight(.medium))
                .foregroundStyle(showsGrid ? Color.yellow : Color.white)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
        }
        .accessibilityLabel(showsGrid ? "Ukryj siatkę" : "Pokaż siatkę")
    }

    @ViewBuilder private var flipButton: some View {
        #if !targetEnvironment(simulator)
        Button { camera.restart(flip: true) } label: {
            Image(systemName: "arrow.triangle.2.circlepath.camera").font(.body.weight(.medium))
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
        }
        .accessibilityLabel("Zmień obiektyw")
        .disabled(isCapturing)
        #endif
    }

    private var header: some View {
        HStack(spacing: 10) {
            closeButton
            Spacer()
        }
        .buttonStyle(.plain)
        .padding(.top, 2)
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

    // The 4:5 frame is exactly what gets saved. In wide windows the shutter sits to its right.
    private func finderAndShutter(in size: CGSize) -> some View {
        let rail = size.width > size.height && size.width >= 360
        let layout = rail ? AnyLayout(HStackLayout(spacing: 18)) : AnyLayout(VStackLayout(spacing: 16))
        let width = max(0, min(size.width - (rail ? 100 : 0), (size.height - (rail ? 0 : 96)) * 0.8))
        return layout {
            viewfinder.frame(width: width, height: width * 1.25)
            shutter(compact: rail && size.height < 232)
                .frame(width: rail ? 80 : min(360, size.width),
                       height: rail ? min(360, size.height) : 80)
        }
        .frame(width: size.width, height: size.height)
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
                        .background(.ultraThinMaterial, in: Circle())
                        .accessibilityLabel("Zapisywanie ujęcia")
                }
            }
            .overlay(alignment: .topLeading) {
                #if targetEnvironment(simulator)
                Text("Symulator")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(.ultraThinMaterial, in: Capsule())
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

    private func shutter(compact: Bool) -> some View {
        Button { camera.shoot() } label: {
            Circle()
                .fill(.white.opacity(canShoot ? 1 : 0.28))
                .padding(6)
                .overlay { Circle().strokeBorder(.white.opacity(canShoot ? 1 : 0.4), lineWidth: 3) }
                .frame(width: compact ? 62 : 78, height: compact ? 62 : 78)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Zrób zdjęcie")
        .disabled(!canShoot)
        .sensoryFeedback(.impact(weight: .medium), trigger: isCapturing) { _, capturing in capturing }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
