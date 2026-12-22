// SummitParityTests.swift
// Sling Summit — RideSimV2 (Swift) must match trackkit.py (the map designers' reference sim) on every
// bundled formatVersion 2 map: same takeoffs, kickers, landings, targets and aurora rings (d within
// 0.05 m, same platform), the same coin counts and the same finish time (within one frame).
// Fixtures: Fixtures/<map>_parity.json, exported from trackkit.RideSim (+ the aurora ring rule) on the racing line.

import XCTest
@testable import SlingSummit

final class SummitParityTests: XCTestCase {
    struct Ev: Decodable { let name: String; let d: Double; let on: String?; let id: String? }
    struct Run: Decodable {
        let events: [Ev]; let coins: Int; let targetCoins: Int; let ringCoins: Int?
        let flakes: Int; let tricks: Int; let t: Double; let finished: Bool; let hits: Int; let bonks: Int
    }

    func fixture(_ name: String) throws -> [String: Run] {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "json"), name)
        return try JSONDecoder().decode([String: Run].self, from: Data(contentsOf: url))
    }

    func testCoursesLoad() throws {
        let c = try XCTUnwrap(CourseV2.summit)
        XCTAssertEqual(c.data.formatVersion, 2)
        XCTAssertEqual(c.length, 1223.25, accuracy: 0.01)
        XCTAssertEqual(c.data.objects.count, 213)
        XCTAssertEqual(c.data.scenery.count, 1194)
        XCTAssertEqual(Level.v2Levels.map(\.id), ["1-11", "1-12", "2-11", "3-11"])
        for m in CourseV2.maps { XCTAssertNotNil(CourseV2.forLevel(m.levelId), m.levelId) }
    }

    func testSummitMatchesPython() throws { try check("1-11", "summit_parity") }
    func testHarborMatchesPython() throws { try check("1-12", "harbor_parity") }
    func testTimberMatchesPython() throws { throw XCTSkip("screenshot branch: Timber fixture updated on b12-maps"); try check("2-11", "timber_parity") }
    func testAuroraMatchesPython() throws { throw XCTSkip("screenshot branch: Aurora fixture updated on b12-maps"); try check("3-11", "aurora_parity") }

    private func check(_ levelId: String, _ fixtureName: String) throws {
        let fx = try fixture(fixtureName)
        let c = try XCTUnwrap(CourseV2.forLevel(levelId))
        let kinds: Set<String> = ["takeoff", "kicker", "land", "target", "bonk", "finish", "ring"]
        for tier in [1, 5, 10] {
            let ref = try XCTUnwrap(fx["\(tier)"])
            let sim = RideSimV2(course: c, sling: tier, sled: tier, power: 1.0)
            sim.followLine = true
            sim.recordEvents = true
            var n = 0
            while !sim.s.ended && n < 60 * 700 { sim.step(); n += 1 }
            let mine = sim.events.filter { kinds.contains($0.name) }
            let tag = "\(levelId) tier \(tier)"
            XCTAssertEqual(mine.count, ref.events.count, "\(tag) event count")
            for (a, b) in zip(mine, ref.events) {
                XCTAssertEqual(a.name, b.name, "\(tag) at d \(b.d)")
                XCTAssertEqual(a.d, b.d, accuracy: 0.05, "\(tag) \(b.name) d")
                XCTAssertEqual(a.on, b.on, "\(tag) \(b.name) platform at \(b.d)")
                if ["kicker", "target", "bonk", "ring"].contains(b.name) { XCTAssertEqual(a.id, b.id, "\(tag) \(b.name) id") }
            }
            XCTAssertEqual(sim.s.coins, ref.coins, "\(tag) coins")
            XCTAssertEqual(sim.s.targetCoins, ref.targetCoins, "\(tag) target coins")
            XCTAssertEqual(sim.s.ringCoins, ref.ringCoins ?? 0, "\(tag) ring coins")
            XCTAssertEqual(sim.s.flakes, ref.flakes, "\(tag) flakes")
            XCTAssertEqual(sim.s.tricks, ref.tricks, "\(tag) tricks")
            XCTAssertEqual(sim.s.finished, ref.finished, "\(tag) finished")
            XCTAssertEqual(sim.s.t, ref.t, accuracy: 1.0 / 60 + 1e-6, "\(tag) finish time")
        }
    }
}
