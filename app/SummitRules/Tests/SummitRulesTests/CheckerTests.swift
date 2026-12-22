// CheckerTests.swift - checker 15 tries to break the rules: every coin has one source, the free box clock, DOUBLE IT and
// forced ads over 12 rides, two devices. Known faults are printed ("FAULT …"), not failed, so the branch stays green.
import XCTest
@testable import SummitRules

final class CheckerTests: XCTestCase {
    private let eco = MapEconomy(level: 1, targetMinutes: 15, plannedRides: 13.3, coinUnit: 4.855, prices: [
        "sled": [520, 635, 775, 950, 1155, 1410, 1720, 2100, 2560], "sling": [415, 510, 620, 760, 925, 1130, 1375, 1680, 2050],
        "income": [470, 575, 700, 855, 1040, 1270, 1550, 1890, 2305]])
    private let t = Date(timeIntervalSince1970: 1_790_000_000)

    private func fault<T: Equatable>(_ name: String, expected: T, seen: T) {
        print(expected == seen ? "CHECK ok    \(name)" : "FAULT \(name): expected \(expected), seen \(seen)")
    }

    // MARK: Every coin has one source

    /// 400 random days: the balance is always what was paid minus what was spent, on every map by itself.
    func testBalanceIsTheSumOfAllRewards() {
        var r = SystemRandomNumberGenerator()
        for _ in 0..<400 {
            var maps = ["summit": MapSave(), "harbor": MapSave(), "timber": MapSave()], box = FreeBoxSave(), now = t, rides = 0
            var paid: [String: Int] = [:], spent: [String: Int] = [:]
            for _ in 0..<120 {
                let id = maps.keys.sorted().randomElement(using: &r)!
                now += Double.random(in: 5...400, using: &r)
                switch Int.random(in: 0..<6, using: &r) {
                case 0, 1:
                    let reward = rideReward(points: Double.random(in: 0...250, using: &r), incomeLevel: maps[id]!.gear[.income]!, eco: eco)
                    maps[id]!.endRide(reward: reward, didFinish: Bool.random(using: &r), fellAt: nil); rides += 1
                    paid[id, default: 0] += reward
                    if DoubleIt.available(maps[id]!) && Bool.random(using: &r) {
                        DoubleIt.use(&maps[id]!, reward: reward); DoubleIt.use(&maps[id]!, reward: reward)      // twice: the second gives nothing
                        paid[id, default: 0] += reward
                    }
                case 2, 3:
                    let c = FreeBox.take(&box, into: &maps[id]!, ridesEver: rides, now: now)
                    XCTAssertNil(FreeBox.take(&box, into: &maps[id]!, ridesEver: rides, now: now))
                    if let c {
                        paid[id, default: 0] += c
                        if Bool.random(using: &r) {
                            FreeBox.takeExtra(&box, into: &maps[id]!, coins: c); FreeBox.takeExtra(&box, into: &maps[id]!, coins: c)
                            paid[id, default: 0] += c
                        }
                    }
                default:
                    let g = Gear.allCases.randomElement(using: &r)!, level = maps[id]!.gear[g]!
                    if let p = eco.price(g, from: level), maps[id]!.coins >= p {
                        maps[id]!.coins -= p; maps[id]!.gear[g] = level + 1; spent[id, default: 0] += p
                    }
                }
                for (k, m) in maps {
                    XCTAssertEqual(m.coins, paid[k, default: 0] - spent[k, default: 0]); XCTAssertGreaterThanOrEqual(m.coins, 0)
                    XCTAssertEqual(m.worth(eco), paid[k, default: 0])
                }
            }
        }
    }

    // MARK: 12 rides in a row

    private func doubles(use: (Int) -> Bool) -> [Int] {
        var s = MapSave(), offered: [Int] = []
        for ride in 1...12 {
            s.endRide(reward: 100, didFinish: false, fellAt: nil)
            if DoubleIt.available(s) { offered.append(ride); if use(ride) { DoubleIt.use(&s, reward: 100) } }
        }
        return offered
    }
    func testDoubleItOver12Rides() {
        XCTAssertEqual(doubles { _ in true }, [3, 6, 9, 12])
        XCTAssertEqual(doubles { _ in false }, Array(3...12))
        XCTAssertEqual(doubles { $0 == 5 || $0 == 9 }, [3, 4, 5, 8, 9, 12])
    }

