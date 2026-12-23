// FreeSteer.swift
// Sling Summit — how a player's finger steers Pip, how a bend pushes him outwards, and which swipe is a flip
// (owner, 23 December: finer steering, no accidental flips, nobody gets round a corner without steering).
// Only player rides use it (RideSimV2.freeSteer). The bot, the map validators and the parity rides keep the old rules.

import Foundation

enum FreeSteer {
    // the finger
    static let fullDrag = 120.0             // pt from the middle to full tilt (it was 60)
    static let deadZone = 3.0               // pt
    // sideways movement
    static let rate = 1.3                   // × Steering.rate: full tilt has to beat every bend
    static let grip = 9.0                   // 1/s: how quickly Pip takes up the sideways speed the player asks for
    static let gripOnIce = 3.5              // …he slides on
    static let gripInAir = 5.0
    // bends. Chosen with simulated players who steer with a finger (skilled, typical, clumsy; branch b/sim): without steering
    // no mountain can be finished with any gear, and those who steer get as far as before.
    static let slide = 0.85                 // s: sideways speed outwards per m/s² of the bend's push
    static let maxSlide = 0.62              // × the full steering rate: with full tilt there is always a way back
    static let bankHold = 0.3               // how much of its slope a banked turn holds him
    static let wallPull = 0.55              // how much of its slope a halfpipe wall pulls back down
    // the edge
    static let edgePush = 0.5               // m/s: from this push on, the outer edge of a bend is dangerous
    static let edgeTime = 0.4               // s against the outer edge, then Pip flies off the track

    /// Finger distance → stick −1…1. Gentle in the middle: a quarter of the way gives an eighth of the tilt.
    static func stick(_ dx: Double) -> Double {
        let t = min(1, max(0, abs(dx) - deadZone) / (fullDrag - deadZone))
        let s = 0.42 * t + 0.58 * t * t
        return dx < 0 ? -s : s
    }

    /// The middle of the stick follows a finger that goes past full tilt, so turning back works at once.
    static func anchor(_ a: Double, finger: Double) -> Double {
        max(finger - fullDrag, min(finger + fullDrag, a))
    }
}

/// Tells a flip from steering: a quick, mostly vertical swipe that starts and ends in the air. Slow drifting of the steering
/// finger never counts. Holding on keeps Pip turning; lifting the finger or moving back stops it.
struct FlipSwipe {
    static let length = 46.0                // pt
    static let within = 0.22                // s
    static let straight = 1.7               // up/down at least this many times ALL the movement sideways (out and back counts twice)
    static let back = 34.0                  // pt back from the furthest point = stop turning

    private var trail: [(t: Double, x: Double, y: Double)] = []
    private var time = 0.0
    private var furthest = 0.0
    /// +1 = front flip (swipe up), −1 = backflip, 0 = none.
    private(set) var input = 0.0

    /// Once per frame with the finger's place. nil = no finger, or no flip possible now.
    mutating func update(dt: Double, finger: (x: Double, y: Double)?) -> Double {
        time += dt
        guard let f = finger else { trail = []; input = 0; return 0 }
        if input != 0 {
            let along = -f.y * input                         // grows while the finger goes on in the flip's direction
            furthest = max(furthest, along)
            if furthest - along > Self.back { input = 0; trail = [] } else { return input }
        }
        trail.append((time, f.x, f.y))
        trail.removeAll { time - $0.t > Self.within }
        guard let from = trail.first else { return 0 }
        let up = from.y - f.y
        // the whole way sideways, not start to end: quick steering out and back would otherwise look like a straight swipe
        let side = zip(trail, trail.dropFirst()).reduce(0) { $0 + abs($1.1.x - $1.0.x) }
        if abs(up) >= Self.length, abs(up) >= Self.straight * side {
            input = up > 0 ? 1 : -1
            furthest = -f.y * input
        }
        return input
    }
}

extension RideSimV2 {
    /// How fast the bend carries Pip sideways here if he doesn't steer, m/s, + = to the right.
    func bendSlide(rate: Double) -> Double {
        let v = s.air ? s.vd : s.v, e = 3.0
        let curve = (c.heading(s.d + e) - c.heading(max(0, s.d - e))) / (s.d + e - max(0, s.d - e))
        var push = -curve * v * v
        if !s.air {
            push += Physics.gravity * sin(c.bank(s.d)) * FreeSteer.bankHold                                     // a banked turn holds him
            push -= Physics.gravity * sin(c.wallAngle(s.d, s.x)) * FreeSteer.wallPull      // a halfpipe wall lets him slide back
        }
        let most = FreeSteer.maxSlide * rate
        return max(-most, min(most, push * FreeSteer.slide))
    }

    /// The player's version of `steer`. `rate0`: the full steering speed of this ground, as in the old rules.
    func steerFreely(_ rate0: Double) {
        let dt = Physics.fixedStep
        var rate = rate0 * FreeSteer.rate
        if steerAssist { rate *= Boosters.assistSteerFactor }
        let ice = !s.air && c.surface(s.d, s.x) == "ice"
        let grip = s.air ? FreeSteer.gripInAir : ice ? FreeSteer.gripOnIce : FreeSteer.grip
        let slide = wheel == nil ? bendSlide(rate: rate) : 0
        let want = max(-1, min(1, stick)) * rate + slide
        s.side += (want - s.side) * min(1, grip * dt)
        s.x += s.side * dt
        edge(slide: slide)
    }

    /// Held against the outside of a bend: a moment to steer back, then over the snowbank.
    private func edge(slide: Double) {
        let lim = c.halfWidth(s.d) - Physics.sledHalfWidth
        let out: Double = s.x < 0 ? -1 : 1
        let pressed = abs(s.x) >= lim - 0.02 && !s.air && plat == nil && wheel == nil
            && c.interp(c.data.centreline.wallHeight, s.d) < 0.6 && slide * out > FreeSteer.edgePush && s.side * out > 0
        s.edgeFor = pressed ? s.edgeFor + Physics.fixedStep : max(0, s.edgeFor - 2 * Physics.fixedStep)
        if abs(s.x) > lim { s.x = lim * out; s.side = s.side * out > 0 ? min(abs(s.side), abs(slide) + 0.5) * out : s.side }
        guard s.edgeFor >= FreeSteer.edgeTime else { return }
        s.wentOver = true
        s.crashed = true; s.ended = true; s.v = 0; s.vd = 0; s.vy = 0
        ev("over")
        pending.append(.crash)
    }
}
