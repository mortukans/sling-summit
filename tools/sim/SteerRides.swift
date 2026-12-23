// Simulated players who steer with a finger (reaction time, aim errors, how well they read a bend). Linux only, branch b/sim.
import XCTest
@testable import SummitRules

struct Dice: RandomNumberGenerator {
    var s: UInt64
    init(_ seed: Int) { s = 0; s = UInt64(seed) &* 0xD1342543DE82EF95; s = next() ^ (next() << 1); _ = next() }
    mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) }
    mutating func one() -> Double { Double.random(in: 0..<1, using: &self) }
    mutating func gauss() -> Double { (-2 * log(max(1e-12, one()))).squareRoot() * cos(2 * .pi * one()) }
}
/// delay: seconds behind what he sees. error: metres of aim error. reads: how much of a bend's push he steers against in advance.
struct Rider { let name: String, delay: Double, error: Double, reads: Double, flips: Double; var still = false }
let skilled = Rider(name: "skilled", delay: 0.18, error: 0.45, reads: 0.9, flips: 0.45)
let typical = Rider(name: "typical", delay: 0.26, error: 0.7, reads: 0.65, flips: 0.30)
let casual = Rider(name: "casual", delay: 0.36, error: 1.0, reads: 0.35, flips: 0.12)
let nobody = Rider(name: "no steering", delay: 0, error: 0, reads: 0, flips: 0, still: true)

final class SteerRides: XCTestCase {
    static let maps = ["summit", "harbor", "timber", "aurora", "express", "clockwork", "boiling", "stormridge"]
    private func data(_ n: String) throws -> Data { try Data(contentsOf: XCTUnwrap(Bundle.module.url(forResource: n, withExtension: "json", subdirectory: "vectors"))) }
    private func course(_ m: String) throws -> CourseV2 { CourseV2(data: try JSONDecoder().decode(CourseV2Data.self, from: data("course_" + m))) }
    private func eco(_ m: String) throws -> MapEconomy { try JSONDecoder().decode(MapEconomy.self, from: data("eco_" + m)) }
    private func f(_ d: Double) -> String { String(format: "%.1f", d) }
    private func mid(_ v: [Double]) -> Double { let s = v.sorted(); return s.isEmpty ? 0 : s[s.count / 2] }

    private func ride(_ c: CourseV2, _ gear: [Gear: Int], glide: GlideMeter?, _ who: Rider, _ r: inout Dice, free: Bool) -> RideSimV2 {
        let power = who.still ? 1 : 0.9 - 0.1 * cos(r.one() * 2 * .pi)
        let s = RideSimV2(course: c, sling: gear[.sling]!, sled: gear[.sled]!, income: gear[.income]!, power: power)
        s.glide = glide; s.freeSteer = free; s.recordEvents = true
        var seen: [(want: Double, side: Double, push: Double)] = [], e = 0.0, to = 0.0, n = 0, stick = 0.0, flying = false, turning = false
        let full = Steering.rate * (free ? FreeSteer.rate : 1)
        while !s.s.ended && n < 36_000 {
            if !who.still {
                if n % 60 == 0 { to = r.gauss() * who.error }
                e += (to - e) * 0.06
                let v = s.s.air ? s.s.vd : s.s.v
                // he looks a little ahead: the line there, and the bend that is coming
                let ahead = s.s.d + v * 0.30, e3 = 3.0
                let curve = (c.heading(ahead + e3) - c.heading(ahead - e3)) / (2 * e3)
                let push = free ? max(-0.62, min(0.62, (-curve * v * v + 9.81 * sin(c.bank(ahead)) * FreeSteer.bankHold) * FreeSteer.slide / full)) : 0
                seen.append((c.racingLine(s.s.d + v * 0.12) + e - s.s.x, s.s.side, push))
                if Double(seen.count) > who.delay * 60 + 1 { seen.removeFirst() }
                let see = seen[0]
                let hand = max(-1, min(1, see.want * (free ? 0.55 : 1) - see.side * (free ? 0.06 : 0) - see.push * who.reads))
                stick += (hand - stick) * (1 - exp(-(1.0 / 60) / (free ? 0.10 : 0.12)))
                s.stick = stick
                if let w = s.wheel, w.a >= w.w.aBot { s.wheelLetGo = true }
                if s.s.air && !flying { turning = s.s.trickArmed && s.s.airPredicted >= 1.2 && r.one() < who.flips }
                flying = s.s.air
                if turning && s.s.flip > 1.7 * .pi { turning = false }
                s.flipInput = turning && s.s.air ? 1 : 0
            }
            s.step(); n += 1
            if !s.quickStop && s.s.v > 10 { s.quickStop = true }
        }
        return s
    }
    private func why(_ s: RideSimV2) -> String {
        s.s.finished ? "FINISH" : s.s.wentOver ? "over the edge" : s.s.crashed ? "flip" : s.trappedIn != nil ? "trap" : s.glideLeft <= 0 ? "glide empty" : "stopped"
    }
    private func gear(_ n: Int) -> [Gear: Int] { [.sling: n, .sled: n, .income: n] }

