// FreeBoxTests.swift - what is in the free box, its timer and its messages. Run with `swift test`.
// Owner: agent 4 (docs/OWNERS.md)
import XCTest
@testable import SummitRules

final class FreeBoxTests: XCTestCase {
    private let t = Date(timeIntervalSince1970: 1_000_000)

    private func save(_ sling: Int, _ sled: Int, _ income: Int, rewards: [Int] = []) -> MapSave {
        var s = MapSave()
        s.gear = [.sling: sling, .sled: sled, .income: income]
        s.lastRewards = rewards
        return s
    }

    // MARK: What is in it

    func testFullyUpgradedNeedsAllThree() {
        XCTAssertFalse(MapSave().fullyUpgraded)
        XCTAssertFalse(save(10, 10, 9).fullyUpgraded)
        XCTAssertTrue(save(10, 10, 10).fullyUpgraded)
    }

    func testCurrentMapGetsTheCoinsUntilItIsFull() {
        let maps = ["summit": save(10, 10, 9), "harbor": MapSave()]
        XCTAssertEqual(FreeBox.prize(current: "summit", openMaps: ["summit", "harbor"]) { maps[$0] ?? MapSave() }, .coins(map: "summit"))
    }

    func testFullMapSendsTheCoinsToTheNewestOpenMap() {
        let maps = ["summit": save(10, 10, 10), "harbor": save(3, 2, 1), "timber": MapSave()]
        XCTAssertEqual(FreeBox.prize(current: "summit", openMaps: ["summit", "harbor", "timber"]) { maps[$0] ?? MapSave() }, .coins(map: "timber"))
        XCTAssertEqual(FreeBox.prize(current: "summit", openMaps: ["summit", "harbor"]) { maps[$0] ?? MapSave() }, .coins(map: "harbor"))
    }

    func testANewestMapThatIsFullIsSkipped() {
        let full = save(10, 10, 10), maps = ["summit": full, "harbor": save(10, 4, 1), "timber": full]
        XCTAssertEqual(FreeBox.prize(current: "timber", openMaps: ["summit", "harbor", "timber"]) { maps[$0] ?? MapSave() }, .coins(map: "harbor"))
    }

    func testEveryOpenMapFullGivesAMagnet() {
        let full = save(10, 10, 10)
        XCTAssertEqual(FreeBox.prize(current: "summit", openMaps: ["summit"]) { _ in full }, .magnet)
        XCTAssertEqual(FreeBox.prize(current: "harbor", openMaps: ["summit", "harbor"]) { _ in full }, .magnet)
    }

    func testMagnetBoxUsesTheSameTimerAndOneExtra() {
        var box = FreeBoxSave()
        XCTAssertFalse(FreeBox.markTaken(&box, ridesEver: 0, now: t))
        XCTAssertTrue(FreeBox.markTaken(&box, ridesEver: 9, now: t))
        XCTAssertFalse(FreeBox.markTaken(&box, ridesEver: 9, now: t.addingTimeInterval(60)))
        XCTAssertEqual(box.taken, 1)
        XCTAssertTrue(FreeBox.markExtra(&box))
        XCTAssertFalse(FreeBox.markExtra(&box))
        XCTAssertEqual(box.taken, 1)                       // extra boxes don't count for the question
    }

    func testValueIsThreeAverageRides() {
        XCTAssertEqual(FreeBox.value(MapSave()), 900)
        XCTAssertEqual(FreeBox.value(save(1, 1, 1, rewards: [700, 780, 860])), 2340)
    }

    // MARK: Timer

    func testReadyAfterExactlyFifteenMinutes() {
        var box = FreeBoxSave(), map = MapSave()
        XCTAssertEqual(FreeBox.remaining(box, ridesEver: 1, now: t), 0)      // the first box waits after the first ride
        XCTAssertNotNil(FreeBox.take(&box, into: &map, ridesEver: 1, now: t))
        XCTAssertEqual(FreeBox.remaining(box, ridesEver: 1, now: t.addingTimeInterval(899)), 1)
        XCTAssertEqual(FreeBox.remaining(box, ridesEver: 1, now: t.addingTimeInterval(900)), 0)
        XCTAssertEqual(FreeBox.remaining(box, ridesEver: 1, now: t.addingTimeInterval(90_000)), 0)   // no stacking
    }

    func testClockSetBackNeverLocksLongerThanFifteenMinutes() {
        var box = FreeBoxSave(), map = MapSave()
        XCTAssertNotNil(FreeBox.take(&box, into: &map, ridesEver: 1, now: t))
        let back = t.addingTimeInterval(-3 * 86_400)
        XCTAssertEqual(FreeBox.remaining(box, ridesEver: 1, now: back), 900)
        FreeBox.repairClock(&box, now: back)
        XCTAssertEqual(FreeBox.remaining(box, ridesEver: 1, now: back.addingTimeInterval(900)), 0)
    }

    // MARK: A clock nobody can set

