// ChestUITests.swift
// Sling Summit — HOME and NEXT on Level complete both lead to the first-finish chest, and it opens once.
// Owner: agent 3 (docs/OWNERS.md)

import XCTest

final class ChestUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testHomeOpensTheChestOnce() { chest(after: "btn.home", shot: "14_home_chest") }
    func testNextOpensTheChestOnce() { chest(after: "complete.next", shot: "14_next_chest") }

    private func chest(after button: String, shot: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-seed", "early", "-screen", "14", "-ride", "1-11"]
        app.launch()
        XCTAssertTrue(app.buttons["complete.next"].waitForExistence(timeout: 15))
        app.buttons[button].tap()
        let collect = app.buttons["chest.collect"]
        XCTAssertTrue(collect.waitForExistence(timeout: 5), "the chest should open on Home")
        Shot.save(app, shot)
        collect.tap()
        XCTAssertTrue(app.buttons["home.levelchip"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(collect.exists, "an opened chest must not come back")
    }
}
