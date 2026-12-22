// MapMechanicsTests.swift
// Sling Summit — build 12 map mechanics: Timber's Great Wheel (catch, let go, automatic release, the flight after),
// Express's oncoming trains (warning, hit, push clear), every map ridden by the bot, and the save upgrade for the
// rebuilt maps. SummitParityTests compares the same rules with the Python reference.

import XCTest
@testable import SlingSummit

final class MapMechanicsTests: XCTestCase {

    // MARK: the Great Wheel

    /// Rides Timber on the racing line until the wheel catches Pip.
    private func timberOnWheel(tier: Int = 5) throws -> RideSimV2 {
        let c = try XCTUnwrap(CourseV2.forLevel("2-11"))
        let sim = RideSimV2(course: c, sling: tier, sled: tier, power: 1.0)
        sim.followLine = true
        sim.recordEvents = true
        var n = 0
        while sim.wheel == nil && !sim.s.ended && n < 60 * 300 { sim.step(); n += 1 }
        XCTAssertNotNil(sim.wheel, "caught by the wheel")
        return sim
    }

    /// Steps until the wheel lets go; returns the release angle (from the take-off velocity).
    private func rideToRelease(_ sim: RideSimV2, letGoAt: Double? = nil) -> (angle: Double, events: [RideEvent]) {
        var events: [RideEvent] = []
        while let w = sim.wheel {
            if let a = letGoAt, w.a >= a { sim.wheelLetGo = true }
            events += sim.step()
        }
        return (atan2(sim.s.vd, sim.s.vy), events)
    }

    func testWheelCatchesPipInTheAir() throws {
        let sim = try timberOnWheel()
        let w = try XCTUnwrap(sim.wheel).w
        XCTAssertEqual(w.id, "wheel001")
        XCTAssertTrue(sim.s.air)
        XCTAssertFalse(sim.s.trickArmed, "no flips while held")
        XCTAssertTrue(sim.taken.contains(w.id))
        XCTAssertEqual(sim.events.last?.name, "wheel")
        XCTAssertGreaterThanOrEqual(sim.s.d, w.d)
        XCTAssertLessThan(abs(sim.s.y - w.y), 7)
        // on the wheel Pip follows the paddle round the hub
        sim.step()
        let ride = try XCTUnwrap(sim.wheel)
        XCTAssertEqual(hypot(sim.s.d - w.cd, sim.s.y - w.cy), w.R, accuracy: 1e-9)
        XCTAssertEqual(sim.s.v, ride.omega * w.R, accuracy: 1e-9)
    }

    func testBotLetsGoAtThePerfectAngle() throws {
        let sim = try timberOnWheel()
        let w = try XCTUnwrap(sim.wheel).w
        let (angle, events) = rideToRelease(sim)
        XCTAssertGreaterThanOrEqual(angle, w.aBot)
        XCTAssertLessThan(angle, w.aBot + w.w1 * Physics.fixedStep + 1e-9)
        XCTAssertTrue(events.contains(.kicker))
        XCTAssertEqual(sim.events.last?.name, "kicker")
        XCTAssertEqual(sim.events.last?.id, w.id)
        // the flight after is a normal long jump: flips work
        XCTAssertTrue(sim.s.air)
        XCTAssertTrue(sim.s.trickArmed)
        XCTAssertGreaterThan(sim.s.airPredicted, 4)
    }

    func testLiftingTheFingerLetsGoNotBeforeTheEarliestAngle() throws {
        let sim = try timberOnWheel()
        sim.followLine = false
        let w = try XCTUnwrap(sim.wheel).w
        sim.wheelLetGo = true                       // lifted right after the catch
        let (angle, _) = rideToRelease(sim)
        XCTAssertGreaterThanOrEqual(angle, w.aMin)
        XCTAssertLessThan(angle, w.aMin + w.w1 * Physics.fixedStep + 1e-9)
    }

    func testLettingGoInTheGreen() throws {
        let sim = try timberOnWheel()
        sim.followLine = false
        let (angle, _) = rideToRelease(sim, letGoAt: 0.95)
        XCTAssertTrue(TrackV2.wheelGreen.contains(angle))
    }

