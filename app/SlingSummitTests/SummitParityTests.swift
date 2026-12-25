// SummitParityTests.swift
// Sling Summit — RideSimV2 (Swift) must match trackkit.py (the map designers' reference sim) on every
// bundled formatVersion 2 map: same takeoffs, kickers, landings, targets, aurora rings, Great Wheel catches and
// hits (d within 0.05 m, same platform), the same coin counts and the same finish time (within one frame).
// Fixtures: Fixtures/<map>_parity.json, exported by tools/parity/export_parity.py from trackkit.RideSim on the racing
// line. trackkit has no map mechanics, so the exporter adds them in a separate subclass, each copied from its spec:
// the aurora rings (sim_ext.py), the Great Wheel and the oncoming trains (build 12 MapMechanics.swift).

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
        XCTAssertEqual(c.data.objects.count, 215)       // 213 from the designer + 2 pads on the village street
        XCTAssertEqual(c.data.scenery?.count, 1194)
        XCTAssertEqual(Level.v2Levels.map(\.id), ["1-11", "1-12", "2-11", "3-11", "4-11", "5-11", "6-11", "7-11"])
        for m in CourseV2.maps { XCTAssertNotNil(CourseV2.forLevel(m.levelId), m.levelId) }
        // build 12: rebuilt Timber and Aurora, new Express
        let timber = try XCTUnwrap(CourseV2.forLevel("2-11")), aurora = try XCTUnwrap(CourseV2.forLevel("3-11"))
        let express = try XCTUnwrap(CourseV2.forLevel("4-11"))
        XCTAssertEqual(timber.length, 1794.5, accuracy: 0.01)
        XCTAssertEqual(aurora.length, 1391, accuracy: 0.01)
        XCTAssertEqual(express.length, 1760.25, accuracy: 0.01)
        XCTAssertEqual(timber.wheels.map(\.id), ["wheel001"])
        XCTAssertEqual(aurora.objects.filter { $0.type == "ring" }.count, 17)
        XCTAssertEqual(express.trainMeets?.a, 222)
        XCTAssertEqual(express.trainMeets?.b, 288)
        XCTAssertTrue(express.data.objects.allSatisfy { TrackV2.radius[$0.type] == nil && $0.type != "log" }, "Express: trains are the only obstacles")
        // the map chunks are found by name, 100 m each, and cover the whole course
        for (id, chunks) in [("2-11", 19), ("3-11", 15), ("4-11", 19)] {
            let c = try XCTUnwrap(CourseV2.forLevel(id))
            let names = (0..<20).filter { Bundle.main.url(forResource: c.chunkPrefix + String(format: "%02d", $0), withExtension: "usdz", subdirectory: "Art3D/\(c.artDir)/map") != nil }
            XCTAssertEqual(names, Array(0..<chunks), id)
            XCTAssertGreaterThanOrEqual(Double(chunks) * 100, c.data.courseEnd, id)
        }
        // the rebuilt Timber has no separate props any more (they are baked into its chunks)
        XCTAssertEqual(timber.data.scenery?.isEmpty, true)
    }

    func testSummitMatchesPython() throws { try check("1-11", "summit_parity") }
    func testHarborMatchesPython() throws { try check("1-12", "harbor_parity") }
    func testTimberMatchesPython() throws { try check("2-11", "timber_parity") }
    func testAuroraMatchesPython() throws { try check("3-11", "aurora_parity") }
    func testExpressMatchesPython() throws { try check("4-11", "express_parity") }

    private func check(_ levelId: String, _ fixtureName: String) throws {
        let fx = try fixture(fixtureName)
        let c = try XCTUnwrap(CourseV2.forLevel(levelId))
        let kinds: Set<String> = ["takeoff", "kicker", "land", "target", "bonk", "finish", "ring", "wheel", "hit"]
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
                if ["kicker", "target", "bonk", "ring", "wheel", "hit"].contains(b.name) { XCTAssertEqual(a.id, b.id, "\(tag) \(b.name) id") }
            }
            XCTAssertEqual(sim.s.coins, ref.coins, "\(tag) coins")
            XCTAssertEqual(sim.s.targetCoins, ref.targetCoins, "\(tag) target coins")
            XCTAssertEqual(sim.s.ringCoins, ref.ringCoins ?? 0, "\(tag) ring coins")
            XCTAssertEqual(sim.s.flakes, ref.flakes, "\(tag) flakes")
            XCTAssertEqual(sim.s.tricks, ref.tricks, "\(tag) tricks")
            XCTAssertEqual(sim.s.hits, ref.hits, "\(tag) hits")
            XCTAssertEqual(sim.s.bonks, ref.bonks, "\(tag) bonks")
            XCTAssertEqual(sim.s.finished, ref.finished, "\(tag) finished")
            XCTAssertEqual(sim.s.t, ref.t, accuracy: 1.0 / 60 + 1e-6, "\(tag) finish time")
        }
    }
}