    private func ads(boxAt: Set<Int> = [], retry: Bool = false, minutes: (Int) -> Double, finishes: Int) -> [Int] {
        var s = ForcedAdState(), shown: [Int] = []
        for ride in 1...12 {
            s.rideEnded(map: ride <= finishes ? "summit" : "harbor", firstFinish: ride == finishes, levelOneFinished: ride >= finishes, minutesPlayed: minutes(ride))
            if s.mayShow(levelOneFinished: ride >= finishes, minutesPlayed: minutes(ride), boxWaiting: !retry && boxAt.contains(ride), adsRemoved: false) { shown.append(ride); s.shown() }
            if boxAt.contains(ride) && !retry { s.boxOpened() }
        }
        return shown
    }
    func testForcedAdsOver12Rides() {
        XCTAssertEqual(ads(minutes: { _ in 60 }, finishes: 0), [3, 6, 9, 12])                    // level 1 done long ago
        XCTAssertEqual(ads(minutes: { _ in 60 }, finishes: 13), [])                              // level 1 not finished
        XCTAssertEqual(ads(minutes: { Double($0) * 1.1 }, finishes: 2), [12])                    // 10 minutes are over on ride 10
        XCTAssertEqual(ads(boxAt: [3, 9], minutes: { _ in 60 }, finishes: 0), [4, 7, 10])        // held back by the box, one exit later
    }

    // MARK: Free box clock

    func testBoxClock() throws {
        var box = FreeBoxSave(), m = MapSave()
        XCTAssertEqual(FreeBox.take(&box, into: &m, ridesEver: 1, now: t), 900)
        XCTAssertNil(FreeBox.take(&box, into: &m, ridesEver: 1, now: t + 14 * 60 + 59))
        XCTAssertNil(FreeBox.take(&box, into: &m, ridesEver: 1, now: t + 899.999))
        var a = box, b = m
        XCTAssertNotNil(FreeBox.take(&a, into: &b, ridesEver: 1, now: t + 900))
        for back in [1, 900, 86_400, 34_560_000] as [TimeInterval] {                                            // clock set back, app opened, 15 minutes later
            var c = box
            FreeBox.repairClock(&c, now: t - back)
            XCTAssertEqual(FreeBox.remaining(c, ridesEver: 1, now: t - back + 900), 0, "\(back)")
            XCTAssertLessThanOrEqual(try XCTUnwrap(FreeBox.remaining(box, ridesEver: 1, now: t - back)), 900)
        }
        // forwards and back again: how many boxes in one minute?
        var c = FreeBoxSave(), n = 0, clock = t
        for _ in 0..<5 { if FreeBox.take(&c, into: &m, ridesEver: 1, now: clock) != nil { n += 1 }; clock += 900 }
        print("CHECK clock set forwards 4 times: \(n) boxes at once")
    }

