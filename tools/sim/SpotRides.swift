// Where do rides end? Simulated players on all mountains, put back on the track after every end, so that every stretch is ridden often.
import XCTest
@testable import SummitRules

final class SpotRides: XCTestCase {
    private func data(_ n: String) throws -> Data { try Data(contentsOf: XCTUnwrap(Bundle.module.url(forResource: n, withExtension: "json", subdirectory: "vectors"))) }
    private func course(_ m: String) throws -> CourseV2 { CourseV2(data: try JSONDecoder().decode(CourseV2Data.self, from: data("course_" + m))) }
    private func gear(_ n: Int) -> [Gear: Int] { [.sling: n, .sled: n, .income: n] }

    /// Where a player with eyes steers: the racing line, but at the middle of a kicker, with a sliding platform, and past a wall he can't get onto.
    static func target(_ s: RideSimV2, _ d: Double, eyes: Bool) -> Double {
        let c = s.c; var x = c.racingLine(d)
        // two more kinds of players at the roofs: one takes the street, one just stays in the middle
        if let r = roofs, d > r.from, d < r.to, let w = way { return w == "street" ? 3.0 : 0 }
        guard eyes else { return x }
        let v = max(8, s.s.air ? s.s.vd : s.s.v), y = s.s.y
        for p in c.platforms where p.d1 > s.s.d && p.d0 < s.s.d + v * 1.0 && !s.s.air && s.plat == nil {
            if p.top(max(p.d0, min(p.d1, s.s.d))) > y + 0.9 && p.x0 - 0.6 < x && x < p.x1 + 0.6 {
                let kick = c.objects(between: s.s.d, p.d0).contains { $0.type == "kicker" }
                if !kick { return c.data.centreline.lowLine.map { $0[min($0.count - 1, Int((d / c.res).rounded()))] } ?? x }
            }
        }
        for o in c.objects(between: s.s.d, s.s.d + v * 1.3) where o.type == "kicker" {
            guard let a = o.x0, let b = o.x1, abs(o.y - y) < 4 else { continue }
            let l = c.racingLine(o.d), sh = s.moved[o.on?.text ?? ""] ?? 0
            if l > a - 0.6 && l < b + 0.6 { x = max(a + 1.1, min(b - 1.1, l)) + sh; return x }
        }
        if let h = s.hardRide {
            for m in h.course.movers where m.d1 > d && m.d0 < d + v * 0.8 {
                if let mv = m.move { x += (h.offsets[m.id] ?? 0) - mv.amp * sin(2 * .pi * (mv.phase ?? 0)); break }
            }
        }
        return x
    }

    nonisolated(unsafe) static var way: String? = nil, roofs: (from: Double, to: Double)? = nil
    struct Hand {
        var seen: [(Double, Double, Double)] = [], e = 0.0, to = 0.0, stick = 0.0
        mutating func steer(_ s: RideSimV2, _ who: Rider, _ r: inout Dice, n: Int, eyes: Bool) {
            let c = s.c, full = Steering.rate * FreeSteer.rate
            if n % 60 == 0 { to = r.gauss() * who.error }
            e += (to - e) * 0.06
            let v = s.s.air ? s.s.vd : s.s.v, ahead = s.s.d + v * 0.30, e3 = 3.0
            let curve = (c.heading(ahead + e3) - c.heading(max(0, ahead - e3))) / (2 * e3)
            let push = max(-0.62, min(0.62, (-curve * v * v + 9.81 * sin(c.bank(ahead)) * FreeSteer.bankHold) * FreeSteer.slide / full))
            seen.append((SpotRides.target(s, s.s.d + v * 0.12, eyes: eyes) + e - s.s.x, s.s.side, push))
            if Double(seen.count) > who.delay * 60 + 1 { seen.removeFirst() }
            let q = seen[0]
            let hand = max(-1, min(1, q.0 * 0.55 - q.1 * 0.06 - q.2 * who.reads))
            stick += (hand - stick) * (1 - exp(-(1.0 / 60) / 0.10))
            s.stick = stick
            if let w = s.wheel, w.a >= w.w.aBot { s.wheelLetGo = true }
        }
    }

