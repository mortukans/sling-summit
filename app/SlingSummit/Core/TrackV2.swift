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
    // Flips (game only, never in the validator): drag up in the air = front flip, down = backflip.
    // Land within `flipLandDeg` of upright or the run ends in a wipeout.
    static let flipMaxRate = 2 * Double.pi / 0.55   // rad/s at full drag: one turn in 0.55 s
    static let flipResponse = 14.0                   // 1/s: how fast the spin follows the finger
    static let flipSettleRate = 7.0                  // 1/s: finger off, how briskly the rider turns upright
    static let flipSettleResponse = 16.0             // 1/s: how fast the spin hands over to the settle
    static let flipLandDeg = 50.0                    // further off than this on touchdown = wipeout
    static let flipCoins = 5                         // coins per landed flip (× coin value)
    static let flipFullDrag = 110.0                  // pt of vertical drag for full spin rate
    // Map mechanics (build 12 MapMechanics.swift): the Great Wheel and the oncoming trains
    static let wheelSteer = 0.5                      // steering on the wheel = half the ground rate
    static let wheelIdleSpin = 0.32                  // rad/s before Pip is caught (model only)
    static let wheelGreen = (45.0 * Double.pi / 180)...(60.0 * Double.pi / 180)   // "Let go!" hint turns green
    static let trainWarnSeconds = 1.5                // horn, headlight and banner this long before a train meets Pip
}

// MARK: - Course file

struct CourseV2Data: Decodable {
    struct Centreline: Decodable {
        let res: Double
        let count: Int
        let X: [Double], Z: [Double], y: [Double], heading: [Double], bank: [Double]
        let halfWidth: [Double], flatHalfWidth: [Double], wallHeight: [Double]
        let section: [String]
        let line: [Double]
        let lowLine: [Double]?
    }
    struct Platform: Decodable, Hashable {
        let id: String, kind: String
        let d0: Double, d1: Double, x0: Double, x1: Double, y0: Double, y1: Double
        let pushX: Double?
        func top(_ d: Double) -> Double { y0 + (y1 - y0) * (d - d0) / (d1 - d0) }
    }
    struct Surf: Decodable {
        let id: String, type: String
        let from: Double, to: Double, x0: Double, x1: Double
    }
    struct Object: Decodable, Identifiable {
        let id: String, type: String
        let tint: String?
        let d: Double, x: Double, y: Double
        let x0: Double?, x1: Double?
        let exitSpeed: Double?, angle: Double?, lipHeight: Double?, rampLength: Double?, width: Double?
        let style: String?
        // wheel: hub (course distance, height), radius, start angle, spin w0 → w1 over `ramp` s, release angles
        let cd: Double?, cy: Double?, R: Double?, a0: Double?, w0: Double?, w1: Double?, ramp: Double?
        let aMin: Double?, aBot: Double?, aMax: Double?
    }
    struct Zone: Decodable { let id: String, name: String, teaches: String?, d0: Double, d1: Double }
    struct LevelStretch: Decodable { let id: String, name: String, finish: Double, targetTier: Int }
    struct Scenery: Decodable { let asset: String, pos: [Double], yaw: Double, scale: Double, d: Double }

    let formatVersion: Int
    let id: String, name: String, theme: String
    let length: Double, courseEnd: Double
    let marks: [String: Double]
    let zones: [Zone]
    let centreline: Centreline
    let platforms: [Platform]
    let surfaces: [Surf]
    let objects: [Object]
    let levels: [LevelStretch]
    let scenery: [Scenery]
}

final class CourseV2 {
    let data: CourseV2Data
    let res: Double
    let length: Double
    let objects: [CourseV2Data.Object]      // stable-sorted by d (as Python's sorted)
    private let od: [Double]
    var platforms: [CourseV2Data.Platform] { data.platforms }
    private var c: CourseV2Data.Centreline { data.centreline }
    /// Great Wheels (Timber) and the oncoming trains' meeting points (Express, marks meetA / meetB).
    let wheels: [GreatWheel]
    let trainMeets: (a: Double, b: Double)?

    init(data: CourseV2Data) {
        self.data = data
        res = data.centreline.res
        length = data.length
        objects = data.objects.enumerated().sorted { a, b in a.element.d != b.element.d ? a.element.d < b.element.d : a.offset < b.offset }.map(\.element)
        od = objects.map(\.d)
        wheels = objects.compactMap(GreatWheel.init)
        if let a = data.marks["meetA"], let b = data.marks["meetB"] { trainMeets = (a, b) } else { trainMeets = nil }
    }

