// HazardPoseTests.swift - drawing and warnings of the hazards, replayed on the recorded rides. Runs on Linux.
// Owner: agent 10
import XCTest
@testable import SummitRules

final class HazardPoseTests: XCTestCase {
    private func json<T: Decodable>(_ name: String, as type: T.Type) throws -> T {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "vectors"))
        return try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }
    /// The columns of a recorded step that matter here (the full format is in RuleTests).
    private struct Row: Decodable {
        var before: RideBody, after: RideBody
        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            func body(_ maxX: Double?) throws -> RideBody {
                let t = try c.decode(Double.self), d = try c.decode(Double.self), x = try c.decode(Double.self), y = try c.decode(Double.self)
                let v = try c.decode(Double.self), air = try c.decode(Double.self) == 1
                let on: String? = try c.decodeNil() ? nil : try c.decode(String.self)
                let limit: Double
                if let maxX { limit = maxX } else { limit = try c.decode(Double.self) }
                return RideBody(time: t, d: d, x: x, y: y, speed: v, inAir: air, platform: on, maxX: limit)
            }
            before = try body(nil)
            _ = try c.decode(Double.self)
            after = try body(before.maxX)
        }
    }
    private struct Recording: Decodable { let course: String, launchSpeed: Double, rows: [Row] }

    func testEveryHazardWarnsInTimeAndIsPassedOnce() throws {
        for map in ["clockwork", "boiling", "stormridge"] {
            let r = try json("ride-\(map)-hits", as: Recording.self), course = try json("course-\(map)", as: HardCourse.self)
            let spots = try json("course-\(map)", as: HazardList.self).spots
            XCTAssertEqual(spots.count, course.timed.count + course.geysers.count, map)
            var ride = HardRide(course: course, launchSpeed: r.launchSpeed), watch = HazardWatch(spots)
            var warned: [String: Double] = [:], passed: [String] = []
            for row in r.rows {
                var b = row.before
                ride.before(&b, dt: 1.0 / 60)
                _ = ride.after(row.after, from: row.before.d)
                for n in watch.step(clock: ride.clock, from: row.before.d, d: row.after.d, time: row.after.time) {
                    switch n {
                    case .warning(let id, _, _): XCTAssertNil(warned[id]); warned[id] = row.after.time
                    case .passed(let id, _, _, _):
                        passed.append(id)
                        XCTAssertGreaterThanOrEqual(row.after.time - (warned[id] ?? row.after.time), 1.5, "\(map) \(id)")
                    }
                }
            }
            XCTAssertEqual(Set(passed), Set(spots.filter { !$0.asleep }.map(\.id)), map)
            XCTAssertEqual(passed.count, Set(passed).count, map)
        }
    }

    /// The drawing never jumps, and shows the rule's position when Pip arrives.
    func testDrawnPositionBlendsIntoTheRules() throws {
        for map in ["clockwork", "stormridge"] {
            let r = try json("ride-\(map)-hits", as: Recording.self), course = try json("course-\(map)", as: HardCourse.self)
            let spots = try json("course-\(map)", as: HazardList.self).spots
            var ride = HardRide(course: course, launchSpeed: r.launchSpeed), poses = HazardPoses()
            var last: [String: Double] = [:]
            for row in r.rows {
                var b = row.before
                ride.before(&b, dt: 1.0 / 60)
                let t = row.before.time, d = row.before.d
                for h in spots where (h.amp ?? 0) != 0 {
                    let now = poses.now(h, ride: ride, d: d, time: t, free: t + 0.7)
                    if let l = last[h.id] { XCTAssertLessThan(abs(now.sideways - l), 0.45, "\(map) \(h.id) jumps at \(d)") }
                    last[h.id] = now.sideways
                    if d <= h.d, h.d <= row.after.d, let rule = course.timed.first(where: { $0.id == h.id }) {
                        XCTAssertEqual(h.x + now.sideways, rule.centre(ride.clock, time: t), accuracy: 1e-6, "\(map) \(h.id)")
                    }
                }
                for p in course.movers {
                    let now = poses.now(p, ride: ride, d: d, time: t, free: t + 0.7)
                    if let l = last[p.id] { XCTAssertLessThan(abs(now.sideways - l), 0.45, "\(map) \(p.id) jumps at \(d)") }
                    last[p.id] = now.sideways
                    if row.before.platform == p.id { XCTAssertEqual(now.sideways, ride.offsets[p.id] ?? 0, accuracy: 1e-6, "\(map) \(p.id)") }
                }
            }
        }
    }

    /// The plume stands exactly while the rules let the vent throw Pip.
    func testPlumeFollowsTheVent() throws {
        let r = try json("ride-boiling-hits", as: Recording.self), course = try json("course-boiling", as: HardCourse.self)
        let spots = try json("course-boiling", as: HazardList.self).spots
        var ride = HardRide(course: course, launchSpeed: r.launchSpeed), poses = HazardPoses(), blown = Set<String>()
        for row in r.rows {
            var b = row.before
            ride.before(&b, dt: 1.0 / 60)
            for g in course.geysers {
                let h = try XCTUnwrap(spots.first { $0.id == g.id })
                let now = poses.now(h, ride: ride, d: b.d, time: b.time, free: b.time)
                if now.burst > 0 { XCTAssertTrue(g.erupts(ride.clock, time: b.time), g.id); blown.insert(g.id) }
                if h.asleep { XCTAssertEqual(now.burst, 0) }
            }
        }
        XCTAssertEqual(blown, Set(spots.filter { $0.type == "geyser" && !$0.asleep }.map(\.id)))
    }

    func testDoorsAndRocks() {
        func at(_ eta: Double, locked: Bool = true) -> HazardNow { HazardNow(eta: eta, locked: locked, sideways: 0, burst: 0) }
        XCTAssertEqual(HazardPoses.doorShut(at(3, locked: false), time: 1), 0.42)
        XCTAssertEqual(HazardPoses.doorShut(at(0.75), time: 0), 0.42, accuracy: 0.001)
        XCTAssertEqual(HazardPoses.doorShut(at(0.45), time: 0), 1)
        XCTAssertEqual(HazardPoses.doorShut(at(-1), time: 0), 1)
        XCTAssertFalse(HazardPoses.rock(at(1, locked: false), fall: 1.5, fromRoof: true).visible)
        XCTAssertEqual(HazardPoses.rock(at(0.3), fall: 1.5, fromRoof: true).left, 0)       // on the ground 0.3 s before Pip
        XCTAssertEqual(HazardPoses.rock(at(0.55), fall: 1.5, fromRoof: false).shadow, 1, accuracy: 1e-9)
        XCTAssertEqual(HazardPoses.rock(at(2.05), fall: 1.5, fromRoof: false).shadow, 0, accuracy: 1e-9)
    }

    func testOneAfterAnother() throws {
        let file = #"{"objects":[{"id":"a","type":"timed","d":50,"x":1,"y":0,"half":1,"look":"lightning"},{"id":"k","type":"kicker","d":55,"x":0,"y":0,"on":"plat1"},{"id":"b","type":"timed","d":70,"x":-1,"y":0,"half":1,"look":"lightning"},{"id":"new","type":"dragon","d":80}]}"#
        let spots = try JSONDecoder().decode(HazardList.self, from: Data(file.utf8)).spots
        XCTAssertEqual(spots.map(\.id), ["a", "b"])
        var watch = HazardWatch(spots), clock = HazardClock(launchSpeed: 20), news: [HazardWatch.News] = []
        for i in 0..<300 {
            let d = Double(i) / 3, t = Double(i) / 60
            clock.track(speed: 20)
            news += watch.step(clock: clock, from: d - 1.0 / 3, d: d, time: t)
        }
        XCTAssertEqual(news, [.warning(id: "a", kind: "lightning", x: 1), .warning(id: "b", kind: "lightning", x: -1),
                              .passed(id: "a", kind: "lightning", x: 1, last: false), .passed(id: "b", kind: "lightning", x: -1, last: true)])
    }
}
