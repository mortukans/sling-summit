// AdsAndNumbersTests.swift - forced ads, play clock, the owner's numbers, newer price files. Owner: agent 9
import XCTest
@testable import SummitRules

final class AdsAndNumbersTests: XCTestCase {
    // MARK: ForcedAds.mayShow, one test for each condition. Every call differs from the allowed one in one point.
    private func mayShow(levelOneFinished: Bool = true, minutes: Double = 10, rides: Int = 3, firstFinish: Bool = false,
                         box: Bool = false, removed: Bool = false) -> Bool {
        ForcedAds.mayShow(levelOneFinished: levelOneFinished, minutesPlayed: minutes, ridesSinceLast: rides,
                          firstFinishJustNow: firstFinish, freeBoxJustBeforeOrAfter: box, adsRemoved: removed)
    }
    func testForcedAdWhenEverythingFits() { XCTAssertTrue(mayShow()); XCTAssertTrue(mayShow(minutes: 500, rides: 9)) }
    func testNoForcedAdBeforeLevelOneIsFinished() { XCTAssertFalse(mayShow(levelOneFinished: false)) }
    func testNoForcedAdInTheFirstTenMinutes() { XCTAssertFalse(mayShow(minutes: 9.99)); XCTAssertFalse(mayShow(minutes: 0)) }
    func testNoForcedAdBeforeTheThirdRide() { XCTAssertFalse(mayShow(rides: 2)); XCTAssertFalse(mayShow(rides: 0)) }
    func testNoForcedAdRightAfterAFirstFinish() { XCTAssertFalse(mayShow(firstFinish: true)) }
    func testNoForcedAdNextToTheFreeBox() { XCTAssertFalse(mayShow(box: true)) }
    func testNoForcedAdWithNoAdsOrClub() { XCTAssertFalse(mayShow(removed: true)) }

    // MARK: the counter
    func testNewPlayerSeesTheFirstForcedAdThreeRidesAfterLevelOne() {
        var s = ForcedAdState(), shownAfter: [Int] = []
        for ride in 1...23 {                                             // about a minute each, level 1 finished on ride 14
            s.rideEnded(map: ride <= 14 ? "summit" : "harbor", firstFinish: ride == 14, levelOneFinished: ride >= 14, minutesPlayed: Double(ride))
            if s.mayShow(levelOneFinished: ride >= 14, minutesPlayed: Double(ride), boxWaiting: false, adsRemoved: false) {
                shownAfter.append(ride); s.shown()
            }
        }
        XCTAssertEqual(shownAfter, [17, 20, 23])
    }
    func testFastPlayerWaitsForTenMinutes() {
        var s = ForcedAdState(), shownAfter: [Int] = []
        for ride in 1...13 {                                             // finishes at once, a minute each
            s.rideEnded(map: ride == 1 ? "summit" : "harbor", firstFinish: ride == 1, levelOneFinished: true, minutesPlayed: Double(ride))
            if s.mayShow(levelOneFinished: true, minutesPlayed: Double(ride), boxWaiting: false, adsRemoved: false) { shownAfter.append(ride); s.shown() }
        }
        XCTAssertEqual(shownAfter, [12])                                 // rides 10, 11, 12 count
    }
    func testForcedAdWaitsForTheNextExit() {
        func may(_ s: ForcedAdState, box: Bool = false) -> Bool { s.mayShow(levelOneFinished: true, minutesPlayed: 60, boxWaiting: box, adsRemoved: false) }
        var s = ForcedAdState()
        for _ in 1...3 { s.rideEnded(map: "harbor", firstFinish: false, levelOneFinished: true, minutesPlayed: 60) }
        XCTAssertFalse(may(s, box: true))
        XCTAssertTrue(may(s))
        s.boxOpened(); XCTAssertFalse(may(s))
        s.rideEnded(map: "harbor", firstFinish: true, levelOneFinished: true, minutesPlayed: 60)
        XCTAssertFalse(may(s))                                           // first finish of level 2
        s.rideEnded(map: "timber", firstFinish: false, levelOneFinished: true, minutesPlayed: 60)
        XCTAssertTrue(may(s)); XCTAssertEqual(s.ridesSinceLast, 5)       // nothing was lost
    }

    // MARK: clock
    func testClockCountsMenusButNotBreaks() {
        var c = PlayClock()
        c.activity(at: 100); c.activity(at: 130); c.activity(at: 730)    // 30 s, then 10 minutes away: 60 s of it count
        XCTAssertEqual(c.minutes, 1.5, accuracy: 1e-9)
        c.stop(at: 760); c.activity(at: 790)                             // a video for 30 s
        XCTAssertEqual(c.take(), 2, accuracy: 1e-9)
        XCTAssertEqual(c.take(), 0)
        c.activity(at: 700)                                              // never backwards
        XCTAssertEqual(c.minutes, 0)
    }

