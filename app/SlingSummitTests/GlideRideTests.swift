// GlideRideTests.swift
// Sling Summit — the glide meter decides how far Pip gets, the ride is paid and saved once, and every moment of a ride
// is reported once, in the right order. The numbers were checked with a replay of the same rules on the bundled courses.

import XCTest
@testable import SlingSummit

/// Hears every GameEvent. Listeners can't be removed, so all tests share one.
@MainActor
private final class EventLog {
    static let shared = EventLog()
    private(set) var events: [GameEvent] = []
    private(set) var frames: [RideFrame] = []
    private init() {
        GameEvents.shared.listen { e in EventLog.shared.events.append(e) }
        GameEvents.shared.listenFrames { f in EventLog.shared.frames.append(f) }
    }
    func clear() { events = []; frames = [] }
    /// "landed(airTime: 0.7, …)" → "landed"
    var names: [String] { events.map { String(String(describing: $0).prefix { $0 != "(" }) } }
}

@MainActor
final class GlideRideTests: XCTestCase {

    /// A player's ride (glide meter, quick stop) on the racing line.
    private func ride(_ levelId: String, map: String, gear: Int, meter: Bool = true) throws -> RideSimV2 {
        let c = try XCTUnwrap(CourseV2.forLevel(levelId))
        var save = MapSave()
        save.gear = [.sling: gear, .sled: gear, .income: gear]
        let sim = RideSimV2(course: c, sling: gear, sled: gear, power: 1.0)
        sim.followLine = true
        sim.quickStop = true
        if meter { sim.glide = GlideMeter(save: save, eco: EconomyFiles.economy(map)) }
        return sim
    }

    private func finish(_ sim: RideSimV2) {
        var n = 0
        while !sim.s.ended && n < 60 * 300 { sim.step(); n += 1 }
        XCTAssertTrue(sim.s.ended)
    }

    // MARK: how far

    func testFirstRideOnFrostfieldEndsAt30To35Percent() throws {
        let sim = try ride("1-11", map: "summit", gear: 1)
        finish(sim)
        XCTAssertFalse(sim.s.finished)
        XCTAssertFalse(sim.s.crashed)
        XCTAssertEqual(sim.glideLeft, 0)
        XCTAssertGreaterThanOrEqual(sim.progress, 0.30)
        XCTAssertLessThanOrEqual(sim.progress, 0.35)
    }

    func testEverythingAtLevel10FinishesAllMaps() throws {
        for m in CourseV2.maps {
            let sim = try ride(m.levelId, map: m.dir, gear: 10)
            finish(sim)
            XCTAssertTrue(sim.s.finished, m.dir)
            XCTAssertGreaterThan(sim.glideLeft, 0, m.dir)
        }
    }

    /// The meter only ever brakes: until it is empty the ride is the same to the last bit.
    func testMeterChangesNothingWhileItIsntEmpty() throws {
        let a = try ride("1-11", map: "summit", gear: 1), b = try ride("1-11", map: "summit", gear: 1, meter: false)
        var steps = 0
        while a.glideLeft > 0 && !a.s.ended && steps < 60 * 300 {
            a.step(); b.step(); steps += 1
            guard a.s.d == b.s.d, a.s.x == b.s.x, a.s.y == b.s.y, a.s.v == b.s.v else { return XCTFail("differs at \(a.s.d) m") }
        }
        XCTAssertGreaterThan(steps, 600)
    }

    /// Empty on the ground: he stands within about 40 m, downhill too.
    func testEmptyMeterStopsWithinFortyMetres() throws {
        let sim = try ride("1-11", map: "summit", gear: 1)
        var emptyAt: Double? = nil
        var n = 0
        while !sim.s.ended && n < 60 * 300 {
            if sim.step().contains(.glideEmpty) { emptyAt = sim.s.d }
            n += 1
        }
        let d = try XCTUnwrap(emptyAt)
        XCTAssertGreaterThan(sim.s.d - d, 10, "slows down, doesn't freeze")
        XCTAssertLessThan(sim.s.d - d, 40)
    }

    // MARK: refills

