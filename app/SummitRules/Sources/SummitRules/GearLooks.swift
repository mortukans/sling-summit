// GearLooks.swift - which sling and sled model to show, and how their parts move (gear/parts.json).
// Owner: agent 5 (docs/OWNERS.md). In the app: Art3D.gear, GearMotion.
import Foundation

enum GearLook {
    /// Upgrade level 1-10 on the CURRENT map -> look 1, 2 or 3.
    static func look(level: Int) -> Int { level >= 10 ? 3 : level >= 5 ? 2 : 1 }
    /// A future map without its own set uses Frostfield's. Add the name here when the set arrives.
    static let sets: Set<String> = ["summit", "harbor", "timber", "aurora", "express", "clockwork", "boiling", "stormridge"]
    static func file(_ kind: String, map: String, level: Int) -> String {   // kind: "sling" or "sled"
        "\(kind)_\(sets.contains(map) ? map : "summit")_\(look(level: level))"
    }
}

/// parts.json: [model file: [mesh name: PartMotion]]. The mesh origin is the turning point.
struct PartMotion: Codable {
    enum Kind: String, Codable { case spin, swing, slide, crank, hop }
    enum When: String, Codable { case always, pull, ride }
    let type: Kind, axis: String, when: When
    let degrees, seconds, secondsPulled, degreesPerMetre, metres, radius, phase: Double?

    /// How far the clock of this part runs in one frame, in whole cycles. Keep the sum per part, so that a change of
    /// speed never makes it jump. `active`: when == .always, or the sling is pulled (.pull), or Pip moves (.ride).
    func advance(dt: Double, active: Bool, slingPulled: Bool) -> Double {
        guard active, let normal = seconds else { return 0 }
        return dt / (slingPulled ? secondsPulled ?? normal : normal)
    }

    /// cycles: the sum of advance(). metres: pull length (when = pull) or distance ridden (when = ride).
    /// Returns the turn about `axis` in radians and the shift in metres, both relative to the rest pose.
    /// A minus sign in degreesPerMetre means the other direction.
    func pose(cycles: Double, metres m: Double) -> (angle: Double, shift: SIMD3<Double>) {
        let turn = 2 * Double.pi, start = phase ?? 0
        let cycle = cycles + start
        let unit: SIMD3<Double> = axis == "x" ? [1, 0, 0] : axis == "y" ? [0, 1, 0] : [0, 0, 1]
        switch type {
        case .spin:  return (degreesPerMetre.map { m * $0 * .pi / 180 } ?? cycle * turn, .zero)
        case .swing: return ((degrees ?? 0) * .pi / 180 * sin(cycle * turn), .zero)
        case .slide: return (0, unit * ((metres ?? 0) / 2 * sin(cycle * turn)))
        case .hop:   return (0, unit * ((metres ?? 0) * abs(sin(cycle * .pi))))
        case .crank:                                    // goes round in a circle about x and stays level; rest pose = lowest point
            let a = m * (degreesPerMetre ?? 0) * .pi / 180 + start * turn, r = radius ?? 0
            return (0, [0, r * (1 - cos(a)), r * sin(a)])
        }
    }
}

/// parts.json as it is in the file.
typealias GearParts = [String: [String: PartMotion]]

extension PartMotion {
    /// Does this part's clock run now? pulled: the sling is stretched. riding: Pip moves.
    func active(pulled: Bool, riding: Bool) -> Bool {
        switch when { case .always: true; case .pull: pulled; case .ride: riding }
    }
    /// Hops and swings are back in their rest pose every so many cycles. Other kinds may stop anywhere.
    var restEvery: Double? { switch type { case .hop: 1; case .swing: 0.5; default: nil } }
}

/// The running clock of one part. A hop or swing always starts from the rest pose (`phase` only delays its start, so the
/// second lid doesn't hang in the air while it waits) and finishes its move before it stops.
struct PartClock {
    let motion: PartMotion
    private(set) var cycles = 0.0
    /// How many hops have started (a puff of steam comes out under the lid each time).
    private(set) var hops = 0
    private var wait = 0.0, resting = true
    private var phase: Double { motion.phase ?? 0 }

    init(_ motion: PartMotion) { self.motion = motion; settle() }

    private mutating func settle() {
        guard motion.restEvery != nil else { return }
        cycles = -phase; wait = phase; resting = true
    }

    mutating func step(dt: Double, pulled: Bool, riding: Bool) {
        let active = motion.active(pulled: pulled, riding: riding)
        guard let every = motion.restEvery else {
            cycles += motion.advance(dt: dt, active: active, slingPulled: pulled)
            return
        }
        if resting && !active { wait = phase; return }
        var go = motion.advance(dt: dt, active: true, slingPulled: pulled)
        if resting { let w = min(wait, go); wait -= w; go -= w }
        guard go > 0 else { return }
        let before = cycles + phase, after = before + go
        if !active && (after / every).rounded(.down) > (before / every).rounded(.down) { settle(); return }
        if motion.type == .hop, resting || (after / every).rounded(.down) > (before / every).rounded(.down) { hops += 1 }
        resting = false
        cycles += go
    }

    /// metres: pull length (when = pull) or distance ridden (when = ride).
    func pose(metres: Double) -> (angle: Double, shift: SIMD3<Double>) { motion.pose(cycles: cycles, metres: metres) }
}

/// The orange light on Storm Ridge's sled 3: it swells and fades once a second, dark for the second half.
enum WarningLight {
    static func brightness(at time: Double) -> Double { max(0, sin(time * 2 * .pi)) }
}
