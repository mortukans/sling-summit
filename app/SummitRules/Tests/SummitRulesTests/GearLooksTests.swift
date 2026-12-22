// GearLooksTests.swift - which look a level shows, and how the parts of look 3 start, move and stop.
import XCTest
@testable import SummitRules

final class GearLooksTests: XCTestCase {
    private func part(_ json: String) throws -> PartMotion { try JSONDecoder().decode(PartMotion.self, from: Data(json.utf8)) }

    func testLooks() {
        XCTAssertEqual((1...10).map(GearLook.look), [1, 1, 1, 1, 2, 2, 2, 2, 2, 3])
        XCTAssertEqual(GearLook.file("sling", map: "harbor", level: 5), "sling_harbor_2")
        XCTAssertEqual(GearLook.file("sled", map: "tomorrow", level: 10), "sled_summit_3")
    }

    func testLidWaitsHopsAndComesDown() throws {
        var lid = PartClock(try part(#"{"type":"hop","axis":"y","metres":0.08,"seconds":0.4,"phase":0.5,"when":"pull"}"#))
        lid.step(dt: 1, pulled: false, riding: false)
        XCTAssertEqual(lid.pose(metres: 0).shift.y, 0, accuracy: 1e-9)          // closed while it waits
        for _ in 0..<2 { lid.step(dt: 0.1, pulled: true, riding: false) }       // half a cycle later than the other lid
        XCTAssertEqual(lid.pose(metres: 0).shift.y, 0, accuracy: 1e-9)
        for _ in 0..<2 { lid.step(dt: 0.1, pulled: true, riding: false) }
        XCTAssertEqual(lid.pose(metres: 0).shift.y, 0.08, accuracy: 1e-9)
        lid.step(dt: 0.1, pulled: false, riding: false)                         // let go: it finishes the hop …
        XCTAssertGreaterThan(lid.pose(metres: 0).shift.y, 0.01)
        for _ in 0..<5 { lid.step(dt: 0.1, pulled: false, riding: false) }      // … and stays down
        XCTAssertEqual(lid.pose(metres: 0).shift.y, 0, accuracy: 1e-9)
    }

    func testEveryHopIsCountedOnce() throws {
        var lid = PartClock(try part(#"{"type":"hop","axis":"y","metres":0.05,"seconds":0.5,"when":"ride"}"#))
        lid.step(dt: 1, pulled: false, riding: false)
        XCTAssertEqual(lid.hops, 0)
        for _ in 0..<117 { lid.step(dt: 1.0 / 60, pulled: false, riding: true) }    // 1.95 s, two hops a second
        XCTAssertEqual(lid.hops, 4)
        for _ in 0..<60 { lid.step(dt: 1.0 / 60, pulled: false, riding: false) }    // the last one ends, no new one
        XCTAssertEqual(lid.hops, 4)
    }

    func testWarningLightBlinksOnceASecond() {
        XCTAssertEqual(WarningLight.brightness(at: 0.25), 1, accuracy: 1e-9)
        XCTAssertEqual(WarningLight.brightness(at: 0.75), 0)
        XCTAssertEqual(WarningLight.brightness(at: 7.25), 1, accuracy: 1e-9)
    }

    func testBellStopsUpright() throws {
        var bell = PartClock(try part(#"{"type":"swing","axis":"z","degrees":18,"seconds":0.8,"when":"ride"}"#))
        for _ in 0..<12 { bell.step(dt: 1.0 / 60, pulled: false, riding: true) }
        XCTAssertEqual(bell.pose(metres: 0).angle, 18 * Double.pi / 180, accuracy: 1e-9)
        for _ in 0..<60 { bell.step(dt: 1.0 / 60, pulled: false, riding: false) }
        XCTAssertEqual(bell.pose(metres: 0).angle, 0, accuracy: 1e-9)
    }

    func testTurbineIsFasterWhilePulledAndNeverJumps() throws {
        var t = PartClock(try part(#"{"type":"spin","axis":"z","seconds":3,"when":"always","secondsPulled":0.6}"#))
        t.step(dt: 0.3, pulled: false, riding: false)
        XCTAssertEqual(t.cycles, 0.1, accuracy: 1e-9)
        t.step(dt: 0.3, pulled: true, riding: false)
        XCTAssertEqual(t.cycles, 0.6, accuracy: 1e-9)
    }

    func testWinchFollowsThePull() throws {
        let winch = PartClock(try part(#"{"type":"spin","axis":"x","degreesPerMetre":180,"when":"pull"}"#))
        XCTAssertEqual(winch.pose(metres: 2).angle, 2 * Double.pi, accuracy: 1e-9)
        XCTAssertEqual(winch.pose(metres: 0).angle, 0)
    }
}