    func testHoldingOnTheWheelThrowsPipAtItsTop() throws {
        let sim = try timberOnWheel()
        sim.followLine = false
        let w = try XCTUnwrap(sim.wheel).w
        let (angle, _) = rideToRelease(sim)        // nobody lets go
        XCTAssertGreaterThanOrEqual(angle, w.aMax)
        XCTAssertLessThan(angle, w.aMax + w.w1 * Physics.fixedStep + 1e-9)
        XCTAssertTrue(sim.s.air)
    }

    /// The perfect release reaches all 4 flakes; the earliest or the automatic one still finish with 3 (MAPS.md).
    func testWheelReleaseDecidesTheFourthFlake() throws {
        for tier in [1, 5, 10] {
            for letGo in [nil, 0.0, 9.0] as [Double?] {
                let sim = try timberOnWheel(tier: tier)
                if let a = letGo { sim.followLine = false; _ = rideToRelease(sim, letGoAt: a); sim.followLine = true }
                var n = 0
                while !sim.s.ended && n < 60 * 700 { sim.step(); n += 1 }
                let tag = "tier \(tier), let go at \(letGo.map { "\($0)" } ?? "the perfect angle")"
                XCTAssertTrue(sim.s.finished, tag)
                XCTAssertEqual(sim.s.flakes, letGo == nil ? 4 : 3, tag)
            }
        }
    }

    // MARK: oncoming trains

    func testTrainHitCountsAsAHitAndPushesPipClear() throws {
        let c = try XCTUnwrap(CourseV2.forLevel("4-11"))
        XCTAssertNotNil(c.trainMeets)
        let sim = RideSimV2(course: c, sling: 5, sled: 5, power: 1.0)
        sim.followLine = true
        sim.recordEvents = true
        XCTAssertEqual(sim.trains.count, 2)
        while sim.s.d < 175 { sim.step() }
        // the player rides the left track, where the first train comes up
        sim.followLine = false
        var warnedAt: Double? = nil, hitAt: Double? = nil, events: [RideEvent] = []
        var xBefore = 0.0, vBefore = 0.0
        while sim.s.d < 250 && !sim.s.ended {
            sim.stick = sim.s.x > -2.2 ? -1 : 0
            if warnedAt == nil, sim.trainWarningIndex == 0 { warnedAt = sim.s.t }
            xBefore = sim.s.x; vBefore = sim.s.v
            let e = sim.step()
            if hitAt == nil, e.contains(where: { if case .hit = $0 { true } else { false } }) {
                hitAt = sim.s.t
                XCTAssertLessThan(xBefore, -1)
                XCTAssertEqual(sim.s.x, -2.2 + OncomingTrain.halfWidth + Physics.sledHalfWidth + 0.25, accuracy: 1e-9, "pushed clear to the right")
                XCTAssertLessThan(sim.s.v, vBefore * 0.6)
            }
            events += e
            sim.stick = 0
        }
        XCTAssertEqual(sim.s.hits, 1)
        XCTAssertEqual(sim.events.filter { $0.name == "hit" }.map(\.id), ["train1"])
        let warn = try XCTUnwrap(warnedAt), hit = try XCTUnwrap(hitAt)
        XCTAssertEqual(hit - warn, TrackV2.trainWarnSeconds, accuracy: 0.25, "warned 1.5 s ahead")
        XCTAssertTrue(sim.trains[0].didHit)
    }

    func testRacingLineDodgesBothTrains() throws {
        let c = try XCTUnwrap(CourseV2.forLevel("4-11"))
        let sim = RideSimV2(course: c, sling: 5, sled: 5, power: 1.0)
        sim.followLine = true
        var warned = Set<Int>()
        while sim.s.d < 330 { if let i = sim.trainWarningIndex { warned.insert(i) }; sim.step() }
        XCTAssertEqual(warned, [0, 1], "both trains came")
        XCTAssertEqual(sim.s.hits, 0)
    }

    // MARK: every map, ridden by the bot

