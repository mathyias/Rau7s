import SwiftUI

/// The one loader of the app: the letters of the name come one after another. It stands wherever something is waited
/// for, in place of the system's spinner.
struct TrendyLoader: View {
    var size: CGFloat = 26
    var ink: Color = .textPrimary
    /// In a dot of glass, where it stands on a picture.
    var glass = false
    @State private var step = 0

    var body: some View {
        LetterDot(index: step, size: size, ink: ink, letterScale: min(1, size / (glass ? 46 : 27)), glass: glass)
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(380))
                    step = LetterDot.after(step)
                }
            }
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel("Wczytywanie")
    }
}

/// The loader for a wait that is usually over before anyone notices it: it only shows when the wait gets long.
struct PatientLoader: View {
    @State private var waited = false

    var body: some View {
        ZStack {
            if waited { TrendyLoader(size: 46, ink: .white, glass: true).transition(.opacity) }
        }
        .task {
            try? await Task.sleep(for: .seconds(0.9))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.25)) { waited = true } }
        }
    }
}

/// Stands at the end of a long list and fetches the next part when it comes near the screen, so nobody has to tap
/// anything. The page takes it away once there is nothing more; without a connection it simply tries again.
struct LoadsMore: View {
    /// The other end of a chat: the list grows upwards, and has to come to rest at its newest message first.
    var settle = Duration.zero
    let load: () async -> Void
    @State private var near = false

    var body: some View {
        TrendyLoader()
            .frame(maxWidth: .infinity, minHeight: 56)
            .onGeometryChange(for: Bool.self) { proxy in
                // A system list only makes the rows that are in view, and does not say where they are.
                guard let seen = proxy.bounds(of: .scrollView) else { return true }
                return seen.insetBy(dx: 0, dy: -300).intersects(CGRect(origin: .zero, size: proxy.size))
            } action: { near = $0 }
            .task(id: near) {
                guard near else { return }
                try? await Task.sleep(for: settle)
                while !Task.isCancelled {
                    await load()
                    try? await Task.sleep(for: .milliseconds(600))
                }
            }
    }
}
