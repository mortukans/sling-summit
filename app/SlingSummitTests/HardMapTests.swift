// HardMapTests.swift
// Sling Summit — levels 6–8 in the real ride: traps, rescues, moving hazards, sliding platforms. The rules themselves are
// tested in SummitRules (testHardMaps); here they run inside RideSimV2 on the bundled courses.
// Owner: agent 10

import XCTest
@testable import SlingSummit

final class HardMapTests: XCTestCase {
    private static var loaded: [String: CourseV2] = [:]
    /// Straight from the bundle: works before the maps are in the level list.
    private func course(_ map: String) throws -> CourseV2 {
        if let c = Self.loaded[map] { return c }
        let url = try XCTUnwrap(Bundle.main.url(forResource: map, withExtension: "json", subdirectory: "Art3D/\(map)"), map)
        let c = CourseV2(data: try JSONDecoder().decode(CourseV2Data.self, from: Data(contentsOf: url)))
        c.artDir = map
        Self.loaded[map] = c
        return c
    }
    private let maps = ["clockwork", "boiling", "stormridge"]

    private func ride(_ c: CourseV2, tier: Int, bot: Bool) -> RideSimV2 {
        let sim = RideSimV2(course: c, sling: tier, sled: tier, power: 1)
        sim.followLine = bot
        sim.quickStop = !bot
        return sim
    }
    private func finish(_ sim: RideSimV2, eachStep: (Double) -> Void = { _ in }) {
        var n = 0
        while !sim.s.ended && n < 60 * 400 { let d = sim.s.d; sim.step(); eachStep(d); n += 1 }
    }

    func testCoursesDecode() throws {
        for (map, timed, movers, traps) in [("clockwork", 15, 7, 0), ("boiling", 19, 0, 0), ("stormridge", 16, 4, 0)] {
            let hard = try XCTUnwrap(course(map).data.hard, map)
            XCTAssertEqual(hard.timed.count, timed, map)
            XCTAssertEqual(hard.movers.count, movers, map)
            XCTAssertGreaterThan(hard.traps.count, traps, map)
            XCTAssertEqual(try course(map).data.hazards.count, hard.timed.count + hard.geysers.count, map)
        }
        XCTAssertEqual(try maps.reduce(0) { $0 + (try course($1).data.hard?.traps.count ?? 0) }, 29)
        XCTAssertEqual(try course("clockwork").objects.filter { $0.on?.text != nil }.count, 5, "kickers on sliding cogs")
    }

    func testOldLevelsHaveNoHardRules() {
        for m in CourseV2.maps where !maps.contains(m.dir) {
            guard let c = CourseV2.forLevel(m.levelId) else { return XCTFail(m.levelId) }
            XCTAssertNil(c.data.hard, m.dir)
            XCTAssertNil(RideSimV2(course: c, sling: 1, sled: 1, power: 1).hardRide, m.dir)
        }
    }

    /// The card's "Done when": no steering ends in the first trap on all three maps.
    func testNoSteeringEndsInTheFirstTrap() throws {
        for map in maps {
            let c = try course(map), first = try XCTUnwrap(c.data.hard?.traps.min { $0.d0 < $1.d0 })
            for tier in [1, 5, 10] {
                let sim = ride(c, tier: tier, bot: false)
                finish(sim)
                XCTAssertEqual(sim.trappedIn?.id, first.id, "\(map) tier \(tier), stopped at \(sim.s.d)")
                XCTAssertFalse(sim.s.finished)
            }
        }
    }

    func testRacingLineFinishes() throws {
        for map in maps {
            for tier in [1, 5, 10] {
                let sim = ride(try course(map), tier: tier, bot: true)
                finish(sim)
                XCTAssertTrue(sim.s.finished, "\(map) tier \(tier) ended at \(sim.s.d), trap \(sim.trappedIn?.id ?? "none")")
            }
        }
    }

    /// The card's "Done when": three rides in a row show every hazard at the same place when Pip arrives.
    func testHazardsStandAtTheSamePlaceEveryRide() throws {
        for map in maps {
            let c = try course(map), hard = try XCTUnwrap(c.data.hard)
            var places: [[String: Double]] = []
            for _ in 0..<3 {
                let sim = ride(c, tier: 5, bot: true)
                var at: [String: Double] = [:]
                finish(sim) { d0 in
                    guard let h = sim.hardRide else { return }
                    for t in hard.timed where d0 <= t.d && t.d <= sim.s.d { at[t.id] = t.centre(h.clock, time: sim.s.t) }
                    for p in hard.movers where d0 <= p.d0 && p.d0 <= sim.s.d { at[p.id] = h.offsets[p.id] }
                }
                XCTAssertEqual(at.count, hard.timed.count + hard.movers.count, map)
                places.append(at)
            }
            XCTAssertEqual(places[0], places[1], map)
            XCTAssertEqual(places[1], places[2], map)
        }
    }

    /// The offsets belong to the ride: the shared course must look the same after it.
    func testSharedCourseIsNeverMoved() throws {
        let c = try course("clockwork"), before = c.platforms
        finish(ride(c, tier: 5, bot: true))
        XCTAssertEqual(c.platforms, before)
    }

