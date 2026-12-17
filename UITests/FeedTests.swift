import XCTest
import UIKit

final class FeedTests: XCTestCase {
    @MainActor
    private func capture(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let shot = XCTAttachment(data: screenshot.pngRepresentation, uniformTypeIdentifier: "public.png")
        // A small preview in CI logs is limited to the bundled local fixture account.
        if ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] != nil {
            let image = screenshot.image
            let size = CGSize(width: 350, height: 350 * image.size.height / image.size.width)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let thumbnail = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.65) { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            print("FixturePreview-\(name) " + thumbnail.base64EncodedString())
        }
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
        // The Debug build opens a built-in sample account for this argument. There is no such path in Release.
        app.launchArguments += ["--uitest-fixture"]
        app.launch()

        let elements = app.descendants(matching: .any)
        let bar = app.buttons["navigation-feed"]
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        let create = app.buttons["create-post"]
        XCTAssertTrue(create.waitForExistence(timeout: 10))
        // Rotating the Duo simulator cannot unfold it. The second destination
        // provides a real regular-width scene for an independent layout check.
        if app.frame.width >= 700 {
            let author = app.buttons["Najnowszy post @igawedruje"]
            XCTAssertTrue(author.waitForExistence(timeout: 12))
            author.tap()
            let image = elements["photo-ridge"]
            let strip = app.buttons["Klatka −2"].firstMatch
            XCTAssertTrue(image.wait(for: \.isHittable, toEqual: true, timeout: 12))
            XCTAssertTrue(strip.waitForExistence(timeout: 10))
            capture("Wide")
            print("Wide", app.frame, "Photo", image.frame, "Film", strip.frame)
            XCTAssertGreaterThan(image.frame.width, 200)
            XCTAssertGreaterThan(strip.frame.width, 44)
            XCTAssertLessThanOrEqual(image.frame.maxX, strip.frame.minX)
            XCTAssertLessThanOrEqual(strip.frame.maxX, bar.frame.minX)
            XCTAssertTrue(app.buttons["Klatka 0"].exists)
            return
        }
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
        print("Narrow photo", elements["photo-ridge"].frame, "Strip", strip.frame, "Home", bar.frame)
        XCTAssertGreaterThan(elements["photo-ridge"].frame.width, viewport.width * 0.7)
        XCTAssertGreaterThan(strip.frame.height, 44)
        let photo = elements["photo-ridge"]
        XCTAssertEqual(photo.value as? String, "Pięć minut różowego nieba nad Dolomitami.")
        continueAfterFailure = true
        for id in ["photo-ridge", "like-ridge"] {
            let item = elements[id]
            print("Action", id, item.frame)
            XCTAssertTrue(item.exists && !item.frame.isEmpty)
            XCTAssertLessThanOrEqual(item.frame.maxX, bar.frame.minX)
            XCTAssertLessThanOrEqual(item.frame.maxY, viewport.maxY)
        }
        XCTAssertLessThanOrEqual(strip.frame.maxX, bar.frame.minX)
        let like = elements["like-ridge"]
        let previousCount = like.value as? String
        like.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
        XCTAssertNotEqual(previousCount, like.value as? String)
        like.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
        strip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let zero = app.buttons["Klatka 0"]
        if zero.waitForExistence(timeout: 8) {
            zero.tap()
            XCTAssertTrue(zero.wait(for: \.isSelected, toEqual: true, timeout: 8))
            app.buttons["Zamknij"].firstMatch.tap()
            XCTAssertTrue(zero.waitForNonExistence(timeout: 10))
        } else {
            capture("TapFailure")
            XCTFail("Film did not open")
        }
    }
}
