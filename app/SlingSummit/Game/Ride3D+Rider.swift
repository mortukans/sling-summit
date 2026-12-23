// Ride3D+Rider.swift
// Sling Summit — the rider in the ride: model, sled, clips, pose, springs.
// Owner: agent 5 (docs/OWNERS.md)

import SwiftUI
import RealityKit
import Combine
import UIKit
import Metal

extension Ride3DRenderer {
    func setupPip() -> Bool {
        let a = Art3D.shared
        guard let p = a.rider(controller?.riderKey) else { return false }
        pip = p
        p.scale = SIMD3(repeating: Self.pipScale)
        pipRig.addChild(p)
        skinned = Self.findSkinned(p)
        let map = controller?.mapID ?? "summit"
        if let s = a.sled(worn: controller?.sledKey ?? Art3D.noWardrobeSled, map: map, level: controller?.store.gear(.sled, on: map) ?? 1) {
            sled = s
            p.addChild(s)   // authored in Pip's space; follows the `sled` joint as a delta from the riding pose
        }
        // preload the clips used during a ride so nothing loads mid-run
        for (n, l) in Self.clipTable { _ = a.clip(n, loops: l) }
        // a soft contact shadow right below Pip on top of the sun's shadow, so his height reads in the air too
        let blob = ModelEntity(mesh: a.groundPlane(1.7, 1.3), materials: [blobMat])
        RideModels.noShadow(blob)
        shadow = blob
        root.addChild(blob)
        root.addChild(pipRig)
        return true
    }

    static let clipTable: [(String, Bool)] = [
        ("ride_center", true), ("ride_lean_left", true), ("ride_lean_right", true), ("pull", false),
        ("loaded_wobble", true), ("launch", false), ("air_spin", false), ("land_clean", false),
        ("wobble", true), ("boost", true), ("out_of_steam", false), ("finish_cheer", false),
        ("slide_stop", false), ("tumble", false), ("get_up_start", false), ("get_up", true), ("finish_slide", false),
    ]

    static func findSkinned(_ e: Entity) -> ModelEntity? {
        if let m = e as? ModelEntity, !m.jointNames.isEmpty { return m }
        for c in e.children { if let r = findSkinned(c) { return r } }
        return nil
    }

    /// Model-space matrix of a joint: the product of local joint transforms along its path.
    static func jointMatrix(_ m: ModelEntity, _ name: String) -> float4x4? {
        let names = m.jointNames, ts = m.jointTransforms
        guard let i = names.firstIndex(where: { $0 == name || $0.hasSuffix("/" + name) }), ts.count == names.count else { return nil }
        var mat = matrix_identity_float4x4
        var prefix = ""
        for part in names[i].split(separator: "/") {
            prefix = prefix.isEmpty ? String(part) : prefix + "/" + part
            if let j = names.firstIndex(of: prefix) { mat = mat * ts[j].matrix }
        }
        return mat
    }

    /// Where a sled (authored in the rider's space) sits when it follows the rider's `sled` joint.
    /// restInv: inverse of the joint's matrix in the riding pose.
    static func sledTransform(_ m: ModelEntity, in rider: Entity, restInv: float4x4) -> Transform? {
        guard let cur = jointMatrix(m, "sled") else { return nil }
        let toRoot = m.transformMatrix(relativeTo: rider)
        return Transform(matrix: toRoot * (cur * restInv) * toRoot.inverse)
    }

    func updateClip(_ c: RideController, st: RideState) {
        if lastPhase == .launch && c.phase == .riding { overrideClip = ("launch", time + 0.45) }
        let (name, loops) = desiredClip(c, st: st)
        guard name != currentClip, let pip, let clip = Art3D.shared.clip(name, loops: loops) else { return }
        let target = Self.find(pip, path: clip.path) ?? pip
        target.playAnimation(clip.anim, transitionDuration: reduceMotion ? 0.05 : name.hasPrefix("ride_") ? 0.4 : 0.2, startsPaused: false)
        currentClip = name
        clipStarted = time
    }

    static func find(_ e: Entity, path: [String]) -> Entity? {
        var cur = e
        for name in path {
            guard let next = cur.children.first(where: { $0.name == name }) else { return nil }
            cur = next
        }
        return cur
    }

    func desiredClip(_ c: RideController, st: RideState) -> (String, Bool) {
        switch c.phase {
        case .launch:
            return c.loaded ? ("loaded_wobble", true) : (c.pull > 6 ? ("pull", false) : ("ride_center", true))
        case .secondPushOffer, .results:
            // a hit just before the stop: tip off the tube, roll, get up; otherwise slide to a stop and shrug
            let e = endingElapsed(c)
            if endingTumble {
                if e < 1.58 { return ("tumble", false) }
                if e < 2.5 { return ("get_up_start", false) }
                return ("get_up", true)
            }
            return Art3D.shared.clip("slide_stop", loops: false) != nil ? ("slide_stop", false) : ("out_of_steam", false)
        case .levelComplete:
            if endingElapsed(c) < 1.21, Art3D.shared.clip("finish_slide", loops: false) != nil { return ("finish_slide", false) }
            return ("finish_cheer", false)
        default:
            endingStart = nil
        }
        if let o = overrideClip, time < o.until { return (o.name, false) }
        // tucked while turning over; opens back up to the riding pose as it comes upright
        if st.air > 0 && abs(remainder(st.flip, 2 * .pi)) > 0.5 { return ("boost", true) }
        if st.air > 0 && st.trickDone { return ("air_spin", false) }
        if st.wobble > 0 { return ("wobble", true) }
        if c.rocketActive || time < boostUntil { return ("boost", true) }
        let s = c.sim.stick
        // the clips only for a real lean; everything smaller is the smooth tilt in updatePipV2
        if s < -0.5 { return ("ride_lean_left", true) }
        if s > 0.5 { return ("ride_lean_right", true) }
        return ("ride_center", true)
    }

