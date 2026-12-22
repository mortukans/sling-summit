import XCTest

/// Pictures of all slings, sleds and the fox (hidden pages 90 and 91, SlingSummit/Game/GearTestScene.swift).
final class GearUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func shot(_ code: String, _ name: String, _ extra: [String], wait: Double = 6) {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-seed", "early", "-screen", code] + extra
        app.launch()
        XCTAssertTrue(app.sliders["gear.slider"].waitForExistence(timeout: 60), "page \(code) should open")
        Thread.sleep(forTimeInterval: wait)
        Shot.save(app, "\(code)_\(name)")
    }

    func test90_AllGearAtRest() { shot("90", "gear_all_rest", ["-at", "0"]) }
    func test90b_AllGearPulled() { shot("90", "gear_all_pulled", ["-at", "2"]) }
    func test90c_EachMapPulled() {
        for map in ["summit", "harbor", "timber", "aurora", "express", "clockwork", "boiling", "stormridge"] {
            shot("90", "gear_\(map)_pulled", ["-ride", map, "-at", "2"], wait: 3)
        }
    }
    func test91_FoxInEveryAnimation() {
        for (at, name) in [("0.33", "33"), ("0.66", "66"), ("1", "end")] { shot("91", "fox_\(name)", ["-ride", "timber", "-at", at]) }
    }
}
