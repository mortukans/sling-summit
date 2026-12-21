// RideSim.swift
// Sling Summit — the ride simulation. Pure Swift, deterministic, 60 Hz fixed step.
// Port of `ride()` in the hand-off's levels/tools/levelkit.py. The validator proves
// every level with these rules, so keep the two in step (LevelRulesTests checks it).
//
// The renderer reads `state` every frame; input (stick, taps, rocket) is applied at
// the start of the next step. Never call `step` with a variable dt.

import Foundation

struct RideState {
    var d: Double = 0           // metres along the track
    var x: Double = 0           // metres sideways
    var v: Double = 0           // m/s
    var t: Double = 0           // seconds since launch
    var air: Double = 0         // seconds of air time left (0 = on the ground)
    var airTotal: Double = 0    // length of the current jump
    var trickArmed = false      // jumped from a ramp; a tap in the air turns this into a spin
    var trickDone = false
    var lateTap = false
    var slowFor: Double = 0
    var wobble: Double = 0
    var rocketLeft: Double = 0  // seconds of rocket thrust left
    var hits = 0, coins = 0, gems = 0, flakes = 0, tricks = 0
    var maxSpeed: Double = 0
    // formatVersion 2 only: absolute height, flight velocity, riding on a platform
    var y: Double = 0, vd: Double = 0, vy: Double = 0
    var onPlatform = false
    var finished = false
    var ended = false
    // flips (formatVersion 2): current rotation (radians, + = forward), flipping allowed, flips landed, wiped out
    var flip: Double = 0
    var flipArmed = false
    var flips = 0
    var crashed = false
}

enum RideEvent: Equatable {
    case coin, gem, flake, pad, crystal, jump(airTime: Double), trickLanded, wobbleLanding
    case hit(TrackObject.Kind), checkpoint(Int), milestone(Int), finish, outOfSteam
    // formatVersion 2 courses
    case kicker, landed(LandingKind, airTime: Double), target(coins: Int, bull: Bool), bonk, ring
    /// Flips landed on this touchdown (+ front, − back) / landed off-balance: the run ends.
    case flipLanded(Int), crash
}

final class RideSim {
    let course: Course
    let sling: Int, sled: Int, income: Int
    private(set) var state = RideState()
    /// Ids of objects already collected, used or hit (the bot reads this, as in levelkit.py).
    private(set) var taken = Set<String>()
    private var nextCheckpoint = 0
    private var nextMilestone = 1

    /// Steer target in metres (bot) or nil when the player steers with `stick`.
    var steerTarget: Double? = nil
    /// Player stick −1…+1 (already smoothed by the input layer). Full stick = full steer rate.
    var stick: Double = 0
    /// Player options (never used by the validator).
    var steerAssist = false
    var magnet = false
    /// Game only: brake when slow and end the run sooner (`Pace`).
    var quickStop = false
    /// Flips exist on formatVersion 2 courses only.
    var flipInput = 0.0

    init(course: Course, sling: Int, sled: Int, income: Int = 1, power: Double) {
        self.course = course
        self.sling = sling; self.sled = sled; self.income = income
        state.v = Launch.speed(slingLevel: sling, power: power)
        state.maxSpeed = state.v
    }

    convenience init(level: Level, sling: Int, sled: Int, income: Int = 1, power: Double) {
        self.init(course: Course(level: level), sling: sling, sled: sled, income: income, power: power)
    }

    /// Player tapped (used for tricks in the air).
    func tap() {
        guard state.air > 0, state.trickArmed, !state.trickDone, !state.lateTap else { return }
        if state.air <= Ramps.lateTapWindow { state.lateTap = true } else { state.trickDone = true }
    }

    /// Rocket booster: +6 m/s spread over 2 s. Returns false if one is already burning.
    @discardableResult
    func fireRocket() -> Bool {
        guard state.rocketLeft <= 0, !state.ended else { return false }
        state.rocketLeft = Boosts.rocketDuration
        return true
    }

    /// Second Push: a fresh launch from where Pip stopped (once per run, after an ad).
    func secondPush(power: Double = 1.0) {
        guard state.ended, !state.finished else { return }
        state.ended = false
        state.slowFor = 0
        state.v = Launch.speed(slingLevel: sling, power: power)
    }

    private var bot: Bool { steerTarget != nil }