    private func clock(_ s: Double, _ boot: String = "A") -> BoxClock { BoxClock(boot: boot, seconds: s) }

    /// Checker 15: clock forward, take, forward, take ... gave five boxes at once.
    func testClockSetForwardGivesNoExtraBoxes() {
        var box = FreeBoxSave(), map = MapSave(), taken = 0
        for i in 0..<5 {
            let wall = t.addingTimeInterval(Double(i) * 3600), real = clock(1000 + Double(i) * 10)      // 10 real seconds each
            FreeBox.repairClock(&box, now: wall, clock: real)
            if FreeBox.take(&box, into: &map, ridesEver: 1, now: wall, clock: real) != nil { taken += 1 }
        }
        XCTAssertEqual(taken, 1); XCTAssertEqual(map.coins, 900)
        // 15 real minutes after the first one there is exactly one more, whatever the wall clock says
        XCTAssertNil(FreeBox.take(&box, into: &map, ridesEver: 1, now: t, clock: clock(1899)))
        XCTAssertNotNil(FreeBox.take(&box, into: &map, ridesEver: 1, now: t, clock: clock(1900)))
        XCTAssertNil(FreeBox.take(&box, into: &map, ridesEver: 1, now: t.addingTimeInterval(9e6), clock: clock(1901)))
    }

    func testRepairMovesLastTakenWithTheClock() {
        var box = FreeBoxSave()
        XCTAssertTrue(FreeBox.markTaken(&box, ridesEver: 1, now: t, clock: clock(1000)))
        for shift in [86_400.0, -86_400, 7200] {
            let wall = t.addingTimeInterval(shift + 60)
            FreeBox.repairClock(&box, now: wall, clock: clock(1060))
            XCTAssertEqual(FreeBox.remaining(box, ridesEver: 1, now: wall), 840)      // the wall clock alone says the same now
        }
        let before = box
        FreeBox.repairClock(&box, now: t.addingTimeInterval(7200 + 63), clock: clock(1061))
        XCTAssertEqual(box, before)                                                   // 2 s from the network: nothing to save
    }

    func testRestartUsesTheWallClockOnceThenTheRealOne() {
        var box = FreeBoxSave()
        XCTAssertTrue(FreeBox.markTaken(&box, ridesEver: 1, now: t, clock: clock(50_000)))
        let up = t.addingTimeInterval(300)
        XCTAssertEqual(FreeBox.remaining(box, ridesEver: 1, now: up, clock: clock(20, "B")), 600)
        FreeBox.repairClock(&box, now: up, clock: clock(20, "B"))
        XCTAssertEqual(FreeBox.remaining(box, ridesEver: 1, now: up.addingTimeInterval(86_400), clock: clock(30, "B")), 590)
        // off for the night: ready
        XCTAssertEqual(FreeBox.remaining(box, ridesEver: 1, now: t.addingTimeInterval(36_000), clock: clock(5, "C")), 0)
        // a restart and a clock set back: 15 minutes at most
        FreeBox.repairClock(&box, now: t.addingTimeInterval(-9000), clock: clock(5, "C"))
        XCTAssertEqual(FreeBox.remaining(box, ridesEver: 1, now: t, clock: clock(905, "C")), 0)
    }

    func testBootLogNoticesARestartAndHidesTheUptime() {
        var log: BootLog?
        let a = BootLog.read(&log, uptime: 5000), b = BootLog.read(&log, uptime: 5900)
        XCTAssertEqual(a.seconds, 0); XCTAssertEqual(b.seconds, 900); XCTAssertEqual(a.boot, b.boot)
        let c = BootLog.read(&log, uptime: 20)
        XCTAssertNotEqual(c.boot, a.boot); XCTAssertEqual(c.seconds, 0)
    }

    // MARK: The extra box after the app was closed

    private func restarted(_ s: FreeBoxSave) throws -> FreeBoxSave {
        try JSONDecoder().decode(FreeBoxSave.self, from: JSONEncoder().encode(s))
    }

    func testExtraBoxSurvivesAKilledAppAndIsGivenOnce() throws {
        var box = FreeBoxSave(), map = MapSave()
        XCTAssertEqual(FreeBox.take(&box, into: &map, mapID: "harbor", ridesEver: 1, now: t, clock: clock(1)), 900)
        box = try restarted(box)
        XCTAssertEqual(FreeBox.waitingExtra(box), BoxContent(map: "harbor", coins: 900))
        XCTAssertTrue(FreeBox.markExtra(&box))
        box = try restarted(box)
        XCTAssertNil(FreeBox.waitingExtra(box)); XCTAssertFalse(FreeBox.markExtra(&box))
    }

