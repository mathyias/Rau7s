import FirebaseAuth
import FirebaseStorage
import SwiftUI
import UIKit

/// What an account asks the server for (functions/account.js): the sign that stands in our mail (MailSign), the devices it was opened
/// on, a new password. It goes by our own domain, which is what tells the server the country a sign-in comes from.
@MainActor
enum AccountServer {
    struct Code: Decodable, Equatable {
        let code: String
        /// Whether mail with the sign goes out already. Until then the plain messages of Firebase do.
        let on: Bool
    }
    struct Login: Decodable, Identifiable, Equatable {
        let id: String, model: String, system: String
        let country: String?
        /// Milliseconds since 1970, as the server says them.
        let last: Double
        var date: Date { Date(timeIntervalSince1970: last / 1000) }
        var place: String? { country.flatMap { Locale.current.localizedString(forRegionCode: $0) } }
    }
    /// Asking for the sign of a checked account (functions/verify.js).
    struct Verification: Decodable, Equatable {
        /// Requests are taken, and only with Trendy+.
        let open: Bool, paid: Bool
        /// new, open (waits for us), approved or refused.
        let status: String
        /// The code that shows a page belongs to the person.
        let proof: String
        let note: String?
        let plus: Bool, badge: Bool
        /// What an account must have before it is looked at: age, profile, posts, clean, key.
        struct Need: Decodable, Equatable, Identifiable { let id: String, ok: Bool }
        let needs: [Need]
        /// After a refusal: when it can be asked for again, in milliseconds since 1970.
        let again: Double?
        var ready: Bool { needs.allSatisfy(\.ok) }
        #if DEBUG
        static func sample(ready: Bool) -> Verification {
            Verification(open: true, paid: true, status: "new", proof: "TRENDY-K7QH3M", note: nil, plus: true, badge: false,
                         needs: ["age", "profile", "posts", "clean", "key"].map { Need(id: $0, ok: ready || $0 == "profile" || $0 == "clean") }, again: nil)
        }
        #endif
    }
    private struct Answer<Value: Decodable>: Decodable { let result: Value }
    private struct Logins: Decodable { let items: [Login] }
    private struct Sent: Decodable { let sent: Bool, on: Bool? }
    private struct Done: Decodable {}

    private static var trouble: CloudFailure { CloudFailure(String(localized: "Nie udało się połączyć. Sprawdź dostęp do internetu.")) }

    /// This installation, so that the server can tell a new device from a known one.
    private static var device: String {
        if let known = UserDefaults.standard.string(forKey: "installation") { return known }
        let made = UUID().uuidString
        UserDefaults.standard.set(made, forKey: "installation")
        return made
    }
    private static var language: String { Bundle.main.preferredLocalizations.first ?? "en" }

    /// Said each time somebody's account is opened here. A device not seen before is told to them everywhere else.
    static func opened() async {
        _ = try? await call("signedIn", [
            "device": device, "model": UIDevice.current.model, "system": "iOS " + UIDevice.current.systemVersion,
            "lang": language, "zone": TimeZone.current.identifier, "token": PushCenter.shared.token ?? ""]) as Done
    }

    static func code() async throws -> Code { try await call("code", ["lang": language]) }

    static func logins() async throws -> [Login] {
        let found: Logins = try await call("logins")
        return found.items
    }

    static func verification() async throws -> Verification { try await call("verification") }
    /// `live` is a photo taken just now with the code in hand. Only the back office sees it, until it has decided.
    static func askForBadge(kind: String, link: String, second: String, about: String, live: Data?) async throws -> Verification {
        if let live {
            guard let uid = Auth.auth().currentUser?.uid else { throw trouble }
            let kind = StorageMetadata()
            kind.contentType = "image/jpeg"
            _ = try await Storage.storage().reference(withPath: "verify/\(uid)/live.jpg").putDataAsync(live, metadata: kind)
        }
        return try await call("verifyApply", ["kind": kind, "link": link, "second": second, "about": about])
    }
    /// Shows the server what the App Store signed. It knows by itself what is bought and until when.
    static func bought(_ receipt: String) async throws -> Verification { try await call("verifyPay", ["receipt": receipt]) }

    static func forgetOthers() async throws { let _: Done = try await call("forgetOthers", ["device": device]) }

    /// False when the message has to go out by Firebase instead.
    static func reset(email: String) async throws -> Bool { try sent(try? await call("reset", ["email": email])) }
    static func change(email: String) async throws -> Bool { try sent(try? await call("changeEmail", ["email": email])) }

    private static func sent(_ answer: Sent?) throws -> Bool {
        guard let answer else { return false }
        // Mail without the sign would look like somebody else's, so it is not sent the other way.
        if !answer.sent, answer.on == true { throw CloudFailure(String(localized: "Nie wysłaliśmy maila. Spróbuj ponownie za chwilę.")) }
        return answer.sent
    }

    private static func call<Value: Decodable>(_ action: String, _ more: [String: Any] = [:]) async throws -> Value {
        guard let url = URL(string: "https://whostrendy.com/account") else { throw trouble }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let user = Auth.auth().currentUser {
            request.setValue("Bearer \(try await user.getIDToken())", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: ["data": more.merging(["action": action]) { $1 }])
        let (data, answer) = try await URLSession.shared.data(for: request)
        guard (answer as? HTTPURLResponse)?.statusCode == 200 else { throw trouble }
        return try JSONDecoder().decode(Answer<Value>.self, from: data).result
    }
}
