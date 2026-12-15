import SwiftUI

@MainActor
struct CameraView: View {
    let onPublish: (_ main: Data, _ film: [Data], _ caption: String) throws -> Void

    @StateObject private var camera = CameraController()
    @State private var showsGrid = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene

    private var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
    }

    var body: some View {
        Group {
            if case .review(let frames) = camera.phase {
                PhotoEditor(frames: frames, retake: { camera.restart() }) { main, originals, caption in
                    try onPublish(main, originals, caption)
                    dismiss()
                }
            } else {
                VStack(spacing: 12) {
                    header
                    Spacer(minLength: 0)
                    viewfinder
                    Spacer(minLength: 0)
                    controls
                    Text("Zdjęcie główne widzą wszyscy. Pięć oryginalnych kadrów zobaczą tylko znajomi.")
                        .font(.footnote)
                        .foregroundStyle(Color.paper.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 8)
                }
                .padding(.horizontal, 14)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Color.paper)
        .background(Color.ink.ignoresSafeArea())
        .tint(Color.lime)
        .preferredColorScheme(.dark)
        .onChange(of: scene, initial: true) { _, scene in
            if scene == .active { camera.resume() }
            else { camera.pause() }
        }
        .onDisappear { camera.pause() }
    }

    private var header: some View {
        ZStack {
            Wordmark().frame(width: 92, height: 25)
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .frame(width: 44, height: 44)
                        .background(Color.panel, in: Circle())
                }
                .accessibilityLabel("Zamknij aparat")
                Spacer()
                Text("BUILD \(build)")
                    .font(.system(.caption2, design: .monospaced, weight: .semibold))
                    .foregroundStyle(Color.paper.opacity(0.7))
            }
        }
        .buttonStyle(.plain)
        .padding(.top, 6)
    }

    private var viewfinder: some View {
        Color.panel
            .aspectRatio(4 / 5, contentMode: .fit)
            .overlay {
                switch camera.phase {
                case .starting, .review:
                    ProgressView().tint(Color.lime)
                case .unavailable(let message):
                    VStack(spacing: 16) {
                        Image(systemName: "camera.fill").font(.largeTitle)
                        Text(message).multilineTextAlignment(.center)
                        Button("Spróbuj ponownie") { camera.restart() }
                            .buttonStyle(.bordered)
                    }
                    .padding(24)
                case .preview(let frame, _, let capturing):
                    Image(decorative: frame, scale: 1)
                        .resizable()
                        .scaledToFill()
                        .overlay { if showsGrid { grid } }
                        .overlay(alignment: .topLeading) {
                            #if targetEnvironment(simulator)
                            Text("SYMULATOR")
                                .font(.system(.caption2, design: .monospaced, weight: .bold))
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(Color.ink.opacity(0.72), in: Capsule())
                                .padding(14)
                            #endif
                        }
                        .overlay {
                            if capturing {
                                ProgressView("Zapisuję ujęcie…")
                                    .tint(Color.lime)
                                    .padding(18)
                                    .background(Color.ink.opacity(0.85), in: RoundedRectangle(cornerRadius: 18))
                            }
                        }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 24))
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
    }

    private var canShoot: Bool {
        if case .preview(_, true, false) = camera.phase { return true }
        return false
    }

    private var controls: some View {
        ZStack {
            HStack {
                Button { showsGrid.toggle() } label: {
                    Image(systemName: "grid")
                        .foregroundStyle(showsGrid ? Color.lime : Color.paper)
                        .frame(width: 48, height: 48)
                        .background(Color.panel, in: Circle())
                }
                .accessibilityLabel(showsGrid ? "Ukryj siatkę" : "Pokaż siatkę")
                Spacer()
                #if !targetEnvironment(simulator)
                Button { camera.restart(flip: true) } label: {
                    Image(systemName: "arrow.triangle.2.circlepath.camera")
                        .frame(width: 48, height: 48)
                        .background(Color.panel, in: Circle())
                }
                .accessibilityLabel("Zmień obiektyw")
                .disabled(isCapturing)
                #endif
            }
            .padding(.horizontal, 22)
            .font(.title2)
            Button { camera.shoot() } label: {
                Circle()
                    .fill(canShoot ? Color.lime : Color.panel)
                    .padding(6)
                    .overlay { Circle().stroke(Color.paper, lineWidth: 2) }
                    .frame(width: 76, height: 76)
            }
            .accessibilityLabel("Zrób zdjęcie")
            .disabled(!canShoot)
            .sensoryFeedback(.impact(weight: .medium), trigger: canShoot) { old, new in
                old && !new && isCapturing
            }
        }
        .buttonStyle(.plain)
    }

    private var isCapturing: Bool {
        if case .preview(_, _, true) = camera.phase { return true }
        return false
    }
}
