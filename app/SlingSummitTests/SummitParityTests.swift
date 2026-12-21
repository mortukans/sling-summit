// SummitParityTests.swift
// Sling Summit — RideSimV2 (Swift) must match trackkit.py (the Winter Map reference sim)
// on Frostfield Summit: same takeoffs, kickers, landings and targets (d within 0.05 m,
// same platform), the same coin count and the same finish time (within one frame).
// Fixture: Fixtures/summit_parity.json, exported from trackkit.RideSim on the racing line.

import XCTest
@testable import SlingSummit

final class SummitParityTests: XCTestCase {
    struct Ev: Decodable { let name: String; let d: Double; let on: String?; let id: String? }
    struct Run: Decodable { let events: [Ev]; let coins: Int; let targetCoins: Int; let flakes: Int; let tricks: Int; let t: Double; let finished: Bool; let hits: Int; let bonks: Int }

    func fixture() throws -> [String: Run] {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "summit_parity", withExtension: "json"))
        return try JSONDecoder().decode([String: Run].self, from: Data(contentsOf: url))
    }

    func testCourseLoads() throws {
        let c = try XCTUnwrap(CourseV2.summit)
        XCTAssertEqual(c.data.formatVersion, 2)
        XCTAssertEqual(c.length, 1223.25, accuracy: 0.01)
        XCTAssertEqual(c.data.objects.count, 213)
        XCTAssertEqual(c.data.scenery.count, 1194)
        XCTAssertNotNil(Level.summit)
    }

    func testSwiftMatchesPython() throws {
        let fx = try fixture()
        let c = try XCTUnwrap(CourseV2.summit)
        for tier in [1, 5, 10] {
            let ref = try XCTUnwrap(fx["\(tier)"])
            let sim = RideSimV2(course: c, sling: tier, sled: tier, power: 1.0)
            sim.followLine = true
            sim.recordEvents = true
            var n = 0
            while !sim.s.ended && n < 60 * 700 { sim.step(); n += 1 }
            let mine = sim.events.filter { ["takeoff", "kicker", "land", "target", "bonk", "finish"].contains($0.name) }
            XCTAssertEqual(mine.count, ref.events.count, "tier \(tier) event count")
            for (a, b) in zip(mine, ref.events) {
                XCTAssertEqual(a.name, b.name, "tier \(tier) at d \(b.d)")
                XCTAssertEqual(a.d, b.d, accuracy: 0.05, "tier \(tier) \(b.name) d")
                XCTAssertEqual(a.on, b.on, "tier \(tier) \(b.name) platform at \(b.d)")
                if b.name == "kicker" || b.name == "target" || b.name == "bonk" { XCTAssertEqual(a.id, b.id, "tier \(tier) \(b.name) id") }
            }
            XCTAssertEqual(sim.s.coins, ref.coins, "tier \(tier) coins")
            XCTAssertEqual(sim.s.targetCoins, ref.targetCoins, "tier \(tier) target coins")
            XCTAssertEqual(sim.s.flakes, ref.flakes, "tier \(tier) flakes")
            XCTAssertEqual(sim.s.tricks, ref.tricks, "tier \(tier) tricks")
            XCTAssertEqual(sim.s.finished, ref.finished, "tier \(tier) finished")
            XCTAssertEqual(sim.s.t, ref.t, accuracy: 1.0 / 60 + 1e-6, "tier \(tier) finish time")
        }
    }
}
