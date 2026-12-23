import XCTest

/// The free box on Home (codes 30, 04b, 30b, 30c are posed by HomeView.poseForScreenshot).
/// Owner: agent 4 (docs/OWNERS.md)
final class FreeBoxUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    @discardableResult
    private func shot(_ code: String, _ name: String, seed: String = "mid", wait: Double = 2.5) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-seed", seed, "-screen", code]
        app.launch()
        Thread.sleep(forTimeInterval: wait)
        Shot.save(app, "\(code)_\(name)")
        return app
    }

    func test30_BoxReady() { shot("30", "home_box_ready") }
    func test04b_BoxWaiting() { shot("04b", "home_box_waiting") }
    func test30b_BoxOpen() { shot("30b", "free_box_open", wait: 7) }
    /// Every map is fully upgraded: a Magnet instead of coins.
    func test30d_BoxWithMagnet() { shot("30b", "free_box_magnet", seed: "late", wait: 14) }
    func test30c_Question() { shot("30c", "notification_question") }

    /// Tap the box, DONE, our question, not now, and the box waits again.
    func test31_JourneyFreeBox() {
        let app = shot("30", "journey_box_ready")
        let box = app.buttons["home.freeBox"]
        XCTAssertTrue(box.waitForExistence(timeout: 5))
        XCTAssertEqual(box.label, "Free box, ready")
        box.tap()
        XCTAssertTrue(app.buttons["box.done"].waitForExistence(timeout: 5))
        app.buttons["box.done"].tap()
        XCTAssertTrue(app.buttons["box.notNow"].waitForExistence(timeout: 5), "our question comes after the first box")
        app.buttons["box.notNow"].tap()
        XCTAssertTrue(app.buttons["home.play"].waitForExistence(timeout: 5))
        XCTAssertTrue(box.label.hasPrefix("Free box, ready in"), "the box is waiting again")
        Shot.save(app, "31_journey_box_waiting")
    }
}
