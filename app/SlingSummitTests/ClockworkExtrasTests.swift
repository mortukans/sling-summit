// ClockworkExtrasTests.swift
// Sling Summit — what ClockworkExtras expects from the files of Clockwork Castle.
// Owner: agent 12

import XCTest
@testable import SlingSummit

@MainActor
final class ClockworkExtrasTests: XCTestCase {
    private func course() throws -> CourseV2 {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "clockwork", withExtension: "json", subdirectory: "Art3D/clockwork"))
        let c = CourseV2(data: try JSONDecoder().decode(CourseV2Data.self, from: Data(contentsOf: url)))
        c.artDir = "clockwork"
        return c
    }

    /// Three mint lamps, and none of them over a door that closes.
    func testMintLampsHangOverOpenDoors() throws {
        let items = MovingThings.load(try course())
        let open = items.filter { $0.model == "doorLampOpen" }, doors = items.filter { $0.kind == "door" }
        XCTAssertEqual(open.count, 3)
        XCTAssertEqual(doors.count, 6)
        for l in open {
            let row = doors.filter { $0.d == l["row"] }
            XCTAssertEqual(row.count, 2)
            for d in row { XCTAssertGreaterThan(abs(d.position.x - l.position.x), 3) }
        }
    }

    func testClockFaceAndTower() throws {
        let c = try course(), items = MovingThings.load(c)
        let lip = try XCTUnwrap(c.data.marks["clockLip"])
        XCTAssertNotNil(c.objects.first { $0.type == "kicker" && abs($0.d - lip) < 1 })
        XCTAssertEqual(items.filter { $0.kind == "iris" && $0["open"] == -66 }.count, 10)
        XCTAssertEqual(items.filter { $0.kind == "clockRing" }.count, 2)
        XCTAssertEqual(items.filter { $0.kind == "hand" && ClockworkExtras.onTower($0) }.count, 8)
        XCTAssertEqual(items.filter { $0.kind == "bell" && ClockworkExtras.onTower($0) }.count, 4)
    }

    func testTickAndBend() throws {
        XCTAssertEqual(ClockworkExtras.step(3, share: 0.2), 3, accuracy: 1e-9)
        XCTAssertEqual(ClockworkExtras.step(3.2, share: 0.2), 4, accuracy: 1e-6)
        XCTAssertEqual(ClockworkExtras.step(3.9, share: 0.2), 4, accuracy: 1e-9)
        let c = try course()
        XCTAssertEqual(ClockworkExtras.bend(c, at: 1060), 1, accuracy: 0.01)
        XCTAssertEqual(ClockworkExtras.bend(c, at: 300), 0, accuracy: 0.01)
        XCTAssertEqual(ClockworkExtras.bend(c, at: c.data.courseEnd), 0, accuracy: 0.01)
    }
}
