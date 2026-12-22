#if DEBUG
import FirebaseAuth
import SwiftUI

/// Opens one screen straight after the launch, for the pictures that tools/screens.sh takes in the simulator.
/// Debug builds only: the app in TestFlight has none of this.
enum ScreenTour {
    private static let environment = ProcessInfo.processInfo.environment
    static var screen: String? { environment["TOUR_SCREEN"] }

    /// Signs the test account in when the script gives one and nobody is signed in yet.
    @MainActor static func signIn(_ session: AppSession) async {
        guard screen != nil, let email = environment["TOUR_EMAIL"], let password = environment["TOUR_PASSWORD"] else { return }
        try? await Task.sleep(for: .seconds(1.5))
        guard Auth.auth().currentUser == nil else { return }
        do { try await session.signIn(email: email, password: password) }
        catch { print("TOUR sign-in failed: \(error.localizedDescription)") }
    }
}

/// The screens that no route leads to are shown on their own.
struct TourPage: View {
    let name: String

    @ViewBuilder var body: some View {
        switch name {
        case "settings": NavigationStack { SettingsView() }
        case "notifications": NavigationStack { NotificationsView() }
        default: EmptyView()
        }
    }

    static func covers(_ name: String?) -> Bool { name == "settings" || name == "notifications" }
}
#endif
