// TrackV2.swift
// Sling Summit — formatVersion 2 courses (real slopes, jumps, platforms, landing targets).
// Line-by-line port of `tools/trackkit.py` from the Winter Map hand-off (class RideSim,
// Course, predict_air). Rules: docs in handoff/wintermap-v1/.../docs/TRACK-V2-RULES.md.
// SummitParityTests checks this port against events exported from the Python sim.
// v1 constants are untouched; the v2 ones live in `TrackV2`.

import Foundation

enum TrackV2 {
    static let airSteer = 0.8          // steering in the air = 80 % of the ground rate
    static let takeoffGap = 0.03       // m: ground falls away more than this below the ballistic path -> airborne
    static let stepUp = 0.6            // m: ground rising more than this in one step is a wall (bonk)
    static let bonkKeep = 0.5
    static let cleanDeg = 15.0
    static let hardDeg = 35.0
    static let minKeep = 0.5
    static let trickMinAir = 0.6
    static let botTrickAir = 0.8
    static let pickupH = 1.2
    static let targetRings: [(r: Double, coins: Int)] = [(0.6, 20), (1.4, 10), (2.4, 5)]
    static let wallSteer = 0.85
    static let radius: [String: Double] = ["tree": 0.8, "rock": 0.9, "snowman": 0.7, "roller": 0.9, "chimney": 0.6]
    static let summitId = "1-11"
    static let ringBoost = 2.0         // aurora rings (maps/aurora/sim_ext.py)
    static let ringCoins = 5
    static let ringReach = 1.2
    // Flips (game only, never in the validator): swipe up in the air = front flip, down = backflip (FlipSwipe).
    // Land within `flipLandDeg` of upright or the run ends in a wipeout.
    static let flipMaxRate = 2 * Double.pi / 0.55   // rad/s at full drag: one turn in 0.55 s
    static let flipResponse = 14.0                   // 1/s: how fast the spin follows the finger
    static let flipSettleRate = 7.0                  // 1/s: finger off, how briskly the rider turns upright
    static let flipSettleResponse = 16.0             // 1/s: how fast the spin hands over to the settle
    static let flipLandDeg = 50.0                    // further off than this on touchdown = wipeout
    static let flipCoins = 5                         // coins per landed flip (× coin value)
    // Map mechanics (build 12 MapMechanics.swift): the Great Wheel and the oncoming trains
    static let wheelSteer = 0.5                      // steering on the wheel = half the ground rate
    static let wheelIdleSpin = 0.32                  // rad/s before Pip is caught (model only)
    static let wheelGreen = (45.0 * Double.pi / 180)...(60.0 * Double.pi / 180)   // "Let go!" hint turns green
    static let trainWarnSeconds = 1.5                // horn, headlight and banner this long before a train meets Pip
    // Glide meter empty (player rides only): Pip stops after this many metres of ground, evenly braked. "Within about
    // 40 m" (1-DEVELOPER.md) with room for a hop on the way; after a hop at least `glideStopMin` metres are left.
    static let glideStop = 30.0
    static let glideStopMin = 8.0
    static let glideLow = 0.20                       // share of the meter that counts as low
}

// MARK: - Simulation

struct RideStateV2 {
    var d = 0.0, x = 0.0, y = 0.0
    var v = 0.0, vd = 0.0, vy = 0.0
    var air = false, airT = 0.0, airPredicted = 0.0, trickArmed = false, trickDone = false
    var t = 0.0, slow = 0.0, wobble = 0.0
    var coins = 0, gems = 0, flakes = 0, tricks = 0, hits = 0, bonks = 0
    var targetCoins = 0, clean = 0, hard = 0
    var rings = 0, ringCoins = 0
    var ended = false, finished = false
    var on: String? = nil
    var maxAir = 0.0
    var rocketLeft = 0.0
    var maxSpeed = 0.0
    // flips (radians, + = forward)
    var flip = 0.0, flipRate = 0.0, flips = 0, flipCoins = 0
    var crashed = false
    // player rides (FreeSteer.swift): sideways speed, seconds against the outer edge of a bend, flew off there
    var side = 0.0, edgeFor = 0.0, wentOver = false
}

/// Events recorded the same way as trackkit.py (`sim.events`), for the parity test.
struct V2Event: Equatable { let name: String; let d: Double; let id: String?; let on: String? }

