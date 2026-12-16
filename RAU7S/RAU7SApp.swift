import SwiftUI

@main
@MainActor
struct RAU7SApp: App {
    @StateObject private var session = AppSession()

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var launching = true

    var body: some Scene {
        WindowGroup {
            ZStack {
                Color.canvas.ignoresSafeArea()
                if let store = session.store {
                    SignedInView(store: store)
                } else if let error = session.restoreError {
                    ContentUnavailableView {
                        Label("Nie udało się otworzyć profilu", systemImage: "icloud.slash")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Spróbuj ponownie") { Task { await session.restore() } }
                        Button("Wyloguj się") {
                            do { try session.signOut() }
                            catch { session.problem = CloudFailure.describe(error) }
                        }
                    }
                } else if session.restoring {
                    ProgressView("Otwieranie profilu…")
                } else if session.needsProfile {
                    CompleteProfileView()
                } else {
                    AuthView()
                }
            }
            .accessibilityHidden(launching)
            .overlay {
                if launching {
                    ZStack {
                        Color.canvas.ignoresSafeArea()
                        Image("LaunchLogo").accessibilityLabel("RAU7S")
                    }
                    .transition(.opacity)
                }
            }
            .task(id: session.restoring) {
                guard launching else { return }
                // A slow profile request gives way to an accessible progress indicator.
                try? await Task.sleep(for: .milliseconds(session.restoring ? 1600 : 280))
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) { launching = false }
            }
            .environmentObject(session)
            .tint(Color.primary)
            .alert("Nie udało się otworzyć konta", isPresented: Binding(
                get: { session.problem != nil },
                set: { if !$0 { session.problem = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: { Text(session.problem ?? "") }
        }
    }
}

private struct SignedInView: View {
    @ObservedObject var store: SocialStore
    var body: some View {
        FeedView()
            .id(store.viewer)
            .environmentObject(store)
    }
}
