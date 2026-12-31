import XCTest

/// What pictures cannot show: that a tap goes where it should. The debug build signs the test account in and opens the
/// screen by itself (Trendy/ScreenTour.swift). The credentials come from TEST_RUNNER_UITEST_EMAIL and
/// TEST_RUNNER_UITEST_PASSWORD; without them the tests are skipped. Nothing here posts, likes or invites.
final class TapTests: XCTestCase {
    @MainActor
    private func open(_ screen: String) throws -> XCUIApplication {
        let environment = ProcessInfo.processInfo.environment
        guard let email = environment["UITEST_EMAIL"], let password = environment["UITEST_PASSWORD"],
              !email.isEmpty, !password.isEmpty else {
            throw XCTSkip("UITEST_EMAIL and UITEST_PASSWORD are not set")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(pl)", "-AppleLocale", "pl_PL", "-pushAsked", "YES"]
        app.launchEnvironment = ["TOUR_SCREEN": screen, "TOUR_EMAIL": email, "TOUR_PASSWORD": password]
        app.launch()
        return app
    }

    @MainActor
    private func tagOpens(on screen: String) throws {
        let app = try open(screen)
        // Every caption of these screens is long and has this tag near its beginning.
        let tag = app.links["roadtrip"].firstMatch
        XCTAssertTrue(tag.waitForExistence(timeout: 90), "No tag on \(screen)")
        sleep(3)
        print("tag at", tag.frame, "hittable", tag.isHittable)
        tag.tap()
        XCTAssertTrue(app.staticTexts["Znacznik"].waitForExistence(timeout: 10), "The tag on \(screen) went nowhere")
    }

    @MainActor func testTagOfAPost() throws { try tagOpens(on: "caption-long") }
    @MainActor func testTagInATrend() throws { try tagOpens(on: "trend-caption-long") }

    @MainActor
    func testLongCaptionOpens() throws {
        let app = try open("caption-long")
        let more = app.buttons.matching(NSPredicate(format: "label CONTAINS 'więcej'")).firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 90))
        sleep(3)
        more.tap()
        XCTAssertTrue(app.buttons["mniej"].firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testFeedListOpensAndCloses() throws {
        let app = try open("feed")
        let picker = app.buttons["Feed: Dla Ciebie"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 90))
        sleep(3)
        picker.tap()
        let friends = app.buttons["Znajomi"].firstMatch
        XCTAssertTrue(friends.waitForExistence(timeout: 5))
        friends.tap()
        XCTAssertTrue(app.buttons["Feed: Znajomi"].firstMatch.waitForExistence(timeout: 5))
    }
}