final class RideSimV2 {
    let c: CourseV2
    let sling: Int, sled: Int, income: Int
    let finish: Double
    var finishBonus = 0
    var s = RideStateV2()
    var taken = Set<String>()
    var passing: [(id: String, p: CourseV2Data.Platform)] = []
    var plat: CourseV2Data.Platform? = nil
    /// Bot: follow the racing line (validate.py `racing`). Player: `stick`.
    var followLine = false
    var stick = 0.0
    var steerAssist = false
    /// A player steers (FreeSteer.swift): Pip has sideways speed, and bends push him outwards.
    var freeSteer = false
    var magnet = false
    /// Game only: brake when slow and end the run sooner (`Pace`).
    var quickStop = false
    /// Bot taps a trick on every jump ≥ 0.8 s (trackkit.py `trick=True`).
    var botTricks = true
    /// Player flip input −1…+1 (+ = front flip). Only works on jumps long enough for a trick.
    var flipInput = 0.0
    var events: [V2Event] = []
    var recordEvents = false
    var pending: [RideEvent] = []
    /// Riding the Great Wheel (Timber). The player lets go by lifting the finger (`wheelLetGo`); the bot at `aBot`.
    var wheel: WheelRide? = nil
    var wheelLetGo = false
    /// Oncoming trains in Express's first tunnel; `speedAvg` times their start.
    var trains: [OncomingTrain]
    /// Rules of levels 6–8 (SummitRules/HardRide.swift): moving hazards, geysers, sliding platforms, wind, traps. nil on 1–5.
    var hardRide: HardRide? = nil
    /// Metres sideways of the sliding platforms, for this ride only.
    var moved: [String: Double] { hardRide?.offsets ?? [:] }
    /// Pip lies in this snow trap: the ride has ended unless he is rescued (RideSimV2+Hard.swift).
    var trappedIn: SnowTrap? = nil
    /// What happened with rescues in this ride (RideController+Rescue.swift).
    var rescue = RescueState()
    var speedAvg: Double
    /// How far the sled still glides. Only real player rides have one (RideController.launch); nil for the bot, previews,
    /// the validator and the parity rides. While it isn't empty the ride is exactly the same as without it.
    var glide: GlideMeter? = nil
    /// Stopping on an empty meter: metres of ground left, and v² per metre (nil in the air: taken anew after the landing).
    private var stopLeft: Double? = nil
    private var stopRate: Double? = nil
    private var lowReported = false, emptyReported = false
    /// Ids of the obstacles hit, in order ("train1" …): RideEvent.hit only knows the kind. Append one for every .hit.
    var hitIds: [String] = []

    init(course: CourseV2, sling: Int, sled: Int, income: Int = 1, power: Double, finish: Double? = nil) {
        c = course
        self.sling = sling; self.sled = sled; self.income = income
        self.finish = finish ?? course.length
        s.v = Launch.speed(slingLevel: sling, power: power)
        s.maxSpeed = s.v
        s.y = course.baseY(0)
        trains = course.trainMeets.map { OncomingTrain.pair(meetA: $0.a, meetB: $0.b) } ?? []
        speedAvg = s.v
        startHardRide(launchSpeed: s.v)
    }

    /// The train to warn about (index into `trains`): its front meets Pip within `trainWarnSeconds`.
    var trainWarningIndex: Int? {
        trains.firstIndex { t in t.secondsToMeet(d: s.d, v: s.v).map { $0 <= TrackV2.trainWarnSeconds } ?? false }
    }

    static let mu: [String: Double] = ["snow": Physics.Friction.snow, "ice": Physics.Friction.ice, "deep": Physics.Friction.deep]

    // MARK: input
    func tap() {
        guard s.air, s.trickArmed, !s.trickDone else { return }
        s.trickDone = true
    }
    /// 1 = full, 0 = empty. Always 1 without a meter.
    var glideLeft: Double { glide?.remaining(progress: progress) ?? 1 }
    /// The golden flakes picked up in this ride, 4 bits in course order: 0b0101 = first and third.
    var flakeBits: Int {
        var bits = 0
        for (i, id) in c.flakeIds.enumerated() where taken.contains(id) { bits |= 1 << i }
        return bits
    }
    /// Screenshots only: pose a flip in the air / mark the run as a wipeout.
    func previewFlip(_ angle: Double) { s.flip = angle; s.trickArmed = true }
    func previewCrash() { s.crashed = true; s.ended = true; s.finished = false }
    func previewStop() { s.ended = true; s.v = 0; s.air = false }

    @discardableResult func fireRocket() -> Bool {
        guard s.rocketLeft <= 0, !s.ended else { return false }
        s.rocketLeft = Boosts.rocketDuration
        return true
    }
    func secondPush(power: Double) {
        guard s.ended, !s.finished else { return }
        s.ended = false; s.slow = 0
        if !s.air { s.v = Launch.speed(slingLevel: sling, power: power) }
    }

