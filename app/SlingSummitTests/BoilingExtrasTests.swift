// BoilingExtrasTests.swift
// Sling Summit — Boiling Point: when the volcano erupts, and that tracks and marks lie on snow.
// Owner: agent 13

import XCTest
@testable import SlingSummit

@MainActor
final class BoilingExtrasTests: XCTestCase {
    private func course() throws -> CourseV2 {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "boiling", withExtension: "json", subdirectory: "Art3D/boiling"))
        let c = CourseV2(data: try JSONDecoder().decode(CourseV2Data.self, from: Data(contentsOf: url)))
        c.artDir = "boiling"
        return c
    }

    /// The last geyser's flight: the volcano starts while Pip is in the air, and never for a Pip who falls.
    func testEruptsDuringTheFlight() throws {
        let c = try course(), sim = RideSimV2(course: c, sling: 8, sled: 8, power: 1)
        sim.followLine = true
        var at: Double?
        while !sim.s.ended, sim.s.t < 400, at == nil {
            sim.step()
            if BoilingExtras.erupts(at: sim.s.d, y: sim.s.y, course: c) {
                at = sim.s.d
                XCTAssertTrue(sim.s.air, "on the ground at \(sim.s.d)")
            }
        }
        XCTAssertEqual(try XCTUnwrap(at), BoilingExtras.eruptsAt, accuracy: 1)
        XCTAssertFalse(BoilingExtras.erupts(at: 2100, y: c.baseY(2100) + 1, course: c), "deep in the crater")
    }

    func testTracksLieOnSnow() throws {
        let c = try course(), half = BoilingSnow.trackWidth / 2
        for run in BoilingSnow.runs {
            for lane in run.lanes.indices {
                for d in stride(from: run.d0, through: run.d1, by: 1) {
                    let x = BoilingSnow.trackX(run, lane: lane, at: d, course: c)
                    for edge in [x - half, x + half] {
                        XCTAssertTrue(BoilingSnow.isSnow(d, edge, course: c), "\(d) m, \(edge)")
                        XCTAssertNil(c.platformAt(d, edge), "\(d) m, \(edge)")
                        XCTAssertLessThan(abs(edge), c.flatHalfWidth(d), "\(d) m")
                    }
                }
            }
        }
    }

    func testTrailsReachTheirGates() {
        for n in BoilingSnow.gates.indices {
            XCTAssertEqual(BoilingSnow.trailX(n, at: BoilingSnow.gateD), BoilingSnow.gates[n].x, accuracy: 0.001)
        }
    }

    /// Everything this map adds hangs on names of the course file and on models that must be there.
    func testModelsAreThere() {
        for m in ["obj_steamPuff", "obj_bubble", "obj_lavaFountain", "obj_volcano", "obj_smokeColumn"] {
            XCTAssertNotNil(Art3D.shared.instance(BoilingExtras.objects, m), m)
        }
        XCTAssertNotNil(BoilingExtras.puff)
    }
}
