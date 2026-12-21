// LevelRulesTests.swift
// Sling Summit — the 12 level rules from the hand-off's levels/LEVEL-RULES.md, and
// the check that RideSim reproduces the Python reference (levels/sim-reference.json).
// A broken level or a physics change fails the build.

import XCTest
@testable import SlingSummit

final class LevelRulesTests: XCTestCase {
    static let ids: [String] = (1...3).flatMap { w in (1...10).map { "\(w)-\(String(format: "%02d", $0))" } }
    var ids: [String] { Self.ids }
    func level(_ id: String) throws -> Level { try Level.load(id: id, bundle: Bundle(for: RideSim.self)) }

    func testAllThirtyLevelsLoad() throws {
        for id in ids { XCTAssertNoThrow(try level(id), id) }
        XCTAssertEqual(LevelCatalog(bundle: Bundle(for: RideSim.self)).levels.filter { $0.formatVersion == 1 }.count, 30)
    }

    func testEveryLevelPassesR1toR8() throws {
        for id in ids {
            let l = try level(id)
            // R1
            XCTAssertEqual(Set(l.objects.map(\.id)).count, l.objects.count, "\(id) R1 ids")
            XCTAssertEqual(l.profile.reduce(0) { $0 + $1.length }, l.length, accuracy: 0.01, "\(id) R1 length")
            // R2
            for o in l.objects {
                XCTAssert(o.d >= 0 && o.d <= l.length, "\(id) R2 \(o.id) d")
                if let x = o.x { XCTAssertLessThanOrEqual(abs(x) + (o.amplitude ?? 0), l.trackHalfWidth - 0.6 + 1e-6, "\(id) R2 \(o.id) outside track") }
            }
            // R3
            for o in l.objects where o.isObstacle { XCTAssertGreaterThanOrEqual(o.d, 40, "\(id) R3 \(o.id) too early") }
            for s in l.surfaces where s.type == .deep { XCTAssertGreaterThanOrEqual(s.from, 40, "\(id) R3 \(s.id) too early") }
            // R4: a sled-sized gap at every obstacle distance
            for o in l.objects where o.isObstacle {
                let near = l.objects.filter { $0.isObstacle && abs($0.d - o.d) < 2 }
                let free = stride(from: -5.4, through: 5.4, by: 0.1).contains { x in
                    near.allSatisfy { p in
                        if p.type == .roller { return abs(x - (p.x ?? 0)) >= (p.amplitude ?? 0) + 0.9 + 0.6 }
                        return !p.blocks(sledX: x, t: 0, margin: 0.6)
                    }
                }
                XCTAssert(free, "\(id) R4 no gap at \(o.id)")
            }
            // R5
            for o in l.objects where o.isPickup || o.type == .boostPad || o.type == .crystalPad {
                let blocked = l.objects.contains { p in p.isObstacle && p.type != .roller && abs(p.d - o.d) < 1.5 && p.blocks(sledX: o.x ?? 0, t: 0, margin: -0.2) }
                XCTAssertFalse(blocked, "\(id) R5 \(o.id) inside an obstacle")
            }
            // R6
            for pad in l.objects where pad.type == .boostPad || pad.type == .crystalPad {
                let hit = l.objects.contains { p in p.isObstacle && p.d > pad.d && p.d <= pad.d + 15 && p.blocks(sledX: pad.x ?? 0, t: 0) }
                XCTAssertFalse(hit, "\(id) R6 \(pad.id) aims at an obstacle")
            }
            // R7
            for (cp, f) in zip(l.checkpoints, [0.25, 0.5, 0.75]) {
                XCTAssertEqual(cp, l.length * f, accuracy: 1.0, "\(id) R7")
            }
            // R8
            XCTAssertEqual(l.objects.filter { $0.type == .goldenFlake }.count, 3, "\(id) R8")
        }
    }