    // MARK: numbers
    private func ride(_ map: String = "summit", progress: Double, finished: Bool = false, first: Bool = false, fell: Double? = nil) -> GameEvent {
        .rideEnded(RideResult(map: map, reward: 300, coins: 10, progress: progress, distance: 100, time: 30, finished: finished, firstFinish: first,
                              newBest: false, stars: 0, flakes: 0, fellAt: fell, minutesOnMap: 0, rideNumberOnMap: 1))
    }
    func testNumbersUntilTheFirstFinish() {
        var n = PlayNumbers()
        n.played(minutes: 5, map: "summit", day: "a")                    // before the first ride: not on the map
        n.rideStarted(map: "summit")
        n.played(minutes: 1, map: "summit", day: "a"); n.hear(ride(progress: 0.32), day: "a")
        n.played(minutes: 1, map: "summit", day: "a"); n.hear(ride(progress: 0.36, fell: 0.36), day: "a")
        n.played(minutes: 2, map: "summit", day: "b"); n.hear(ride(progress: 1, finished: true, first: true), day: "b")
        n.played(minutes: 9, map: "summit", day: "b"); n.hear(ride(progress: 1, finished: true), day: "b")
        let m = n.maps["summit"]
        XCTAssertEqual(m?.ridesToFirstFinish, 3); XCTAssertEqual(m?.minutesToFirstFinish, 4); XCTAssertEqual(m?.minutes, 4)
        XCTAssertEqual(m?.rides, 4); XCTAssertEqual(m?.finishes, 2)
        XCTAssertEqual(m?.endedAt, [6: 1, 7: 1]); XCTAssertEqual(m?.fellAt, [7: 1])
        XCTAssertEqual(n.days["a"]?.minutes, 7); XCTAssertEqual(n.days["b"]?.rides, 2)
    }
    /// Why "Reset everything" needs empty numbers (Tracking.reset): old ones would spoil the second measurement.
    func testSecondMeasurementNeedsEmptyNumbers() {
        func measure(_ n: inout PlayNumbers) {
            n.rideStarted(map: "summit")
            n.played(minutes: 1, map: "summit", day: "a"); n.hear(ride(progress: 0.4), day: "a")
            n.played(minutes: 2, map: "summit", day: "a"); n.hear(ride(progress: 1, finished: true, first: true), day: "a")
        }
        var n = PlayNumbers()
        measure(&n); measure(&n)
        XCTAssertEqual(n.maps["summit"]?.ridesToFirstFinish, 4)          // wrong: both runs together
        n = PlayNumbers()
        measure(&n)
        XCTAssertEqual(n.maps["summit"]?.ridesToFirstFinish, 2); XCTAssertEqual(n.maps["summit"]?.minutesToFirstFinish, 3)
    }
    func testBoxesAnswersVideosAndDoubles() {
        var n = PlayNumbers()
        for e: GameEvent in [.boxOpened(number: 1, coins: 900), .boxSecond(coins: 900), .notificationQuestion(box: 1, yes: false),
                             .boxOpened(number: 3, coins: 900), .notificationQuestion(box: 3, yes: true), .notifications(on: false)] { n.hear(e, day: "a") }
        n.video(.doubleIt, rewarded: true); n.video(.doubleIt, rewarded: false)
        n.doubleOffered(map: "summit"); n.doubleOffered(map: "summit"); n.doubleUsed(map: "summit")
        XCTAssertEqual(n.days["a"]?.boxes, 2); XCTAssertEqual(n.days["a"]?.secondBoxes, 1)
        XCTAssertEqual(n.answers, [.init(box: 1, yes: false), .init(box: 3, yes: true)])
        XCTAssertEqual(n.messagesSwitchedOff, 1); XCTAssertEqual(n.messagesSwitchedOn, 0)
        XCTAssertEqual(n.videos["doubleIt"]?.started, 2); XCTAssertEqual(n.videos["doubleIt"]?.rewarded, 1)
        XCTAssertEqual(n.maps["summit"]?.doubleOffered, 2); XCTAssertEqual(n.maps["summit"]?.doubleUsed, 1)
        XCTAssertTrue(n.text(plan: ["summit": 15]).contains("planned 15.0"))
    }
    func testNumbersSurviveTheFile() throws {
        var n = PlayNumbers()
        n.rideStarted(map: "summit"); n.hear(ride(progress: 0.3, fell: 0.3), day: "a"); n.hear(ride(progress: 1, finished: true, first: true), day: "a")
        n.video(.secondBox, rewarded: true); n.forcedAds = 2
        XCTAssertEqual(try JSONDecoder().decode(PlayNumbers.self, from: JSONEncoder().encode(n)), n)
        let old = try JSONDecoder().decode(PlayNumbers.self, from: Data(#"{"maps":{"summit":{"rides":4}},"forcedAds":1}"#.utf8))
        XCTAssertEqual(old.maps["summit"]?.rides, 4); XCTAssertEqual(old.forcedAds, 1)
    }
    func testDayKey() throws {
        var utc = Calendar(identifier: .gregorian); utc.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        XCTAssertEqual(PlayNumbers.day(Date(timeIntervalSince1970: 0), calendar: utc), "1970-01-01")
    }

    // MARK: newer prices
    private func file(version: Int? = nil, level: Int = 1, unit: Double = 4.8, prices: [Int] = [1, 2, 3, 4, 5, 6, 7, 8, 9]) throws -> Data {
        var d: [String: Any] = ["level": level, "targetMinutes": 15.0, "plannedRides": 13.3, "coinUnit": unit,
                                "prices": ["sling": prices, "sled": prices, "income": prices]]
        if let version { d["version"] = version }
        return try JSONSerialization.data(withJSONObject: d)
    }
    func testNewerPriceFile() throws {
        let app = try file()
        XCTAssertNotNil(EconomyUpdate.newer(try file(version: 1), than: app))
        XCTAssertNil(EconomyUpdate.newer(try file(), than: app), "same version")
        XCTAssertNil(EconomyUpdate.newer(try file(version: 1), than: try file(version: 2)), "older")
        XCTAssertNil(EconomyUpdate.newer(try file(version: 1, level: 2), than: app), "another map")
        XCTAssertNil(EconomyUpdate.newer(try file(version: 1, unit: 0), than: app))
        XCTAssertNil(EconomyUpdate.newer(try file(version: 1, prices: [1, 2, 3]), than: app))
        XCTAssertNil(EconomyUpdate.newer(try file(version: 1, prices: [1, 2, 3, 4, 5, 6, 7, 8, 0]), than: app))
        XCTAssertNil(EconomyUpdate.newer(Data("broken".utf8), than: app))
    }
}
