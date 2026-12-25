// FreeSteerTests.swift
// Sling Summit — the owner's rules of 23 December: a little finger is a little tilt, steering never starts a flip, and
// nobody gets round a corner without steering.

import XCTest
@testable import SlingSummit

final class FreeSteerTests: XCTestCase {
    // MARK: the finger

    func testSmallMovementIsASmallTilt() {
        XCTAssertEqual(FreeSteer.stick(0), 0)
        XCTAssertEqual(FreeSteer.stick(2), 0, "a resting finger trembles")
        XCTAssertLessThan(FreeSteer.stick(30), 0.17)
        XCTAssertLessThan(FreeSteer.stick(60), 0.4)
        XCTAssertEqual(FreeSteer.stick(120), 1, accuracy: 0.001)
        XCTAssertEqual(FreeSteer.stick(400), 1, accuracy: 0.001)
        XCTAssertEqual(FreeSteer.stick(-60), -FreeSteer.stick(60))
        var last = 0.0
        for dx in stride(from: 0.0, through: 130, by: 1) { XCTAssertGreaterThanOrEqual(FreeSteer.stick(dx), last); last = FreeSteer.stick(dx) }
    }

    func testTurningBackWorksAtOnce() {
        var middle = 0.0
        for x in [50.0, 150, 260] { middle = FreeSteer.anchor(middle, finger: x) }
        XCTAssertEqual(middle, 140)
        middle = FreeSteer.anchor(middle, finger: 200)               // 60 pt back: half the way, not still full right
        XCTAssertLessThan(FreeSteer.stick(200 - middle), 0.4)
    }

    // MARK: flips

    /// Moves a finger along `path` (pt, one point per frame at 60 Hz) and returns every input that came out.
    private func swipe(_ path: [(Double, Double)]) -> [Double] {
        var s = FlipSwipe()
        return path.map { s.update(dt: 1.0 / 60, finger: ($0.0, $0.1)) }
    }

    func testSteeringNeverFlips() {
        // wide steering with a finger that drifts up and down, slow or fast sideways
        let slow = (0..<120).map { (100 * sin(Double($0) / 20), 45 * sin(Double($0) / 31)) }
        let fast = (0..<60).map { (120 * sin(Double($0) / 6), 40 * sin(Double($0) / 7)) }
        let creeping = (0..<180).map { (0.0, -Double($0)) }          // 60 pt a second straight up
        for path in [slow, fast, creeping] { XCTAssertTrue(swipe(path).allSatisfy { $0 == 0 }) }
    }

    /// Every speed and rhythm of steering, with the finger drifting up and down by a third of the way.
    func testNoRhythmOfSteeringFlips() {
        for w in stride(from: 3.0, through: 14, by: 1) {
            for w2 in stride(from: 0.5, through: 1.3, by: 0.1) {
                for phase in stride(from: 0.0, to: 6.2, by: 0.4) {
                    let path = (0..<180).map { (110 * sin(w * Double($0) / 60), 36 * sin(w * w2 * Double($0) / 60 + phase)) }
                    XCTAssertTrue(swipe(path).allSatisfy { $0 == 0 }, "rhythm \(w) \(w2) \(phase)")
                }
            }
        }
    }

    func testQuickSwipeFlips() {
        let up = (0..<10).map { (Double($0), -9 * Double($0)) }
        XCTAssertEqual(swipe(up).last, 1)
        XCTAssertEqual(swipe(up.map { ($0.0, -$0.1) }).last, -1)
        // holding goes on turning, moving back stops it
        XCTAssertEqual(swipe(up + Array(repeating: (9, -81), count: 40)).last, 1)
        XCTAssertEqual(swipe(up + (0..<10).map { (9, -81 + 5 * Double($0)) }).last, 0)
        var s = FlipSwipe()
        for p in up { _ = s.update(dt: 1.0 / 60, finger: p) }
        XCTAssertEqual(s.update(dt: 1.0 / 60, finger: nil), 0, "finger lifted")
    }

    // MARK: bends

    private func ride(_ id: String, gear: Int, stick: (RideSimV2) -> Double) throws -> RideSimV2 {
        let sim = RideSimV2(course: try XCTUnwrap(CourseV2.forLevel(id)), sling: gear, sled: gear, power: 1)
        sim.freeSteer = true
        var n = 0
        while !sim.s.ended && n < 60 * 300 {
            sim.stick = stick(sim)
            sim.step(); n += 1
            if sim.s.v > 10 { sim.quickStop = true }
        }
        return sim
    }

    func testNobodyFinishesWithoutSteering() throws {
        for m in CourseV2.maps {
            for gear in [1, 5, 10] {
                let sim = try ride(m.levelId, gear: gear) { _ in 0 }
                XCTAssertFalse(sim.s.finished, "\(m.dir) gear \(gear)")
            }
        }
    }

    /// With full tilt there is always a way back from the outer edge.
    func testFullTiltBeatsEveryBend() throws {
        for m in CourseV2.maps {
            let c = try XCTUnwrap(CourseV2.forLevel(m.levelId)), sim = RideSimV2(course: c, sling: 10, sled: 10, power: 1)
            for d in stride(from: 10.0, to: c.length - 10, by: 5) {
                sim.s.d = d; sim.s.v = Physics.maxSpeed; sim.s.x = 0
                let full = Steering.rate * FreeSteer.rate
                XCTAssertGreaterThan(full - abs(sim.bendSlide(rate: full)), 0.3 * full, "\(m.dir) \(d)")
            }
        }
    }

    /// Frostfield's Chalet Rooftops and Timber's Sawmill Rooftops: who clips the last house lands on the street with hardly any
    /// speed, in front of a hill. The two pads there carry him over it, if he steers onto them.
    func testASlowRiderGetsOutOfTheRooftopStreets() throws {
        for (id, crystal, boost, over) in [("1-11", "crystalPad003", "boostPad005", 745.0), ("2-11", "crystalPad002", "boostPad007", 653.0)] {
            let c = try XCTUnwrap(CourseV2.forLevel(id))
            let first = try XCTUnwrap(c.objects.first { $0.id == crystal }), second = try XCTUnwrap(c.objects.first { $0.id == boost })
            func ride(steering: Bool) -> RideSimV2 {
                let sim = RideSimV2(course: c, sling: 4, sled: 4, power: 1)
                sim.freeSteer = true; sim.quickStop = true
                sim.s.d = first.d - 5; sim.s.x = 0.1; sim.s.y = c.baseY(sim.s.d); sim.s.v = 6.5       // as he comes off the wall of the last house
                var n = 0
                while !sim.s.ended && sim.s.d < over && n < 60 * 60 {
                    let to = sim.s.d < first.d ? first.x : second.x
                    sim.stick = steering ? max(-1, min(1, (to - sim.s.x) * 0.8)) : 0
                    sim.step(); n += 1
                }
                return sim
            }
            let good = ride(steering: true)
            XCTAssertTrue(good.taken.isSuperset(of: [crystal, boost]), id)
            XCTAssertGreaterThanOrEqual(good.s.d, over, "\(id) stopped at \(good.s.d)")
            let still = ride(steering: false)
            XCTAssertTrue(still.s.ended && still.s.d < over, "\(id): no steering, no help. \(still.s.d)")
        }
    }
}