    func testRefills() throws {
        let sim = try ride("1-11", map: "summit", gear: 1)
        func after(_ e: [RideEvent]) -> (gain: Double, events: [RideEvent]) {
            let before = sim.glide?.refilled ?? 0
            sim.pending = e
            sim.glideEvents()
            return ((sim.glide?.refilled ?? 0) - before, sim.pending.filter { $0 == .glideRefilled })
        }
        XCTAssertEqual(after([.landed(.clean, airTime: 0.7)]).gain, 0.004, accuracy: 1e-9)
        XCTAssertEqual(after([.landed(.clean, airTime: 0.5)]).gain, 0, "too short")
        XCTAssertEqual(after([.landed(.hard, airTime: 1.5)]).gain, 0, "not clean")
        XCTAssertTrue(after([.coin]).events.isEmpty)
        let all = after([.flipLanded(-1), .target(coins: 20, bull: true), .landed(.clean, airTime: 1.4)])
        XCTAssertEqual(all.gain, 0.027, accuracy: 1e-9)
        XCTAssertEqual(all.events.count, 1, "one landing, one refill")
        for _ in 0..<20 { _ = after([.flipLanded(1)]) }
        XCTAssertEqual(sim.glide?.refilled ?? 0, GlideMeter.refillCap, accuracy: 1e-9)
        XCTAssertTrue(after([.flipLanded(1)]).events.isEmpty, "nothing added, nothing reported")
    }

    // MARK: one whole ride through RideController

    func testOneRideReportsEverythingOnceAndInOrder() throws {
        let log = EventLog.shared
        let store = GameStore(inMemory: true)
        let level = try XCTUnwrap(store.catalog.level("1-11"))
        let c = RideController(mode: .level(level), store: store)
        log.clear()

        c.pullChanged(0)
        c.pullChanged(60)
        c.pullChanged(60)
        c.pullChanged(200)
        c.power = 1
        XCTAssertTrue(c.release())
        c.simV2?.followLine = true
        var n = 0
        while c.phase == .riding && n < 60 * 120 { c.tick(dt: Physics.fixedStep); n += 1 }

        let names = log.names
        func count(_ s: String) -> Int { names.filter { $0 == s }.count }
        func at(_ s: String) throws -> Int { try XCTUnwrap(names.firstIndex(of: s), s) }

        XCTAssertEqual(Array(names.prefix(4)), ["pullStarted", "pulled", "pulled", "launched"])
        XCTAssertEqual(names.last, "rideEnded")
        for once in ["pullStarted", "launched", "glideLow", "glideEmpty", "rideEnded"] { XCTAssertEqual(count(once), 1, once) }
        XCTAssertLessThan(try at("glideLow"), try at("glideEmpty"))
        XCTAssertEqual(count("pullCancelled") + count("wipeout") + count("paused"), 0)
        XCTAssertGreaterThan(count("landed"), 3)

        // in the air and down again, in turns
        var inAir = false
        for name in names where name == "takeoff" || name == "landed" {
            XCTAssertEqual(inAir, name == "landed", "\(name) out of turn")
            inAir = name == "takeoff"
        }
        // a refill belongs to a touchdown
        for (i, name) in names.enumerated() where name == "glideRefilled" {
            XCTAssertTrue(names[..<i].suffix(4).contains("landed"))
        }

        // one frame per tick; the meter only grows with a refill and ends empty
        XCTAssertEqual(log.frames.count, n)
        XCTAssertEqual(log.frames.last?.map, "summit")
        XCTAssertEqual(log.frames.last?.glide, 0)

        // paid and saved once, before the results
        guard case .rideEnded(let r)? = log.events.last else { return XCTFail("no rideEnded") }
        XCTAssertEqual(c.phase, .results)
        XCTAssertGreaterThan(r.progress, 0.30)
        XCTAssertLessThan(r.progress, 0.35)
        XCTAssertFalse(r.finished)
        XCTAssertNil(r.fellAt)
        XCTAssertEqual(r.rideNumberOnMap, 1)
        let points = Double(r.coins) + 100 * r.progress
        XCTAssertEqual(r.reward, rideReward(points: points, incomeLevel: 1, eco: store.economy("summit")))
        XCTAssertEqual(c.summary.earned, r.reward)
        XCTAssertEqual(c.summary.coinValue + c.summary.targetValue + c.summary.progressValue + c.summary.incomeBonus, r.reward)
        XCTAssertEqual(store.map("summit").coins, r.reward)
        XCTAssertEqual(store.map("summit").lastRewards, [r.reward])
        XCTAssertEqual(store.map("summit").ridesBeforeFirstFinish, 1)
        XCTAssertEqual(store.map("harbor"), MapSave(), "other maps don't change")
        XCTAssertEqual(store.ridesEver, 1)

        c.finishRide()
        c.quitRide()
        XCTAssertEqual(store.map("summit").coins, r.reward, "paid once")
        XCTAssertEqual(EventLog.shared.names.filter { $0 == "rideEnded" }.count, 1)
    }