    func ev(_ name: String, id: String? = nil, on: String? = nil) {
        if recordEvents { events.append(V2Event(name: name, d: (s.d * 100).rounded() / 100, id: id, on: on)) }
    }

    func steer(_ rate0: Double) {
        let dt = Physics.fixedStep
        var rate = rate0
        if followLine {
            let tx = c.racingLine(s.d) + lineShift
            s.x += max(-rate * dt, min(rate * dt, tx - s.x))
        } else if freeSteer {
            steerFreely(rate0)
        } else {
            if steerAssist { rate *= Boosters.assistSteerFactor }
            s.x += max(-1, min(1, stick)) * rate * dt
        }
        let lim = c.halfWidth(s.d) - Physics.sledHalfWidth
        s.x = max(-lim, min(lim, s.x))
        passing.removeAll { s.d > $0.p.d1 }
        for (_, p) in passing {
            let x0 = p.x0 + shift(p), x1 = p.x1 + shift(p)
            if p.d0 - 0.5 <= s.d && x0 - Physics.sledHalfWidth < s.x && s.x < x1 + Physics.sledHalfWidth && s.y < min(p.y0, p.y1) {
                s.x = (p.pushX ?? 1) > 0 ? x1 + Physics.sledHalfWidth + 0.05 : x0 - Physics.sledHalfWidth - 0.05
            }
        }
    }

    func slope(_ d: Double, _ p: CourseV2Data.Platform?) -> Double {
        if let p { return (p.y1 - p.y0) / (p.d1 - p.d0) }
        let e = 0.5
        return (c.baseY(d + e) - c.baseY(d - e)) / (2 * e)
    }

    func isPassing(_ id: String) -> Bool { passing.contains { $0.id == id } }

    @discardableResult
    func step() -> [RideEvent] {
        let events = rideStep()
        guard glide != nil else { return events }
        glideEvents()
        return pending
    }

    // MARK: glide meter (player rides only)

    /// On the ground with an empty meter: brakes evenly so that Pip stands still when `stopLeft` is used up, uphill or
    /// downhill. In the air nothing happens: he lands first. A refill that brings the meter back ends the stop.
    private func glideBrake(cosSlope: Double) {
        guard glideLeft <= 0 else { stopLeft = nil; stopRate = nil; return }
        s.rocketLeft = 0
        var left = stopLeft ?? TrackV2.glideStop
        if stopRate == nil {
            left = max(left, TrackV2.glideStopMin)
            stopRate = s.v * s.v / left
        }
        s.v = min(s.v, ((stopRate ?? 0) * max(0, left)).squareRoot())
        stopLeft = left - s.v * cosSlope * Physics.fixedStep
    }

    /// After each step: this step's landing refills the meter, then low and empty are reported, once until a refill
    /// lifts the meter above that mark again.
    func glideEvents() {
        guard var m = glide, !s.ended else { return }
        let before = m.refilled
        for e in pending {
            switch e {
            case .landed(let kind, let air):
                if kind == .clean && air >= TrackV2.trickMinAir { m.refill(GlideMeter.cleanLanding) }
            case .target: m.refill(GlideMeter.target)
            case .flipLanded: m.refill(GlideMeter.flip)       // once per landing, as the prices were calculated
            default: break
            }
        }
        glide = m
        let left = glideLeft
        if m.refilled > before {
            pending.append(.glideRefilled)
            if left >= TrackV2.glideLow { lowReported = false }
            if left > 0 { emptyReported = false }
        }
        if left < TrackV2.glideLow && !lowReported { lowReported = true; pending.append(.glideLow) }
        if left <= 0 && !s.air && !emptyReported { emptyReported = true; pending.append(.glideEmpty) }
    }

    // MARK: the ride step (SummitParityTests locks it)

