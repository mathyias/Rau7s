import XCTest

final class FeedTests: XCTestCase {
    @MainActor
    private func capture(_ name: String) {
        let shot = XCTAttachment(data: XCUIScreen.main.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testPagingAccessAndSafeArea() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        app.launch()
        let local = app.buttons["Kontynuuj lokalnie"]
        XCTAssertTrue(local.waitForExistence(timeout: 20))
        local.tap()

        let elements = app.descendants(matching: .any)
        let bar = app.buttons["navigation-feed"]
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        let create = app.buttons["create-post"]
        XCTAssertTrue(create.waitForExistence(timeout: 10))
        capture("Outer")
        print("Outer", app.frame, "Home", bar.frame, "Camera", create.frame)
        XCTAssertGreaterThan(bar.frame.minY, create.frame.maxY)
        XCTAssertGreaterThan(bar.frame.midX, app.frame.width * 0.8)
        XCTAssertTrue(app.buttons["add-photo"].waitForExistence(timeout: 8))
        create.tap()
        let closeCamera = app.buttons["Zamknij aparat"]
        XCTAssertTrue(closeCamera.waitForExistence(timeout: 15))
        closeCamera.tap()
        XCTAssertTrue(closeCamera.waitForNonExistence(timeout: 10))
        let first = elements["photo-night"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertTrue(first.isHittable)
        let hidden = app.buttons["Klatka −2"].firstMatch
        // LazyHStack may prepare the next page offscreen. XCTest cannot
        // compute an activation point for it until the swipe completes.
        if hidden.exists {
            XCTAssertTrue(hidden.frame.intersection(app.frame).isEmpty)
        }
        capture("Public")
        // Start inside the photo, outside the system back gesture area, and
        // move more than half a page even on a slow simulator.
        let start = first.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
        let end = first.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
        let strip = app.buttons["Klatka −2"].firstMatch
        XCTAssertTrue(strip.waitForExistence(timeout: 10))
        let viewport = app.frame
        let visible = NSPredicate { object, _ in
            guard let item = object as? XCUIElement else { return false }
            return viewport.contains(item.frame) && !item.frame.isEmpty
        }
        let result = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: visible, object: strip)], timeout: 10)
        capture("Narrow")
        XCTAssertEqual(result, .completed, "Screen \(viewport), frame \(strip.frame)")
        XCTAssertTrue(strip.isHittable)
        for id in ["caption-ridge", "like-ridge"] {
            let item = elements[id]
            XCTAssertTrue(item.isHittable)
            XCTAssertLessThanOrEqual(item.frame.maxX, bar.frame.minX)
            XCTAssertLessThanOrEqual(item.frame.maxY, viewport.maxY)
        }
        XCTAssertLessThanOrEqual(strip.frame.maxX, bar.frame.minX)
        strip.tap()
        let zero = app.buttons["Klatka 0"]
        XCTAssertTrue(zero.waitForExistence(timeout: 5))
        zero.tap()
        XCTAssertTrue(zero.wait(for: \.isSelected, toEqual: true, timeout: 8))
        app.buttons["Zamknij"].firstMatch.tap()

        XCTAssertTrue(zero.waitForNonExistence(timeout: 10))
        XCUIDevice.shared.orientation = .landscapeLeft
        let image = elements["photo-ridge"]
        XCTAssertTrue(image.wait(for: \.isHittable, toEqual: true, timeout: 8))
        capture("Wide")
        print("Wide", app.frame, "Photo", image.frame, "Film", strip.frame)
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertGreaterThan(image.frame.width, 100)
        XCTAssertGreaterThan(strip.frame.width, 0)
        XCTAssertLessThanOrEqual(image.frame.maxX, strip.frame.minX)
    }
}
