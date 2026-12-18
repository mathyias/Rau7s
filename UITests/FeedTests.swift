import XCTest

/// Runs against the real Firebase project with a dedicated test account. The credentials come from
/// the TEST_RUNNER_UITEST_EMAIL and TEST_RUNNER_UITEST_PASSWORD environment variables (CI secrets
/// UITEST_EMAIL and UITEST_PASSWORD). Without them the tests are skipped.
final class FeedTests: XCTestCase {
    @MainActor
    private func capture(_ name: String) {
        let shot = XCTAttachment(data: XCUIScreen.main.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    private func launchSignedIn() throws -> XCUIApplication {
        let environment = ProcessInfo.processInfo.environment
        guard let email = environment["UITEST_EMAIL"], let password = environment["UITEST_PASSWORD"],
              !email.isEmpty, !password.isEmpty else {
            throw XCTSkip("UITEST_EMAIL and UITEST_PASSWORD are not set")
        }
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = .portrait
        // The app follows the system language, and these tests look labels up by their Polish text.
        app.launchArguments += ["-AppleLanguages", "(pl)", "-AppleLocale", "pl_PL"]
        app.launch()
        let signIn = app.buttons["Zaloguj się"].firstMatch
        XCTAssertTrue(signIn.waitForExistence(timeout: 30))
        signIn.tap()
        let address = app.textFields["Adres e-mail"]
        XCTAssertTrue(address.waitForExistence(timeout: 10))
        address.tap()
        address.typeText(email)
        let secret = app.secureTextFields["Hasło"]
        XCTAssertTrue(secret.waitForExistence(timeout: 10))
        secret.tap()
        secret.typeText(password + "\n")
        XCTAssertTrue(tab(app, "Feed").waitForExistence(timeout: 45), "Sign-in did not reach the feed")
        return app
    }

    /// The native tab bar (or the sidebar the system shows instead of it).
    private func tab(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        let bar = app.tabBars.buttons[name]
        return bar.exists ? bar : app.buttons[name].firstMatch
    }

    @MainActor
    func testShellAndCamera() throws {
        continueAfterFailure = false
        let app = try launchSignedIn()
        let bar = tab(app, "Feed")
        let create = tab(app, "Utwórz")
        XCTAssertTrue(create.waitForExistence(timeout: 10))
        capture("Shell")
        print("Shell", app.frame, "Home", bar.frame, "Camera", create.frame)
        // The bar is either a bottom row or a side column. Either way it stays inside the window.
        XCTAssertTrue(app.frame.contains(bar.frame), "Navigation leaves the screen: \(bar.frame) in \(app.frame)")
        XCTAssertTrue(app.frame.contains(create.frame))
        XCTAssertTrue(create.isHittable)
        create.tap()
        let close = app.buttons["Zamknij aparat"]
        XCTAssertTrue(close.waitForExistence(timeout: 15))
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 10))
    }

    @MainActor
    func testPostPageStaysInsideSafeAreas() throws {
        continueAfterFailure = false
        let app = try launchSignedIn()
        let bar = tab(app, "Feed")
        let photos = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'photo-'"))
        guard photos.firstMatch.waitForExistence(timeout: 20) else {
            capture("EmptyFeed")
            throw XCTSkip("The test account has no posts to check")
        }
        let photo = photos.firstMatch
        XCTAssertTrue(photo.isHittable)
        let viewport = app.frame
        capture("Post")
        print("Post", photo.frame, "Viewport", viewport, "Bar", bar.frame)
        XCTAssertGreaterThan(photo.frame.width, viewport.width * 0.4)
        XCTAssertLessThanOrEqual(photo.frame.maxY, viewport.maxY)
        // Side column: the photo never runs under it. Bottom row: it ends above the bar.
        if bar.frame.midX > viewport.width * 0.8 {
            XCTAssertLessThanOrEqual(photo.frame.maxX, bar.frame.minX)
        } else {
            XCTAssertLessThanOrEqual(photo.frame.maxY, bar.frame.minY + 1)
        }
        // Friends of the author also get the film strip. Check it only when it is there.
        let strip = app.buttons["Klatka −2"].firstMatch
        if strip.waitForExistence(timeout: 5) {
            capture("Film")
            XCTAssertTrue(viewport.contains(strip.frame))
            XCTAssertTrue(app.buttons["Klatka 0"].exists)
        }
    }
}