    private func rideStep() -> [RideEvent] {
        pending = []
        guard !s.ended else { return [] }
        if wheel != nil { wheelStep(); return pending }
        let dt = Physics.fixedStep, g = Physics.gravity
        let d0 = s.d
        hardBefore(dt)
        let moved = self.moved
        if s.air {
            s.airT += dt
            steer(Steering.rate * TrackV2.airSteer)
            let sp = hypot(s.vd, s.vy)
            let k = max(0.0, 1 - Physics.drag * sp * dt)
            s.vd *= k; s.vy *= k
            s.vy -= g * dt
            if s.rocketLeft > 0 { s.vd += Boosts.rocketBoost / Boosts.rocketDuration * dt }
            s.d += s.vd * dt
            s.y += s.vy * dt
            s.v = hypot(s.vd, s.vy)
            spin(dt)
            if let wall = c.wallPlatform(s.d, s.x, s.y, moved: moved), !isPassing(wall.id) { bonk(wall) }
            let gr = c.ground(s.d, s.x, below: s.y + TrackV2.stepUp, moved: moved)
            if s.y <= gr.y { land(gr.y, gr.p) }
        } else {
            let surf = c.surface(s.d, s.x)
            var rate = surf == "ice" ? Steering.rateOnIce : Steering.rate
            if abs(s.x) > c.flatHalfWidth(s.d) + 0.01 { rate *= TrackV2.wallSteer }
            steer(rate)
            let k = slope(s.d, plat)
            let th = atan(-k)
            var mu = (Self.mu[surf] ?? Physics.Friction.snow) * Sled.frictionFactor(level: sled)
            if abs(s.x) >= c.halfWidth(s.d) - Physics.sledHalfWidth - 1e-6 { mu += Physics.edgeExtraFriction }
            let a = g * sin(th) - mu * g * cos(th) - Physics.drag * s.v * s.v
            s.v = max(0, s.v + a * dt)
            if quickStop && s.v < Pace.brakeBelow && s.rocketLeft <= 0 { s.v = max(0, s.v - Pace.brake * dt) }
            if s.rocketLeft > 0 { s.v += Boosts.rocketBoost / Boosts.rocketDuration * dt }
            if glide != nil { glideBrake(cosSlope: cos(th)) }
            let nd = s.d + s.v * cos(th) * dt
            let vy = -s.v * sin(th)
            let yb = s.y + vy * dt - 0.5 * g * dt * dt
            if let wall = c.wallPlatform(nd, s.x, s.y, moved: moved), !isPassing(wall.id) {
                s.d = nd
                bonk(wall)
            } else {
                let gr = c.ground(nd, s.x, below: s.y + TrackV2.stepUp, moved: moved)
                var crest = false
                if gr.p == nil && plat == nil {
                    let e = 1.0
                    let curv = (c.baseY(nd + e) - 2 * c.baseY(nd) + c.baseY(nd - e)) / (e * e)
                    let vd = s.v * cos(th)
                    crest = curv * vd * vd < -g * cos(th)
                }
                if gr.y < yb - TrackV2.takeoffGap || crest {
                    takeoff(vd: s.v * cos(th), vy: vy, d: nd, y: crest ? max(yb, gr.y) : yb, kicker: nil)
                } else {
                    s.d = nd; s.y = gr.y
                    s.on = gr.p?.id
                    plat = gr.p
                }
            }
        }
        if s.rocketLeft > 0 { s.rocketLeft -= dt }
        s.v = min(s.v, Physics.maxSpeed)
        s.maxSpeed = max(s.maxSpeed, s.v)
        s.t += dt
        objects(d0)
        rings(d0)
        if s.d >= finish && !s.crashed { s.finished = true; s.ended = true; ev("finish"); pending.append(.finish) }
        guard !s.crashed else { return pending }
        if !s.ended && !s.air {
            if s.v < (quickStop ? Pace.stopSpeed : Physics.stopSpeed) && s.rocketLeft <= 0 {
                s.slow += dt
                if s.slow >= (quickStop ? Pace.stopTime : Physics.stopTime) { s.ended = true; ev("outOfSteam"); pending.append(.outOfSteam) }
            } else { s.slow = 0 }
        }
        if s.t > 600 { s.ended = true }
        s.wobble = max(0, s.wobble - dt)
        mechanics()
        hardAfter(from: d0)
        return pending
    }

    // MARK: map mechanics (after the base step, as the reference: catch the wheel, run the trains)

    func mechanics() {
        if s.air && !s.ended, let w = c.wheels.first(where: { !taken.contains($0.id) && WheelRide.catches($0, d: s.d, y: s.y) }) {
            taken.insert(w.id)
            wheel = WheelRide(w); wheelLetGo = false
            s.trickArmed = false; s.trickDone = false; s.flip = 0; s.flipRate = 0
            ev("wheel", id: w.id)
        }
        if !s.ended {
            for i in trains.indices {
                var x = s.x
                let hit = trains[i].step(dt: Physics.fixedStep, d: s.d, x: &x, smoothedSpeed: speedAvg)
                s.x = x
                guard hit else { continue }
                s.v *= Obstacles.speedKeptOnHit; s.hits += 1; s.wobble = Obstacles.wobble
                ev("hit", id: "train\(i + 1)")
                hitIds.append("train\(i + 1)")
                pending.append(.hit(.rock))
            }
        }
        speedAvg += (s.v - speedAvg) * 0.04
    }

