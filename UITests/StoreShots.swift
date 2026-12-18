import XCTest

/// Takes the pictures of the real app that the website uses. Needs the same test account as FeedTests.
/// Each picture is attached under the name "<screen>-<language>", for example "feed-en".
final class StoreShots: XCTestCase {
    private struct Words {
        let signIn, address, password, feed, explore, create, messages, profile, closeCamera: String
    }

    private let words: [String: Words] = [
        "pl": Words(signIn: "Zaloguj się", address: "Adres e-mail", password: "Hasło", feed: "Feed", explore: "Odkrywaj",
                    create: "Utwórz", messages: "Wiadomości", profile: "Profil", closeCamera: "Zamknij aparat"),
        "en": Words(signIn: "Sign in", address: "Email address", password: "Password", feed: "Feed", explore: "Explore",
                    create: "Create", messages: "Messages", profile: "Profile", closeCamera: "Close camera"),
    ]

    @MainActor
    private func capture(_ name: String) {
        let shot = XCTAttachment(data: XCUIScreen.main.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func tab(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        let bar = app.tabBars.buttons[name]
        return bar.exists ? bar : app.buttons[name].firstMatch
    }

    @MainActor
    private func launch(_ language: String, _ w: Words) throws -> XCUIApplication {
        let environment = ProcessInfo.processInfo.environment
        guard let email = environment["UITEST_EMAIL"], let password = environment["UITEST_PASSWORD"],
              !email.isEmpty, !password.isEmpty else {
            throw XCTSkip("UITEST_EMAIL and UITEST_PASSWORD are not set")
        }
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments += ["-AppleLanguages", "(\(language))", "-AppleLocale", language == "pl" ? "pl_PL" : "en_US"]
        app.launch()
        if tab(app, w.feed).waitForExistence(timeout: 12) { return app }
        let signIn = app.buttons[w.signIn].firstMatch
        XCTAssertTrue(signIn.waitForExistence(timeout: 30))
        signIn.tap()
        let address = app.textFields[w.address]
        XCTAssertTrue(address.waitForExistence(timeout: 10))
        address.tap()
        address.typeText(email)
        let secret = app.secureTextFields[w.password]
        XCTAssertTrue(secret.waitForExistence(timeout: 10))
        secret.tap()
        secret.typeText(password + "\n")
        XCTAssertTrue(tab(app, w.feed).waitForExistence(timeout: 45), "Sign-in did not reach the feed")
        return app
    }

    @MainActor
    func testStoreShots() throws {
        continueAfterFailure = true
        for language in ["pl", "en"] {
            guard let w = words[language] else { continue }
            let app = try launch(language, w)
            // Feed: wait until a photo is on screen and loaded.
            let photos = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'photo-'"))
            _ = photos.firstMatch.waitForExistence(timeout: 25)
            sleep(5)
            capture("feed-\(language)")
            // Comments of the photo on screen.
            let comments = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Komentarze' OR label BEGINSWITH 'Comments'")).firstMatch
            if comments.waitForExistence(timeout: 5) {
                comments.tap()
                sleep(3)
                capture("comments-\(language)")
                let back = app.navigationBars.buttons.firstMatch
                if back.exists { back.tap() }
            }
            tab(app, w.explore).tap()
            sleep(4)
            capture("explore-\(language)")
            tab(app, w.messages).tap()
            sleep(3)
            capture("messages-\(language)")
            tab(app, w.profile).tap()
            sleep(4)
            capture("profile-\(language)")
            // The camera shows the sample shot on the simulator.
            tab(app, w.create).tap()
            let close = app.buttons[w.closeCamera]
            if close.waitForExistence(timeout: 15) {
                sleep(3)
                capture("camera-\(language)")
                close.tap()
            }
            app.terminate()
        }
    }
}
