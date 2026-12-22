import SwiftUI

/// The one loader of the app: the letters of the name come one after another. It stands wherever something is waited
/// for, in place of the system's spinner.
struct RaulsLoader: View {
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
                    step = (step + 1) % 5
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
            if waited { RaulsLoader(size: 46, ink: .white, glass: true).transition(.opacity) }
        }
        .task {
            try? await Task.sleep(for: .seconds(0.9))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.25)) { waited = true } }
        }
    }
}

/// The sign of a photo that carries its moment: our own name, small.
struct RaulsBadge: View {
    var height: CGFloat = 10

    var body: some View {
        Wordmark()
            .frame(width: height * 4, height: height)
            .padding(.horizontal, height * 0.9).padding(.vertical, height * 0.65)
            .background(.black.opacity(0.42), in: Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(0.28), lineWidth: 0.8) }
            .foregroundStyle(.white)
    }
}
