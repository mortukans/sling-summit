// HazardPose.swift - what the drawing, the warnings and the sound need to know about the hazards of levels 6-8.
// The rules (HardMapRules, HardRide) decide what hits Pip; this file only looks at their clock. Pure logic, no RealityKit.
// Owner: agent 10 (docs/OWNERS.md)
import Foundation

/// One hazard or vent of the course file, with the fields that only the drawing uses.
struct HazardSpot: Decodable, Equatable {
    let id: String, type: String, d: Double, x: Double, y: Double
    let look: String?, kind: String?
    let half: Double?, amp: Double?, period: Double?, phase: Double?
    let fall: Double?, up: Double?, on: Double?, big: Double?

    /// "pendulum", "clockHand", "door", "rollingCog", "caveStone", "lavaBomb", "turbine", "lightning" or "geyser".
    var name: String { look ?? kind ?? type }
    /// Vents with `on: 0` never blow.
    var asleep: Bool { type == "geyser" && on == 0 }
    /// Where its middle is when Pip arrives.
    var arrivalX: Double { x + (amp ?? 0) * sin(2 * .pi * (phase ?? 0)) }
}

/// Reads the hazards from a course file and skips everything else in it (coins, kickers, kinds of later maps).
struct HazardList: Decodable {
    let spots: [HazardSpot]
    private struct Item: Decodable {
        let spot: HazardSpot?
        private enum Key: String, CodingKey { case type }
        init(from decoder: Decoder) throws {
            let type = try decoder.container(keyedBy: Key.self).decodeIfPresent(String.self, forKey: .type)
            spot = type == "timed" || type == "geyser" ? try HazardSpot(from: decoder) : nil
        }
    }
    private enum Key: String, CodingKey { case objects }
    init(from decoder: Decoder) throws {
        let items = try decoder.container(keyedBy: Key.self).decodeIfPresent([Item].self, forKey: .objects) ?? []
        spots = items.compactMap(\.spot).sorted { $0.d < $1.d }
    }
}

/// A hazard (or a sliding platform) at this moment, for drawing.
struct HazardNow: Equatable {
    /// Seconds until Pip is expected there, negative afterwards. Before the trigger: estimated from his speed.
    var eta: Double
    /// Pip has passed the trigger: from now on it moves exactly as the rules say.
    var locked: Bool
    /// Metres sideways from its place in the course file: free swinging, blend and locked movement in one number.
    var sideways: Double
    /// Geysers: 0 = quiet, 1 = blowing at full height.
    var burst: Double
}

/// Before the trigger a hazard swings freely; from the trigger on it blends to the locked position over 0.9 s.
struct HazardPoses {
    static let blendTime = 0.9
    private var last: [String: Double] = [:]
    private var blends: [String: (error: Double, start: Double)] = [:]

    init() {}

    /// After a rescue every clock starts again: blend once more instead of jumping.
    mutating func relock() { blends = [:] }

    /// Position in the swing (1 = once there and back). `time` = ride time, `free` = a clock that keeps running, also
    /// while the ride stands still (the blend after a rescue happens while the rope pulls).
    mutating func cycle(_ id: String, period: Double, clock: HazardClock, time: Double, free: Double) -> Double {
        guard let locked = clock.phase(id, period: period, time: time) else {
            let q = Self.wrap(free / period)
            last[id] = q; blends[id] = nil
            return q
        }
        let b = blends[id] ?? (error: last[id].map { Self.wrap($0 - locked) } ?? 0, start: free)
        blends[id] = b
        let q = locked + b.error * (1 - Self.ease((free - b.start) / Self.blendTime))
        last[id] = q
        return q
    }

    mutating func now(_ h: HazardSpot, ride: HardRide, d: Double, time: Double, free: Double) -> HazardNow {
        let q = cycle(h.id, period: h.period ?? 2.4, clock: ride.clock, time: time, free: free)
        return HazardNow(eta: Self.eta(h.id, at: h.d, clock: ride.clock, d: d, time: time), locked: ride.clock.phase(h.id, period: 1, time: time) != nil,
                         sideways: (h.amp ?? 0) * sin(2 * .pi * (q + (h.phase ?? 0))), burst: Self.burst(h, clock: ride.clock, time: time))
    }