    func testTheOfferComesBackOnlyOnceAndOnlyOnThisPhone() throws {
        var box = FreeBoxSave()
        XCTAssertTrue(FreeBox.markTaken(&box, ridesEver: 1, now: t))
        box.extra?.device = "phone"
        XCTAssertNil(FreeBox.offerAgain(&box, device: "pad"))
        XCTAssertNotNil(FreeBox.offerAgain(&box, device: "phone"))
        XCTAssertNotNil(FreeBox.waitingExtra(box, device: "phone"), "the shown offer can be used")
        box = try restarted(box)
        XCTAssertNil(FreeBox.offerAgain(&box, device: "phone"))
        // the next free box has its own offer
        XCTAssertTrue(FreeBox.markTaken(&box, ridesEver: 1, now: t.addingTimeInterval(900)))
        XCTAssertNotNil(FreeBox.offerAgain(&box))
    }

    func testMagnetExtraAndOldSaves() throws {
        var box = FreeBoxSave()
        XCTAssertTrue(FreeBox.markTaken(&box, ridesEver: 1, now: t))
        XCTAssertEqual(FreeBox.waitingExtra(try restarted(box)), BoxContent(map: nil, coins: 0))
        // a save from before this change doesn't know what was in the box: no offer
        let old = try JSONDecoder().decode(FreeBoxSave.self, from: Data(#"{"taken":2,"extraAvailable":true}"#.utf8))
        XCTAssertNil(FreeBox.waitingExtra(old))
    }

    // MARK: Messages

    /// Plans in Riga, flies while the phone sleeps: 9:00 on the clock there, and never before the box is ready.
    func testMorningMessageAfterAFlight() throws {
        var riga = Calendar(identifier: .gregorian), there = riga
        riga.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Riga"))
        let taken = try XCTUnwrap(riga.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 20, minute: 50)))
        let nine = try XCTUnwrap(FreeBox.morning(taken: taken, calendar: riga))
        XCTAssertNil(nine.day); XCTAssertNil(nine.timeZone)
        for zone in ["Asia/Tokyo", "America/New_York", "Pacific/Auckland", "Europe/Riga"] {
            there.timeZone = try XCTUnwrap(TimeZone(identifier: zone))
            let landed = taken.addingTimeInterval(10 * 3600)
            let fires = try XCTUnwrap(there.nextDate(after: landed, matching: nine, matchingPolicy: .nextTime), zone)
            XCTAssertEqual(there.component(.hour, from: fires), 9, zone)
            XCTAssertGreaterThanOrEqual(fires.timeIntervalSince(taken), FreeBox.interval, zone)
        }
        let noon = try XCTUnwrap(riga.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 12)))
        XCTAssertNil(FreeBox.morning(taken: noon, calendar: riga))
    }

    /// No 9:00 lies between taking a box and getting it ready when the message is moved, for every minute of a day.
    func testMorningIsNeverBeforeTheBoxIsReady() throws {
        var riga = Calendar(identifier: .gregorian)
        riga.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Riga"))
        let midnight = try XCTUnwrap(riga.date(from: DateComponents(year: 2026, month: 6, day: 10)))
        for minute in 0..<1440 {
            let taken = midnight.addingTimeInterval(Double(minute) * 60)
            guard let nine = FreeBox.morning(taken: taken, calendar: riga) else { continue }
            let fires = try XCTUnwrap(riga.nextDate(after: taken, matching: nine, matchingPolicy: .nextTime))
            XCTAssertGreaterThanOrEqual(fires.timeIntervalSince(taken), FreeBox.interval, "minute \(minute)")
        }
    }


    func testQuietHoursInRiga() throws {
        var riga = Calendar(identifier: .gregorian)
        riga.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Riga"))
        func at(_ day: Int, _ hour: Int, _ minute: Int, month: Int = 6) throws -> Date {
            try XCTUnwrap(riga.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute)))
        }
        XCTAssertEqual(FreeBox.fireDate(taken: try at(10, 12, 0), calendar: riga), try at(10, 12, 15))
        XCTAssertEqual(FreeBox.fireDate(taken: try at(10, 20, 44), calendar: riga), try at(10, 20, 59))
        XCTAssertEqual(FreeBox.fireDate(taken: try at(10, 20, 50), calendar: riga), try at(11, 9, 0))
        XCTAssertEqual(FreeBox.fireDate(taken: try at(11, 2, 0), calendar: riga), try at(11, 9, 0))
        XCTAssertEqual(FreeBox.fireDate(taken: try at(11, 8, 45), calendar: riga), try at(11, 9, 0))
        // the night the clocks go forward (29 March 2026): still 9:00 local time
        XCTAssertEqual(FreeBox.fireDate(taken: try at(28, 22, 0, month: 3), calendar: riga), try at(29, 9, 0, month: 3))
    }

    func testQuestionAtBoxes1And3And8AndNeverWhenAllowed() {
        XCTAssertEqual((1...20).filter { FreeBox.shouldAsk(taken: $0, alreadyAllowed: false) }, [1, 3, 8, 13, 18])
        XCTAssertTrue((1...20).allSatisfy { !FreeBox.shouldAsk(taken: $0, alreadyAllowed: true) })
    }
}