    func testCancelledPullAndQuittingFromPause() throws {
        let log = EventLog.shared
        let store = GameStore(inMemory: true)
        let level = try XCTUnwrap(store.catalog.level("1-11"))
        let c = RideController(mode: .level(level), store: store)
        log.clear()
        XCTAssertFalse(c.release(), "a tap isn't a pull")
        XCTAssertTrue(log.names.isEmpty)
        c.pullChanged(10)
        XCTAssertFalse(c.release())
        XCTAssertEqual(log.names, ["pullStarted", "pulled", "pullCancelled"])

        c.launch(power: 1)
        c.simV2?.followLine = true
        for _ in 0..<600 { c.tick(dt: Physics.fixedStep) }
        c.pause()
        c.quitRide()
        XCTAssertEqual(Array(log.names.suffix(2)), ["paused", "rideEnded"])
        XCTAssertEqual(c.phase, .paused, "no result card")
        XCTAssertGreaterThan(store.map("summit").coins, 0)
        XCTAssertEqual(store.map("summit").coins, c.summary.earned)
    }

    /// Golden flakes are saved one by one: the best set of a single ride.
    func testFlakesAndFirstFinishAreSaved() throws {
        let log = EventLog.shared
        let store = GameStore(inMemory: true)
        store.change("summit") { $0.gear = [.sling: 10, .sled: 10, .income: 10]; $0.flakes = 0b0101 }
        let level = try XCTUnwrap(store.catalog.level("1-11"))
        let c = RideController(mode: .level(level), store: store)
        log.clear()
        c.launch(power: 1)
        c.simV2?.followLine = true
        var n = 0
        while c.phase == .riding && n < 60 * 120 { c.tick(dt: Physics.fixedStep); n += 1 }
        XCTAssertEqual(c.phase, .levelComplete)
        var flakes: [Int] = []
        for e in log.events { if case .flake(let i) = e { flakes.append(i) } }
        XCTAssertEqual(flakes, [0, 1, 2, 3])
        XCTAssertEqual(store.map("summit").flakes, 0b1111)
        XCTAssertTrue(store.map("summit").finished)
        guard case .rideEnded(let r)? = log.events.last else { return XCTFail("no rideEnded") }
        XCTAssertTrue(r.firstFinish)
        XCTAssertEqual(r.flakes, 0b1111)
        XCTAssertEqual(r.stars, 3)
    }

    // MARK: a fall into a snow trap (levels 6–8)

    private func trapped(gear: Int) throws -> (c: RideController, store: GameStore, trap: SnowTrap) {
        let store = GameStore(inMemory: true)
        store.save.allLevelsOpen = true
        store.save.gems = 100
        store.change("clockwork") { $0.gear = [.sling: gear, .sled: gear, .income: 1] }
        let c = RideController(mode: .level(try XCTUnwrap(store.catalog.levels.first { $0.mapID == "clockwork" })), store: store)
        c.launch(power: 1)
        let sim = try XCTUnwrap(c.simV2), trap = try XCTUnwrap(sim.c.data.hard?.traps.last)
        sim.s.d = trap.d0 + 5; sim.s.y = sim.c.baseY(sim.s.d); sim.s.air = false; sim.s.v = 0
        sim.trappedIn = trap; sim.s.ended = true
        return (c, store, trap)
    }

    /// Pulled out on an empty glide meter he would stop again at once: nobody is asked to pay for that.
    func testNoRescueIsSoldOnAnEmptyGlideMeter() throws {
        let (c, store, _) = try trapped(gear: 1)
        c.tick(dt: Physics.fixedStep)
        XCTAssertEqual(c.phase, .results)
        XCTAssertEqual(store.save.gems, 100)
        XCTAssertTrue(store.map("clockwork").failsAtSpot.isEmpty, "out of glide is no fall")
    }

    func testARescuedRideWaitsWhenTheAppGoesAway() throws {
        let (c, store, trap) = try trapped(gear: 10)
        c.tick(dt: Physics.fixedStep)
        XCTAssertTrue(c.asksForRescue)
        c.rescueForGems()
        XCTAssertEqual(store.save.gems, 100 - RescueRules.gems)
        c.appWentAway()                          // a call while the rope pulls
        for _ in 0..<40 { c.updateHardMap(dt: 0.1, reduceMotion: false) }
        XCTAssertEqual(c.phase, .paused)
        c.resume()
        XCTAssertEqual(c.phase, .riding)
        XCTAssertGreaterThan(try XCTUnwrap(c.simV2).glideLeft, 0)
        XCTAssertGreaterThanOrEqual(c.state.d, trap.rescue)
        c.quitRide()
    }

