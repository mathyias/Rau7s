import XCTest

/// What pictures cannot show: that a tap goes where it should. The debug build signs the test account in and opens the
/// screen by itself (Trendy/ScreenTour.swift). The credentials come from TEST_RUNNER_UITEST_EMAIL and
/// TEST_RUNNER_UITEST_PASSWORD; without them the tests are skipped. Nothing here posts or invites, and a heart
/// that is given is taken away again.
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
        let tags = app.links.matching(identifier: "roadtrip")
        XCTAssertTrue(tags.firstMatch.waitForExistence(timeout: 90), "No tag on \(screen)")
        sleep(6)
        // The next post is there already, under the edge of the screen.
        let window = app.windows.firstMatch.frame
        guard let tag = tags.allElementsBoundByIndex.first(where: { window.contains($0.frame) }) else {
            XCTFail("No tag in sight on \(screen)")
            return
        }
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

    /// One tap opens the picture alone, and the way back leads to the feed.
    @MainActor
    func testTapOpensThePicture() throws {
        let app = try open("post")
        XCTAssertTrue(app.buttons["Opcje posta"].firstMatch.waitForExistence(timeout: 90))
        sleep(5)
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.4)).tap()
        let pictures = app.descendants(matching: .any).matching(identifier: "full-picture")
        XCTAssertTrue(pictures.firstMatch.waitForExistence(timeout: 8), "A tap does not open the picture")
        sleep(2)
        let first = pictures.firstMatch.label
        app.swipeUp()
        sleep(2)
        let window = app.windows.firstMatch.frame
        let now = pictures.allElementsBoundByIndex.first { $0.frame.midY > window.minY && $0.frame.midY < window.maxY }
        print("SHOW \(first) -> \(now?.label ?? "nothing") \(now?.frame ?? .zero)")
        XCTAssertNotNil(now)
        // The comments open over it, and the menu leads to a report.
        let onScreen = { (name: String) in app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name))
            .allElementsBoundByIndex.last { $0.isHittable } }
        try XCTUnwrap(onScreen("Opcje posta"), "No menu").tap()
        XCTAssertTrue(app.buttons["Zgłoś post"].firstMatch.waitForExistence(timeout: 5))
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.1)).tap()
        sleep(1)
        try XCTUnwrap(onScreen("Komentarze,"), "No comments").tap()
        let close = app.buttons["Zamknij"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        sleep(1)
        close.tap()
        sleep(2)
        app.buttons["Wstecz"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Opcje posta"].firstMatch.waitForExistence(timeout: 5))
    }

    /// The settings lead to what was done here, and each part of it opens.
    @MainActor
    func testActivityOpens() throws {
        let app = try open("activity-watched")
        let back = app.buttons["Wstecz"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 90))
        sleep(4)
        back.tap()
        let comments = app.staticTexts["Twoje komentarze"].firstMatch
        XCTAssertTrue(comments.waitForExistence(timeout: 8), "The way back does not lead to the activity")
        sleep(1)
        comments.tap()
        sleep(3)
        XCTAssertFalse(app.staticTexts["Polubione posty"].firstMatch.isHittable, "The comments do not open")
    }

    /// Two quick taps give a heart, which is taken away again here.
    @MainActor
    func testTwoTapsAreAHeart() throws {
        let app = try open("post")
        XCTAssertTrue(app.buttons["Opcje posta"].firstMatch.waitForExistence(timeout: 90))
        sleep(5)
        let liked = app.buttons["Cofnij polubienie"].firstMatch
        if liked.exists, liked.isHittable { liked.tap(); sleep(3) }
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.4)).doubleTap()
        XCTAssertTrue(liked.waitForExistence(timeout: 8), "Two taps give no heart")
        XCTAssertFalse(app.descendants(matching: .any)["full-picture"].exists, "Two taps open the picture as well")
        liked.tap()
        XCTAssertTrue(app.buttons["Polub"].firstMatch.waitForExistence(timeout: 8))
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

    /// The feed goes as far as the finger does, down and back up, and stays where it was let go. `aside`: every trend is
    /// moved on to a further contender before it is left. `lean`: a thumb goes in a bow and not straight; how much it goes
    /// aside for every point it goes up or down. `flick`: let go in movement it runs on the same way, and never back.
    @MainActor
    private func feedGoesBothWays(_ screen: String, aside: Bool = false, lean: Double = 0, flick: Bool = false) throws {
        executionTimeAllowance = 600
        let app = try open(screen)
        let report = app.staticTexts["scroll-report"].firstMatch
        XCTAssertTrue(report.waitForExistence(timeout: 90))
        XCTAssertTrue(app.buttons["Opcje posta"].firstMatch.waitForExistence(timeout: 60))
        // The posts are still coming in; a finger that meets a busy app is noticed late.
        sleep(10)
        let window = app.windows.firstMatch
        func place() -> Double { Double(report.label.split(separator: " ").first ?? "") ?? -1 }
        func drag(_ from: CGVector, _ to: CGVector, _ speed: XCUIGestureVelocity, hold: Double) {
            window.coordinate(withNormalizedOffset: from)
                .press(forDuration: 0.02, thenDragTo: window.coordinate(withNormalizedOffset: to), withVelocity: speed, thenHoldForDuration: hold)
        }
        var wrong = 0, asides = 0
        for (turn, step) in ([1, 1, 1, 1, 1, 1, -1, -1, -1, -1, -1, -1] as [Double]).enumerated() {
            if aside, step > 0 {
                // On the picture of a trend, which stands over its ladder. On the comments a finger is a tap.
                let ladder = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pokaż post'")).allElementsBoundByIndex.map(\.frame)
                    .first { !$0.isEmpty && $0.minY > 280 && $0.minY < window.frame.height + 60 }
                if let ladder {
                    let y = (ladder.minY - 190) / window.frame.height
                    for _ in 0..<2 { drag(CGVector(dx: 0.26, dy: y), CGVector(dx: 0.03, dy: y), .fast, hold: 0); usleep(500_000) }
                    asides += 1
                }
            }
            let before = place()
            // Not always equally far. Slowly, so that nothing runs on after the finger.
            let near = 0.3, far = turn % 2 == 0 ? 0.68 : 0.55
            let side = lean * (far - near) * window.frame.height / window.frame.width
            let left = CGVector(dx: lean == 0 ? 0.2 : 0.05, dy: near), right = CGVector(dx: lean == 0 ? 0.2 : 0.05 + side, dy: far)
            if step > 0 { drag(right, left, flick ? .default : .slow, hold: flick ? 0 : 1) } else { drag(left, right, flick ? .default : .slow, hold: flick ? 0 : 1) }
            sleep(2)
            let after = place(), way = (after - before) * step, finger = (far - near) * window.frame.height
            // At its start the feed goes no further.
            let ended = step < 0 && after <= 1
            let good = flick ? ended || way > finger - 30 : ended || abs(way - finger) < 30
            if !good { wrong += 1 }
            print("SCROLL \(screen) \(aside ? "aside" : "") lean \(lean) \(step > 0 ? "down" : "up") finger \(Int(finger)) \(before) -> \(after) \(good ? "ok" : "WRONG") | \(report.label)")
        }
        if aside { XCTAssertGreaterThan(asides, 0, "No trend was met") }
        XCTAssertEqual(wrong, 0, "The feed did not go where it was pulled")
    }

    /// The name of the feed goes to the middle as the Drops go away, leaves after that, and comes back on the way up.
    @MainActor
    func testNameOfTheFeedComesBack() throws {
        let app = try open("scroll")
        XCTAssertTrue(app.staticTexts["scroll-report"].firstMatch.waitForExistence(timeout: 90))
        XCTAssertTrue(app.buttons["Opcje posta"].firstMatch.waitForExistence(timeout: 60))
        sleep(4)
        let page = app.windows.firstMatch, name = app.buttons.matching(identifier: "Feed: Dla Ciebie")
        func pull(_ from: Double, _ to: Double) {
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: from))
                .press(forDuration: 0.02, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: to)), withVelocity: .slow, thenHoldForDuration: 1)
            sleep(2)
        }
        func shown(_ when: String) -> CGRect? {
            let frames = name.allElementsBoundByIndex.map(\.frame).filter { !$0.isEmpty && $0.minY >= -4 && $0.maxY < page.frame.midY }
            print("SCROLL name \(when) \(frames)")
            XCTAssertLessThan(frames.count, 2, "The name is there twice")
            return frames.first
        }
        let start = shown("at the start")
        XCTAssertNotNil(start)
        pull(0.5, 0.35)
        let middle = shown("on its way")
        XCTAssertNotNil(middle, "The name went at once")
        if let start, let middle { XCTAssertGreaterThan(middle.minX, start.minX + 40, "The name did not go to the middle") }
        for _ in 0..<4 { pull(0.68, 0.3) }
        XCTAssertNil(shown("further down"), "The name stands over the pictures on the way down")
        pull(0.3, 0.5)
        XCTAssertNotNil(shown("back up"), "The name has not come back")
        for _ in 0..<6 { pull(0.3, 0.68) }
        if let start, let end = shown("at the start again") { XCTAssertEqual(end.minX, start.minX, accuracy: 2) } else { XCTFail("No name at the start") }
    }

    /// Every list does as the feed: its name comes in the middle with the first movement, and a tap on it leads back up.
    @MainActor func testNameOfSettingsComes() throws { try nameComes("settings", "Ustawienia") }
    @MainActor func testNameOfDiscoverComes() throws { try nameComes("discover", "Szukaj") }

    @MainActor private func nameComes(_ screen: String, _ name: String) throws {
        let app = try open(screen)
        let page = app.windows.firstMatch
        func middle(_ when: String) -> XCUIElement? {
            let found = app.buttons.matching(identifier: name).allElementsBoundByIndex.first {
                !$0.frame.isEmpty && $0.frame.minY >= -4 && $0.frame.maxY < 90 && $0.frame.minX > 60 && $0.frame.maxX < page.frame.maxX - 60
            }
            print("SCROLL \(name) \(when) \(found?.frame ?? .zero)")
            return found
        }
        func pull(_ from: Double, _ to: Double) {
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: from))
                .press(forDuration: 0.02, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: to)), withVelocity: .slow, thenHoldForDuration: 1)
            sleep(2)
        }
        XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: 90))
        sleep(15)
        XCTAssertNil(middle("at the start"), "The name is there before anything has moved")
        pull(0.6, 0.45)
        let button = try XCTUnwrap(middle("moved"), "The name has not come")
        button.tap()
        sleep(3)
        XCTAssertNil(middle("after a tap"), "A tap on the name does not lead back to the start")
    }

    @MainActor func testFeedGoesBothWays() throws { try feedGoesBothWays("scroll") }
    @MainActor func testFeedRunsOnAfterAFlick() throws { try feedGoesBothWays("scroll", flick: true) }
    @MainActor func testFeedWithTrendsMovedAside() throws { try feedGoesBothWays("scroll", aside: true) }
    @MainActor func testFeedUnderALeaningThumb() throws { try feedGoesBothWays("scroll", lean: 0.7) }
    @MainActor func testFeedUnderAThumbInABow() throws { try feedGoesBothWays("scroll", lean: 1.1) }
    @MainActor func testFeedWithTrendsOpenedFurtherDown() throws { try feedGoesBothWays("scroll-chance") }
}