    func testNobodySteers() throws {
        for m in Self.maps {
            let c = try course(m); var out: [String] = []
            for free in [false, true] {
                for g in [1, 5, 10] {
                    var r = Dice(1); let s = ride(c, gear(g), glide: nil, nobody, &r, free: free)
                    out.append("\(free ? "new" : "old") gear \(g): \(Int(s.progress * 100))% \(why(s)) hits \(s.s.hits) bonks \(s.s.bonks)")
                }
            }
            print("STILL \(m): " + out.joined(separator: " | "))
        }
    }

    func testPlayers() throws {
        for m in Self.maps {
            let c = try course(m)
            for g in [4, 10] {
                for who in [skilled, typical, casual] {
                    var line = "RIDE \(m) gear \(g) \(who.name):"
                    for free in [false, true] {
                        var ends: [String: Int] = [:], over: [Int: Int] = [:], times: [Double] = [], reach: [Double] = [], n = 30
                        n = 30
                        for i in 0..<n {
                            var r = Dice(9000 + i); let s = ride(c, gear(g), glide: nil, who, &r, free: free)
                            ends[why(s), default: 0] += 1; reach.append(s.progress * 100)
                            if s.s.finished { times.append(s.s.t) }
                            if s.s.wentOver { over[Int(s.s.d / 20) * 20, default: 0] += 1 }
                        }
                        line += " \(free ? "NEW" : "old") finish \(ends["FINISH"] ?? 0)/\(n) \(f(mid(times))) s reach \(Int(mid(reach)))% \(ends.filter { $0.key != "FINISH" }.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" })\(over.isEmpty ? "" : " over at \(over.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" })") |"
                    }
                    print(line)
                }
            }
        }
    }

    /// Many settings at once.
    func testSweep() throws {
        let courses = try Self.maps.map { ($0, try course($0)) }
        for (slide, hold, time, most) in [(0.45, 0.6, 0.5, 0.62), (0.65, 0.6, 0.5, 0.62), (0.65, 0.4, 0.4, 0.62), (0.85, 0.6, 0.4, 0.62), (0.85, 0.3, 0.4, 0.62), (0.85, 0.3, 0.4, 0.5), (1.1, 0.3, 0.35, 0.55), (1.1, 0.0, 0.35, 0.55)] {
            FreeSteer.slide = slide; FreeSteer.bankHold = hold; FreeSteer.edgeTime = time; FreeSteer.maxSlide = most
            var still: [String] = [], play: [String] = []
            for (m, c) in courses {
                var parts: [String] = []
                for g in [1, 5, 10] { var r = Dice(1); let s = ride(c, gear(g), glide: nil, nobody, &r, free: true); parts.append("\(Int(s.progress * 100))\(s.s.finished ? "F" : s.s.wentOver ? "o" : s.trappedIn != nil ? "t" : "s")") }
                still.append("\(m) \(parts.joined(separator: "/"))")
                guard ["summit", "harbor", "timber", "aurora", "express", "clockwork"].contains(m) else { continue }
                var line = "\(m)"
                for who in [skilled, typical, casual] {
                    var done = 0, over = 0
                    for i in 0..<20 { var r = Dice(9000 + i); let s = ride(c, gear(6), glide: nil, who, &r, free: true); if s.s.finished { done += 1 }; if s.s.wentOver { over += 1 } }
                    line += " \(done)f\(over)o"
                }
                play.append(line)
            }
            print("SWEEP slide \(slide) hold \(hold) time \(time) most \(most) STILL " + still.joined(separator: ", ") + " || PLAY(20 skilled typical casual) " + play.joined(separator: ", "))
        }
    }

    /// From the first ride to the first finish on Frostfield, as the checker's earlier test: 18 s of menus per ride, upgrades bought cheapest first.
    func testNewPlayersOnFrostfield() throws {
        let c = try course("summit"), eco = try eco("summit")
        for free in [false, true] {
            for who in [skilled, typical, casual] {
                var rides: [Double] = [], minutes: [Double] = [], over = 0, all = 0, first: [Double] = [], lost = 0
                for seed in 100..<130 {
                    var r = Dice(seed), m = MapSave(), n = 0, min = 0.0
                    while n < 80 {
                        let s = ride(c, m.gear, glide: GlideMeter(save: m, eco: eco), who, &r, free: free); n += 1; all += 1
                        if s.s.wentOver { over += 1 }; if n == 1 { first.append(s.progress * 100) }
                        let reward = rideReward(points: Double(s.s.coins + s.s.targetCoins) + 100 * s.progress, incomeLevel: m.gear[.income]!, eco: eco)
                        m.endRide(reward: reward, didFinish: s.s.finished, fellAt: s.s.crashed ? s.progress : nil); min += (s.s.t + 18) / 60
                        if s.s.finished { break }
                        while let g = Gear.allCases.filter({ m.gear[$0]! < 10 }).min(by: { eco.price($0, from: m.gear[$0]!)! < eco.price($1, from: m.gear[$1]!)! }),
                              let p = eco.price(g, from: m.gear[g]!), p <= m.coins { m.coins -= p; m.gear[g]! += 1 }
                    }
                    if n >= 80 { lost += 1 }
                    rides.append(Double(n)); minutes.append(min)
                }
                print("NEWPLAYER \(free ? "NEW" : "old") \(who.name): first finish after \(f(mid(minutes))) min, \(Int(mid(rides))) rides (\(Int(rides.min()!))-\(Int(rides.max()!))), first ride \(Int(mid(first)))%, over the edge in \(100 * over / all)% of rides, never finished \(lost)/30")
            }
        }
    }
}