    func testSpots() throws {
        let N = 40
        for m in SteerRides.maps {
            let c = try course(m)
            for eyes in [false, true] {
                for (g, who) in [(5, skilled), (5, typical), (10, typical), (5, casual)] {
                    var ends: [String: Int] = [:], pass = [Int](repeating: 0, count: 200), first: [String: Int] = [:], done = 0
                    var bumps: [String: Int] = [:], again: [String: Int] = [:], under: [Int: Int] = [:], crawl: [Int: Int] = [:]
                    var trail: [String: String] = [:]
                    for i in 0..<N {
                        var r = Dice(7000 + i)
                        let s = RideSimV2(course: c, sling: g, sled: g, income: g, power: 0.9 - 0.1 * cos(r.one() * 2 * .pi))
                        s.freeSteer = true; s.recordEvents = true
                        var h = Hand(), n = 0, tries = 0, lastEnd = -1000.0, bin = -1, speeds: [Int] = []
                        while !s.s.finished && n < 40_000 && tries < 40 {
                            h.steer(s, who, &r, n: n, eyes: eyes)
                            let b0 = s.s.bonks, h0 = s.s.hard, k0 = s.s.hits
                            s.step(); n += 1
                            if n % 30 == 0 { speeds.append(Int(s.s.v)); if speeds.count > 14 { speeds.removeFirst() } }
                            if !s.quickStop && s.s.v > 10 { s.quickStop = true }
                            let here = Int(s.s.d / 20) * 20
                            if here / 20 != bin { bin = here / 20; if bin < 200 { pass[bin] += 1 } }
                            if s.s.bonks > b0 { bumps["bonk \(s.passing.last?.id ?? "?")", default: 0] += 1 }
                            if s.s.hard > h0 { bumps["hard@\(here)", default: 0] += 1 }
                            if s.s.hits > k0 { bumps["hit \(s.hitIds.last ?? "?")", default: 0] += 1 }
                            if !s.s.air && s.wheel == nil && s.s.y < c.baseY(s.s.d) - 0.4 { under[here, default: 0] += 1 }
                            if !s.s.ended && !s.s.air && s.s.v < 4 && n > 200 { crawl[here, default: 0] += 1 }
                            guard s.s.ended, !s.s.finished else { continue }
                            let what = s.trappedIn.map { "trap " + $0.id } ?? (s.s.wentOver ? "over" : s.s.crashed ? "flip" : "stop")
                            let key = "\(what)@\(here)"
                            ends[key, default: 0] += 1
                            if tries == 0 { first[key, default: 0] += 1 }
                            if s.s.d - lastEnd < 80 { again[key, default: 0] += 1 }
                            if trail[key] == nil { trail[key] = "x \(String(format: "%.1f", s.s.x)) v/0.5s \(speeds) " + s.events.suffix(7).map { "\($0.name)\($0.id.map { ":" + $0 } ?? "")@\(Int($0.d))" }.joined(separator: " ") }
                            tries += 1; lastEnd = s.s.d
                            if let t = s.trappedIn { s.pullOut(of: t) } else {
                                s.s.ended = false; s.s.crashed = false; s.s.wentOver = false; s.s.edgeFor = 0; s.s.slow = 0; s.s.side = 0
                                s.s.v = 16; if what != "stop" { s.s.x = c.racingLine(s.s.d); s.s.y = c.ground(s.s.d, s.s.x).y }
                            }
                            h = Hand()
                        }
                        if s.s.finished && tries == 0 { done += 1 }
                    }
                    func top(_ x: [String: Int], _ k: Int = 8) -> String { x.sorted { $0.value > $1.value }.prefix(k).map { e in "\(e.key):\(e.value)" }.joined(separator: " ") }
                    let rates = ends.sorted { $0.value > $1.value }.prefix(9).map { e -> String in
                        let d = Int(e.key.split(separator: "@").last!)! / 20
                        return "\(e.key) \(e.value)/\(max(1, pass[d]))" }
                    let tag = "\(m) \(eyes ? "eyes" : "line") g\(g) \(who.name)"
                    print("SPOT \(tag): straight finish \(done)/\(N) ENDS \(rates.joined(separator: ", ")) || FIRST \(top(first, 5)) || BUMPS \(top(bumps, 9)) || AGAIN \(top(again, 4)) || UNDER \(under.sorted { $0.key < $1.key }) || CRAWL \(crawl.sorted { $0.value > $1.value }.prefix(4).map { "\($0.key):\($0.value)" })")
                    if eyes { for (k, _) in ends.sorted(by: { $0.value > $1.value }).prefix(5) { print("TRAIL \(tag) \(k) \(trail[k] ?? "")") } }
                }
            }
        }
    }
}
