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
                VStack(spacing: 8) {
                    header
                    if case .unavailable(let message) = camera.phase {
                        unavailable(message)
                    } else {
                        GeometryReader { proxy in
                            if proxy.size.height < 210 {
                                ScrollView {
                                    finderAndShutter(in: CGSize(width: proxy.size.width, height: 280))
                                }
                            } else {
                                finderAndShutter(in: proxy.size)
                            }
                        }
                        Label("Aparat zapisuje też klatki przed i po zdjęciu.", systemImage: "lock")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.6))
                            .multilineTextAlignment(.center)
                            .padding(.bottom, 8)
                    }
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: 950)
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

    private var header: some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Zamknij aparat")
            Spacer()
            Button { showsGrid.toggle() } label: {
                Image(systemName: "grid")
                    .font(.body.weight(.medium))
                    .foregroundStyle(showsGrid ? Color.yellow : Color.white)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(showsGrid ? "Ukryj siatkę" : "Pokaż siatkę")
            #if !targetEnvironment(simulator)
            Button { camera.restart(flip: true) } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .font(.body.weight(.medium))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Zmień obiektyw")
            .disabled(isCapturing)
            #endif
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
        Color(white: 0.095)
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
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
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
