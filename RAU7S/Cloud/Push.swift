import SwiftUI
import UIKit
import UserNotifications
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import FirebaseMessaging

/// Where a tapped notification should lead. The Cloud Functions put these three ids in every push message.
struct PushTarget: Equatable, Sendable {
    let type: String
    let from: String?
    let thread: String?
    let post: String?

    init(_ info: [AnyHashable: Any]) {
        type = info["type"] as? String ?? ""
        from = info["from"] as? String
        thread = info["thread"] as? String
        post = info["post"] as? String
    }
}

/// Permission, device token and the tap target. The token lives in users/{uid}/devices/{token}, which is where
/// the Cloud Functions look when they send a message.
@MainActor
final class PushCenter: ObservableObject {
    static let shared = PushCenter()

    @Published var target: PushTarget?
    @Published private(set) var status = UNAuthorizationStatus.notDetermined
    weak var messagingDelegate: MessagingDelegate?
    /// The person whose conversation is on screen: their messages need no banner over it.
    var openChat: String?
    private var token: String?

    var allowed: Bool {
        status == .authorized || status == .provisional || status == .ephemeral
    }

    func refresh() async {
        status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// Called once a person is signed in. Registers the device when notifications are already allowed.
    func start() async {
        guard FirebaseApp.app() != nil else { return }
        FirebaseMessaging.Messaging.messaging().delegate = messagingDelegate
        await refresh()
        await scheduleMoments()
        guard allowed else { return }
        UIApplication.shared.registerForRemoteNotifications()
        if let known = token { await save(token: known) }
        else if let fetched = try? await FirebaseMessaging.Messaging.messaging().token() { await save(token: fetched) }
    }

    static let momentKey = "momentReminders"
    var momentsWanted: Bool { UserDefaults.standard.object(forKey: Self.momentKey) as? Bool ?? true }

    /// The phone reminds of the moment of the day by itself: the next three weeks are put in, anew on every launch.
    func scheduleMoments() async {
        let center = UNUserNotificationCenter.current()
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("moment-") }
        center.removePendingNotificationRequests(withIdentifiers: old)
        guard allowed, momentsWanted, Auth.auth().currentUser != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Moment dnia")
        content.body = String(localized: "Pokaż znajomym, co robisz właśnie teraz. Masz dwie godziny.")
        content.sound = .default
        content.userInfo = ["type": "moment"]
        let now = Date()
        for date in DailyMoment.upcoming(after: now, count: 21) {
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSince(now)), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: "moment-\(DailyMoment.key(for: date))",
                                                        content: content, trigger: trigger))
        }
    }

    /// Shows the system permission prompt, then registers.
    func enable() async {
        _ = try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .badge, .sound])
        await start()
    }

    func save(token: String) async {
        self.token = token
        guard let uid = Auth.auth().currentUser?.uid else { return }
        let ref = Firestore.firestore().document("users/\(uid)/devices/\(token)")
        do {
            // The language picks the language of push messages, so it is refreshed on every launch.
            let language = String((Locale.preferredLanguages.first ?? "en").prefix(2))
            if try await ref.getDocument().exists {
                try await ref.updateData(["lang": language])
                return
            }
            try await ref.setData(["created": FieldValue.serverTimestamp(), "lang": language])
        } catch {}
    }

    /// Before signing out: this device must stop receiving the account's notifications.
    func forget() async {
        guard FirebaseApp.app() != nil else { return }
        let center = UNUserNotificationCenter.current()
        let moments = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("moment-") }
        center.removePendingNotificationRequests(withIdentifiers: moments)
        var current = token
        if current == nil { current = try? await FirebaseMessaging.Messaging.messaging().token() }
        if let uid = Auth.auth().currentUser?.uid, let current {
            try? await Firestore.firestore().document("users/\(uid)/devices/\(current)").delete()
        }
        try? await FirebaseMessaging.Messaging.messaging().deleteToken()
        token = nil
    }

    func setBadge(_ count: Int) {
        guard allowed else { return }
        Task { try? await UNUserNotificationCenter.current().setBadgeCount(count) }
    }
}

final class PushAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, MessagingDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        PushCenter.shared.messagingDelegate = self
        return true
    }

    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        // Automatic swizzling is off in Info.plist, so the system token is handed to Firebase here.
        guard FirebaseApp.app() != nil else { return }
        FirebaseMessaging.Messaging.messaging().apnsToken = deviceToken
    }

    func messaging(_ messaging: FirebaseMessaging.Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let fcmToken else { return }
        Task { @MainActor in await PushCenter.shared.save(token: fcmToken) }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let target = PushTarget(notification.request.content.userInfo)
        let reading = await MainActor.run { PushCenter.shared.openChat }
        if target.type == "message", let from = target.from, from == reading { return [] }
        return [.banner, .list, .sound, .badge]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        let target = PushTarget(response.notification.request.content.userInfo)
        await MainActor.run { PushCenter.shared.target = target }
    }
}
