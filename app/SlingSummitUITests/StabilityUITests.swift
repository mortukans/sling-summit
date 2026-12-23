// StabilityUITests.swift
// Sling Summit — opens rides on every mountain again and again and counts how often the app is gone.
// Run it alone: ios-ci with ui_only "StabilityUITests".

import XCTest

final class StabilityUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func ride(_ level: String, at: Int, round: Int) {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-seed", "max", "-screen", "09", "-ride", level, "-at", "\(at)"]
        app.launch()
        Thread.sleep(forTimeInterval: 14)
        XCTAssertEqual(app.state, .runningForeground, "round \(round): \(level) at \(at) m")
    }

    func testFirstFiveMountains() {
        for r in 1...5 { for (l, at) in [("1-11", 238), ("1-12", 860), ("2-11", 800), ("3-11", 700), ("4-11", 205)] { ride(l, at: at, round: r) } }
    }

    func testAgainAndAgainOnHarbor() {
        for r in 1...8 { ride("1-12", at: 860, round: r) }
    }
}
