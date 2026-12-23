// MemoryUITests.swift
// Sling Summit — holds every mountain on the screen for a while. CI samples the memory of the simulator's graphics service
// next to it (ios-ci.yml, "memory of the graphics service"); marks.txt says what was on the screen when.
// Run it alone: ios-ci with ui_only "MemoryUITests".

import XCTest

final class MemoryUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func hold(_ name: String, _ arguments: [String], seconds: Double) {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-seed", "max"] + arguments
        mark(name)
        app.launch()
        Thread.sleep(forTimeInterval: seconds)
        XCTAssertEqual(app.state, .runningForeground, name)
    }

    private func mark(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty else { return }
        let url = URL(fileURLWithPath: dir).appendingPathComponent("marks.txt")
        let line = "\(Int(Date().timeIntervalSince1970)) \(name)\n"
        let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? (old + line).write(to: url, atomically: true, encoding: .utf8)
    }

    func testEveryMountain() {
        hold("home", ["-screen", "04"], seconds: 35)
        for (l, at) in [("1-11", 340), ("1-12", 860), ("2-11", 1215), ("3-11", 700), ("4-11", 700), ("5-11", 700), ("6-11", 2000), ("7-11", 1200)] {
            hold("still " + l, ["-screen", "09", "-ride", l, "-at", "\(at)"], seconds: 35)
        }
        for l in ["1-11", "5-11", "6-11", "7-11"] { hold("riding " + l, ["-screen", "09", "-ride", l, "-at", "99999"], seconds: 75) }
        mark("end")
    }
}
