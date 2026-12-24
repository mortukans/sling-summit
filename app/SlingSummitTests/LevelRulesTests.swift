// LevelRulesTests.swift
// Sling Summit — game rules outside the map physics (SummitParityTests covers those):
// economy, launch, flips and wipeouts, level unlocking and the test saves.

import Combine
import XCTest
@testable import SlingSummit

final class GameRulesTests: XCTestCase {
    /// Prices come from economy/<map>.json, nine per gear, and every map of this build has its own file.
    func testUpgradePrices() {
        let summit = EconomyFiles.economy("summit")
        XCTAssertEqual(summit.price(.sled, from: 1), 520)
        XCTAssertEqual(summit.price(.sled, from: 9), 2560)
        XCTAssertEqual(summit.price(.sling, from: 1), 415)
        XCTAssertEqual(summit.price(.income, from: 1), 470)
        XCTAssertNil(summit.price(.sled, from: 10), "10 is the last level")
        for (i, l) in LevelCatalog.shared.levels.enumerated() {
            let e = EconomyFiles.economy(l.mapID)
            XCTAssertEqual(e.level, i + 1, l.mapID)
            for g in Gear.allCases { XCTAssertEqual(e.prices[g.rawValue]?.count, 9, "\(l.mapID) \(g)") }
        }
        XCTAssertEqual(EconomyFiles.economy("no-such-map").level, EconomyFiles.economy(allMaps.last!.id).level, "the newest known map")
    }

    func testLaunchRules() {
        XCTAssertEqual(Launch.speed(slingLevel: 1, power: 1), 8.0 * 1.08, accuracy: 1e-9)       // Perfect
        XCTAssertEqual(Launch.speed(slingLevel: 1, power: 0.9), 7.2, accuracy: 1e-9)             // not Perfect
        XCTAssertEqual(Launch.speed(slingLevel: 11, power: 0.5), 8.0 * 2.0 * 0.5, accuracy: 1e-9)
    }

