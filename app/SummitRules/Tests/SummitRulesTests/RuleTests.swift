// RuleTests.swift - run with `swift test`. The expected values come from the owner's simulator, not from this Swift code. NOT compiled.
import XCTest
@testable import SummitRules

final class RuleTests: XCTestCase {
    private func json<T: Decodable>(_ name: String, as type: T.Type) throws -> T {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "vectors"))
        return try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }

    // MARK: Economy, free box, messages
    private struct Economy: Decodable {
        struct Case: Decodable {
            let map: String, gear: [String: Int], ridesBefore: Int, finished: Bool, capacity: Double, refill: Double
            let progress: Double, remaining: Double, freeRescues: Int, points: Double, reward: Int
        }
        struct Box: Decodable { let lastRewards: [Int], value: Int }
        struct Message: Decodable { let taken: String, message: String }
        let economies: [String: MapEconomy], cases: [Case], freeBox: [Box], messages: [Message], askAtBoxes: [Int]
    }

    func testEconomy() throws {
        let all = try json("economy", as: Economy.self)
        for c in all.cases {
            let eco = try XCTUnwrap(all.economies[c.map])
            var save = MapSave()
            for g in Gear.allCases { save.gear[g] = c.gear[g.rawValue] }
            save.ridesBeforeFirstFinish = c.ridesBefore; save.finished = c.finished
            var meter = GlideMeter(save: save, eco: eco)
            XCTAssertEqual(meter.capacity, c.capacity, accuracy: 1e-9)
            meter.refill(c.refill)
            XCTAssertEqual(meter.remaining(progress: c.progress), c.remaining, accuracy: 1e-9)
            XCTAssertEqual(freeRescues(save: save, eco: eco), c.freeRescues)
            XCTAssertEqual(rideReward(points: c.points, incomeLevel: save.gear[.income] ?? 1, eco: eco), c.reward)
        }
        for b in all.freeBox { var s = MapSave(); s.lastRewards = b.lastRewards; XCTAssertEqual(FreeBox.value(s), b.value) }
        XCTAssertEqual((1...30).filter { FreeBox.shouldAsk(taken: $0, alreadyAllowed: false) }, all.askAtBoxes)
        var utc = Calendar(identifier: .gregorian); utc.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let iso = ISO8601DateFormatter()
        for m in all.messages {
            XCTAssertEqual(FreeBox.fireDate(taken: try XCTUnwrap(iso.date(from: m.taken)), calendar: utc), iso.date(from: m.message), m.taken)
        }
    }

    func testDoubleItComesEveryThirdRide() {
        var s = MapSave(), seen: [Bool] = []
        for ride in 1...8 {
            s.endRide(reward: 100, didFinish: false, fellAt: nil); seen.append(DoubleIt.available(s))
            if ride == 3 || ride == 7 { DoubleIt.use(&s, reward: 100) }        // offered on 6, skipped, still there on 7
        }
        XCTAssertEqual(seen, [false, false, true, false, false, true, true, false])
        XCTAssertEqual(s.coins, 1000); XCTAssertEqual(s.lastRewards, [100, 100, 100])
    }

    func testFreeBoxTimer() {
        var box = FreeBoxSave(), map = MapSave(); let t = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertNil(FreeBox.remaining(box, ridesEver: 0, now: t))
        XCTAssertEqual(FreeBox.take(&box, into: &map, ridesEver: 1, now: t), 900)
        XCTAssertNil(FreeBox.take(&box, into: &map, ridesEver: 1, now: t.addingTimeInterval(899)))
        FreeBox.takeExtra(&box, into: &map, coins: 900); FreeBox.takeExtra(&box, into: &map, coins: 900)   // the second call gives nothing
        XCTAssertEqual(map.coins, 1800)
        FreeBox.repairClock(&box, now: t.addingTimeInterval(-86_400))
        XCTAssertEqual(FreeBox.remaining(box, ridesEver: 1, now: t.addingTimeInterval(-86_400)), 900)
    }

    func testOldSavesStillOpen() throws {
        XCTAssertEqual(try JSONDecoder().decode(MapSave.self, from: Data(#"{"coins":7}"#.utf8)).coins, 7)
        XCTAssertEqual(try JSONDecoder().decode(FreeBoxSave.self, from: Data("{}".utf8)).taken, 0)
    }

    // MARK: Hard maps: replay real rides
    private struct Row: Decodable {
        var before: RideBody, xAfterBefore: Double, after: RideBody
        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            func number() throws -> Double { try c.decode(Double.self) }
            func name() throws -> String? { try c.decodeNil() ? nil : try c.decode(String.self) }
            let t = try number(), d = try number(), x = try number(), y = try number(), v = try number(), air = try number() == 1, on = try name(), maxX = try number()
            before = RideBody(time: t, d: d, x: x, y: y, speed: v, inAir: air, platform: on, maxX: maxX)
            xAfterBefore = try number()
            let t2 = try number(), d2 = try number(), x2 = try number(), y2 = try number(), v2 = try number(), air2 = try number() == 1, on2 = try name()
            after = RideBody(time: t2, d: d2, x: x2, y: y2, speed: v2, inAir: air2, platform: on2, maxX: maxX)
        }
    }
    private struct Recording: Decodable {
        struct Command: Decodable { let step: Int, kind: String, id: String }
        let course: String, launchSpeed: Double, rows: [Row], commands: [Command]
    }

    func testHardMaps() throws {
        for name in ["clockwork-hits", "clockwork-trap", "boiling-hits", "boiling-trap", "stormridge-hits", "stormridge-trap"] {
            let r = try json("ride-\(name)", as: Recording.self), course = try json("course-\(r.course)", as: HardCourse.self)
            var ride = HardRide(course: course, launchSpeed: r.launchSpeed), found: [String] = []
            for (i, row) in r.rows.enumerated() {
                var b = row.before
                ride.before(&b, dt: 1.0 / 60)
                XCTAssertEqual(b.x, row.xAfterBefore, accuracy: 1e-4, "\(name), step \(i)")
                for command in ride.after(row.after, from: row.before.d) {
                    switch command {
                    case .hit(let id): found.append("\(i) hit \(id)")
                    case .takeOff(let id, _, _): found.append("\(i) takeOff \(id)")
                    case .trapped(let id): found.append("\(i) trapped \(id)")
                    }
                }
            }
            XCTAssertEqual(found, r.commands.map { "\($0.step) \($0.kind) \($0.id)" }, name)
        }
    }
}