    /// Where this course's art lives under Art3D (`<dir>/map/<chunkPrefix>NN.usdz`, `<dir>/assets`, `<dir>/objects`).
    private(set) var artDir = "summit"
    private(set) var chunkPrefix = "frostfield_summit_chunk_"
    /// Sky texture of its own (`<dir>/tex_<dir>_sky.png`), if the map ships one.
    var customSky: String? = nil

    /// The bundled formatVersion 2 maps in play order: level id → (art folder, JSON name, chunk prefix, world, index, blurb,
    /// par time in s; nil = length / 17.5 m/s).
    struct MapInfo {
        let levelId: String; let dir: String; let json: String; let chunkPrefix: String; let world: Int; let index: Int; let teaches: String; let sky: String?
        var par: Int? = nil
    }
    static let maps: [MapInfo] = [
        .init(levelId: "1-11", dir: "summit", json: "frostfield_summit", chunkPrefix: "frostfield_summit_chunk_", world: 1, index: 11,
              teaches: "The whole mountain: jumps, ice pillars, rooftops, a halfpipe and the big ski jump.", sky: nil),
        .init(levelId: "1-12", dir: "harbor", json: "harbor", chunkPrefix: "harbor_chunk_", world: 1, index: 12,
              teaches: "Town stairs, container hops, a crane launch, an icebreaker and the lighthouse leap.", sky: nil),
        .init(levelId: "2-11", dir: "timber", json: "timber", chunkPrefix: "timber_chunk_", world: 2, index: 11,
              teaches: "The log flume, the sawmill roofs, the broken trestle and the Great Wheel: hold on, let go in the green!", sky: nil, par: 96),
        .init(levelId: "3-11", dir: "aurora", json: "aurora", chunkPrefix: "aurora_chunk_", world: 3, index: 11,
              teaches: "A crystal cave, spire hops, an ice bridge, the observatory and the telescope launch. Fly through the aurora rings!", sky: "tex_aurora_sky", par: 70),
        .init(levelId: "4-11", dir: "express", json: "express", chunkPrefix: "express_chunk_", world: 4, index: 11,
              teaches: "Dodge the oncoming trains in the tunnel, then the falling viaduct, the ice flume, the snow shed and the station leap.", sky: nil, par: 90),
    ]

    private static var cache: [String: CourseV2] = [:]
    static func forLevel(_ id: String) -> CourseV2? {
        if let c = cache[id] { return c }
        guard let m = maps.first(where: { $0.levelId == id }),
              let url = Bundle.main.url(forResource: m.json, withExtension: "json", subdirectory: "Art3D/\(m.dir)"),
              let d = try? Data(contentsOf: url), let data = try? JSONDecoder().decode(CourseV2Data.self, from: d) else { return nil }
        let c = CourseV2(data: data)
        c.artDir = m.dir; c.chunkPrefix = m.chunkPrefix; c.customSky = m.sky
        cache[id] = c
        return c
    }
    /// The bundled Frostfield Summit (nil if the 3D art is missing).
    static var summit: CourseV2? { forLevel(TrackV2.summitId) }

    // ground ------------------------------------------------------------------------------
    func interp(_ arr: [Double], _ d: Double) -> Double {
        let f = max(0.0, min(d / res, Double(arr.count) - 1.000001))
        let i = Int(f)
        return arr[i] + (arr[i + 1] - arr[i]) * (f - Double(i))
    }
    func baseY(_ d: Double) -> Double { interp(c.y, d) }
    func halfWidth(_ d: Double) -> Double { interp(c.halfWidth, d) }
    func flatHalfWidth(_ d: Double) -> Double { interp(c.flatHalfWidth, d) }
    func heading(_ d: Double) -> Double { interp(c.heading, d) }
    func bank(_ d: Double) -> Double { interp(c.bank, d) }
    func centre(_ d: Double) -> (x: Double, z: Double) { (interp(c.X, d), interp(c.Z, d)) }
    func racingLine(_ d: Double) -> Double {
        let i = min(c.line.count - 1, max(0, Int((d / res).rounded(.toNearestOrEven))))
        return c.line[i]
    }
    func section(_ d: Double) -> String { c.section[min(c.section.count - 1, max(0, Int(d / res)))] }

    /// Highest platform covering (d, x) whose top is not above `below` (nil = any).
    func platformAt(_ d: Double, _ x: Double, below: Double? = nil) -> (top: Double, p: CourseV2Data.Platform)? {
        var best: (Double, CourseV2Data.Platform)? = nil
        for p in data.platforms where p.d0 <= d && d <= p.d1 && p.x0 <= x && x <= p.x1 {
            let top = p.top(d)
            if let below, top > below { continue }
            if best == nil || top > best!.0 { best = (top, p) }
        }
        return best.map { (top: $0.0, p: $0.1) }
    }