    /// On the wheel Pip goes round with the paddle (steering at half rate, pickups as usual) until he lets go
    /// (not before `aMin`) or the wheel throws him at `aMax`; the flight after that is a normal jump.
    func wheelStep() {
        guard var w = wheel else { return }
        let d0 = s.d
        steer(Steering.rate * TrackV2.wheelSteer)
        w.advance(dt: Physics.fixedStep)
        s.d = w.d; s.y = w.y; s.v = w.speed
        s.vd = w.speed * sin(w.a); s.vy = w.speed * cos(w.a)      // flight direction, for the rider's pose
        s.t += Physics.fixedStep
        objects(d0)
        rings(d0)
        let wants = followLine ? w.a >= w.w.aBot : wheelLetGo
        if w.releases(wantsRelease: wants) {
            wheel = nil
            takeoff(vd: s.vd, vy: s.vy, d: s.d, y: s.y, kicker: w.w.id)
        } else {
            wheel = w
        }
    }

    // MARK: air

    /// The player's flip: the spin follows the finger. Let go and the rider turns to the nearest
    /// upright (carrying the spin's momentum into it), timed to be straight before touchdown.
    /// Short hops (no trick window) never spin.
    func spin(_ dt: Double) {
        guard !followLine else { return }
        guard s.trickArmed else { s.flipRate = 0; s.flip *= max(0, 1 - 10 * dt); return }
        let input = max(-1, min(1, flipInput))
        if input != 0 {
            let target = input * TrackV2.flipMaxRate
            s.flipRate += (target - s.flipRate) * min(1, TrackV2.flipResponse * dt)
        } else {
            let residual = remainder(s.flip, 2 * .pi)            // − = short of upright, + = past it
            let left = max(0.12, s.airPredicted - s.airT)
            var want = -residual * TrackV2.flipSettleRate         // spring back to upright
            let needed = -residual / left * 1.25                   // fast enough to be straight in time
            if abs(needed) > abs(want) { want = needed }
            want = max(-TrackV2.flipMaxRate * 1.3, min(TrackV2.flipMaxRate * 1.3, want))
            s.flipRate += (want - s.flipRate) * min(1, TrackV2.flipSettleResponse * dt)
        }
        s.flip += s.flipRate * dt
    }

    func takeoff(vd: Double, vy: Double, d: Double, y: Double, kicker: String?) {
        s.air = true; s.vd = vd; s.vy = vy; s.d = d; s.y = y; s.airT = 0; s.on = nil
        stopRate = nil
        let T = Self.predictAir(c, d: d, x: s.x, y: y, vd: vd, vy: vy, moved: moved)
        s.airPredicted = T
        s.trickArmed = T >= TrackV2.trickMinAir
        s.trickDone = botTricks && s.trickArmed && followLine && T >= TrackV2.botTrickAir
        ev(kicker != nil ? "kicker" : "takeoff", id: kicker)
        pending.append(kicker != nil ? .kicker : .jump(airTime: T))
    }