    /// Seconds since the run started ending (first frame of results / level complete); decides tumble vs slide once.
    func endingElapsed(_ c: RideController) -> Double {
        if endingStart == nil {
            endingStart = time
            endingTumble = (c.state.crashed || time - lastHit < 2.0) && Art3D.shared.clip("tumble", loops: false) != nil
        }
        return time - (endingStart ?? time)
    }

    // MARK: Pip

    func updatePipV2(_ c: RideController, _ v2: CourseV2, st: RideState, pipD: Double, pipY: Double) {
        let inAir = st.air > 0
        let h = v2.heading(pipD)
        var pitch: Double
        if inAir {
            pitch = atan2(st.vy, max(0.1, st.vd)) * 0.6
        } else if st.onPlatform, let p = v2.platformAt(pipD, st.x, moved: moved) {
            pitch = atan((p.p.y1 - p.p.y0) / (p.p.d1 - p.p.d0))
        } else {
            pitch = atan((v2.baseY(pipD + 1) - v2.baseY(pipD - 1)) / 2)
        }
        pitch += atan(rampNow.slope)
        let roll = pipRoll(v2, st: st, d: pipD)
        // he turns towards where he is really going, a little for a little steering; in a bend he looks into it
        let drift = c.simV2?.freeSteer == true ? atan2(st.side, max(9, st.v)) * 0.55 : 0
        let steerYaw = reduceMotion ? 0 : -c.sim.stick * 0.17 - drift
        // secondary motion: lean into turns, wobble after knocks, bob with speed over the snow
        let dt = frameDt
        let live = c.phase == .riding && !reduceMotion
        lean.step(dt, target: live ? -c.sim.stick * 0.34 : 0)
        wobbleYaw.step(dt, target: 0)
        squash.step(dt, target: 0)
        pop = max(0, pop - dt * 6)
        var bob = 0.0, bobPitch = 0.0
        if live && !inAir {
            bobPhase += dt * (5 + st.v * 0.45)
            let amp = min(1, st.v / 14)
            bob = abs(sin(bobPhase)) * 0.045 * amp
            bobPitch = sin(bobPhase * 0.5) * 0.05 * amp
        }
        let base = yawQ(h) * simd_quatf(angle: Float(steerYaw + wobbleYaw.x * 0.12), axis: [0, 1, 0])
            * simd_quatf(angle: Float(pitch + bobPitch), axis: [1, 0, 0]) * simd_quatf(angle: Float(roll + lean.x), axis: [0, 0, 1])
        // the flip turns the rider about the body's middle, not the feet (front flip = nose down)
        let flipQ = simd_quatf(angle: Float(-st.flip), axis: [1, 0, 0])
        let full = base * flipQ
        let mid: SIMD3<Float> = [0, 0.62 * Self.pipScale, 0]
        pipRig.position = v2.world(pipD, st.x, pipY + bob) + base.act(mid) - full.act(mid)
        pipRig.orientation = full
        if !c.launched {
            let k = Float(min(1, c.pull / 160))
            pipRig.scale = [1 + k * 0.03, 1 - k * 0.08, 1]
        } else {
            let q = Float(max(-0.6, min(1, squash.x)))
            let p = Float(sin(min(1, pop) * .pi) * 0.05)
            pipRig.scale = [1 + q * 0.14 + p, 1 - q * 0.24 + p, 1 + q * 0.14 + p]
        }
        if let m = skinned, let s = sled, let p = pip {
            if sledRestCaptured {
                if let t = Self.sledTransform(m, in: p, restInv: sledRestInv) { s.transform = t }
            } else {
                if currentClip == "ride_center" && time - clipStarted > 0.15, let cur = Self.jointMatrix(m, "sled") { sledRestInv = cur.inverse; sledRestCaptured = true }
                s.transform = .identity
            }
        }
        let moving = c.phase == .riding && st.v > 0.5
        GearMotion.update(sled, dt: dt, ridden: st.d, riding: moving, boost: moving && (c.rocketActive || time < boostUntil), still: reduceMotion)
        updateGround(c, v2, st: st, pipD: pipD, pipY: pipY)
    }
}

/// A damped spring (unit mass) for the rider's secondary motion.
struct RiderSpring {
    var x = 0.0, v = 0.0
    let k: Double, damping: Double
    init(k: Double, damping: Double) { self.k = k; self.damping = damping }
    mutating func step(_ dt: Double, target: Double) {
        // two half steps keep it stable at low frame rates
        for _ in 0..<2 {
            let h = dt / 2
            v += (k * (target - x) - damping * v) * h
            x += v * h
        }
    }
}