    func ground(_ d: Double, _ x: Double, below: Double? = nil) -> (y: Double, p: CourseV2Data.Platform?) {
        let b = baseY(d)
        if let p = platformAt(d, x, below: below), p.top >= b { return (p.top, p.p) }
        return (b, nil)
    }

    func wallPlatform(_ d: Double, _ x: Double, _ h: Double) -> CourseV2Data.Platform? {
        if let p = platformAt(d, x), p.top > h + TrackV2.stepUp { return p.p }
        return nil
    }

    func wallLift(_ d: Double, _ x: Double) -> Double {
        let f = interp(c.flatHalfWidth, d), h = interp(c.halfWidth, d), w = interp(c.wallHeight, d)
        if w <= 0 || abs(x) <= f || h <= f { return 0 }
        let u = min(1.0, (abs(x) - f) / (h - f))
        return w * u * u
    }
    /// Wall slope dy/d|x| at x (for rolling Pip on the halfpipe walls).
    func wallAngle(_ d: Double, _ x: Double) -> Double {
        let f = interp(c.flatHalfWidth, d), h = interp(c.halfWidth, d), w = interp(c.wallHeight, d)
        if w <= 0 || abs(x) <= f || h <= f { return 0 }
        let u = min(1.0, (abs(x) - f) / (h - f))
        return atan(2 * w * u / (h - f)) * (x < 0 ? -1 : 1)
    }

    func vis(_ d: Double, _ x: Double) -> Double { wallLift(d, x) - x * tan(bank(d)) }

    func surface(_ d: Double, _ x: Double) -> String {
        for s in data.surfaces where s.from <= d && d <= s.to && s.x0 <= x && x <= s.x1 { return s.type }
        return "snow"
    }

    func objects(between d0: Double, _ d1: Double) -> ArraySlice<CourseV2Data.Object> {
        var lo = 0, hi = od.count
        while lo < hi { let m = (lo + hi) / 2; if od[m] < d0 { lo = m + 1 } else { hi = m } }   // bisect_left
        var a = lo, b = od.count
        while a < b { let m = (a + b) / 2; if od[m] <= d1 { a = m + 1 } else { b = m } }        // bisect_right
        return objects[lo..<max(lo, a)]
    }

    /// World position of (d, x) at height y. Downhill at heading 0 is −Z.
    func world(_ d: Double, _ x: Double, _ y: Double) -> SIMD3<Float> {
        let (cx, cz) = centre(d), h = heading(d)
        return SIMD3(Float(cx + x * cos(h)), Float(y), Float(cz + x * sin(h)))
    }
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
}

/// Events recorded the same way as trackkit.py (`sim.events`), for the parity test.
struct V2Event: Equatable { let name: String; let d: Double; let id: String?; let on: String? }

final class RideSimV2 {
    let c: CourseV2
    let sling: Int, sled: Int, income: Int
    let finish: Double
    var finishBonus = 0
    private(set) var s = RideStateV2()
    private(set) var taken = Set<String>()
    private var passing: [(id: String, p: CourseV2Data.Platform)] = []
    private var plat: CourseV2Data.Platform? = nil
    /// Bot: follow the racing line (validate.py `racing`). Player: `stick`.
    var followLine = false
    var stick = 0.0
    var steerAssist = false
    var magnet = false
    /// Game only: brake when slow and end the run sooner (`Pace`).
    var quickStop = false
    /// Bot taps a trick on every jump ≥ 0.8 s (trackkit.py `trick=True`).
    var botTricks = true
    /// Player flip input −1…+1 (+ = front flip). Only works on jumps long enough for a trick.
    var flipInput = 0.0
    private(set) var events: [V2Event] = []
    var recordEvents = false
    private var pending: [RideEvent] = []
    /// Riding the Great Wheel (Timber). The player lets go by lifting the finger (`wheelLetGo`); the bot at `aBot`.
    private(set) var wheel: WheelRide? = nil
    var wheelLetGo = false
    /// Oncoming trains in Express's first tunnel; `speedAvg` times their start.
    private(set) var trains: [OncomingTrain]
    private var speedAvg: Double

    init(course: CourseV2, sling: Int, sled: Int, income: Int = 1, power: Double, finish: Double? = nil) {
        c = course
        self.sling = sling; self.sled = sled; self.income = income
        self.finish = finish ?? course.length
        s.v = Launch.speed(slingLevel: sling, power: power)
        s.maxSpeed = s.v
        s.y = course.baseY(0)
        trains = course.trainMeets.map { OncomingTrain.pair(meetA: $0.a, meetB: $0.b) } ?? []
        speedAvg = s.v
    }

