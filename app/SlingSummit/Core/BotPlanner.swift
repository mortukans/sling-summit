// BotPlanner.swift
// Sling Summit — the validator's bot. Port of `plan_target()` and the bot side of
// `ride()` in levels/tools/levelkit.py. Used by unit tests (rules R9–R12), by the
// UI-test preview frames, and for the attract-mode ride behind the splash.

import Foundation

struct BotPlanner {
    var wantFlakes = true

    /// Chooses a lateral target (metres) for the next 0.2 s. Greedy look-ahead.
    func target(course: Course, taken: Set<String>, d: Double, x: Double, v: Double, t: Double) -> Double {
        let look = max(18.0, min(60.0, v * 2.2))
        let ahead = course.objects(from: d - 6, to: d + look + 6).filter { $0.d >= d - 0.5 && !taken.contains($0.id) }
        var best = x, bestScore = -1e9
        let rate = Steering.rate
        for k in -18...18 {
            let tx = Double(k) * 0.3
            if abs(tx) > Physics.trackHalfWidth - Physics.sledHalfWidth { continue }
            var score = -abs(tx - x) * 0.05
            for o in ahead {
                let dd = o.d - d
                let tt = dd / max(v, 1.0)
                let px = x + max(-rate * tt, min(rate * tt, tx - x))
                let w = 1.0 / (1.0 + dd / 25.0)
                let ox = o.x ?? 0
                if o.isObstacle {
                    if o.blocks(sledX: px, t: t + tt, margin: 0.35) { score -= 400 * w }
                    continue
                }
                switch o.type {
                case .boostPad, .crystalPad:
                    if abs(px - ox) < Boosts.padHalfWidth + 0.2 { score += 60 * w }
                case .goldenFlake:
                    if abs(px - ox) < Obstacles.pickupRadius { score += (wantFlakes ? 300 : 25) * w }
                case .coin, .gem:
                    if abs(px - ox) < Obstacles.pickupRadius { score += (o.type == .coin ? 6 : 40) * w }
                case .ramp:
                    if abs(px - ox) < (o.width ?? 3.0) / 2 { score += 30 * w }
                default: break
                }
            }
            // surfaces: prefer ice, avoid deep snow
            for frac in [0.3, 0.6, 1.0] {
                let sd = d + look * frac
                let tt = (sd - d) / max(v, 1.0)
                let px = x + max(-rate * tt, min(rate * tt, tx - x))
                switch course.surface(at: sd, x: px) {
                case .deep?: score -= 25
                case .ice?: score += 6
                case nil: break
                }
            }
            if score > bestScore { best = tx; bestScore = score }
        }
        return best
    }
}

/// Drives a `RideSim` the way the validator does: re-plans every 0.2 s on the ground.
final class BotDriver {
    let planner: BotPlanner
    private var replan = 0.0
    init(wantFlakes: Bool = true) { planner = BotPlanner(wantFlakes: wantFlakes) }

    /// Call once before every `sim.step()`.
    /// Steers either engine: v2 courses follow their racing line (validate.py), which keeps clear of the oncoming
    /// trains; with `followLine` RideSimV2 also lets go of the Great Wheel at its perfect angle (`aBot`).
    func drive(_ e: RideEngine) {
        if let v1 = e as? RideSim { prepare(v1) } else if let v2 = e as? RideSimV2 { v2.followLine = true }
    }

    func prepare(_ sim: RideSim) {
        replan -= Physics.fixedStep
        if replan <= 0 && sim.state.air <= 0 {
            sim.steerTarget = planner.target(course: sim.course, taken: sim.taken,
                                             d: sim.state.d, x: sim.state.x, v: sim.state.v, t: sim.state.t)
            replan = 0.2
        }
    }
}

/// Plays a whole run the way the validator does: Perfect launch at full power.
func botRun(level: Level, sling: Int, sled: Int, income: Int = 1, wantFlakes: Bool = true) -> RideSim {
    let sim = RideSim(level: level, sling: sling, sled: sled, income: income, power: 1.0)
    let driver = BotDriver(wantFlakes: wantFlakes)
    while !sim.state.ended {
        driver.prepare(sim)
        sim.step()
    }
    return sim
}