    func land(_ gy: Double, _ p: CourseV2Data.Platform?) {
        let k = slope(s.d, p)
        plat = p
        let phi = atan(-k)
        let alpha = atan2(-s.vy, s.vd)
        let diff = abs((alpha - phi) * 180 / .pi)
        let sp = hypot(s.vd, s.vy)
        s.v = sp * max(TrackV2.minKeep, cos(diff * .pi / 180))
        s.y = gy; s.air = false; s.on = p?.id
        s.maxAir = max(s.maxAir, s.airT)
        if !followLine {
            // flips: land upright (within flipLandDeg) or wipe out
            let residual = remainder(s.flip, 2 * .pi)
            let turns = Int(((s.flip - residual) / (2 * .pi)).rounded())
            s.flip = 0; s.flipRate = 0
            if abs(residual) * 180 / .pi > TrackV2.flipLandDeg {
                s.crashed = true; s.ended = true; s.v = 0; s.vd = 0; s.vy = 0
                s.trickArmed = false; s.trickDone = false
                ev("crash")
                pending.append(.crash)
                return
            }
            if turns != 0 {
                let n = abs(turns)
                s.flips += n; s.tricks += n
                s.flipCoins += n * TrackV2.flipCoins
                s.v += Ramps.trickBonus * Double(n)
                pending.append(.flipLanded(turns))
            }
        }
        let kind: LandingKind = diff <= TrackV2.cleanDeg ? .clean : diff > TrackV2.hardDeg ? .hard : .ok
        if kind == .clean { s.clean += 1 }
        if kind == .hard { s.hard += 1; s.wobble = Obstacles.wobble }
        if s.trickDone && kind != .hard {
            s.v += Ramps.trickBonus; s.tricks += 1; pending.append(.trickLanded)
        } else if followLine && s.trickArmed && !s.trickDone && kind == .hard { pending.append(.wobbleLanding) }
        s.trickArmed = false; s.trickDone = false
        for o in c.objects(between: s.d - 3, s.d + 3) where o.type == "target" && !taken.contains(o.id) && abs(o.y - gy) < 1.5 {
            let r = hypot(o.d - s.d, o.x - s.x)
            for ring in TrackV2.targetRings where r <= ring.r {
                s.targetCoins += ring.coins; taken.insert(o.id)
                ev("target", id: o.id)
                pending.append(.target(coins: ring.coins, bull: ring.r == TrackV2.targetRings[0].r))
                break
            }
        }
        ev("land", on: s.on)
        pending.append(.landed(kind, airTime: s.airT))
    }

    func bonk(_ p: CourseV2Data.Platform) {
        passing.append((p.id, p))
        s.x = (p.pushX ?? 1) > 0 ? p.x1 + shift(p) + Physics.sledHalfWidth + 0.1 : p.x0 + shift(p) - Physics.sledHalfWidth - 0.1
        let lim = c.halfWidth(s.d) - Physics.sledHalfWidth
        s.x = max(-lim, min(lim, s.x))
        s.v *= TrackV2.bonkKeep; s.vd *= TrackV2.bonkKeep; s.vy = min(s.vy, 0)
        s.bonks += 1; s.wobble = Obstacles.wobble
        ev("bonk", id: p.id)
        pending.append(.bonk)
    }

    // MARK: objects
    func objects(_ d0: Double) {
        let reach = magnet ? Boosters.magnetRadius : steerAssist ? Boosters.assistAttractRadius : Obstacles.pickupRadius
        for o in c.objects(between: d0 - 4, s.d + 4) {
            if taken.contains(o.id) { continue }
            let t = o.type
            if t == "coin" || t == "gem" || t == "goldenFlake" {
                let py = s.y + (s.air || plat != nil ? 0 : c.vis(s.d, s.x))
                let r = t == "coin" ? max(reach, Obstacles.pickupRadius) : Obstacles.pickupRadius
                if d0 <= o.d && o.d <= s.d && abs(s.x - o.x) < r && abs(py + 0.5 - o.y) < TrackV2.pickupH + 0.5 {
                    taken.insert(o.id)
                    if t == "coin" { s.coins += 1; pending.append(.coin) }
                    else if t == "gem" { s.gems += 1; pending.append(.gem) }
                    else { s.flakes += 1; pending.append(.flake) }
                }
                continue
            }
            if t == "kicker" {
                if let x0 = o.x0, let x1 = o.x1, let lip = o.lipHeight, let V = o.exitSpeed, let ang = o.angle,
                   d0 <= o.d && o.d <= s.d && x0 <= s.x && s.x <= x1 && o.y - 1.0 <= s.y && s.y <= o.y + lip + 1.5 {
                    taken.insert(o.id)
                    let a = ang * .pi / 180
                    takeoff(vd: V * cos(a), vy: V * sin(a), d: o.d, y: o.y + lip, kicker: o.id)
                }
                continue
            }
            if s.air { continue }
            if abs(s.y + (plat != nil ? 0 : c.vis(s.d, s.x)) - o.y) > 1.0 { continue }
            if t == "boostPad" || t == "crystalPad" {
                if d0 <= o.d + Boosts.padLength && s.d >= o.d && abs(s.x - o.x) < Boosts.padHalfWidth {
                    s.v = min(Physics.maxSpeed, s.v + (t == "boostPad" ? Boosts.padBoost : Boosts.crystalBoost))
                    taken.insert(o.id); ev("pad", id: o.id)
                    pending.append(t == "boostPad" ? .pad : .crystal)
                }
            } else if let r = TrackV2.radius[t] {
                if d0 <= o.d && o.d <= s.d && abs(s.x - o.x) < r + Physics.sledHalfWidth {
                    s.v *= Obstacles.speedKeptOnHit; s.hits += 1; s.wobble = Obstacles.wobble
                    taken.insert(o.id); ev("hit", id: o.id)
                    hitIds.append(o.id)
                    pending.append(.hit(TrackObject.Kind(rawValue: t) ?? .rock))
                }
            } else if t == "log", let x0 = o.x0, let x1 = o.x1 {
                if d0 <= o.d && o.d <= s.d && x0 - Physics.sledHalfWidth < s.x && s.x < x1 + Physics.sledHalfWidth {
                    s.v *= Obstacles.speedKeptOnHit; s.hits += 1; s.wobble = Obstacles.wobble
                    taken.insert(o.id); ev("hit", id: o.id)
                    hitIds.append(o.id)
                    pending.append(.hit(.log))
                }
            }
        }
    }

