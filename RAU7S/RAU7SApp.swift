import SwiftUI

@main
@MainActor
struct RAU7SApp: App {
    @StateObject private var session = AppSession()

    var body: some Scene {
        WindowGroup {
            Group {
                if let store = session.store {
                    SignedInView(store: store)
                } else if session.restoring {
                    ProgressView("Otwieram profil…")
                } else if session.needsProfile {
                    CompleteProfileView()
                } else {
                    AuthView()
                }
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
