import SwiftUI

@main
@MainActor
struct TrendyApp: App {
    @UIApplicationDelegateAdaptor(PushAppDelegate.self) private var pushDelegate
    @StateObject private var session = AppSession()

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var launching = true
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system.rawValue

    /// What belongs on the screen now: the app, or a page on the way to it.
    @ViewBuilder private var root: some View {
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
                TrendyLoader(size: 46, glass: true)
                Text("Otwieranie profilu…").font(.subheadline).foregroundStyle(Color.textSecondary)
            }
        } else if session.needsProfile {
            SetupView()
        } else {
            AuthView()
        }
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                Color.canvas.ignoresSafeArea()
                #if DEBUG
                if ScreenTour.screen?.hasPrefix("auth") == true { AuthView() }
                else if ScreenTour.screen?.hasPrefix("setup") == true { SetupView() }
                else { root }
                #else
                root
                #endif
            }
            .modifier(SoftEdge())
            // Folded or unfolded: the app delegate is asked again which way up the app may stand.
            .onGeometryChange(for: Bool.self) { min($0.size.width, $0.size.height) >= 540 } action: { _ in
                for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                    for window in scene.windows { window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
                }
            }
            .accessibilityHidden(launching || session.entering)
            .overlay {
                if launching {
                    LaunchMark().transition(.opacity.combined(with: .scale(scale: 1.05)))
                } else if session.entering {
                    OpeningMark {
                        // The T has already played; the feed may still be on its way.
                        for _ in 0..<30 where session.store?.loading == true { try? await Task.sleep(for: .milliseconds(100)) }
                        #if DEBUG
                        if ScreenTour.screen == "opening" { return }
                        #endif
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.4)) { session.entering = false }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 1.05)))
                } else if session.leaving {
                    ClosingMark {
                        // Without the net the last goodbyes to the server take a moment; the T waits for them.
                        while !session.left, session.leaving { try? await Task.sleep(for: .milliseconds(100)) }
                        #if DEBUG
                        if ScreenTour.screen == "closing" { return }
                        #endif
                        withAnimation(.easeInOut(duration: 0.4)) { session.leaving = false }
                    }
                    .transition(.opacity)
                }
            }
            #if DEBUG
            .task {
                await ScreenTour.signIn(session)
                if ScreenTour.screen == "closing" { session.leaving = true }
                if ScreenTour.screen == "opening" { session.entering = true }
                await ScreenTour.move()
            }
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
            .onOpenURL { url in if let link = AppLink(url) { PushCenter.shared.link = link } }
            .preferredColorScheme(Appearance(rawValue: appearance)?.scheme)
            .environmentObject(session)
            .tint(Color.brand)
            .notice("Nie udało się otworzyć konta", $session.problem)
        }
    }
}

private struct SignedInView: View {
    @ObservedObject var store: SocialStore
    @Environment(\.scenePhase) private var scene

    @ViewBuilder private var content: some View {
        #if DEBUG
        if let name = ScreenTour.screen, TourPage.covers(name) { TourPage(name: name).measuresRail() } else { FeedView() }
        #else
        FeedView()
        #endif
    }

    var body: some View {
        content
            .savesToPhone()
            .id(store.viewer)
            .onChange(of: scene, initial: true) { _, now in DayClock.shared.run(now == .active ? store.viewer.id : nil) }
            .onDisappear { DayClock.shared.run(nil) }
            .environmentObject(store)
    }
}
