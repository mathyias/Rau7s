import SwiftUI

@main
@MainActor
struct RAU7SApp: App {
    @UIApplicationDelegateAdaptor(PushAppDelegate.self) private var pushDelegate
    @StateObject private var session = AppSession()

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var launching = true
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system.rawValue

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
                            Task {
                                do { try await session.signOut() }
                                catch { session.problem = CloudFailure.describe(error) }
                            }
                        }
                    }
                } else if session.restoring {
                    VStack(spacing: 14) {
                        RaulsLoader(size: 46, glass: true)
                        Text("Otwieranie profilu…").font(.subheadline).foregroundStyle(Color.textSecondary)
                    }
                } else if session.needsProfile {
                    CompleteProfileView()
                } else {
                    AuthView()
                }
            }
            .accessibilityHidden(launching)
            .overlay {
                if launching {
                    LaunchMark().transition(.opacity.combined(with: .scale(scale: 1.05)))
                }
            }
            #if DEBUG
            .task { await ScreenTour.signIn(session) }
            #endif
            .task {
                // Run once per cold launch. Auth callbacks never reset this clock.
                do {
                    try await Task.sleep(for: .milliseconds(2600))
                    for _ in 0..<20 {
                        if !session.restoring && session.store?.loading != true { break }
                        try await Task.sleep(for: .milliseconds(100))
                    }
                    try Task.checkCancellation()
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.34)) { launching = false }
                } catch { return }
            }
            .preferredColorScheme(Appearance(rawValue: appearance)?.scheme)
            .environmentObject(session)
            .tint(Color.brand)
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

    @ViewBuilder private var content: some View {
        #if DEBUG
        if let name = ScreenTour.screen, TourPage.covers(name) { TourPage(name: name).measuresRail() } else { FeedView() }
        #else
        FeedView()
        #endif
    }

    var body: some View {
        content
            .id(store.viewer)
            .environmentObject(store)
    }
}
