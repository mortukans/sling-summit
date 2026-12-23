// RideSimV2+Hard.swift
// Sling Summit — connects the rules of levels 6–8 (HardRide) to the ride step. TrackV2.step() calls both; they do
// nothing while `hardRide` is nil (levels 1–5). Don't move the two calls: SummitParityTests locks the step order.
// Owner: agent 10 (docs/OWNERS.md)

import Foundation

/// Rescues of one ride, and the moments the hazards announce. Lives in the sim, so that a new ride starts empty.
struct RescueState {
    /// The rope is pulling Pip out: from where he fell to the rescue point.
    struct Pull { let trap: SnowTrap, paid: Bool, from: RideState; var time = 0.0 }
    var freeUsed = 0
    var bought = false                    // for gems or a video: once per ride
    var asking = false                    // a video is loading or playing: no second tap
    var pull: Pull? = nil
    var count = 0                         // rescues so far
    var watch: HazardWatch? = nil
    var news: [(time: Double, what: HazardWatch.News)] = []
}

extension RideSimV2 {
    /// Called once, when the ride is created.
    func startHardRide(launchSpeed: Double) {
        guard let course = c.data.hard else { return }
        hardRide = HardRide(course: course, launchSpeed: launchSpeed)
        rescue.watch = HazardWatch(c.data.hazards)
    }

    /// What the rules see of Pip, in SummitRules' terms.
    var hardBody: RideBody {
        RideBody(time: s.t, d: s.d, x: s.x, y: s.y, speed: s.air ? s.vd : s.v, inAir: s.air, platform: s.on,
                 maxX: c.halfWidth(s.d) - Physics.sledHalfWidth)
    }

    func hardBefore(_ dt: Double) {
        guard var h = hardRide else { return }
        var b = hardBody
        h.before(&b, dt: dt)
        s.x = b.x
        hardRide = h
    }

    func hardAfter(from d0: Double) {
        guard var h = hardRide, !s.ended else { return }
        let commands = h.after(hardBody, from: d0)
        hardRide = h
        watchHazards(from: d0)
        for command in commands {
            switch command {
            case .hit(let id):                       // the same as an obstacle in objects(_:); in the air it also takes forward speed
                s.v *= Obstacles.speedKeptOnHit; s.vd *= Obstacles.speedKeptOnHit
                s.hits += 1; s.wobble = Obstacles.wobble
                hitIds.append(id); ev("hit", id: id)
                pending.append(.hit(.rock))
            case .takeOff(let id, let forward, let up):
                takeoff(vd: forward, vy: up, d: s.d, y: s.y + 0.05, kicker: id)
            case .trapped(let id):
                trappedIn = h.course.traps.first { $0.id == id }
                s.ended = true
                ev("trapped", id: id)
            }
        }
    }

    // MARK: sliding platforms

    /// Metres sideways of a platform now (0 for all that stand still).
    func shift(_ p: CourseV2Data.Platform) -> Double { hardRide?.offsets[p.id] ?? 0 }

    /// The racing line is drawn for the moment Pip arrives. On a sliding platform the bot aims at the same place on the platform.
    var lineShift: Double {
        guard let p = plat, let h = hardRide, let m = h.course.movers.first(where: { $0.id == p.id })?.move else { return 0 }
        return shift(p) - Self.arrivalShift(m)
    }
    private static func arrivalShift(_ m: PlatformMove) -> Double { m.amp * sin(2 * .pi * (m.phase ?? 0)) }

    // MARK: rescue

    /// Puts Pip behind the trap, on the platform or ground there, with the speed from the course file. All hazards start their
    /// clocks again from here: the rescue points were tested with `rescueSpeed`, not with the speed of the ride before.
    func pullOut(of trap: SnowTrap) {
        guard let course = hardRide?.course else { return }
        let d = trap.rescue, line = c.racingLine(d)
        var arrival: [String: Double] = [:]
        for p in course.movers { arrival[p.id] = p.move.map(Self.arrivalShift) }
        let p = c.ground(d, line, moved: arrival).p

        var h = HardRide(course: course, launchSpeed: trap.rescueSpeed)
        var b = RideBody(time: s.t, d: d, x: line, y: 0, speed: trap.rescueSpeed, inAir: true, platform: nil,
                         maxX: c.halfWidth(d) - Physics.sledHalfWidth)
        h.before(&b, dt: 0)
        hardRide = h

        s.d = d
        plat = p; s.on = p?.id
        s.x = line + lineShift
        s.y = p?.top(d) ?? c.baseY(d)
        s.v = trap.rescueSpeed; s.vd = 0; s.vy = 0
        s.air = false; s.airT = 0; s.airPredicted = 0
        s.trickArmed = false; s.trickDone = false; s.flip = 0; s.flipRate = 0
        s.slow = 0; s.wobble = 0; s.side = 0; s.edgeFor = 0
        s.ended = false
        passing = []
        speedAvg = s.v
        trappedIn = nil
        rescue.count += 1
        rescue.watch?.restart()
        watchHazards(from: d)                 // what comes right behind the rescue point is announced while the rope pulls
        ev("rescued", id: trap.id)
    }

    // MARK: warnings

    private func watchHazards(from d0: Double) {
        guard let h = hardRide, let news = rescue.watch?.step(clock: h.clock, from: d0, d: s.d, time: s.t), !news.isEmpty else { return }
        for n in news { rescue.news.append((time: s.t, what: n)) }
    }
}
