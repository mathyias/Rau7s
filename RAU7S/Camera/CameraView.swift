import SwiftUI

@MainActor
struct CameraView: View {
    let onPublish: @MainActor (_ main: Data, _ film: [Data], _ caption: String, _ privateFilm: Bool) async throws -> Void

    @StateObject private var camera = CameraController()
    @AppStorage("showCameraGrid") private var showsGrid = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene

    private var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
    }

    var body: some View {
        Group {
            if case .review(let frames) = camera.phase {
                PhotoEditor(frames: frames, retake: { camera.restart() }) { main, originals, caption, privateFilm in
                    try await onPublish(main, originals, caption, privateFilm)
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
                        Label("Po zrobieniu zdjęcia wybierzesz, kto zobaczy klatki RAULS.", systemImage: "lock")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.7))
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
        ZStack {
            Wordmark()
                .frame(width: 84, height: 21)
                .foregroundStyle(.white)
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.medium))
                        .frame(width: 44, height: 44)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("Zamknij aparat")
                Spacer()
                Text("Build \(build)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.68))
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .frame(maxWidth: 90, alignment: .trailing)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
        .padding(.top, 4)
    }

    private func unavailable(_ message: String) -> some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "camera").font(.largeTitle)
                Text(message).multilineTextAlignment(.center)
                Button("Spróbuj ponownie") { camera.restart() }
                    .buttonStyle(SilkButton())
            }
            .padding(24)
            .frame(maxWidth: 380)
            .containerRelativeFrame(.vertical) { height, _ in max(240, height) }
            .frame(maxWidth: .infinity)
        }
    }

    // Keep the entire 4:5 sensor crop visible. In wide windows the shutter sits to its right.
    private func finderAndShutter(in size: CGSize) -> some View {
        let rail = size.width > size.height && size.width >= 360
        let layout = rail ? AnyLayout(HStackLayout(spacing: 18)) : AnyLayout(VStackLayout(spacing: 18))
        let width = max(0, min(size.width - (rail ? 100 : 0), (size.height - (rail ? 0 : 100)) * 0.8))
        return layout {
            viewfinder.frame(width: width, height: width * 1.25)
            controls(vertical: rail, compact: rail && size.height < 232)
                .frame(width: rail ? 80 : min(360, size.width),
                       height: rail ? min(360, size.height) : 80)
        }
        .frame(width: size.width, height: size.height)
    }

    private var viewfinder: some View {
        Color(white: 0.095)
            .overlay {
                if case .preview(let frame, _, let capturing) = camera.phase {
                    Image(decorative: frame, scale: 1)
                        .resizable()
                        .scaledToFit()
                        .overlay { if showsGrid { grid } }
                        .overlay(alignment: .topLeading) {
                            #if targetEnvironment(simulator)
                            Text("Symulator")
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(.ultraThinMaterial, in: Capsule())
                                .padding(14)
                            #endif
                        }
                        .overlay {
                            if capturing {
                                ProgressView()
                                    .tint(.white)
                                    .frame(width: 56, height: 56)
                                    .background(.ultraThinMaterial, in: Circle())
                                    .accessibilityLabel("Zapisywanie ujęcia")
                            }
                        }
                } else {
                    ProgressView().tint(.white)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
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

    private func controls(vertical: Bool, compact: Bool) -> some View {
        let axis = vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        return axis {
            Button { showsGrid.toggle() } label: {
                Image(systemName: "grid")
                    .foregroundStyle(showsGrid ? Color.black : Color.white)
                    .frame(width: 44, height: 44)
                    .background { if showsGrid { Circle().fill(.white) } }
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel(showsGrid ? "Ukryj siatkę" : "Pokaż siatkę")
            Spacer(minLength: 0)
            Button { camera.shoot() } label: {
                Circle()
                    .fill(.white.opacity(canShoot ? 1 : 0.28))
                    .padding(6)
                    .overlay { Circle().strokeBorder(.white, lineWidth: 2) }
                    .frame(width: compact ? 62 : 76, height: compact ? 62 : 76)
            }
            .accessibilityLabel("Zrób zdjęcie")
            .disabled(!canShoot)
            .sensoryFeedback(.impact(weight: .medium), trigger: isCapturing) { _, capturing in capturing }
            Spacer(minLength: 0)
            #if targetEnvironment(simulator)
            Color.clear.frame(width: 44, height: 44)
            #else
            Button { camera.restart(flip: true) } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("Zmień obiektyw")
            .disabled(isCapturing)
            #endif
        }
        .font(.title3)
        .buttonStyle(.plain)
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
