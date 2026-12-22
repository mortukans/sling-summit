// Only on the check branch: new players on Frostfield with the app's own ride code (copied files beside this one).
import XCTest
@testable import SummitRules

struct Dice: RandomNumberGenerator {
    var s: UInt64
    init(_ seed: Int) { s = 0; s = UInt64(seed) &* 0xD1342543DE82EF95; s = next() ^ (next() << 1); _ = next() }
    mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) }
    mutating func one() -> Double { Double.random(in: 0..<1, using: &self) }
    mutating func gauss() -> Double { (-2 * log(max(1e-12, one()))).squareRoot() * cos(2 * .pi * one()) }
}
struct Rider { let name: String, delay: Double, error: Double, flips: Double, line: Bool; var dodge = false }
let bot = Rider(name: "test bot (racing line)", delay: 0, error: 0, flips: 0, line: true)
let skilled = Rider(name: "skilled", delay: 0.15, error: 0.45, flips: 0.45, line: false)
let typical = Rider(name: "typical", delay: 0.25, error: 0.7, flips: 0.30, line: false)
let casual = Rider(name: "casual", delay: 0.35, error: 1.0, flips: 0.12, line: false)

extension CourseV2 { func racingRoofY(_ d: Double) -> Double { -76.15 - (d - 643.29) * 0.0938 - 1.5 } }      // below this Pip is in the street beside the roofs
extension Rider { var dodging: Rider { var r = self; r.dodge = true; return r } }

final class CheckerRides: XCTestCase {
    private func file(_ n: String) throws -> Data { try Data(contentsOf: XCTUnwrap(Bundle.module.url(forResource: n, withExtension: "json", subdirectory: "vectors"))) }

    /// One ride as RideController runs it (60 Hz, quickStop after 10 m/s, glide meter, 0.12 s stick smoothing).
    private func ride(_ c: CourseV2, _ save: MapSave, _ eco: MapEconomy, _ who: Rider, _ r: inout Dice, quick: Bool = true) -> RideSimV2 {
        let power = who.line ? 1 : 0.9 - 0.1 * cos(r.one() * 2 * .pi)
        let s = RideSimV2(course: c, sling: save.gear[.sling]!, sled: save.gear[.sled]!, income: save.gear[.income]!, power: power)
        s.glide = GlideMeter(save: save, eco: eco); s.followLine = who.line; s.recordEvents = true
        var mem: [Double] = [], e = 0.0, to = 0.0, n = 0, stick = 0.0, flying = false, turning = false
        while !s.s.ended && n < 36_000 {
            if !who.line {
                if n % 60 == 0 { to = r.gauss() * who.error }
                e += (to - e) * 0.06
                let bonked = s.s.bonks > 0 && s.s.d > 630 && s.s.d < 716 && s.s.y < c.racingRoofY(s.s.d)
                mem.append(who.dodge && bonked ? 3 : c.racingLine(s.s.d)); if Double(mem.count) > who.delay * 60 + 1 { mem.removeFirst() }
                stick += (max(-1, min(1, mem[0] + e - s.s.x)) - stick) * (1 - exp(-(1.0 / 60) / 0.12))
                s.stick = stick
                if s.s.air && !flying { turning = s.s.trickArmed && s.s.airPredicted >= 1.2 && r.one() < who.flips }
                flying = s.s.air
                if turning && s.s.flip > 1.7 * .pi { turning = false }
                s.flipInput = turning && s.s.air ? 1 : 0
            }
            s.step(); n += 1
            if quick && !s.quickStop && s.s.v > 10 { s.quickStop = true }
        }
        return s
    }

