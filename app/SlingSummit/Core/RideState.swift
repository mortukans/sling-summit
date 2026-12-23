// RideState.swift
// Sling Summit — what the HUD, the results and the renderer see of a ride, and the one-shot ride events.
// Owner: agent 2 (docs/OWNERS.md)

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
    // steering (player rides): sideways speed in m/s, 0…1 how close he is to flying off the bend, flew off
    var side: Double = 0, edge: Double = 0, wentOver = false
}

enum RideEvent: Equatable {
    case coin, gem, flake, pad, crystal, jump(airTime: Double), trickLanded, wobbleLanding
    case hit(TrackObject.Kind), checkpoint(Int), milestone(Int), finish, outOfSteam
    // formatVersion 2 courses
    case kicker, landed(LandingKind, airTime: Double), target(coins: Int, bull: Bool), bonk, ring
    /// Flips landed on this touchdown (+ front, − back) / landed off-balance: the run ends.
    case flipLanded(Int), crash
    /// The glide meter (player rides): got some back, under 20 %, empty and on the ground (Pip is stopping).
    case glideRefilled, glideLow, glideEmpty
}
