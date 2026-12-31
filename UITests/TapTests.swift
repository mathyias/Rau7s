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

    /// A menu opens at its button, and what it holds leads on.
    @MainActor
    func testMenuOfAPost() throws {
        let app = try open("post")
        let menu = app.buttons["Opcje posta"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 90))
        sleep(3)
        menu.tap()
        let report = app.buttons["Zgłoś post"].firstMatch
        XCTAssertTrue(report.waitForExistence(timeout: 5))
        report.tap()
        XCTAssertTrue(app.buttons["Spam"].firstMatch.waitForExistence(timeout: 5))
    }

    /// What cannot be undone still asks in a window, after the menu has gone.
    @MainActor
    func testMenuLeadsToAQuestion() throws {
        let app = try open("chat")
        let menu = app.buttons["Opcje rozmowy"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 90))
        sleep(3)
        menu.tap()
        let delete = app.buttons["Usuń rozmowę"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        let no = app.buttons["Anuluj"].firstMatch
        XCTAssertTrue(no.waitForExistence(timeout: 5))
        no.tap()
    }

    /// The Drop stands still for as long as its menu is open.
    @MainActor
    func testMenuOfADropPausesIt() throws {
        let app = try open("drop")
        let flag = app.buttons["Zgłoś Drop"].firstMatch
        XCTAssertTrue(flag.waitForExistence(timeout: 90))
        flag.tap()
        let spam = app.buttons["Spam"].firstMatch
        XCTAssertTrue(spam.waitForExistence(timeout: 5))
        sleep(20)
        XCTAssertTrue(spam.exists, "The Drop went on under its menu")
    }

    /// The feed goes one page at a time, down and back up, and stays where it was left. `aside`: every trend is moved on
    /// to a further contender before it is left.
    @MainActor
    private func feedGoesBothWays(_ screen: String, aside: Bool = false, lean: Double = 0, speeds: [XCUIGestureVelocity] = [.default]) throws {
        executionTimeAllowance = 600
        let app = try open(screen)
        let report = app.staticTexts["scroll-report"].firstMatch
        XCTAssertTrue(report.waitForExistence(timeout: 90))
        XCTAssertTrue(app.buttons["Opcje posta"].firstMatch.waitForExistence(timeout: 60))
        sleep(4)
        func place() -> Double { Double(report.label.split(separator: " ").first ?? "") ?? -1 }
        func drag(_ from: CGVector, _ to: CGVector, _ speed: XCUIGestureVelocity) {
            let page = app.windows.firstMatch
            page.coordinate(withNormalizedOffset: from)
                .press(forDuration: 0.02, thenDragTo: page.coordinate(withNormalizedOffset: to), withVelocity: speed, thenHoldForDuration: 0)
        }
        var wrong = 0
        for speed in speeds {
            for step in [1, 1, 1, 1, 1, -1, -1, -1, -1, -1] as [Double] {
                if aside, step > 0 {
                    for _ in 0..<2 { drag(CGVector(dx: 0.26, dy: 0.4), CGVector(dx: 0.03, dy: 0.4), .fast); usleep(500_000) }
                }
                let before = place()
                // Slowly the finger has to carry it over the half of a page.
                let near = CGVector(dx: 0.2, dy: speed == .slow ? 0.12 : 0.3), far = CGVector(dx: 0.2, dy: speed == .slow ? 0.82 : 0.68)
                // A thumb goes in a bow and not straight: `lean` is how much it goes aside for every point it goes up or down.
                let page = app.windows.firstMatch.frame, side = lean * (far.dy - near.dy) * page.height / page.width
                let left = CGVector(dx: 0.05, dy: 0), right = CGVector(dx: 0.05 + side, dy: 0)
                func at(_ point: CGVector, _ x: CGVector) -> CGVector { lean == 0 ? point : CGVector(dx: x.dx, dy: point.dy) }
                if step > 0 { drag(at(far, right), at(near, left), speed) } else { drag(at(near, left), at(far, right), speed) }
                sleep(2)
                let after = place()
                let good = abs(after - before - step) < 0.05
                if !good { wrong += 1 }
                print("SCROLL \(screen) \(aside ? "aside" : "") lean \(lean) \(speed.rawValue) \(step > 0 ? "down" : "up") \(before) -> \(after) \(good ? "ok" : "WRONG") | \(report.label)")
            }
        }
        XCTAssertEqual(wrong, 0, "The feed did not go where it was pulled")
    }

    /// On the way back up the name of the feed comes over the pictures, and the song of the post makes room for it.
    @MainActor
    func testNameOfTheFeedComesBack() throws {
        let app = try open("scroll")
        XCTAssertTrue(app.staticTexts["scroll-report"].firstMatch.waitForExistence(timeout: 90))
        XCTAssertTrue(app.buttons["Opcje posta"].firstMatch.waitForExistence(timeout: 60))
        sleep(4)
        let page = app.windows.firstMatch, name = app.buttons.matching(identifier: "Feed: Dla Ciebie")
        func pull(_ from: Double, _ to: Double) {
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: from))
                .press(forDuration: 0.02, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: to)), withVelocity: .default, thenHoldForDuration: 0)
            sleep(2)
        }
        func shown() -> CGRect? {
            name.allElementsBoundByIndex.map(\.frame).first { !$0.isEmpty && $0.minY >= -4 && $0.maxY < page.frame.midY }
        }
        for _ in 0..<5 { pull(0.68, 0.3) }
        XCTAssertNil(shown(), "The name stands over the pictures on the way down")
        var songs = 0
        for _ in 0..<4 {
            pull(0.3, 0.68)
            guard let place = shown() else { XCTFail("The name has not come back"); continue }
            for chip in app.buttons.matching(NSPredicate(format: "label IN %@", ["Odtwórz muzykę", "Zatrzymaj muzykę"])).allElementsBoundByIndex.map(\.frame)
            where !chip.isEmpty && chip.minY >= 0 && chip.maxY < page.frame.midY {
                songs += 1
                print("SCROLL name \(place) song \(chip)")
                XCTAssertFalse(chip.intersects(place.insetBy(dx: 0, dy: 4)), "The name lies on the song")
            }
        }
        print("SCROLL songs met \(songs)")
    }

    @MainActor func testFeedGoesBothWays() throws { try feedGoesBothWays("scroll", speeds: [.default, .slow]) }
    @MainActor func testFeedWithTrendsMovedAside() throws { try feedGoesBothWays("scroll", aside: true) }
    @MainActor func testFeedUnderALeaningThumb() throws { try feedGoesBothWays("scroll", lean: 0.7) }
    @MainActor func testFeedUnderAThumbInABow() throws { try feedGoesBothWays("scroll", lean: 1.1) }
    @MainActor func testFeedWithTrendsOpenedFurtherDown() throws { try feedGoesBothWays("scroll-chance") }
}