    /// Aurora rings (maps/aurora/sim_ext.py): in the air, crossing a ring's d within 1.2 m sideways and
    /// 1.2 m in height (Pip's centre = y + 0.5) adds 2 m/s along the flight direction and 5 coins, once.
    func rings(_ d0: Double) {
        guard s.air else { return }
        for o in c.objects(between: d0, s.d) where o.type == "ring" && !taken.contains(o.id) {
            if d0 <= o.d && o.d <= s.d && abs(s.x - o.x) <= TrackV2.ringReach && abs(s.y + 0.5 - o.y) <= TrackV2.ringReach {
                taken.insert(o.id)
                let sp = hypot(s.vd, s.vy)
                let k = min(Physics.maxSpeed, sp + TrackV2.ringBoost) / max(1e-6, sp)
                s.vd *= k; s.vy *= k
                s.v = hypot(s.vd, s.vy)
                s.rings += 1; s.ringCoins += TrackV2.ringCoins
                ev("ring", id: o.id)
                pending.append(.ring)
            }
        }
    }

    /// Seconds until a ballistic path from (d, y) meets the ground (no steering).
    static func predictAir(_ c: CourseV2, d d0: Double, x: Double, y y0: Double, vd vd0: Double, vy vy0: Double,
                           moved: [String: Double] = [:]) -> Double {
        var d = d0, y = y0, vd = vd0, vy = vy0, T = 0.0
        let dt = Physics.fixedStep
        while T < 6 {
            let sp = hypot(vd, vy)
            let k = max(0.0, 1 - Physics.drag * sp * dt)
            vd *= k; vy *= k; vy -= Physics.gravity * dt
            d += vd * dt; y += vy * dt; T += dt
            if y <= c.ground(d, x, below: y + TrackV2.stepUp, moved: moved).y { return T }
        }
        return T
    }
}

// MARK: - Map mechanics (the designer's MapMechanics.swift, in Double like the rest of the sim)

/// Timber Mill Run's Great Wheel (object type `wheel`). Angles are radians from the hub's level on the uphill
/// side, growing as the wheel lifts Pip: his position is (cd − R cos a, cy + R sin a).
struct GreatWheel {
    let id: String, d: Double, x: Double, y: Double     // catch point
    let cd: Double, cy: Double, R: Double               // hub (course distance, height) and radius
    let a0: Double, w0: Double, w1: Double, ramp: Double
    let aMin: Double, aBot: Double, aMax: Double         // earliest release, perfect (the bot's), automatic

    init?(_ o: CourseV2Data.Object) {
        guard o.type == "wheel", let cd = o.cd, let cy = o.cy, let R = o.R, let a0 = o.a0, let w0 = o.w0, let w1 = o.w1,
              let ramp = o.ramp, let aMin = o.aMin, let aBot = o.aBot, let aMax = o.aMax else { return nil }
        id = o.id; d = o.d; x = o.x; y = o.y
        self.cd = cd; self.cy = cy; self.R = R; self.a0 = a0; self.w0 = w0; self.w1 = w1; self.ramp = ramp
        self.aMin = aMin; self.aBot = aBot; self.aMax = aMax
    }
}

struct WheelRide {
    let w: GreatWheel
    var a: Double, t = 0.0, omega: Double
    init(_ w: GreatWheel) { self.w = w; a = w.a0; omega = w.w0 }

    /// Pip is in the air within 3 m past the catch point and 7 m of its height (once per run).
    static func catches(_ w: GreatWheel, d: Double, y: Double) -> Bool { d >= w.d && d < w.d + 3 && abs(y - w.y) < 7 }