    /// The train to warn about (index into `trains`): its front meets Pip within `trainWarnSeconds`.
    var trainWarningIndex: Int? {
        trains.firstIndex { t in t.secondsToMeet(d: s.d, v: s.v).map { $0 <= TrackV2.trainWarnSeconds } ?? false }
    }

    private static let mu: [String: Double] = ["snow": Physics.Friction.snow, "ice": Physics.Friction.ice, "deep": Physics.Friction.deep]

    // MARK: input
    func tap() {
        guard s.air, s.trickArmed, !s.trickDone else { return }
        s.trickDone = true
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

    private func ev(_ name: String, id: String? = nil, on: String? = nil) {
        if recordEvents { events.append(V2Event(name: name, d: (s.d * 100).rounded() / 100, id: id, on: on)) }
    }

    private func steer(_ rate0: Double) {
        let dt = Physics.fixedStep
        var rate = rate0
        if followLine {
            let tx = c.racingLine(s.d)
            s.x += max(-rate * dt, min(rate * dt, tx - s.x))
        } else {
            if steerAssist { rate *= Boosters.assistSteerFactor }
            s.x += max(-1, min(1, stick)) * rate * dt
        }
        let lim = c.halfWidth(s.d) - Physics.sledHalfWidth
        s.x = max(-lim, min(lim, s.x))
        passing.removeAll { s.d > $0.p.d1 }
        for (_, p) in passing {
            if p.d0 - 0.5 <= s.d && p.x0 - Physics.sledHalfWidth < s.x && s.x < p.x1 + Physics.sledHalfWidth && s.y < min(p.y0, p.y1) {
                s.x = (p.pushX ?? 1) > 0 ? p.x1 + Physics.sledHalfWidth + 0.05 : p.x0 - Physics.sledHalfWidth - 0.05
            }
        }
    }

    private func slope(_ d: Double, _ p: CourseV2Data.Platform?) -> Double {
        if let p { return (p.y1 - p.y0) / (p.d1 - p.d0) }
        let e = 0.5
        return (c.baseY(d + e) - c.baseY(d - e)) / (2 * e)
    }

    private func isPassing(_ id: String) -> Bool { passing.contains { $0.id == id } }

    @discardableResult
    func step() -> [RideEvent] {
        pending = []
        guard !s.ended else { return [] }
        if wheel != nil { wheelStep(); return pending }
        let dt = Physics.fixedStep, g = Physics.gravity
        let d0 = s.d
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
            if let wall = c.wallPlatform(s.d, s.x, s.y), !isPassing(wall.id) { bonk(wall) }
            let gr = c.ground(s.d, s.x, below: s.y + TrackV2.stepUp)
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
            let nd = s.d + s.v * cos(th) * dt
            let vy = -s.v * sin(th)
            let yb = s.y + vy * dt - 0.5 * g * dt * dt
            if let wall = c.wallPlatform(nd, s.x, s.y), !isPassing(wall.id) {
                s.d = nd
                bonk(wall)
            } else {
                let gr = c.ground(nd, s.x, below: s.y + TrackV2.stepUp)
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
        return pending
    }

    // MARK: map mechanics (after the base step, as the reference: catch the wheel, run the trains)

    private func mechanics() {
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
                pending.append(.hit(.rock))
            }
        }
        speedAvg += (s.v - speedAvg) * 0.04
    }

