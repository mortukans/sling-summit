// LevelRulesTests.swift
// Sling Summit — game rules outside the map physics (SummitParityTests covers those):
// economy, launch, flips and wipeouts, level unlocking and the test saves.

import XCTest
@testable import SlingSummit

final class GameRulesTests: XCTestCase {
    func testUpgradeCosts() {
        XCTAssertEqual(UpgradeKind.sling.cost(from: 1), 160)
        XCTAssertEqual(UpgradeKind.sling.cost(from: 5), 250)
        XCTAssertEqual(UpgradeKind.sling.cost(from: 10), 445)
        XCTAssertEqual(UpgradeKind.sling.cost(from: 20), 1380)
        XCTAssertEqual(UpgradeKind.sled.cost(from: 1), 190)
        XCTAssertEqual(UpgradeKind.income.cost(from: 1), 220)
    }

    func testLaunchRules() {
        XCTAssertEqual(Launch.speed(slingLevel: 1, power: 1), 8.0 * 1.08, accuracy: 1e-9)       // Perfect
        XCTAssertEqual(Launch.speed(slingLevel: 1, power: 0.9), 7.2, accuracy: 1e-9)             // not Perfect
        XCTAssertEqual(Launch.speed(slingLevel: 11, power: 0.5), 8.0 * 2.0 * 0.5, accuracy: 1e-9)
    }

    func testFiveLevelsInOrder() {
        let cat = LevelCatalog.shared
        XCTAssertEqual(cat.levels.map(\.id), ["1-11", "1-12", "2-11", "3-11", "4-11"])
        XCTAssertEqual(cat.levels.map(\.index), [1, 2, 3, 4, 5])
        XCTAssertEqual(cat.level("4-11")?.name, "Runaway Express")
        XCTAssertEqual(cat.next(of: "3-11")?.id, "4-11")
        XCTAssertNil(cat.next(of: "4-11"))
        // par times from the designer's table (tier 5 ride); the others keep length / 17.5 m/s
        XCTAssertEqual(cat.levels.map(\.parSeconds), [70, 65, 96, 70, 90])
    }

    // MARK: flips

    /// Rides Frostfield Summit on the racing line until a long jump, then hands the sled to the "player".
    private func simAtLongJump(minAir: Double = 1.2) throws -> RideSimV2 {
        let c = try XCTUnwrap(CourseV2.forLevel("1-11"))
        let sim = RideSimV2(course: c, sling: 40, sled: 40, power: 1.0)
        sim.followLine = true
        var n = 0
        while n < 60 * 300 {
            sim.step(); n += 1
            if sim.s.ended { break }
            if sim.s.air && sim.s.trickArmed && sim.s.airPredicted >= minAir && sim.s.airT < 0.05 { break }
        }
        XCTAssertTrue(sim.s.air, "found a long jump")
        sim.followLine = false
        return sim
    }

    func testFlipsOnlyOnLongJumpsAndNotForTheBot() throws {
        let c = try XCTUnwrap(CourseV2.forLevel("1-11"))
        let bot = RideSimV2(course: c, sling: 10, sled: 10, power: 1.0)
        bot.followLine = true
        bot.flipInput = 1
        var n = 0
        while !bot.s.ended && n < 60 * 700 { bot.step(); n += 1 }
        XCTAssertFalse(bot.s.crashed)
        XCTAssertEqual(bot.s.flips, 0)
    }

    func testLettingGoMidFlipStraightensUp() throws {
        let sim = try simAtLongJump()
        // spin about half a turn, then let go: the rider turns upright before touchdown
        while sim.s.air && sim.s.flip < .pi * 0.9 { sim.flipInput = 1; sim.step() }
        sim.flipInput = 0
        while sim.s.air && !sim.s.ended { sim.step() }
        XCTAssertFalse(sim.s.crashed)
    }

    func testStillFlippingOnTouchdownIsAWipeout() throws {
        let sim = try simAtLongJump()
        // half a turn, then keep the finger down (slow spin) all the way to the ground
        while sim.s.air && sim.s.flip < .pi { sim.flipInput = 1; sim.step() }
        var events: [RideEvent] = []
        while sim.s.air && !sim.s.ended { sim.flipInput = sim.s.flip < .pi ? 0.2 : -0.2; events += sim.step() }   // hover upside down
        XCTAssertTrue(sim.s.crashed)
        XCTAssertTrue(sim.s.ended)
        XCTAssertFalse(sim.s.finished)
        XCTAssertTrue(events.contains(.crash))
        XCTAssertEqual(sim.step(), [])          // nothing more happens after a wipeout
    }

