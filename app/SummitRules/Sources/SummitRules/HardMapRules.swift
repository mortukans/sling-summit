// HardMapRules.swift - extra rules for levels 6-8: moving hazards, geysers, sliding platforms, side wind, snow traps.
// Same logic as kit/hard_rules.py. NOT compiled. Pure logic, no RealityKit. Fixed step: dt = 1/60.
//
// Idea: every hazard starts its clock when Pip passes `trigger`, using his speed at that moment, so that it is always
// in the same place when he arrives. Same every run, at every upgrade level: the player can learn it.
import Foundation

struct HazardClock {                                 // one per ride
    private var arrival: [String: Double] = [:]      // predicted arrival time per id
    private(set) var averageSpeed: Double
    init(launchSpeed: Double) { averageSpeed = launchSpeed }
    mutating func track(speed: Double) { averageSpeed += (speed - averageSpeed) * 0.04 }   // every step; in the air: forward speed
    mutating func arm(_ id: String, hazardAt hd: Double, trigger: Double?, d: Double, time: Double) {
        guard arrival[id] == nil, d >= trigger ?? (hd - 60) else { return }
        arrival[id] = time + (hd - d) / max(8, averageSpeed)
    }
    /// 0 = the moment Pip was predicted to arrive. nil before the trigger.
    func phase(_ id: String, period: Double, time: Double) -> Double? { arrival[id].map { (time - $0) / period } }
}

struct TimedHazard: Codable {                        // objects with type "timed": pendulums, clock hands, doors, cogs, turbines, rocks, lightning
    let id: String, d: Double, x: Double, y: Double, half: Double
    let amp: Double?, period: Double?, phase: Double?, trigger: Double?, h: Double?
    func centre(_ c: HazardClock, time: Double) -> Double {
        let p = c.phase(id, period: period ?? 2.4, time: time) ?? 0
        return x + (amp ?? 0) * sin(2 * .pi * (p + (phase ?? 0)))
    }
    /// Test once, in the step where Pip's d passes `d`. true = same result as hitting a rock (speed x 0.55, wobble 0.4 s, no "clean" star).
    func hits(px: Double, py: Double, clock: HazardClock, time: Double, sledHalf: Double = 0.6) -> Bool {
        abs(px - centre(clock, time: time)) < half + sledHalf && py - y > -1 && py - y < (h ?? 2.5)
    }
}

struct Geyser: Codable {                             // objects with type "geyser". on == 0: this vent always sleeps
    let id: String, d: Double, x: Double, y: Double, up: Double
    let r: Double?, fwd: Double?, period: Double?, on: Double?, phase: Double?, trigger: Double?
    func erupts(_ c: HazardClock, time: Double) -> Bool {
        let share = on ?? 0.5
        guard share > 0, let p = c.phase(id, period: period ?? 2.4, time: time) else { return false }
        var q = (p + (phase ?? 0) + 0.5).truncatingRemainder(dividingBy: 1); if q < 0 { q += 1 }
        return abs(q - 0.5) <= share / 2
    }
    /// Test once, in the step where Pip's d passes `d`, only on the ground.
    /// true = start a normal jump: forward speed `fwd` (default 18), upward speed `up`, from 5 cm above the ground.
    func launches(px: Double, clock: HazardClock, time: Double) -> Bool { abs(px - x) < (r ?? 1.8) && erupts(clock, time: time) }
}

struct PlatformMove: Codable {                       // `move` on a platform: sliding cogs, swinging bridges
    let amp: Double, period: Double?, phase: Double?, d: Double?, trigger: Double?
    /// Add to x0 and x1 AS WRITTEN IN THE COURSE FILE (never to last step's values). Its arrival point is `d`, or the platform's d0.
    func offset(id: String, clock: HazardClock, time: Double) -> Double {
        let p = clock.phase(id, period: period ?? 2.4, time: time) ?? 0
        return amp * sin(2 * .pi * (p + (phase ?? 0)))
    }
}

struct Gust: Codable { let d0: Double, d1: Double, push: Double }          // side wind in m/s, on the ground and in the air
struct SnowTrap: Codable { let id: String, d0: Double, d1: Double, rescue: Double, rescueSpeed: Double }

/* ORDER INSIDE ONE STEP (keep it exactly):
   1. clock.track(speed)
   2. clock.arm(...) for every timed hazard, geyser and moving platform
   3. moving platforms: new = offset(...). If Pip STANDS on it (not in the air), pip.x += new - old. Then move x0 and x1.
      A kicker with "on": "<platform id>" moves with that platform.
   4. gusts: if d0 <= pip.d <= d1, pip.x += push * dt, kept inside the track
   5. your normal ride step
   6. for every hazard whose d was passed in this step: hits(...) or launches(...), once per ride

   DRAWING: before the trigger a hazard may swing freely. Blend to the locked phase over 0.9 s, or the player sees a jump.

   TRAPS: Pip falls off a deck, lands in deep snow between d0 and d1 and can't get out. As soon as he is on the ground
   between d0 and d1, NOT on a platform, and slower than 3 m/s: rescue (if one is left) or end the ride.
   Rescue: put him on the centre line (`centreline.line`) at d = rescue, on the platform or ground there, with
   speed rescueSpeed. All 29 points are tested in the simulator at tiers 1, 5 and 10. The 3 m/s limit: 540 rides, no false alarm, none missed. */
