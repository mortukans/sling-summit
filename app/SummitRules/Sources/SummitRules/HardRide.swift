// HardRide.swift - runs all rules of HardMapRules.swift in the right order. The ride step only calls before() and after().
// Pure logic, NOT compiled. Tests/vectors/ride-*.json holds real rides from the simulator to test it with.
import Foundation

/// What the rules need to know about Pip. Fill it from your own ride state, and write x back after before().
struct RideBody {
    var time: Double, d: Double, x: Double, y: Double
    var speed: Double                    // on the ground: speed along the track. In the air: forward speed
    var inAir: Bool, platform: String?   // id of the platform under Pip
    var maxX: Double                     // half the track width here, minus half a sled (0.6)
}
enum RideCommand: Equatable {
    case hit(id: String)                                     // speed x 0.55, wobble 0.4 s, no "clean" star
    case takeOff(id: String, forward: Double, up: Double)    // a normal jump from 5 cm above the ground
    case trapped(id: String)                                 // rescue if one is left, otherwise end the ride
}

/// The parts of maps/<id>/<id>.json that these rules use. Levels 1-5 have none of them: then before() and after() do nothing.
struct HardCourse: Decodable {
    struct Platform: Decodable { let id: String, d0: Double, d1: Double, x0: Double, x1: Double; let move: PlatformMove? }
    private struct Item: Decodable {
        var timed: TimedHazard?, geyser: Geyser?
        private enum Key: String, CodingKey { case type }
        init(from decoder: Decoder) throws {
            switch try decoder.container(keyedBy: Key.self).decodeIfPresent(String.self, forKey: .type) {
            case "timed": timed = try TimedHazard(from: decoder)
            case "geyser": geyser = try Geyser(from: decoder)
            default: break
            }
        }
    }
    let timed: [TimedHazard], geysers: [Geyser], movers: [Platform], gusts: [Gust], traps: [SnowTrap]
    private enum Key: String, CodingKey { case objects, platforms, gusts, traps }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        let items = try c.decodeIfPresent([Item].self, forKey: .objects) ?? []
        timed = items.compactMap(\.timed); geysers = items.compactMap(\.geyser)
        movers = (try c.decodeIfPresent([Platform].self, forKey: .platforms) ?? []).filter { $0.move != nil }
        gusts = try c.decodeIfPresent([Gust].self, forKey: .gusts) ?? []
        traps = try c.decodeIfPresent([SnowTrap].self, forKey: .traps) ?? []
    }
}

struct HardRide {
    let course: HardCourse
    private(set) var clock: HazardClock
    /// Metres sideways, per platform id. The platform is at x0 + offset ... x1 + offset (x0, x1 from the course file).
    private(set) var offsets: [String: Double] = [:]
    private var passed = Set<String>()

    init(course: HardCourse, launchSpeed: Double) { self.course = course; clock = HazardClock(launchSpeed: launchSpeed) }

    /// Before your ride step.
    mutating func before(_ b: inout RideBody, dt: Double) {
        clock.track(speed: b.speed)
        for h in course.timed { clock.arm(h.id, hazardAt: h.d, trigger: h.trigger, d: b.d, time: b.time) }
        for g in course.geysers { clock.arm(g.id, hazardAt: g.d, trigger: g.trigger, d: b.d, time: b.time) }
        for p in course.movers {
            guard let m = p.move else { continue }
            clock.arm(p.id, hazardAt: m.d ?? p.d0, trigger: m.trigger, d: b.d, time: b.time)
            let new = m.offset(id: p.id, clock: clock, time: b.time)
            if b.platform == p.id, !b.inAir { b.x += new - offsets[p.id, default: 0] }       // never while he is in the air
            offsets[p.id] = new
        }
        for g in course.gusts where g.d0 <= b.d && b.d <= g.d1 { b.x = max(-b.maxX, min(b.maxX, b.x + g.push * dt)) }
    }

    /// After your ride step. d0 = Pip's d before the step. Carry out the commands in this order.
    mutating func after(_ b: RideBody, from d0: Double) -> [RideCommand] {
        var out: [RideCommand] = []
        for g in course.geysers where d0 <= g.d && g.d <= b.d && !passed.contains(g.id) {
            passed.insert(g.id)
            if !b.inAir, g.launches(px: b.x, clock: clock, time: b.time) { out.append(.takeOff(id: g.id, forward: g.fwd ?? 18, up: g.up)) }
        }
        for h in course.timed where d0 <= h.d && h.d <= b.d && !passed.contains(h.id) {
            passed.insert(h.id)
            if h.hits(px: b.x, py: b.y, clock: clock, time: b.time) { out.append(.hit(id: h.id)) }
        }
        if !b.inAir, b.platform == nil, b.speed < 3, let t = course.traps.first(where: { $0.d0 <= b.d && b.d <= $0.d1 }) { out.append(.trapped(id: t.id)) }
        return out
    }
}