    func testFullBackflipLands() throws {
        let sim = try simAtLongJump()
        let coins = sim.s.flipCoins, v0 = sim.s.v
        // spin backwards and let go early enough to finish the turn upright
        while sim.s.air && sim.s.flip > -(2 * .pi - 1.0) { sim.flipInput = -1; sim.step() }
        sim.flipInput = 0
        var events: [RideEvent] = []
        while sim.s.air && !sim.s.ended { events += sim.step() }
        XCTAssertFalse(sim.s.crashed, "landed upright")
        XCTAssertEqual(sim.s.flips, 1)
        XCTAssertEqual(sim.s.flipCoins - coins, TrackV2.flipCoins)
        XCTAssertTrue(events.contains(.flipLanded(-1)))
        XCTAssertEqual(sim.s.flip, 0)
        XCTAssertGreaterThan(sim.s.v, 0.3 * v0)
    }

    func testSmallWobbleSettlesUpright() throws {
        let sim = try simAtLongJump()
        // a small nudge: let go and it settles back, no wipeout
        while sim.s.air && sim.s.flip < 0.35 { sim.flipInput = 0.4; sim.step() }
        sim.flipInput = 0
        while sim.s.air && !sim.s.ended { sim.step() }
        XCTAssertFalse(sim.s.crashed)
        XCTAssertEqual(sim.s.flips, 0)
    }
}

@MainActor
final class SaveTests: XCTestCase {
    func testStarsAndSequentialUnlock() {
        let cat = LevelCatalog.shared
        var s = SaveData()
        XCTAssertTrue(s.levelUnlocked("1-11", catalog: cat))
        XCTAssertFalse(s.levelUnlocked("1-12", catalog: cat))
        s.record(levelId: "1-11", distance: 1300, finished: true, flakes: 4, hits: 0)
        XCTAssertEqual(s.levels["1-11"]?.stars, 3)
        XCTAssertTrue(s.levelUnlocked("1-12", catalog: cat))
        XCTAssertFalse(s.levelUnlocked("2-11", catalog: cat))
        s.record(levelId: "1-12", distance: 200, finished: false, flakes: 1, hits: 0)
        s.record(levelId: "1-12", distance: 100, finished: false, flakes: 0, hits: 0)
        XCTAssertEqual(s.levels["1-12"]?.failedRunsInARow, 2)
        XCTAssertEqual(s.levels["1-12"]?.bestDistance, 200)
        s.record(levelId: "1-12", distance: 1100, finished: true, flakes: 3, hits: 2)
        XCTAssertEqual(s.levels["1-12"]?.stars, 1)          // 3 of 4 flakes and hits: finish star only
        XCTAssertEqual(s.totalStars, 4)
        s.allLevelsOpen = true
        XCTAssertTrue(s.levelUnlocked("3-11", catalog: cat))
    }

    func testUpgradeSpending() {
        let store = GameStore(inMemory: true)
        store.save.coins = 500
        XCTAssertTrue(store.buy(.sling))
        XCTAssertEqual(store.level(.sling), 2)
        XCTAssertEqual(store.save.coins, 340)
        XCTAssertFalse(store.buy(.income) && store.save.coins < 0)
    }

    func testDailyLadder() {
        let store = GameStore(inMemory: true)
        store.save.sessions = 2
        XCTAssertTrue(store.dailyAvailable)
        XCTAssertEqual(store.claimDaily(doubled: false), .coins(100))
        XCTAssertEqual(store.save.coins, 100)
        XCTAssertFalse(store.dailyAvailable)
    }

    func testSeedsAreConsistent() {
        let cat = LevelCatalog.shared
        for name in ["new", "early", "mid", "rich", "late", "max"] {
            let s = SeedSaves.make(name, catalog: cat)
            XCTAssertGreaterThanOrEqual(s.coins, 0, name)
            for id in s.levels.keys { XCTAssertNotNil(cat.level(id), "\(name): \(id)") }
        }
        XCTAssertTrue(SeedSaves.make("max", catalog: cat).levelUnlocked("3-11", catalog: cat))
        XCTAssertTrue(SeedSaves.make("mid", catalog: cat).levelUnlocked("1-12", catalog: cat))
        XCTAssertFalse(SeedSaves.make("mid", catalog: cat).levelUnlocked("2-11", catalog: cat))
    }

    /// Saves written before Free Ride and the classic levels were removed still load.
    func testOldSaveStillDecodes() throws {
        var old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(SaveData())) as! [String: Any]
        old["freeRideBest"] = ["frostfield": 1200.0]
        old.removeValue(forKey: "allLevelsOpen")
        let data = try JSONSerialization.data(withJSONObject: old)
        XCTAssertNoThrow(try JSONDecoder().decode(SaveData.self, from: data))
    }
}