    @discardableResult
    func step() -> [RideEvent] {
        guard !state.ended else { return [] }
        var events: [RideEvent] = []
        let dt = Physics.fixedStep
        var s = state

        if s.air > 0 {
            s.air -= dt
            s.v -= Physics.drag * s.v * s.v * dt
            if s.air <= 0 {
                // levelkit.py: the bot always lands the trick. A player has to tap in the air.
                if s.trickArmed && (bot || (s.trickDone && !s.lateTap)) {
                    s.v += Ramps.trickBonus; s.tricks += 1; events.append(.trickLanded)
                } else if s.lateTap { events.append(.wobbleLanding); s.wobble = Obstacles.wobble }
                s.trickArmed = false; s.trickDone = false; s.lateTap = false
            }
        } else {
            let surf = course.surface(at: s.d, x: s.x)
            var rate = surf == .ice ? Steering.rateOnIce : Steering.rate
            if let target = steerTarget {
                s.x += max(-rate * dt, min(rate * dt, target - s.x))
            } else {
                if steerAssist { rate *= Boosters.assistSteerFactor }
                s.x += max(-1, min(1, stick)) * rate * dt
            }
            var mu: Double
            switch surf {
            case .ice?: mu = Physics.Friction.ice
            case .deep?: mu = Physics.Friction.deep
            case nil: mu = Physics.Friction.snow
            }
            mu *= Sled.frictionFactor(level: sled)
            if abs(s.x) >= Physics.trackHalfWidth - Physics.sledHalfWidth - 1e-6 { mu += Physics.edgeExtraFriction }
            let g = course.grade(at: s.d)
            let a = Physics.gravity * g - mu * Physics.gravity * (max(0, 1 - g * g)).squareRoot() - Physics.drag * s.v * s.v
            s.v += a * dt
            if quickStop && s.v < Pace.brakeBelow && s.rocketLeft <= 0 { s.v = max(0, s.v - Pace.brake * dt) }
        }
        if s.rocketLeft > 0 {
            s.v += Boosts.rocketBoost / Boosts.rocketDuration * dt
            s.rocketLeft -= dt
        }
        s.v = min(s.v, Physics.maxSpeed)
        let edge = Physics.trackHalfWidth - Physics.sledHalfWidth
        s.x = max(-edge, min(edge, s.x))
        let step = max(s.v, 0) * dt
        let d0 = s.d
        s.d += step
        s.t += dt
        s.maxSpeed = max(s.maxSpeed, s.v)

        let coinReach = magnet ? Boosters.magnetRadius : steerAssist ? Boosters.assistAttractRadius : Obstacles.pickupRadius
        for o in course.objects(from: d0 - 6, to: s.d + 6) {
            if taken.contains(o.id) { continue }
            let ox = o.x ?? 0
            let reach = o.type == .coin ? max(coinReach, Obstacles.pickupRadius) : Obstacles.pickupRadius
            if s.air > 0 {
                // airborne: only floating pickups can be collected
                if o.isPickup && d0 <= o.d && o.d <= s.d && abs(s.x - ox) < reach {
                    taken.insert(o.id); events.append(collect(o, &s))
                }
                continue
            }
            switch o.type {
            case .boostPad, .crystalPad:
                if d0 <= o.d + Boosts.padLength && s.d >= o.d && abs(s.x - ox) < Boosts.padHalfWidth {
                    s.v = min(Physics.maxSpeed, s.v + (o.type == .boostPad ? Boosts.padBoost : Boosts.crystalBoost))
                    taken.insert(o.id); events.append(o.type == .boostPad ? .pad : .crystal)
                }
            case .ramp:
                let lip = o.d + Ramps.length
                if d0 <= lip && s.d >= lip && abs(s.x - ox) < (o.width ?? 3) / 2 {
                    s.air = Ramps.airTime(speed: s.v); s.airTotal = s.air; s.trickArmed = true
                    taken.insert(o.id); events.append(.jump(airTime: s.air))
                }
            default:
                guard d0 <= o.d && o.d <= s.d else { continue }
                if o.isObstacle {
                    if o.blocks(sledX: s.x, t: s.t) {
                        s.v *= Obstacles.speedKeptOnHit; s.hits += 1; s.wobble = Obstacles.wobble
                        taken.insert(o.id); events.append(.hit(o.type))
                    }
                } else if o.isPickup && abs(s.x - ox) < reach {
                    taken.insert(o.id); events.append(collect(o, &s))
                }
            }
        }
        if course.endless {
            while s.d >= Double(nextMilestone) * Rewards.milestoneEvery { events.append(.milestone(nextMilestone)); nextMilestone += 1 }
        } else {
            while nextCheckpoint < course.checkpoints.count && s.d >= course.checkpoints[nextCheckpoint] {
                events.append(.checkpoint(nextCheckpoint)); nextCheckpoint += 1
            }
            if s.d >= course.length { s.finished = true; s.ended = true; events.append(.finish) }
        }
        if !s.ended {
            if s.v < (quickStop ? Pace.stopSpeed : Physics.stopSpeed) && s.air <= 0 && s.rocketLeft <= 0 {
                s.slowFor += dt
                if s.slowFor >= (quickStop ? Pace.stopTime : Physics.stopTime) { s.ended = true; events.append(.outOfSteam) }
            } else { s.slowFor = 0 }
        }
        if s.t > 900 { s.ended = true }
        s.wobble = max(0, s.wobble - dt)
        state = s
        return events
    }

    private func collect(_ o: TrackObject, _ s: inout RideState) -> RideEvent {
        switch o.type {
        case .coin: s.coins += 1; return .coin
        case .gem: s.gems += 1; return .gem
        default: s.flakes += 1; return .flake
        }
    }

    /// Distance that counts (levels stop at the finish flag).
    var distance: Double { course.endless ? state.d : min(state.d, course.length) }

    /// Coins earned by this run (before Triple it). Free Ride rate is applied by the caller.
    var earnedCoins: Int {
        let incomeMult = 1 + 0.10 * Double(income - 1)
        var earned = Int(((Double(state.coins * Rewards.coinValue) + distance * Rewards.coinsPerMetre) * incomeMult).rounded())
        if state.finished { earned += Int((Double(course.finishBonus) * incomeMult).rounded()) }
        return earned
    }

    /// Progress 0…1 for the progress rail.
    var progress: Double { course.endless ? 0 : min(1, state.d / course.length) }
}
