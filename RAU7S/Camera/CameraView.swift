import SwiftUI
import AVFoundation

/// Everything that goes out with a new post.
struct NewPhoto {
    let main: Data
    let live: Data
    let caption: String
    let partner: Person?
    let music: PostMusic?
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
    /// 0...1: how much of the moment after the shutter is recorded. It runs round the shutter.
    @State private var recorded: CGFloat = 0
    @State private var flash = false
    @State private var pinchStart: CGFloat?

    var body: some View {
        Group {
            if case .review(let shot) = camera.phase {
                PhotoEditor(shot: shot, retake: { camera.restart() }) { photo in
                    onPublish(photo)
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
                            Button { timer = timer == 0 ? 3 : timer == 3 ? 10 : 0 } label: {
                                Image(systemName: timer == 0 ? "timer" : timer == 3 ? "3.circle.fill" : "10.circle.fill")
                                    .foregroundStyle(timer == 0 ? Color.white : Color.yellow)
                            }
                            .accessibilityLabel("Samowyzwalacz")
                            .accessibilityValue(timer == 0 ? LocalizedStringKey("Wył.") : LocalizedStringKey("\(timer) s"))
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
                            .disabled(isCapturing || countdown != nil)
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
            else { stopCounting(); camera.pause() }
        }
        .onChange(of: isCapturing) { _, now in
            guard now else { recorded = 0; return }
            flash = true
            withAnimation(.easeOut(duration: 0.3)) { flash = false }
            withAnimation(.linear(duration: LiveBuffer<Int>.tail)) { recorded = 1 }
        }
        #if DEBUG
        .onChange(of: canShoot, initial: true) { _, ready in
            if ready, ScreenTour.screen?.hasPrefix("studio") == true { camera.shoot() }
        }
        #endif
        .onDisappear { stopCounting(); camera.pause() }
    }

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
        }
    }

    private var zoomRow: some View {
        HStack(spacing: 6) {
            ForEach([1, 2, 3], id: \.self) { step in
                let on = Int(camera.zoom) == step || (step == 3 && camera.zoom >= 3)
                Button { withAnimation(.snappy) { camera.zoom(to: CGFloat(step)) } } label: {
                    // The chosen one says exactly how close it is, also after a pinch.
                    Text(verbatim: on ? "\(Double(camera.zoom).formatted(.number.precision(.fractionLength(0...1))))×" : "\(step)")
                        .font(.footnote.weight(.bold)).monospacedDigit()
                        .foregroundStyle(on ? Color.yellow : Color.white)
                        .frame(width: on ? 44 : 36, height: on ? 44 : 36)
                        .background(.black.opacity(on ? 0.55 : 0.38), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Zbliżenie \(step)×")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .frame(height: 44)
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
                } else if case .preview(let frame?, _, _) = camera.phase {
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
                    .overlay(alignment: .bottomLeading) {
                        // Lit while the moment after the shutter is still being recorded.
                        RaulsBadge(height: 11)
                            .opacity(isCapturing ? 1 : 0.6)
                            .scaleEffect(isCapturing ? 1.12 : 1, anchor: .bottomLeading)
                            .animation(.snappy, value: isCapturing)
                            .padding(16)
                            .accessibilityHidden(true)
                    }
                    .overlay(alignment: .top) {
                        // Under the buttons at the top of an ordinary iPhone.
                        if !isCapturing { occasion.padding(.top, 44) }
                    }
                    .overlay {
                        if let countdown {
                            Text(countdown, format: .number)
                                .font(.system(size: 120, weight: .bold, design: .rounded)).monospacedDigit()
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
            .buttonStyle(ShutterStyle(enabled: canShoot || isCapturing, counting: countdown != nil, recorded: recorded))
            .accessibilityLabel(countdown == nil ? LocalizedStringKey("Zrób zdjęcie") : LocalizedStringKey("Zatrzymaj odliczanie"))
            .disabled(!canShoot)
            .sensoryFeedback(.impact(weight: .medium), trigger: isCapturing) { _, capturing in capturing }
            .sensoryFeedback(.impact(weight: .light), trigger: countdown) { _, now in now != nil }
    }

    private func press() {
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

/// A ring with a disc inside; the disc gives a little under the finger. While the moment after the shutter is recorded,
/// the ring fills up, so it is clear that the phone should stay where it is for a breath longer.
private struct ShutterStyle: ButtonStyle {
    let enabled: Bool
    let counting: Bool
    let recorded: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        ZStack {
            Circle().strokeBorder(.white.opacity(recorded > 0 ? 0.3 : enabled ? 0.95 : 0.4), lineWidth: 4)
            Circle().inset(by: 2)
                .trim(from: 0, to: recorded)
                .stroke(Color.brand, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            RoundedRectangle(cornerRadius: counting ? 8 : 34, style: .continuous)
                .fill(.white.opacity(enabled ? 1 : 0.3))
                .padding(counting ? 26 : 9)
                .scaleEffect(configuration.isPressed || recorded > 0 ? 0.88 : 1)
        }
        .frame(width: 84, height: 84)
        .contentShape(Circle())
        .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        .animation(.snappy, value: counting)
    }
}