    func testEightLevelsInOrder() {
        let cat = LevelCatalog.shared
        XCTAssertEqual(cat.levels.map(\.id), ["1-11", "1-12", "2-11", "3-11", "4-11", "5-11", "6-11", "7-11"])
        XCTAssertEqual(cat.levels.map(\.index), Array(1...8))
        XCTAssertEqual(cat.level("4-11")?.name, "Runaway Express")
        XCTAssertEqual(cat.next(of: "3-11")?.id, "4-11")
        XCTAssertEqual(cat.next(of: "4-11")?.id, "5-11")
        XCTAssertNil(cat.next(of: "7-11"))
        // par times from the designer's table (tier 5 ride); the others keep length / 17.5 m/s
        XCTAssertEqual(cat.levels.map(\.parSeconds), [70, 65, 96, 70, 90, 124, 139, 145])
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

    /// Every map has its own coins and gear.
    func testUpgradeSpending() {
        let store = GameStore(inMemory: true)
        store.change("summit") { $0.coins = 900 }
        XCTAssertTrue(store.buy(.sled, on: "summit"))
        XCTAssertEqual(store.gear(.sled, on: "summit"), 2)
        XCTAssertEqual(store.map("summit").coins, 380)
        XCTAssertFalse(store.buy(.sled, on: "summit"), "635 is too much")
        XCTAssertEqual(store.map("summit").coins, 380)
        let summit = store.map("summit")

        store.change("harbor") { $0.coins = 100_000 }
        for _ in 1...9 { XCTAssertTrue(store.buy(.sled, on: "harbor")) }
        XCTAssertFalse(store.buy(.sled, on: "harbor"), "10 is the last level")
        XCTAssertEqual(store.gear(.sled, on: "harbor"), 10)
        XCTAssertEqual(store.map("summit"), summit, "Harbor doesn't change Frostfield")
    }

    func testDailyLadder() {
        let store = GameStore(inMemory: true)
        store.save.sessions = 2
        XCTAssertTrue(store.dailyAvailable)
        XCTAssertEqual(store.claimDaily(doubled: false), .coins(300))        // one ride on a map without rides
        XCTAssertEqual(store.map("summit").coins, 300)
        XCTAssertFalse(store.dailyAvailable)
    }

    /// From week 2 on the sled of day 7 is owned: gems instead, and those can be doubled.
    func testDay7PaysEveryWeek() {
        let store = GameStore(inMemory: true)
        store.save.sessions = 2; store.save.daily.day = 6
        XCTAssertEqual(store.claimDaily(doubled: false), .skin("sled.berry"))
        XCTAssertTrue(store.save.ownedSkins.contains("sled.berry")); XCTAssertEqual(store.save.gems, 0)
        store.save.daily.day = 13; store.save.daily.lastClaim = nil
        XCTAssertEqual(store.claimDaily(doubled: true), .gems(10))
        XCTAssertEqual(store.save.gems, 20); XCTAssertEqual(store.save.daily.day, 14)
    }

    /// The current level is the one last played or picked; only a first finish moves on.
    func testCurrentLevelFollowsThePlayer() {
        let store = GameStore(inMemory: true)
        XCTAssertEqual(store.currentMap, "summit")
        store.select(level: "1-12")
        XCTAssertEqual(store.currentMap, "summit", "locked")
        func ride(_ id: String, finished: Bool) { store.save.lastLevelPlayed = id; store.save.record(levelId: id, distance: 500, finished: finished, flakes: 0, hits: 1) }
        ride("1-11", finished: false); XCTAssertEqual(store.currentMap, "summit")
        ride("1-11", finished: true); XCTAssertEqual(store.currentMap, "harbor", "the first finish moves on")

        store.change("summit") { $0.coins = 1000 }                             // coins left on the finished map
        store.select(level: "1-11")
        XCTAssertEqual(store.currentMap, "summit"); XCTAssertEqual(store.coinMap, "summit")
        XCTAssertTrue(store.buy(.sled, on: store.currentMap))
        ride("1-11", finished: true); XCTAssertEqual(store.currentMap, "summit", "a second finish stays")

        for id in ["1-12", "2-11", "3-11", "4-11", "5-11", "6-11", "7-11"] { ride(id, finished: true) }
        XCTAssertEqual(store.currentMap, "stormridge", "there is no next level")
    }

    func testOnePaymentIsOneChange() {
        let store = GameStore(inMemory: true)
        var changes = 0
        let watching = store.$save.dropFirst().sink { _ in changes += 1 }
        XCTAssertTrue(store.pay { $0.gems += 200; $0.boosters["rocket", default: 0] += 1; $0.ridesEver += 1 })
        XCTAssertEqual(changes, 1)
        XCTAssertTrue(store.buySkin(Skin.byId("rider.husky")!)); XCTAssertEqual(changes, 2); XCTAssertEqual(store.save.gems, 50)
        XCTAssertFalse(store.buySkin(Skin.byId("rider.fox")!)); XCTAssertEqual(changes, 2)
        XCTAssertTrue(store.openChest(level: "1-11")); XCTAssertEqual(changes, 3)
        XCTAssertFalse(store.openChest(level: "1-11")); XCTAssertEqual(changes, 3)
        XCTAssertEqual(store.save.gems, 60); XCTAssertEqual(store.map("summit").coins, 600); XCTAssertEqual(store.save.boosters["rocket"], 2)
        _ = store.claimDaily(doubled: true); XCTAssertEqual(changes, 4)
        XCTAssertTrue(store.saveNow()); XCTAssertEqual(changes, 4)
        watching.cancel()
    }

    /// Gift coins are rides on the current map; a full map passes them on to the newest open one.
    func testGiftsAreCountedInRides() {
        let store = GameStore(inMemory: true, seed: SeedSaves.make("mid", catalog: .shared))
        XCTAssertEqual(store.currentMap, "harbor")
        XCTAssertEqual(store.coins(forRides: 2, on: "harbor"), 900)           // (420 + 455 + 480) / 3 = 451.7
        XCTAssertEqual(store.chest(forLevel: "1-11").first, .coins(900))
        XCTAssertEqual(store.coinMap, "harbor")
        store.testerMaxGear(map: "harbor")
        XCTAssertEqual(store.coinMap, "summit")
        store.testerMaxGear(map: "summit")
        XCTAssertNil(store.coinMap)
        store.testerOpenAll()
        XCTAssertEqual(store.coinMap, "stormridge")
    }

    func testTesterMaxEverything() {
        let store = GameStore(inMemory: true, seed: SeedSaves.make("mid", catalog: .shared))
        let stars = store.save.totalStars
        store.testerMaxEverything()
        for l in LevelCatalog.shared.levels {
            XCTAssertTrue(store.unlocked(l.id), l.id)
            XCTAssertTrue(store.map(l.mapID).isMaxed, l.id); XCTAssertGreaterThanOrEqual(store.map(l.mapID).coins, 99_999, l.id)
        }
        XCTAssertEqual(store.save.gems, 99_999); XCTAssertEqual(store.save.boosters, ["rocket": 99, "magnet": 99])
        XCTAssertEqual(store.save.ownedSkins, Set(Skin.all.map(\.id)))
        XCTAssertEqual(store.save.totalStars, stars, "played results stay")
        // still there after saving and loading
        let again = SaveFile.encode(store.save).flatMap { SaveFile.decode($0) }
        XCTAssertEqual(again?.gems, 99_999); XCTAssertEqual(again?.boosters["rocket"], 99)
        store.testerReset()
        XCTAssertEqual(store.map("summit"), MapSave()); XCTAssertEqual(store.save.gems, 0)
    }

    func testTesterReset() {
        let store = GameStore(inMemory: true, seed: SeedSaves.make("rich", catalog: .shared))
        store.testerReset()
        XCTAssertEqual(store.currentMap, "summit")
        XCTAssertEqual(store.map("summit"), MapSave())
        XCTAssertEqual(store.save.totalStars, 0); XCTAssertEqual(store.ridesEver, 0)
        XCTAssertFalse(store.unlocked("1-12"))
    }

    func testSeedsAreConsistent() {
        let cat = LevelCatalog.shared
        for name in SeedSaves.names {
            let s = SeedSaves.make(name, catalog: cat)
            for (id, m) in s.maps {
                XCTAssertNotNil(Level.of(map: id), "\(name): \(id)")
                XCTAssertGreaterThanOrEqual(m.coins, 0, name)
                XCTAssertTrue(m.gear.values.allSatisfy { (1...MapSave.maxGear).contains($0) }, name)
                if name != "max" { XCTAssertEqual(m.finished, Level.of(map: id).flatMap { s.levels[$0.id]?.finished }, "\(name): \(id)") }
            }
            for id in s.levels.keys { XCTAssertNotNil(cat.level(id), "\(name): \(id)") }
        }
        XCTAssertTrue(SeedSaves.make("max", catalog: cat).levelUnlocked("3-11", catalog: cat))
        XCTAssertTrue(SeedSaves.make("mid", catalog: cat).levelUnlocked("1-12", catalog: cat))
        XCTAssertFalse(SeedSaves.make("mid", catalog: cat).levelUnlocked("2-11", catalog: cat))
    }

    /// The build 14 save itself is tested in app/SummitRules (SaveTests). Here: its level ids are this app's maps.
    func testOldLevelIdsMatchTheMapList() {
        XCTAssertEqual(SaveData.oldLevels, Dictionary(uniqueKeysWithValues: CourseV2.maps.prefix(5).map { ($0.levelId, $0.dir) }))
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
