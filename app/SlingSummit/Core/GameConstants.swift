// GameConstants.swift
// Sling Summit — every number that affects how the game plays.
// Written without compiling. Must stay identical to levels/tools/levelkit.py,
// because the level validator proves the levels with these values.
// If you change one here, change it there, run build_levels.py and commit both.

import Foundation

enum Physics {
    static let fixedStep: Double = 1.0 / 60.0      // seconds; the ride always simulates at 60 Hz
    static let gravity: Double = 9.81              // m/s²
    static let trackHalfWidth: Double = 6.0        // m; track x is −6…+6
    static let sledHalfWidth: Double = 0.6         // m
    static let drag: Double = 0.0030               // a −= drag × v²
    static let maxSpeed: Double = 33.0             // m/s (119 km/h)
    static let stopSpeed: Double = 0.4             // m/s; below this…
    static let stopTime: Double = 0.3              // …for this long, the run ends ("out of steam")
    static let edgeExtraFriction: Double = 0.05    // added µ while rubbing the snowbank

    enum Friction {                                // µ before the Sled upgrade
        static let snow: Double = 0.030
        static let ice: Double = 0.008
        static let deep: Double = 0.12
    }
}

/// Faster pace in play (owner, 21 Dec): once Pip is slow on the ground he stops quickly instead of
/// crawling. Only the game turns this on (`quickStop`); the level validators and parity tests use the
/// original rules, which the map designers proved their courses with.
enum Pace {
    static let brakeBelow: Double = 7.0            // m/s (25 km/h): under this, on the ground…
    static let brake: Double = 2.5                 // …lose an extra 2.5 m/s² (pads and the rocket still work)
    static let stopSpeed: Double = 1.5             // m/s: the run ends under this…
    static let stopTime: Double = 0.15             // …after this long
}

enum Steering {
    static let rate: Double = 5.5                  // m/s sideways at full stick
    static let rateOnIce: Double = 3.0
    static let fullDeflection: Double = 60         // pt of horizontal drag for full stick
    static let smoothing: Double = 0.12            // s, first-order filter on the stick value
    static let fadeOutAfterRelease: Double = 0.3   // s, stick graphic fade
}

enum Launch {
    static let baseSpeed: Double = 8.0             // m/s at Sling level 1 and full power
    static let speedPerSlingLevel: Double = 0.10   // +10 % per level
    static let pullForEightyPercent: Double = 160  // pt of downward drag = 80 % power
    static let loadedMin: Double = 0.80            // past this the needle swings 80…100 %
    static let needleHz: Double = 1.2
    static let perfectMin: Double = 0.92           // power ≥ 92 % = Perfect
    static let perfectBonus: Double = 1.08
    static let cancelBelow: Double = 0.15          // releasing under 15 % cancels the launch

    static func speed(slingLevel: Int, power: Double) -> Double {
        var v = baseSpeed * (1 + speedPerSlingLevel * Double(slingLevel - 1)) * power
        if power >= perfectMin { v *= perfectBonus }
        return v
    }
}

enum Sled {
    static let frictionStepPerLevel: Double = 0.08
    static func frictionFactor(level: Int) -> Double { 1.0 / (1 + frictionStepPerLevel * Double(level - 1)) }
}

enum Boosts {
    static let padBoost: Double = 4.5              // m/s
    static let crystalBoost: Double = 7.0          // m/s
    static let padLength: Double = 3.0             // m
    static let padHalfWidth: Double = 1.2          // m
    static let rocketBoost: Double = 6.0           // m/s spread over rocketDuration (not used by the validator)
    static let rocketDuration: Double = 2.0        // s
}

enum Ramps {
    static let length: Double = 4.0                // lip is at d + 4
    static let lipSin: Double = 0.26               // 15°
    static let minAir: Double = 0.4
    static let maxAir: Double = 2.2
    static let trickBonus: Double = 2.0            // m/s on a clean landing
    static let lateTapWindow: Double = 0.15        // s before landing: a tap here is a wobble, no bonus
    static func airTime(speed v: Double) -> Double { min(maxAir, max(minAir, 2 * v * lipSin / Physics.gravity)) }
}

enum Obstacles {
    static let speedKeptOnHit: Double = 0.55
    static let wobble: Double = 0.4                // s
    static let radius: [String: Double] = ["tree": 0.8, "rock": 0.9, "snowman": 0.7, "roller": 0.9]
    static let pickupRadius: Double = 0.9
}

enum Rewards {
    static let coinValue = 2
    static let coinsPerMetre: Double = 0.6
    static let freeRideRate: Double = 0.5          // Summit Club: 1.0
    static let milestoneEvery: Double = 500        // m, Free Ride
    static let milestoneBonusStep = 25             // 25 × milestone number
}

enum CameraRig {
    static let distanceBehind: Double = 9.0        // m (3D camera; was 6 m: Phase 1 pulls back so more slope is in view)
    static let height: Double = 5.0
    static let lookAhead: Double = 12.0
    static let fovRest: Double = 60                // degrees
    static let fovMax: Double = 72
    static let fovSmoothing: Double = 0.5          // s
    static let pipScreenY: Double = 0.66           // fraction of screen height from the top
    static let fogStart: Double = 80
    static let farPlane: Double = 140
}

enum HapticPattern {
    // Core Haptics / UIFeedbackGenerator patterns, see design document § 4.4.
    static let pullTick = "selection"
    static let bandLoaded = "impact.medium"
    static let release = "impact.heavy"
    static let perfect = "notification.success"
    static let pad = "boost.rise"                  // custom: 0.25 s continuous, intensity 0.4 → 0.9
    static let coinMinInterval: Double = 0.08
    static let hit = "hit.double"                  // heavy + rigid 60 ms later
    static let finish = "fanfare"                  // 3 taps 0.12 s apart
}

/// Optional boosters (never used by the validator).
enum Boosters {
    static let magnetRadius: Double = 3.0          // m: coins within this fly to Pip for one run
    static let assistAttractRadius: Double = 1.5   // m: Steer assist pulls coins from this far
    static let assistSteerFactor: Double = 1.3     // Steer assist: steering 30 % faster
}
