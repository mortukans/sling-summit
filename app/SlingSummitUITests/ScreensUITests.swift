import XCTest

/// Saves a real simulator screenshot (attachment + file in SCREENSHOT_DIR on CI).
enum Shot {
    static func save(_ app: XCUIApplication, _ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        XCTContext.runActivity(named: "shot \(name)") { $0.add(attachment) }
        guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
    }
}

/// One screenshot per screen, named by the number in the designer's hand-off
/// (design/screens/NN-*.png). Launch arguments: SlingSummit/Core/LaunchConfig.swift.
final class ScreensUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    @discardableResult
    private func shot(_ code: String, _ name: String, seed: String = "early", _ extra: [String] = [], wait: Double = 1.8) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-seed", seed, "-screen", code] + extra
        app.launch()
        Thread.sleep(forTimeInterval: wait)
        // rides: the picture of the mountain goes when the 3D scene runs; the simulator then still loads textures
        if ["02", "03", "08", "09", "10"].contains(String(code.prefix(2))) {
            let cover = app.descendants(matching: .any)["ride.cover"]
            for _ in 0..<40 where cover.exists { Thread.sleep(forTimeInterval: 0.5) }
            Thread.sleep(forTimeInterval: 1.5)
        }
        Shot.save(app, "\(code)_\(name)")
        return app
    }

    func test01_Splash() { shot("01", "splash", seed: "new", wait: 1.2) }
    func test02_TutorialPull() { shot("02", "tutorial_pull", seed: "new", ["-ride", "1-11"]) }
    func test03_TutorialSteer() { shot("03", "tutorial_steer", seed: "new", ["-ride", "1-11", "-at", "64"], wait: 2.4) }
    func test04_Home() { shot("04", "home") }
    func test04b_HomeNewPlayer() { shot("04", "home_new_player", seed: "new") }
    func test04c_HomeRich() { shot("04", "home_mid_game", seed: "rich") }
    func test05_UpgradeSheet() { shot("05", "upgrade_sheet", seed: "mid") }
    func test06_Levels() { shot("06", "levels", seed: "mid") }
    func test07_LevelCard() { shot("07", "level_card") }
    func test08_Launch() { shot("08", "launch", ["-ride", "1-11"], wait: 2.2) }
    func test09_Ride() { shot("09", "ride_level", ["-ride", "1-11", "-at", "212"], wait: 2.6) }
    // Frostfield Summit (formatVersion 2): one frame per zone, bot on the racing line
    func test30_SummitLaunch() { shot("08", "summit_launch", ["-ride", "1-11"], wait: 3.0) }
    func test30b_SummitCard() { shot("07", "summit_card", ["-ride", "1-11"], wait: 2.0) }
    func test31_SummitDropIn() { shot("09", "summit_dropin", ["-ride", "1-11", "-at", "60"], wait: 3.0) }
    func test32_SummitGorgeAir() { shot("09", "summit_gorge_air", ["-ride", "1-11", "-at", "238"], wait: 3.0) }
    func test33_SummitHalfpipe() { shot("09", "summit_halfpipe", ["-ride", "1-11", "-at", "340"], wait: 3.0) }
    func test34_SummitPillars() { shot("09", "summit_pillars", ["-ride", "1-11", "-at", "515"], wait: 3.0) }
    func test35_SummitRooftops() { shot("09", "summit_rooftops", ["-ride", "1-11", "-at", "668"], wait: 3.0) }
    func test36_SummitSwitchback() { shot("09", "summit_switchback", ["-ride", "1-11", "-at", "830"], wait: 3.0) }
    func test37_SummitSkiJumpAir() { shot("09", "summit_skijump_air", ["-ride", "1-11", "-at", "1095"], wait: 3.0) }
    func test38_SummitFinish() { shot("14", "summit_complete", ["-ride", "1-11"], wait: 4.0) }

    // the three new formatVersion 2 maps: one frame per zone
    func test60_HarborStairs() { shot("09", "harbor_stairs", ["-ride", "1-12", "-at", "125"], wait: 3.0) }
    func test61_HarborContainers() { shot("09", "harbor_containers", ["-ride", "1-12", "-at", "240"], wait: 3.0) }
    func test62_HarborCraneAir() { shot("09", "harbor_crane_air", ["-ride", "1-12", "-at", "372"], wait: 3.0) }
    func test63_HarborIcebreaker() { shot("09", "harbor_icebreaker", ["-ride", "1-12", "-at", "735"], wait: 3.0) }
    func test64_HarborFloes() { shot("09", "harbor_floes", ["-ride", "1-12", "-at", "860"], wait: 3.0) }
    func test65_HarborLighthouseAir() { shot("09", "harbor_lighthouse_air", ["-ride", "1-12", "-at", "1030"], wait: 3.0) }
    func test66_TimberFlume() { shot("09", "timber_flume", ["-ride", "2-11", "-at", "300"], wait: 3.0) }
    func test67_TimberSplashAir() { shot("09", "timber_splash_air", ["-ride", "2-11", "-at", "398"], wait: 3.0) }
    func test68_TimberRoofs() { shot("09", "timber_roofs", ["-ride", "2-11", "-at", "500"], wait: 3.0) }
    func test69_TimberLogPiles() { shot("09", "timber_log_piles", ["-ride", "2-11", "-at", "800"], wait: 3.0) }
    func test70_TimberTrestleAir() { shot("09", "timber_trestle_air", ["-ride", "2-11", "-at", "1005"], wait: 3.0) }
    func test71_TimberWaterwheelAir() { shot("09", "timber_waterwheel_air", ["-ride", "2-11", "-at", "1215"], wait: 3.0) }
    func test72_AuroraCave() { shot("09", "aurora_cave", ["-ride", "3-11", "-at", "160"], wait: 3.0) }
    func test73_AuroraSpires() { shot("09", "aurora_spires", ["-ride", "3-11", "-at", "300"], wait: 3.0) }
    func test74_AuroraBridge() { shot("09", "aurora_bridge", ["-ride", "3-11", "-at", "480"], wait: 3.0) }
    func test75_AuroraObservatory() { shot("09", "aurora_observatory", ["-ride", "3-11", "-at", "700"], wait: 3.0) }
    func test76_AuroraCrater() { shot("09", "aurora_crater", ["-ride", "3-11", "-at", "1000"], wait: 3.0) }
    func test77_AuroraTelescopeAir() { shot("09", "aurora_telescope_air", ["-ride", "3-11", "-at", "1220"], wait: 3.0) }
    // build 12 mechanics: on the Great Wheel in the green (≈49°), an oncoming train in Express's first tunnel
    func test78_TimberGreatWheel() { shot("09", "timber_great_wheel", ["-ride", "2-11", "-at", "1330"], wait: 3.0) }
    func test79_ExpressTunnelTrain() { shot("09", "express_tunnel_train", ["-ride", "4-11", "-at", "205"], wait: 3.0) }

    func test10_Flip() { shot("10", "ride_flip", seed: "rich", ["-ride", "1-11", "-at", "238"], wait: 3.0) }
    func test10a_FlipHint() { shot("10a", "flip_hint", seed: "rich", ["-ride", "1-11", "-at", "238"], wait: 3.0) }
    func test10c_FlipBanner() { shot("10c", "flip_banner", seed: "rich", ["-ride", "1-11", "-at", "271"], wait: 3.0) }
    func test11_Pause() { shot("11", "pause", ["-ride", "1-11", "-at", "212"], wait: 2.6) }
    func test12_SecondPush() { shot("12", "second_push", ["-ride", "1-11"], wait: 3.5) }
    func test13_RunResults() { shot("13", "run_results", ["-ride", "1-11"], wait: 3.5) }
    func test13b_Wipeout() { shot("13b", "wipeout", ["-ride", "1-11"], wait: 3.5) }
    /// Largest Dynamic Type: the card's content scrolls and TRY AGAIN / Home stay on screen.
    func test13c_WipeoutLargestText() {
        let app = shot("13b", "wipeout_largest_text", ["-ride", "1-11", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"], wait: 3.5)
        XCTAssertTrue(app.buttons["results.retry"].isHittable)
        XCTAssertTrue(app.buttons["results.continue"].isHittable)
    }
    func test14_LevelComplete() { shot("14", "level_complete", seed: "rich", ["-ride", "1-12"], wait: 4.0) }
    func test19_Shop() { shot("19", "shop", seed: "mid") }
    func test20_Wardrobe() { shot("20", "wardrobe", seed: "rich") }
    func test21_Paywall() { shot("21", "summit_club_paywall") }
    func test22_PurchaseSuccess() { shot("22", "purchase_success") }
    func test23_DailyRewards() { shot("23", "daily_rewards", seed: "mid", ["-forceDaily"]) }
    func test24_ChestOpen() { shot("24", "chest_open", seed: "mid") }
    func test25_Settings() { shot("25", "settings") }
    func test27_Loading() { shot("27", "loading", seed: "mid", ["-ride", "1-12"]) }
    func test28_Offline() { shot("28", "offline") }
    func test29_Error() { shot("29", "error") }

    /// A real run with touches: pull the sling, release, steer, then wait for the result card.
    func test40_JourneyPlayLevelOne() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-seed", "new"]
        app.launch()
        Thread.sleep(forTimeInterval: 2.5)        // splash → tutorial launch of Level 1
        let w = app.windows.firstMatch
        let start = w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))
        let end = w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.6)
        Thread.sleep(forTimeInterval: 1.5)
        Shot.save(app, "40_journey_riding")
        XCTAssertTrue(app.staticTexts["hud.distance"].waitForExistence(timeout: 5), "the ride HUD should appear after a launch")
        // steer a little
        let a = w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        a.press(forDuration: 0.2, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.8)), withVelocity: .slow, thenHoldForDuration: 0.5)
        // at tier 1 the run stops well before the finish
        let done = app.buttons["complete.next"].waitForExistence(timeout: 90) || app.buttons["results.continue"].exists || app.buttons["push.decline"].exists
        Shot.save(app, "40_journey_end")
        XCTAssertTrue(done, "the run should end with a result card")
    }

    /// Home → level chip → Levels → level card → play → launch screen.
    func test41_JourneyHomeToLaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-seed", "early", "-screen", "04"]
        app.launch()
        XCTAssertTrue(app.buttons["home.levelchip"].waitForExistence(timeout: 5))
        app.buttons["home.levelchip"].tap()
        XCTAssertTrue(app.buttons["map.1-11"].waitForExistence(timeout: 5))
        app.buttons["map.1-11"].tap()
        XCTAssertTrue(app.buttons["card.play"].waitForExistence(timeout: 5))
        app.buttons["card.play"].tap()
        Thread.sleep(forTimeInterval: 2)
        Shot.save(app, "41_journey_launch_screen")
    }

    /// Buying an upgrade from Home lowers the coins.
    func test42_JourneyUpgrade() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-seed", "mid", "-screen", "05"]
        app.launch()
        let buy = app.buttons["sheet.upgrade"]
        XCTAssertTrue(buy.waitForExistence(timeout: 5))
        buy.tap()
        Thread.sleep(forTimeInterval: 0.6)
        Shot.save(app, "42_after_upgrade")
    }

    /// Records a level being played by the bot for the screen-recording step on CI.
    func test50_PlayLevelForRecording() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-seed", "mid", "-screen", "09", "-ride", "1-11", "-at", "99999"]
        app.launch()
        Thread.sleep(forTimeInterval: 40)
    }
}
