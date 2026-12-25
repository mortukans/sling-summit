// Tries changes to the rooftop streets of Frostfield and Timber (the same roofs, 92 m apart).
import XCTest
@testable import SummitRules

final class FixRides: XCTestCase {
    struct Pad { let type: String, before: Double, x: Double }       // metres before the end of the last roof
    struct Variant { let name: String, kicker: Double?, pads: [Pad] }
    static let variants: [Variant] = [
        .init(name: "now", kicker: nil, pads: []),
    ]
    private func data(_ n: String) throws -> Data { try Data(contentsOf: XCTUnwrap(Bundle.module.url(forResource: n, withExtension: "json", subdirectory: "vectors"))) }
    private func course(_ m: String, _ v: Variant) throws -> CourseV2 {
        var j = try XCTUnwrap(JSONSerialization.jsonObject(with: data("course_" + m)) as? [String: Any])
        var o = try XCTUnwrap(j["objects"] as? [[String: Any]])
        let kick = m == "summit" ? "kicker006" : "kicker002", end = m == "summit" ? 715.89 : 623.89
        if let k = v.kicker, let i = o.firstIndex(where: { $0["id"] as? String == kick }) { o[i]["x1"] = k; o[i]["width"] = k + 6; o[i]["x"] = (k - 6) / 2 }
        let plain = CourseV2(data: try JSONDecoder().decode(CourseV2Data.self, from: data("course_" + m)))
        for (i, p) in v.pads.enumerated() { let d = end - p.before; o.append(["id": "fix\(i)", "type": p.type, "d": d, "x": p.x, "y": plain.baseY(d)]) }
        j["objects"] = o
        return CourseV2(data: try JSONDecoder().decode(CourseV2Data.self, from: JSONSerialization.data(withJSONObject: j)))
    }
    private func ride(_ c: CourseV2, _ gear: [Gear: Int], glide: GlideMeter?, _ who: Rider, _ r: inout Dice, eyes: Bool) -> RideSimV2 {
        let s = RideSimV2(course: c, sling: gear[.sling]!, sled: gear[.sled]!, income: gear[.income]!, power: who.still ? 1 : 0.9 - 0.1 * cos(r.one() * 2 * .pi))
        s.freeSteer = true; s.glide = glide; s.recordEvents = true
        var h = SpotRides.Hand(), n = 0
        while !s.s.ended && n < 36_000 { if !who.still { h.steer(s, who, &r, n: n, eyes: eyes) }; s.step(); n += 1; if !s.quickStop && s.s.v > 10 { s.quickStop = true } }
        return s
    }
    func testVariants() throws {
        for m in ["summit", "timber"] {
            for v in Self.variants {
                let c = try course(m, v); var line = "FIX \(m) \(v.name): still"
                for g in [1, 5, 10] { var r = Dice(1); let s = ride(c, [.sling: g, .sled: g, .income: g], glide: nil, nobody, &r, eyes: false); line += " \(Int(s.progress * 100))\(s.s.finished ? "FINISH" : s.s.wentOver ? "over" : "stop")" }
                let a = m == "summit" ? 615.0 : 525.0, b = m == "summit" ? 750.0 : 655.0
                SpotRides.roofs = m == "summit" ? (612, 722) : (520, 630)
                defer { SpotRides.way = nil; SpotRides.roofs = nil }
                for way in ["ramp", "street", "middle"] {
                    let eyes = true; SpotRides.way = way == "ramp" ? nil : way
                    line += " | " + way
                    for (g, who) in [(4, skilled), (4, typical), (10, typical), (4, casual)] {
                        var fin = 0, came = 0, lost = 0
                        for i in 0..<60 { var r = Dice(5000 + i); let s = ride(c, [.sling: g, .sled: g, .income: g], glide: nil, who, &r, eyes: eyes)
                            if s.s.finished { fin += 1 }; if s.s.d > a { came += 1; if s.s.d < b { lost += 1 } } }
                        line += " \(who.name)\(g) fin \(fin)/60 lost there \(lost)/\(came);"
                    }
                }
                print(line)
            }
        }
    }
    func testStreet() throws {
        for (m, crystal, boost, over) in [("summit", "crystalPad003", "boostPad005", 745.0), ("timber", "crystalPad002", "boostPad007", 653.0)] {
            let c = try course(m, Self.variants[0])
            let first = c.objects.first { $0.id == crystal }!, second = c.objects.first { $0.id == boost }!
            for steering in [true, false] {
                let sim = RideSimV2(course: c, sling: 4, sled: 4, power: 1)
                sim.freeSteer = true; sim.quickStop = true
                sim.s.d = first.d - 5; sim.s.x = 0.1; sim.s.y = c.baseY(sim.s.d); sim.s.v = 6.5
                var n = 0
                while !sim.s.ended && sim.s.d < over && n < 3600 { let to = sim.s.d < first.d ? first.x : second.x; sim.stick = steering ? max(-1, min(1, (to - sim.s.x) * 0.8)) : 0; sim.step(); n += 1 }
                print("STREET \(m) steering \(steering) d \(sim.s.d) v \(sim.s.v) ended \(sim.s.ended) pads \(sim.taken.contains(crystal)) \(sim.taken.contains(boost))")
            }
        }
    }
    func testNewPlayers() throws {
        let eco = try JSONDecoder().decode(MapEconomy.self, from: data("eco_summit"))
        for v in Self.variants {
            let c = try course("summit", v); var line = "NEW \(v.name):"
            for eyes in [true, false] { for who in [skilled, typical, casual] {
                var rides: [Double] = [], mins: [Double] = []
                for seed in 100..<150 {
                    var r = Dice(seed), m = MapSave(), n = 0, min = 0.0
                    while n < 80 {
                        let s = ride(c, m.gear, glide: GlideMeter(save: m, eco: eco), who, &r, eyes: eyes); n += 1
                        m.endRide(reward: rideReward(points: Double(s.s.coins + s.s.targetCoins) + 100 * s.progress, incomeLevel: m.gear[.income]!, eco: eco), didFinish: s.s.finished, fellAt: s.s.crashed ? s.progress : nil); min += (s.s.t + 18) / 60
                        if s.s.finished { break }
                        while let g = Gear.allCases.filter({ m.gear[$0]! < 10 }).min(by: { eco.price($0, from: m.gear[$0]!)! < eco.price($1, from: m.gear[$1]!)! }), let p = eco.price(g, from: m.gear[g]!), p <= m.coins { m.coins -= p; m.gear[g]! += 1 }
                    }
                    rides.append(Double(n)); mins.append(min)
                }
                line += " \(eyes ? "eyes" : "line") \(who.name) \(String(format: "%.1f", mins.sorted()[25])) min \(Int(rides.sorted()[25])) rides;"
            } }
            print(line)
        }
    }
}
