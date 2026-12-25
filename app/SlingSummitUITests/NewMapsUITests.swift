// NewMapsUITests.swift
// Sling Summit — pictures of levels 6–8: card, loading screen, launch, the ride every few hundred metres, the rescue question.
// Run one map: ios-ci with ui_only "NewMapsUITests/test6_Clockwork".

import XCTest

final class NewMapsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func shot(_ code: String, _ level: String, _ name: String, at: Int? = nil, wait: Double = 2.5) {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-seed", "max", "-screen", code, "-ride", level] + (at.map { ["-at", "\($0)"] } ?? [])
        app.launch()
        Thread.sleep(forTimeInterval: wait)
        if code == "08" || code == "09" || code == "15" {
            let cover = app.descendants(matching: .any)["ride.cover"]
            for _ in 0..<60 where cover.exists { Thread.sleep(forTimeInterval: 0.5) }
            Thread.sleep(forTimeInterval: 2.5)
        }
        XCTAssertEqual(app.state, .runningForeground, "\(name) \(at ?? 0)")
        Shot.save(app, name)
    }

    private func map(_ level: String, _ name: String, stops: [Int]) {
        shot("07", level, "n_\(name)_card")
        shot("27", level, "n_\(name)_loading")
        shot("08", level, "n_\(name)_launch")
        for d in stops { shot("09", level, "n_\(name)_\(String(format: "%04d", d))", at: d) }
        shot("15", level, "n_\(name)_rescue")
    }

    func test6_Clockwork() { map("5-11", "clockwork", stops: [150, 320, 545, 600, 640, 990, 1060, 1255, 1310, 1360, 1530, 1760, 1790, 1890, 2110, 2195]) }
    func test7_Boiling() { map("6-11", "boiling", stops: [40, 290, 340, 1050, 1150, 1205, 1230, 1300, 1550, 1875, 2055, 2085, 2105, 2160, 2215, 2480]) }
    func test8_Storm() { map("7-11", "storm", stops: [30, 300, 560, 880, 1200, 1600, 1995, 2225, 2240, 2256, 2270, 2330, 2640, 2790]) }
}

/// The rescue question while something else covers the game: Notification Centre, like a call, makes the app inactive.
final class RescueCountdownUITests: XCTestCase {
    func testTheCountdownWaitsUnderNotificationCentre() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-seed", "max", "-screen", "15", "-ride", "5-11", "-countdown"]
        app.launch()
        let question = app.buttons["rescue.decline"]
        XCTAssertTrue(question.waitForExistence(timeout: 20))
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.002))
            .press(forDuration: 0.05, thenDragTo: board.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.8)))
        Thread.sleep(forTimeInterval: 9)                    // the question lasts 5 seconds
        Shot.save(app, "n_rescue_covered")
        XCUIDevice.shared.press(.home)                      // closes Notification Centre
        app.activate()
        XCTAssertTrue(question.waitForExistence(timeout: 2), "the countdown ran out under Notification Centre")
        XCTAssertTrue(app.buttons["results.retry"].waitForExistence(timeout: 15), "the countdown goes on afterwards")
    }
}