    func testPlatformQueriesFollowTheOffset() throws {
        let c = try course("clockwork"), p = try XCTUnwrap(c.platforms.first { $0.id == "plat004" })
        let d = p.d0 + 2, x = p.x1 + 0.5
        XCTAssertNotEqual(c.platformAt(d, x)?.p.id, p.id)
        XCTAssertEqual(c.platformAt(d, x, moved: [p.id: 0.8])?.p.id, p.id)
        XCTAssertNotEqual(c.platformAt(d, p.x0 + 0.2, moved: [p.id: 0.8])?.p.id, p.id)
    }

    func testEveryRescueLeadsToTheFinish() throws {
        for map in maps {
            let c = try course(map)
            for trap in try XCTUnwrap(c.data.hard?.traps) {
                for tier in [1, 5, 10] {
                    let sim = ride(c, tier: tier, bot: true)
                    sim.step()
                    sim.trappedIn = trap; sim.s.ended = true
                    sim.pullOut(of: trap)
                    XCTAssertNil(sim.trappedIn)
                    XCTAssertFalse(sim.s.ended)
                    XCTAssertEqual(sim.s.d, trap.rescue)
                    XCTAssertEqual(sim.s.v, trap.rescueSpeed)
                    finish(sim)
                    XCTAssertTrue(sim.s.finished, "\(map) \(trap.id) tier \(tier) ended at \(sim.s.d)")
                }
            }
        }
    }

    func testWarningsComeInTimeAndOnce() throws {
        for map in maps {
            let sim = ride(try course(map), tier: 5, bot: true)
            var warned: [String: Double] = [:], passed = 0
            finish(sim)
            for n in sim.rescue.news {
                switch n.what {
                case .warning(let id, _, _): XCTAssertNil(warned[id], id); warned[id] = n.time
                case .passed(let id, _, _, _): passed += 1; XCTAssertGreaterThanOrEqual(n.time - (warned[id] ?? n.time), 1.5, "\(map) \(id)")
                }
            }
            XCTAssertEqual(passed, warned.count, map)
            XCTAssertGreaterThan(passed, 10, map)
        }
    }

    func testRopeStartsAndEndsAtTheRightPlace() throws {
        let c = try course("boiling")
        var a = RideState(), b = RideState()
        a.d = 210; a.x = 3; a.y = c.baseY(210); b.d = 260; b.x = -1; b.y = c.baseY(260) + 2
        MainActor.assumeIsolated {
            let start = RideController.onRope(from: a, to: b, k: 0, course: c), end = RideController.onRope(from: a, to: b, k: 1, course: c)
            XCTAssertEqual(start.d, a.d, accuracy: 1e-6); XCTAssertEqual(start.y, a.y, accuracy: 1e-6)
            XCTAssertEqual(end.d, b.d, accuracy: 1e-6); XCTAssertEqual(end.x, b.x, accuracy: 1e-6); XCTAssertEqual(end.y, b.y, accuracy: 1e-6)
        }
    }

    /// Every line of the three files becomes an item with a model that is in the bundle (or a known place without one).
    func testMovingThingsHaveTheirModels() throws {
        for map in maps {
            let c = try course(map)
            try MainActor.assumeIsolated {
                let items = MovingThings.load(c)
                XCTAssertGreaterThan(items.count, 90, map)
                XCTAssertEqual(Set(items.map(\.key)).count, items.count, "\(map): keys are unique")
                for m in Set(items.compactMap(\.model)) {
                    XCTAssertNotNil(Bundle.main.url(forResource: m, withExtension: "usdz", subdirectory: "Art3D/\(map)/objects"), "\(map) \(m)")
                }
                let ids = Set(try XCTUnwrap(c.data.hard).timed.map(\.id) + XCTUnwrap(c.data.hard).movers.map(\.id))
                XCTAssertTrue(ids.isSubset(of: Set(items.compactMap(\.hazard))), "\(map): not drawn \(ids.subtracting(items.compactMap(\.hazard)))")
            }
        }
    }
}

/// The picture of Pip follows the ramp of a kicker; the ride itself knows nothing of it.
final class RampLiftTests: XCTestCase {
    func testPipIsLiftedOnlyOnTheRamp() throws {
        for id in ["1-11", "5-11", "6-11", "7-11"] {
            let c = try XCTUnwrap(CourseV2.forLevel(id))
            let o = try XCTUnwrap(c.data.objects.first { $0.type == "kicker" && $0.style != "skijump" && $0.on == nil })
            let long = o.rampLength ?? 4, high = o.lipHeight ?? 1
            XCTAssertEqual(c.rampLift(o.d, o.x, y: o.y).up, high, accuracy: 0.001, id)
            XCTAssertEqual(c.rampLift(o.d - long * 0.75, o.x, y: c.ground(o.d - long * 0.75, o.x, below: o.y + 1.5).y).up, high * 0.125, accuracy: 0.01, id)
            XCTAssertEqual(c.rampLift(o.d - long - 0.1, o.x, y: o.y).up, 0, id)
            XCTAssertEqual(c.rampLift(o.d + 0.1, o.x, y: o.y).up, 0, accuracy: 0.001, id)
            XCTAssertEqual(c.rampLift(o.d - 0.5, o.x + (o.width ?? 3) / 2 + 0.5, y: o.y).up, 0, id)
        }
    }
}