    // MARK: a hop before a kicker

    /// A hop right before a kicker isn't reported until it is clear that he misses the kicker: never a lone `landed`.
    func testHopBeforeAMissedKicker() throws {
        let log = EventLog.shared
        let store = GameStore(inMemory: true)
        let level = try XCTUnwrap(store.catalog.level("1-11"))
        let c = RideController(mode: .level(level), store: store)
        c.launch(power: 1)
        let sim = try XCTUnwrap(c.simV2)
        let kicker = try XCTUnwrap(sim.c.objects.first { $0.type == "kicker" })
        sim.s.d = kicker.d - 0.5
        sim.s.x = (try XCTUnwrap(kicker.x0) + XCTUnwrap(kicker.x1)) / 2

        log.clear()
        c.report([.jump(airTime: 0.6)])
        XCTAssertEqual(log.names, [], "the kicker may still take over")
        c.report([.landed(.clean, airTime: 0.6)])
        XCTAssertEqual(log.names, ["takeoff", "landed"], "missed: both, in order")

        log.clear()
        c.report([.jump(airTime: 0.1)])
        c.report([.landed(.clean, airTime: 0.1)])
        XCTAssertEqual(log.names, [], "too small to report")

        c.report([.jump(airTime: 0.1)])
        c.report([.kicker])
        c.report([.landed(.clean, airTime: 1.2)])
        XCTAssertEqual(log.names, ["takeoff", "landed"], "caught: one jump")

        log.clear()
        sim.s.d = kicker.d + 20
        c.report([.jump(airTime: 0.1)])
        c.report([.landed(.clean, airTime: 0.1)])
        XCTAssertEqual(log.names, ["takeoff", "landed"], "no kicker ahead: nothing held back")
    }

    // MARK: the app is killed

    func testKilledRideIsPaidOnceAtTheNextStart() throws {
        let file = RunningRideFile(url: FileManager.default.temporaryDirectory.appendingPathComponent("ride-test.json"))
        file.delete()
        RideController.recordFile = file
        defer { RideController.recordFile = nil; file.delete() }
        let log = EventLog.shared
        let store = GameStore(inMemory: true)
        let level = try XCTUnwrap(store.catalog.level("1-11"))
        let c = RideController(mode: .level(level), store: store)
        c.launch(power: 1)
        XCTAssertNotNil(file.unpaid(in: store.save), "written at the launch")
        c.simV2?.followLine = true
        for _ in 0..<600 { c.tick(dt: Physics.fixedStep) }
        let regular = try XCTUnwrap(file.unpaid(in: store.save))
        XCTAssertGreaterThan(regular.time, 6, "and every few seconds")
        c.appWentAway()
        XCTAssertEqual(c.phase, .paused)
        let ride = try XCTUnwrap(file.unpaid(in: store.save))
        XCTAssertEqual(ride.reward, c.rewardSoFar)
        XCTAssertEqual(ride.map, "summit")

        RideController.payLeftover(into: store)
        XCTAssertEqual(store.map("summit").coins, 0, "the ride is still there")

        // killed: a new process with the same save
        RideController.running = nil
        let next = GameStore(inMemory: true, seed: store.save)
        log.clear()
        RideController.payLeftover(into: next)
        XCTAssertEqual(log.names, ["paused", "rideEnded"])
        XCTAssertEqual(next.map("summit").coins, ride.reward)
        XCTAssertEqual(next.ridesEver, 1)
        XCTAssertEqual(next.progress("1-11").bestDistance, ride.distance, accuracy: 1e-9)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.url.path))
        file.write(ride)                        // killed after the payment, before the record was deleted
        RideController.payLeftover(into: next)
        XCTAssertEqual(next.map("summit").coins, ride.reward, "paid once")
        XCTAssertEqual(next.ridesEver, 1)

        // the normal end pays once and leaves no record
        c.quitRide()
        XCTAssertEqual(store.map("summit").coins, ride.reward)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.url.path))
        c.appWentAway()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.url.path), "nothing is recorded after the payment")
    }
}