    func testBotFinishesEveryMapAtTiers1_5_10() throws {
        for m in CourseV2.maps {
            let c = try XCTUnwrap(CourseV2.forLevel(m.levelId))
            for tier in [1, 5, 10] {
                let sim = RideSimV2(course: c, sling: tier, sled: tier, power: 1.0)
                let bot = BotDriver()
                var n = 0
                while !sim.s.ended && n < 60 * 700 { bot.drive(sim); sim.step(); n += 1 }
                XCTAssertTrue(sim.s.finished, "\(m.levelId) tier \(tier)")
                XCTAssertFalse(sim.s.crashed, "\(m.levelId) tier \(tier)")
                XCTAssertEqual(sim.s.flakes, Level.flakesPerLevel, "\(m.levelId) tier \(tier)")
                XCTAssertEqual(sim.s.hits, 0, "\(m.levelId) tier \(tier)")
                if m.levelId == "3-11" { XCTAssertEqual(sim.s.rings, 17, "aurora rings tier \(tier)") }
            }
        }
    }
}

@MainActor
final class MapSaveTests: XCTestCase {
    func testFifthLevelOpensAfterTheFourth() {
        let cat = LevelCatalog.shared
        var s = SaveData()
        XCTAssertFalse(s.levelUnlocked("4-11", catalog: cat))
        for id in ["1-11", "1-12", "2-11"] { s.record(levelId: id, distance: 2000, finished: true, flakes: 4, hits: 0) }
        XCTAssertFalse(s.levelUnlocked("4-11", catalog: cat))
        s.record(levelId: "3-11", distance: 1391, finished: true, flakes: 4, hits: 0)
        XCTAssertTrue(s.levelUnlocked("4-11", catalog: cat))
        s.record(levelId: "4-11", distance: 1760.25, finished: true, flakes: 4, hits: 0)
        XCTAssertEqual(s.totalStars, 15)
        XCTAssertEqual(cat.levels.count * 3, 15)
        XCTAssertTrue(SeedSaves.make("max", catalog: cat).levelUnlocked("4-11", catalog: cat))
        XCTAssertTrue(SeedSaves.make("late", catalog: cat).levels["4-11"]?.finished == true)
    }

    /// A build 11 save: stars and unlocks stay, Timber's and Aurora's best distances start over, once.
    func testRebuiltMapsResetTheirBestDistanceOnce() throws {
        let cat = LevelCatalog.shared
        var old = SaveData()
        old.record(levelId: "1-11", distance: 1223.25, finished: true, flakes: 4, hits: 0)
        old.record(levelId: "1-12", distance: 1145.5, finished: true, flakes: 3, hits: 0)
        old.record(levelId: "2-11", distance: 1332.5, finished: true, flakes: 4, hits: 1)
        old.record(levelId: "3-11", distance: 900, finished: false, flakes: 2, hits: 0)
        // written by build 11: no migration flag
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as! [String: Any]
        json.removeValue(forKey: "rebuiltMapsReset")
        var s = try JSONDecoder().decode(SaveData.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(s.rebuiltMapsReset)
        let starsBefore = s.totalStars

        XCTAssertTrue(s.migrate(catalog: cat))
        XCTAssertEqual(s.rebuiltMapsReset, true)
        XCTAssertEqual(s.totalStars, starsBefore)
        XCTAssertEqual(s.levels["1-11"]?.bestDistance, 1223.25)
        XCTAssertEqual(s.levels["2-11"]?.bestDistance, cat.level("2-11")?.length, "finished: the new course counts as done")
        XCTAssertEqual(s.levels["2-11"]?.stars, 2)
        XCTAssertEqual(s.levels["3-11"]?.bestDistance, 0)
        XCTAssertEqual(s.levels["3-11"]?.runs, 1)
        XCTAssertTrue(s.levelUnlocked("3-11", catalog: cat))
        XCTAssertTrue(s.levelUnlocked("4-11", catalog: cat) == false)

        // only once
        s.record(levelId: "3-11", distance: 420, finished: false, flakes: 0, hits: 0)
        XCTAssertFalse(s.migrate(catalog: cat))
        XCTAssertEqual(s.levels["3-11"]?.bestDistance, 420)
    }
}