    /// On the wheel Pip goes round with the paddle (steering at half rate, pickups as usual) until he lets go
    /// (not before `aMin`) or the wheel throws him at `aMax`; the flight after that is a normal jump.
    private func wheelStep() {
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
    private func spin(_ dt: Double) {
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

    private func takeoff(vd: Double, vy: Double, d: Double, y: Double, kicker: String?) {
        s.air = true; s.vd = vd; s.vy = vy; s.d = d; s.y = y; s.airT = 0; s.on = nil
        let T = Self.predictAir(c, d: d, x: s.x, y: y, vd: vd, vy: vy)
        s.airPredicted = T
        s.trickArmed = T >= TrackV2.trickMinAir
        s.trickDone = botTricks && s.trickArmed && followLine && T >= TrackV2.botTrickAir
        ev(kicker != nil ? "kicker" : "takeoff", id: kicker)
        pending.append(kicker != nil ? .kicker : .jump(airTime: T))
    }

    private func land(_ gy: Double, _ p: CourseV2Data.Platform?) {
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

    private func bonk(_ p: CourseV2Data.Platform) {
        passing.append((p.id, p))
        s.x = (p.pushX ?? 1) > 0 ? p.x1 + Physics.sledHalfWidth + 0.1 : p.x0 - Physics.sledHalfWidth - 0.1
        let lim = c.halfWidth(s.d) - Physics.sledHalfWidth
        s.x = max(-lim, min(lim, s.x))
        s.v *= TrackV2.bonkKeep; s.vd *= TrackV2.bonkKeep; s.vy = min(s.vy, 0)
        s.bonks += 1; s.wobble = Obstacles.wobble
        ev("bonk", id: p.id)
        pending.append(.bonk)
    }

    // MARK: objects
    private func objects(_ d0: Double) {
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
                    pending.append(.hit(TrackObject.Kind(rawValue: t) ?? .rock))
                }
            } else if t == "log", let x0 = o.x0, let x1 = o.x1 {
                if d0 <= o.d && o.d <= s.d && x0 - Physics.sledHalfWidth < s.x && s.x < x1 + Physics.sledHalfWidth {
                    s.v *= Obstacles.speedKeptOnHit; s.hits += 1; s.wobble = Obstacles.wobble
                    taken.insert(o.id); ev("hit", id: o.id)
                    pending.append(.hit(.log))
                }
            }
        }
    }

    /// Aurora rings (maps/aurora/sim_ext.py): in the air, crossing a ring's d within 1.2 m sideways and
    /// 1.2 m in height (Pip's centre = y + 0.5) adds 2 m/s along the flight direction and 5 coins, once.
    private func rings(_ d0: Double) {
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
    static func predictAir(_ c: CourseV2, d d0: Double, x: Double, y y0: Double, vd vd0: Double, vy vy0: Double) -> Double {
        var d = d0, y = y0, vd = vd0, vy = vy0, T = 0.0
        let dt = Physics.fixedStep
        while T < 6 {
            let sp = hypot(vd, vy)
            let k = max(0.0, 1 - Physics.drag * sp * dt)
            vd *= k; vy *= k; vy -= Physics.gravity * dt
            d += vd * dt; y += vy * dt; T += dt
            if y <= c.ground(d, x, below: y + TrackV2.stepUp).y { return T }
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
    private(set) var a: Double, t = 0.0, omega: Double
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
    private(set) var front: Double? = nil
    private(set) var done = false, didHit = false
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

// MARK: - Common engine interface (v1 RideSim and v2 RideSimV2)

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
    var earnedCoins: Int { get }
    var progress: Double { get }
    func tap()
    @discardableResult func fireRocket() -> Bool
    func secondPush(power: Double)
    @discardableResult func step() -> [RideEvent]
}

extension RideSim: RideEngine {}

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
        r.finished = s.finished; r.ended = s.ended
        return r
    }
    var distance: Double { min(s.d, finish) }
    var progress: Double { min(1, s.d / finish) }
    var earnedCoins: Int {
        let incomeMult = 1 + 0.10 * Double(income - 1)
        var earned = Int(((Double((s.coins + s.targetCoins + s.ringCoins + s.flipCoins) * Rewards.coinValue) + distance * Rewards.coinsPerMetre) * incomeMult).rounded())
        if s.finished { earned += Int((Double(finishBonus) * incomeMult).rounded()) }
        return earned
    }
}

extension Level {
    /// Golden flakes hidden on every level (the flake star needs all of them).
    static let flakesPerLevel = 4

    /// The bundled formatVersion 2 maps as level cards (the ride loads `CourseV2.forLevel`).
    /// Numbered 1…n in play order (the ids keep their original names so saves carry over).
    static let v2Levels: [Level] = CourseV2.maps.enumerated().compactMap { i, m in
        guard let c = CourseV2.forLevel(m.levelId) else { return nil }
        let theme = WorldTheme.of(world: m.world)
        return Level(formatVersion: 2, id: m.levelId, world: m.world, worldName: theme.title, index: i + 1,
                     name: c.data.name, teaches: m.teaches,
                     length: c.length, targetTier: 1, firstRunFinish: true, finishBonus: 600, trackHalfWidth: 6,
                     theme: theme, profile: [], surfaces: [], checkpoints: [], objects: [],
                     intendedSolution: "", hints: ["Steer onto the blue kickers: they always land you safely.",
                                                   "On long jumps, drag up for a front flip or down for a backflip. Let go before you land.",
                                                   "Land in the middle of the targets for 20 coins."],
                     parSeconds: m.par ?? Int((c.length / 17.5).rounded()))
    }
    static var summit: Level? { v2Levels.first { $0.id == TrackV2.summitId } }
}