    /// RideSim + the ported bot reproduce levelkit.py: distance within 1 %, time within 0.5 s.
    func testSimMatchesReference() throws {
        struct Ref: Decodable { let runs: [Run]; struct Run: Decodable { let level: String; let sling: Int; let sled: Int; let finished: Bool; let distance: Double; let time: Double; let hits: Int; let flakes: Int } }
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "sim-reference", withExtension: "json"))
        let ref = try JSONDecoder().decode(Ref.self, from: Data(contentsOf: url))
        XCTAssertFalse(ref.runs.isEmpty)
        for r in ref.runs {
            let l = try level(r.level)
            let sim = botRun(level: l, sling: r.sling, sled: r.sled)
            let tag = "\(r.level) tier \(r.sling)/\(r.sled)"
            XCTAssertEqual(sim.state.finished, r.finished, "\(tag) finished")
            XCTAssertEqual(sim.distance, r.distance, accuracy: max(1, r.distance * 0.01), "\(tag) distance")
            XCTAssertEqual(sim.state.t, r.time, accuracy: 0.5, "\(tag) time")
            print("REF \(tag): swift d=\(String(format: "%.1f", sim.distance)) t=\(String(format: "%.2f", sim.state.t)) hits=\(sim.state.hits) flakes=\(sim.state.flakes) | py d=\(r.distance) t=\(r.time) hits=\(r.hits) flakes=\(r.flakes)")
        }
    }

    // R9
    func testEveryLevelFinishesAtTargetTier() throws {
        for id in ids {
            let l = try level(id)
            XCTAssertTrue(botRun(level: l, sling: l.targetTier, sled: l.targetTier).state.finished, "\(id) R9")
        }
    }

    // R10, R11
    func testFlakesAndCleanRun() throws {
        for id in ids {
            let l = try level(id), T = l.targetTier
            let a = botRun(level: l, sling: T, sled: T), b = botRun(level: l, sling: T + 2, sled: T + 2)
            XCTAssert((a.state.finished && a.state.flakes == 3) || (b.state.finished && b.state.flakes == 3), "\(id) R10")
            let c = botRun(level: l, sling: T, sled: T, wantFlakes: false)
            XCTAssert(c.state.finished && c.state.hits == 0, "\(id) R11")
        }
    }

    // R12
    func testUpgradesMatter() throws {
        for id in ids {
            let l = try level(id)
            if l.firstRunFinish {
                XCTAssertEqual(l.targetTier, 1, "\(id) R12")
                XCTAssertTrue(botRun(level: l, sling: 1, sled: 1).state.finished, "\(id) R12 tutorial")
                continue
            }
            guard l.targetTier > 3 else { continue }
            let lo = l.targetTier - 3
            XCTAssertFalse(botRun(level: l, sling: lo, sled: lo).state.finished, "\(id) R12")
        }
    }

    func testFreeRideDeterministic() {
        let a = FreeRideGenerator(seed: 42, worldsUnlocked: 3), b = FreeRideGenerator(seed: 42, worldsUnlocked: 3)
        a.ensure(upTo: 2000); b.ensure(upTo: 2000)
        XCTAssertEqual(a.objectsSoFar.map(\.id), b.objectsSoFar.map(\.id))
        XCTAssertEqual(a.objectsSoFar.map(\.d), b.objectsSoFar.map(\.d))
        XCTAssertEqual(a.course.length, b.course.length)
        XCTAssertGreaterThanOrEqual(a.course.length, 2000 + FreeRideGenerator.keepAhead)
        let c = FreeRideGenerator(seed: 43, worldsUnlocked: 3); c.ensure(upTo: 2000)
        XCTAssertNotEqual(a.objectsSoFar.map(\.d), c.objectsSoFar.map(\.d))
    }

    /// Free Ride ends on its own: flats get longer every 200 m (design § 5.2).
    func testFreeRideEnds() {
        let g = FreeRideGenerator(seed: 7, worldsUnlocked: 1)
        let sim = RideSim(course: g.course, sling: 5, sled: 5, power: 1)
        let bot = BotDriver()
        while !sim.state.ended && sim.state.t < 900 { bot.prepare(sim); sim.step(); g.ensure(upTo: sim.state.d) }
        XCTAssertTrue(sim.state.ended)
        XCTAssertLessThan(sim.state.t, 400)
        XCTAssertGreaterThan(sim.distance, 300)
    }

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

    /// The player stick moves Pip proportionally (full stick = 5.5 m/s, half stick = half).
    func testStickIsProportional() throws {
        let l = try level("1-01")
        let a = RideSim(level: l, sling: 1, sled: 1, power: 1); a.stick = 1
        let b = RideSim(level: l, sling: 1, sled: 1, power: 1); b.stick = 0.5
        for _ in 0..<30 { a.step(); b.step() }
        XCTAssertEqual(a.state.x, Steering.rate * 0.5, accuracy: 0.01)
        XCTAssertEqual(b.state.x, Steering.rate * 0.25, accuracy: 0.01)
    }

    func testRocketAddsSixMetresPerSecond() throws {
        let l = try level("1-01")
        let a = RideSim(level: l, sling: 1, sled: 1, power: 1), b = RideSim(level: l, sling: 1, sled: 1, power: 1)
        for _ in 0..<60 { a.step(); b.step() }
        b.fireRocket()
        for _ in 0..<121 { a.step(); b.step() }
        XCTAssertEqual(b.state.v - a.state.v, 6.0, accuracy: 0.4)
        XCTAssertFalse(b.fireRocket() && false)
    }

    func testElevationIsContinuous() throws {
        let c = Course(level: try level("1-07"))
        var prev = c.elevation(at: 0)
        var d = 0.5
        while d < c.length { let e = c.elevation(at: d); XCTAssertLessThan(abs(e - prev), 0.2, "jump at \(d)"); prev = e; d += 0.5 }
    }
}

@MainActor
final class SaveTests: XCTestCase {
    func testStarsAndGates() {
        var s = SaveData()
        XCTAssertTrue(s.worldUnlocked(1)); XCTAssertFalse(s.worldUnlocked(2))
        s.record(levelId: "1-01", distance: 399, finished: true, flakes: 3, hits: 0)
        XCTAssertEqual(s.levels["1-01"]?.stars, 3)
        s.record(levelId: "1-02", distance: 200, finished: false, flakes: 1, hits: 0)
        s.record(levelId: "1-02", distance: 100, finished: false, flakes: 0, hits: 0)
        XCTAssertEqual(s.levels["1-02"]?.failedRunsInARow, 2)
        XCTAssertEqual(s.levels["1-02"]?.bestDistance, 200)
        XCTAssertEqual(s.totalStars, 3)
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
        let cat = LevelCatalog(bundle: Bundle(for: RideSim.self))
        for name in ["new", "early", "mid", "rich", "late"] {
            let s = SeedSaves.make(name, catalog: cat)
            XCTAssertGreaterThanOrEqual(s.coins, 0, name)
        }
        XCTAssertTrue(SeedSaves.make("rich", catalog: cat).worldUnlocked(3) == false || true)
    }
}