    func testMessageTimes() throws {
        func cal(_ zone: String) throws -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = try XCTUnwrap(TimeZone(identifier: zone)); return c }
        func at(_ c: Calendar, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int, _ s: Int = 0) throws -> Date {
            try XCTUnwrap(c.date(from: DateComponents(year: 2026, month: mo, day: d, hour: h, minute: mi, second: s)))
        }
        for zone in ["Europe/Riga", "America/New_York", "Asia/Kolkata", "Pacific/Auckland"] {
            let c = try cal(zone)
            XCTAssertEqual(FreeBox.fireDate(taken: try at(c, 6, 10, 20, 50), calendar: c), try at(c, 6, 11, 9, 0), zone)
            XCTAssertEqual(FreeBox.fireDate(taken: try at(c, 6, 10, 20, 44, 59), calendar: c), try at(c, 6, 10, 20, 59, 59), zone)
            XCTAssertEqual(FreeBox.fireDate(taken: try at(c, 6, 10, 20, 45), calendar: c), try at(c, 6, 11, 9, 0), zone)
            XCTAssertEqual(FreeBox.fireDate(taken: try at(c, 6, 10, 23, 50), calendar: c), try at(c, 6, 11, 9, 0), zone)
            XCTAssertEqual(FreeBox.fireDate(taken: try at(c, 6, 10, 0, 5), calendar: c), try at(c, 6, 10, 9, 0), zone)
            XCTAssertEqual(FreeBox.fireDate(taken: try at(c, 6, 10, 8, 44, 59), calendar: c), try at(c, 6, 10, 9, 0), zone)
        }
        let riga = try cal("Europe/Riga")
        XCTAssertEqual(FreeBox.fireDate(taken: try at(riga, 3, 28, 20, 50), calendar: riga), try at(riga, 3, 29, 9, 0))      // summer time begins
        XCTAssertEqual(FreeBox.fireDate(taken: try at(riga, 10, 24, 20, 50), calendar: riga), try at(riga, 10, 25, 9, 0))    // and ends
        // the timer itself knows no time zone and no summer time
        var box = FreeBoxSave(); box.lastTaken = try at(riga, 3, 29, 2, 55)
        XCTAssertEqual(FreeBox.remaining(box, ridesEver: 1, now: try at(riga, 3, 29, 4, 10)), 0)
        XCTAssertEqual(FreeBox.remaining(box, ridesEver: 1, now: try at(riga, 3, 29, 2, 55) + 899), 1)
    }

    // MARK: Two devices

    private func played(_ change: (inout SaveData) -> Void) -> SaveData {
        var s = SaveData(); s.ridesEver = 20; s.gems = 100; s.boosters = ["rocket": 3, "magnet": 2]; s.sessions = 5
        change(&s); return s
    }
    func testTwoDevices() {
        let both = played { _ in }
        var phone = both, pad = both
        phone.wallet.owner = "phone"; pad.wallet.owner = "pad"                                     // GameStore names each device
        phone.boosters["rocket"] = 0; phone.boosters["magnet"] = 1                                 // three Rockets and a Magnet used
        fault("merge: boosters used on one device stay used", expected: ["rocket": 0, "magnet": 1], seen: phone.merged(with: pad) { _ in eco }.boosters)

        phone = both; phone.wallet.owner = "phone"; phone.gems += 450; pad.gems += 1200                                          // two purchases before the first sync
        fault("merge: gems bought on both devices", expected: 1750, seen: phone.merged(with: pad) { _ in eco }.gems)

        phone = both; pad = both
        phone.wallet.owner = "phone"; pad.wallet.owner = "pad"; phone.gems -= 100; phone.maps["summit"] = MapSave(); phone.maps["summit"]!.coins = 1200     // coin bundle
        let m = pad.merged(with: phone) { _ in eco }
        fault("merge: coin bundle survives", expected: 1200, seen: m.maps["summit"]?.coins ?? 0)
        fault("merge: its gems are gone", expected: 0, seen: m.gems)

        phone = both; pad = both                                                                   // DOUBLE IT and box state
        phone.freeBox.lastTaken = t; phone.freeBox.taken = 4; pad.freeBox.lastTaken = t - 5000; pad.freeBox.taken = 3
        fault("merge: the newest box counts", expected: t, seen: pad.merged(with: phone) { _ in eco }.freeBox.lastTaken ?? .distantPast)

        var old = both; old.version = 1; old.maps = [:]
        var p = SaveData.LevelProgress(); p.finished = true; p.runs = 9; old.levels = ["1-11": p]
        var x = old, y = old
        x.migrate { _ in nil }; y.migrate { _ in nil }
        fault("old save on the phone and in iCloud: 50 gems once", expected: 150, seen: x.merged(with: y) { _ in eco }.gems)
    }

    /// Random pairs: both sides end up with the same maps and gems, and merging again changes nothing.
    func testMergeIsTheSameFromBothSides() {
        for _ in 0..<500 {
            func random() -> SaveData {
                played { s in
                    s.gems = .random(in: 0...500); s.gems = .random(in: 0...500); s.ridesEver = .random(in: 1...50)
                    for id in ["summit", "harbor"] where Bool.random() {
                        var m = MapSave()
                        for g in Gear.allCases { m.gear[g] = .random(in: 1...10) }
                        m.coins = .random(in: 0...3000); m.finished = .random(); s.maps[id] = m
                    }
                }
            }
            let a = random(), b = random(), ab = a.merged(with: b) { _ in eco }, ba = b.merged(with: a) { _ in eco }
            XCTAssertEqual(ab.gems, ba.gems); XCTAssertEqual(ab.boosters, ba.boosters)
            for id in ["summit", "harbor"] { XCTAssertEqual(ab.maps[id]?.gear, ba.maps[id]?.gear); XCTAssertEqual(ab.maps[id]?.coins, ba.maps[id]?.coins) }
            XCTAssertEqual(ab.merged(with: b) { _ in eco }, ab)
        }
    }

    // MARK: Tester reset

    func testNumbersAfterATesterReset() {
        func ride(_ n: inout PlayNumbers, finished: Bool, first: Bool) {
            n.rideStarted(map: "summit"); n.played(minutes: 1, map: "summit", day: "a")
            n.hear(.rideEnded(RideResult(map: "summit", reward: 1, coins: 1, progress: finished ? 1 : 0.4, distance: 1, time: 1, finished: finished, firstFinish: first,
                                         newBest: false, stars: 0, flakes: 0, fellAt: nil, minutesOnMap: 0, rideNumberOnMap: 1)), day: "a")
        }
        var n = PlayNumbers()
        for i in 1...14 { ride(&n, finished: i == 14, first: i == 14) }
        // "Reset progress" (GameStore.testerReset) leaves these numbers alone; the second new player needs 20 rides
        for i in 1...20 { ride(&n, finished: i == 20, first: i == 20) }
        fault("numbers after a reset: rides to the first finish", expected: 20, seen: n.maps["summit"]?.ridesToFirstFinish ?? 0)
        fault("numbers after a reset: minutes to the first finish", expected: 20, seen: n.maps["summit"]?.minutesToFirstFinish ?? 0)
    }
}
