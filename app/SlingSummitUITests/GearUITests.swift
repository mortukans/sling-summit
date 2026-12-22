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
    /// Levels 6–8: steam, puffs, snow, glow and warning light on look 3 (right column); lowest row = sleds from behind.
    func test90d_Effects() {
        for map in ["clockwork", "boiling", "stormridge"] { shot("90", "gear_\(map)_effects", ["-ride", map, "-at", "0"], wait: 3) }
    }
    /// The same gear in the real ride: seed "max" has level 10 on every map.
    func test92_Look3InTheRide() {
        for (id, map) in [("5-11", "clockwork"), ("6-11", "boiling"), ("7-11", "stormridge")] {
            for (code, extra) in [("08", [String]()), ("09", ["-at", "60"])] {
                let app = XCUIApplication()
                app.launchArguments = ["-uitest", "-seed", "max", "-screen", code, "-ride", id] + extra
                app.launch()
                Thread.sleep(forTimeInterval: 5)
                Shot.save(app, "\(code)_gear3_\(map)")
            }
        }
    }
    func test91_FoxInEveryAnimation() {
        for (at, name) in [("0.33", "33"), ("0.66", "66"), ("1", "end")] { shot("91", "fox_\(name)", ["-ride", "timber", "-at", at]) }
    }
}
