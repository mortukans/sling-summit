// RideSimV2+Hard.swift
// Sling Summit — connects the rules of levels 6–8 (HardRide) to the ride step. TrackV2.step() calls both; they do
// nothing while `hardRide` is nil (levels 1–5). Don't move the two calls: SummitParityTests locks the step order.
// Owner: agent 10 (docs/OWNERS.md)

import Foundation
@testable import SummitRules

extension RideSimV2 {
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
        for _ in commands { }        // agent 10 (build B): hit, takeOff, trapped
    }
}