    /// The wheel speeds up from w0 to w1 over `ramp` seconds (smoothstep).
    mutating func advance(dt: Double) {
        t += dt
        let k = min(1, max(0, t / w.ramp)), s = k * k * (3 - 2 * k)
        omega = w.w0 + (w.w1 - w.w0) * s
        a += omega * dt
    }
    var d: Double { w.cd - w.R * cos(a) }
    var y: Double { w.cy + w.R * sin(a) }
    var speed: Double { omega * w.R }
    func releases(wantsRelease: Bool) -> Bool { (wantsRelease && a >= w.aMin) || a >= w.aMax }
}

/// Runaway Express: two trains come up the first tunnel, first on the left track, then on the right.
/// Touching one counts as a hit and pushes Pip clear.
struct OncomingTrain {
    let x: Double, meet: Double, length: Double, trigger: Double
    var front: Double? = nil
    var done = false, didHit = false
    static let speed = 27.0, halfWidth = 1.65

    init(x: Double, meet: Double, length: Double, trigger: Double) { self.x = x; self.meet = meet; self.length = length; self.trigger = trigger }

    static func pair(meetA: Double, meetB: Double) -> [OncomingTrain] {
        [.init(x: -2.2, meet: meetA, length: 78, trigger: meetA - 104),
         .init(x: 2.2, meet: meetB, length: 62, trigger: meetB - 90)]
    }

    /// One step. When Pip passes `trigger` the train starts where it meets him at `meet` if he keeps his average speed.
    /// Returns true in the step Pip is hit. After it has passed him it keeps rolling (for the renderer only).
    mutating func step(dt: Double, d: Double, x px: inout Double, smoothedSpeed: Double) -> Bool {
        guard let f = front else {
            if d > trigger { front = meet + Self.speed * (meet - d) / max(10, smoothedSpeed + 1.2) }
            return false
        }
        let now = f - Self.speed * dt
        front = now
        if done { return false }
        if now + length < d { done = true; return false }
        let sledHalf = Physics.sledHalfWidth
        guard d >= now - 0.3, d <= now + length, abs(px - x) < Self.halfWidth + sledHalf else { return false }
        px = x - (x < 0 ? -1 : 1) * (Self.halfWidth + sledHalf + 0.25)
        if didHit { return false }
        didHit = true
        return true
    }

    /// Seconds until the front reaches Pip (nil before the train starts and once the front is past him).
    func secondsToMeet(d: Double, v: Double) -> Double? {
        guard let f = front, !done, f > d else { return nil }
        return (f - d) / (Self.speed + max(0, v))
    }
}

enum LandingKind: Equatable { case clean, ok, hard }

// MARK: - Engine interface

/// What RideController and the renderers need from a ride simulation.
protocol RideEngine: AnyObject {
    var state: RideState { get }
    var taken: Set<String> { get }
    var stick: Double { get set }
    var steerAssist: Bool { get set }
    var magnet: Bool { get set }
    var quickStop: Bool { get set }
    var flipInput: Double { get set }
    var sling: Int { get }
    var income: Int { get }
    var distance: Double { get }
    var progress: Double { get }
    func tap()
    @discardableResult func fireRocket() -> Bool
    func secondPush(power: Double)
    @discardableResult func step() -> [RideEvent]
}

extension RideSimV2: RideEngine {
    /// v1-shaped view of the v2 state for the HUD, results and the shared renderer code.
    /// `air` is > 0 while airborne; target coins count as collected coins (rules § 3.4).
    var state: RideState {
        var r = RideState()
        r.d = s.d; r.x = s.x; r.v = s.v; r.t = s.t
        r.air = s.air ? max(Physics.fixedStep, s.airPredicted - s.airT) : 0
        r.airTotal = s.airPredicted
        r.trickArmed = s.trickArmed; r.trickDone = s.trickDone
        r.slowFor = s.slow; r.wobble = s.wobble; r.rocketLeft = s.rocketLeft
        r.flip = s.flip; r.flipArmed = s.air && s.trickArmed; r.flips = s.flips; r.crashed = s.crashed
        r.hits = s.hits; r.coins = s.coins + s.targetCoins + s.ringCoins + s.flipCoins; r.gems = s.gems; r.flakes = s.flakes; r.tricks = s.tricks
        r.maxSpeed = s.maxSpeed
        r.y = s.y; r.vd = s.vd; r.vy = s.vy; r.onPlatform = s.on != nil
        r.side = s.side; r.edge = min(1, s.edgeFor / FreeSteer.edgeTime); r.wentOver = s.wentOver
        r.finished = s.finished; r.ended = s.ended
        return r
    }
    var distance: Double { min(s.d, finish) }
    var progress: Double { min(1, s.d / finish) }
}