    struct Result { var minutes = 0.0, rides = 0, boxes = 0, doubles = 0, first = 0.0, rideSeconds = 0.0, crashes = 0, dry = 0, gear: [Gear: Int] = [:], coinsLeft = 0, paid = 0, finished = false, reach: [Int] = [], finishReward = 0 }
    /// From the first ride to the first finish. 18 s of menus per ride and 8-minute sessions with a 3-hour break, as in economy.py.
    private func play(_ c: CourseV2, _ eco: MapEconomy, _ who: Rider, seed: Int, videos: Bool = false, box useBox: Bool = true, session: Double = 8, buy: Bool = true, quitsFirst: Int = 0) -> Result {
        var r = Dice(seed), m = MapSave(), box = FreeBoxSave(), out = Result(), clock = Date(timeIntervalSince1970: 1_790_000_000), sess = 0.0, dry = 0
        for _ in 0..<quitsFirst { m.endRide(reward: 5, didFinish: false, fellAt: nil); out.minutes += 10.0 / 60; out.paid += 5 }
        while out.rides < 120 {
            let s = ride(c, m, eco, who, &r); out.rides += 1
            let reward = rideReward(points: Double(s.s.coins + s.s.targetCoins) + 100 * s.progress, incomeLevel: m.gear[.income]!, eco: eco)
            m.endRide(reward: reward, didFinish: s.s.finished, fellAt: s.s.crashed ? s.progress : nil); out.paid += reward
            out.reach.append(Int(s.progress * 100)); if out.rides == 1 { out.first = s.progress }
            if s.s.crashed { out.crashes += 1 }
            let dt = s.s.t + 18; out.minutes += dt / 60; out.rideSeconds += s.s.t; clock += dt; sess += dt
            if videos && DoubleIt.available(m) { DoubleIt.use(&m, reward: reward); out.doubles += 1; out.paid += reward }
            if sess >= session * 60 { clock += 180 * 60; sess = 0 }
            if s.s.finished { out.finished = true; out.finishReward = reward; break }
            if useBox, let n = FreeBox.take(&box, into: &m, ridesEver: out.rides, now: clock) {
                out.boxes += 1; out.paid += n
                if videos { FreeBox.takeExtra(&box, into: &m, coins: n); out.paid += n }
            }
            var bought = false
            while buy, let g = Gear.allCases.filter({ m.gear[$0]! < 10 }).min(by: { eco.price($0, from: m.gear[$0]!)! < eco.price($1, from: m.gear[$1]!)! }),
                  let p = eco.price(g, from: m.gear[g]!), p <= m.coins { m.coins -= p; m.gear[g]! += 1; bought = true }
            dry = bought ? 0 : dry + 1; out.dry = max(out.dry, dry)
        }
        out.gear = m.gear; out.coinsLeft = m.coins
        XCTAssertEqual(m.worth(eco), out.paid, "every coin has one source")
        return out
    }
    private func mid(_ v: [Double]) -> Double { let s = v.sorted(); return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2 }
    private func f(_ d: Double) -> String { String(format: "%.1f", d) }

    func testNewPlayers() throws {
        let c = CourseV2(data: try JSONDecoder().decode(CourseV2Data.self, from: file("frostfield_summit"))), eco = try JSONDecoder().decode(MapEconomy.self, from: file("summit"))
        for who in [typical] {
            for i in 1...5 {
                let p = play(c, eco, who, seed: i)
                print("PLAYER \(who.name) \(i): \(p.finished ? "finished" : "NOT finished") after \(f(p.minutes)) min, \(p.rides) rides (\(f(p.rideSeconds / 60)) min riding), \(p.boxes) boxes, \(p.crashes) wipeouts, sling \(p.gear[.sling]!) sled \(p.gear[.sled]!) income \(p.gear[.income]!), longest without buying \(p.dry), finish pays \(p.finishReward), coins left \(p.coinsLeft), reach % \(p.reach)")
            }
        }
        func many(_ name: String, _ n: Int = 40, _ run: (Int) -> Result) {
            let all = (100..<100 + n).map(run), min = all.map(\.minutes).sorted()
            print("GROUP \(name): median \(f(mid(min))) min (\(f(min.first!)) to \(f(min.last!))), \(f(mid(all.map { Double($0.rides) }))) rides, \(f(mid(all.map { Double($0.boxes) }))) boxes, first ride \(f(mid(all.map(\.first)) * 100)) %, ride \(f(all.map(\.rideSeconds).reduce(0, +) / Double(all.map(\.rides).reduce(0, +)))) s, unfinished \(all.filter { !$0.finished }.count)")
        }
        for who in [skilled, typical, casual] { many(who.name) { play(c, eco, who, seed: $0) } }
        for who in [skilled, typical, casual] { many("\(who.name), steers away from the roofs after a bump") { play(c, eco, who.dodging, seed: $0) } }
        many("typical, one sitting") { play(c, eco, typical, seed: $0, session: 9_999) }
        many("typical, every video") { play(c, eco, typical, seed: $0, videos: true) }
        many("typical, ignores the box") { play(c, eco, typical, seed: $0, box: false) }
        many("typical, buys nothing", 10) { play(c, eco, typical, seed: $0, buy: false) }
        many("typical, first 32 rides left at once (Pause, Restart)", 20) { play(c, eco, typical, seed: $0, quitsFirst: 32) }
        // nobody may finish without buying before the quiet help starts (ride 17)
        var best = 0.0
        for i in 0..<60 { var r = Dice(i), m = MapSave(); m.ridesBeforeFirstFinish = 15; best = max(best, ride(c, m, eco, skilled, &r).progress) }
        print("CHECK without gear, best of 60 skilled rides: \(f(best * 100)) %"); XCTAssertLessThan(best, 1)
    }