    mutating func now(_ p: HardCourse.Platform, ride: HardRide, d: Double, time: Double, free: Double) -> HazardNow {
        let m = p.move, at = m?.d ?? p.d0
        let q = cycle(p.id, period: m?.period ?? 2.4, clock: ride.clock, time: time, free: free)
        return HazardNow(eta: Self.eta(p.id, at: at, clock: ride.clock, d: d, time: time), locked: ride.clock.phase(p.id, period: 1, time: time) != nil,
                         sideways: (m?.amp ?? 0) * sin(2 * .pi * (q + (m?.phase ?? 0))), burst: 0)
    }

    static func eta(_ id: String, at hd: Double, clock: HazardClock, d: Double, time: Double) -> Double {
        clock.phase(id, period: 1, time: time).map { -$0 } ?? (hd - d) / max(8, clock.averageSpeed)
    }

    /// Follows `Geyser.erupts`, but rises and falls within 0.18 s.
    private static func burst(_ h: HazardSpot, clock: HazardClock, time: Double) -> Double {
        guard h.type == "geyser", !h.asleep, let p = clock.phase(h.id, period: h.period ?? 2.4, time: time) else { return 0 }
        let inside = (h.on ?? 0.5) / 2 - abs(wrap(p + (h.phase ?? 0)))
        return min(1, max(0, inside * (h.period ?? 2.4) / 0.18))
    }

    /// −0.5…0.5: the shortest way round.
    static func wrap(_ x: Double) -> Double { x - x.rounded() }
    static func ease(_ x: Double) -> Double { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }

    /// Doors hang half open and rattle, then slam 0.45 s before Pip arrives. 0 = right up, 1 = shut.
    static func doorShut(_ now: HazardNow, time: Double) -> Double {
        let half = 0.42
        guard now.locked, now.eta <= 0.75 else { return now.locked ? half + 0.025 * sin(time * 60) : half }
        return now.eta <= 0.45 ? 1 : 1 + (half - 1) * (now.eta - 0.45) / 0.3
    }

    /// Falling rocks land 0.3 s before Pip arrives; their shadow grows for `fall` seconds before that.
    static func rock(_ now: HazardNow, fall: Double, fromRoof: Bool) -> (left: Double, visible: Bool, shadow: Double) {
        guard now.locked else { return (1, false, 0) }
        let time = fromRoof ? 0.62 : 1.0
        return (min(1, max(0, (now.eta - 0.3) / time)), now.eta < 0.3 + time, min(1, max(0, (fall + 0.55 - now.eta) / fall)))
    }
}

/// Finds the moments for `hazardWarning` and `hazardPassed`. Once per ride step, after HardRide.after().
struct HazardWatch {
    enum News: Equatable {
        case warning(id: String, kind: String, x: Double)
        case passed(id: String, kind: String, x: Double, last: Bool)       // last: no other one of this kind within 4 s
    }
    /// Seconds between the warning and Pip's predicted arrival. In the six recorded rides Pip is there 1.6 s after it at the
    /// earliest (the rule is 1.5): he can become faster than the prediction.
    static let lead = 2.0
    private let spots: [HazardSpot]
    private var warned = Set<String>(), passed = Set<String>()

    init(_ spots: [HazardSpot]) { self.spots = spots.filter { !$0.asleep } }

    /// After a rescue: hazards still ahead warn again, because their clocks started again.
    mutating func restart() { warned = []; passed = [] }

    mutating func step(clock: HazardClock, from d0: Double, d: Double, time: Double) -> [News] {
        var out: [News] = []
        for (i, h) in spots.enumerated() {
            if h.d > d + 120 { break }
            if d < h.d, !warned.contains(h.id), HazardPoses.eta(h.id, at: h.d, clock: clock, d: d, time: time) <= Self.lead {
                warned.insert(h.id)
                out.append(.warning(id: h.id, kind: h.name, x: h.arrivalX))
            }
            if d0 < h.d, h.d <= d, passed.insert(h.id).inserted {
                let reach = 4 * max(8, clock.averageSpeed)
                let more = spots[(i + 1)...].contains { $0.name == h.name && $0.d - h.d < reach }
                out.append(.passed(id: h.id, kind: h.name, x: h.arrivalX, last: !more))
            }
        }
        return out
    }
}