    /// Where rides with full gear end, and why.
    func testWhereFullGearRidesEnd() throws {
        let c = CourseV2(data: try JSONDecoder().decode(CourseV2Data.self, from: file("frostfield_summit"))), eco = try JSONDecoder().decode(MapEconomy.self, from: file("summit"))
        for level in [7, 10] {
            for who in [typical, typical.dodging, casual.dodging] {
                for quick in [true] {
                    var ends: [Int: Int] = [:], done = 0, notes: [String] = []
                    for i in 0..<40 {
                        var r = Dice(5000 + i), m = MapSave(); for g in Gear.allCases { m.gear[g] = level }; m.finished = true
                        let s = ride(c, m, eco, who, &r, quick: quick)
                        if s.s.finished { done += 1 } else {
                            ends[Int(s.progress * 100), default: 0] += 1
                            if s.glideLeft > 0 && notes.count < 3 {
                                let k = c.section(s.s.d), last = s.events.suffix(5).map { "\($0.name) \($0.id ?? $0.on ?? "") \($0.d)" }.joined(separator: ", ")
                                notes.append("d \(f(s.s.d)) x \(f(s.s.x)) section \(k) meter left \(f(s.glideLeft * 100)) % bonks \(s.s.bonks) hits \(s.s.hits) crashed \(s.s.crashed) [\(last)]")
                            }
                        }
                    }
                    print("ENDS gear \(level) \(who.name) steers away \(who.dodge): finished \(done)/40, others at % \(ends.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" })")
                    if quick { for n in notes { print("   ENDNOTE \(n)") } }
                }
            }
        }
    }

    func testRowsAddUp() throws {
        let eco = try JSONDecoder().decode(MapEconomy.self, from: file("summit"))
        for _ in 0..<20_000 {
            let coins = Int.random(in: 0...200), target = Int.random(in: 0...160), p = Double.random(in: 0...1), income = Int.random(in: 1...10)
            var s = RunSummary(); s.setReward(coins: coins, targetCoins: target, progress: p, incomeLevel: income, eco: eco)
            XCTAssertEqual(s.earned, rideReward(points: Double(coins + target) + 100 * p, incomeLevel: income, eco: eco))
            XCTAssertEqual(s.coinValue + s.targetValue + s.progressValue + s.incomeBonus, s.earned)
        }
    }

    func testPurchases() {
        let now = Date(timeIntervalSince1970: 1_790_000_000), day = 86_400.0
        var l = PurchaseLedger(), s = SaveData()
        let gems = PurchaseRecord(id: 7, originalID: 7, productID: Products.gemsM), starter = PurchaseRecord(id: 8, originalID: 8, productID: Products.starterPack)
        XCTAssertEqual(l.grant(gems, to: &s), .granted); XCTAssertEqual(l.grant(gems, to: &s), .alreadyGranted); XCTAssertEqual(s.gems, 450)
        XCTAssertEqual(l.grant(starter, to: &s), .granted); XCTAssertEqual(l.grant(PurchaseRecord(id: 9, originalID: 8, productID: Products.starterPack), to: &s), .alreadyGranted)
        XCTAssertEqual(s.gems, 750); XCTAssertEqual(s.boosters["rocket"], 3)
        // the Club: one yearly period, 4 honest weeks = 5 payments
        let year = [DateInterval(start: now, end: now + 365 * day)], club: Set<String> = [Products.clubYearly]
        l = PurchaseLedger(); s = SaveData()
        for d in 0...28 { l.sync(owned: club, clubPeriods: year, to: &s, now: now + Double(d) * day) }
        XCTAssertEqual(s.gems, 250)
        // clock forwards 50 weeks, back, forwards, back
        l = PurchaseLedger(); s = SaveData()
        for d in [0.0, 350, 0, 350, 0, 350, 0] { l.sync(owned: club, clubPeriods: year, to: &s, now: now + d * day) }
        print(s.gems <= 50 * 51 ? "CHECK ok    Club gems and the clock: \(s.gems)" : "FAULT Club gems, clock 3 times 50 weeks forwards and back on the first day: expected at most 50 (at the very most 2,550 a year), seen \(s.gems)")
    }
}
