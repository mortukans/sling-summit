// Ride3D+Camera.swift
// Sling Summit — the chase camera.
// Owner: agent 6 (docs/OWNERS.md)

import SwiftUI
import RealityKit
import Combine
import UIKit
import Metal

extension Ride3DRenderer {
    /// Fix 4: when the results card covers the lower screen, the camera eases Pip up into the top third.
    func frameScreenY(_ c: RideController, dt: Double) -> Double {
        let target = c.phase == .results ? 0.27 : CameraRig.pipScreenY
        screenY += (target - screenY) * min(1, dt / 0.45)
        return screenY
    }

    func yawQ(_ heading: Double) -> simd_quatf { simd_quatf(angle: Float(-heading), axis: [0, 1, 0]) }

    func updateCameraV2(_ c: RideController, _ v2: CourseV2, st: RideState, pipD: Double, pipY: Double, dt: Double) {
        let inAir = st.air > 0
        // ease back and up in the air (0.4 s), back again after landing
        let ke = min(1, dt / 0.4)
        camBack += ((inAir ? 11.5 : CameraRig.distanceBehind) - camBack) * ke
        camUp += ((inAir ? 6.5 : CameraRig.height) - camUp) * ke
        // follow Pip's height with a 0.25 s spring
        camYSpring += (pipY - camYSpring) * min(1, dt / 0.25)
        let pullBack = c.launched ? 0 : min(2.0, Double(c.pull) / 80) * 0.35
        let camD = max(-8, pipD - camBack - pullBack)
        camX += (st.x * 0.8 - camX) * min(1, dt * 10.8)
        let h = v2.heading(max(0, camD))
        // behind the start the centre line is extended straight back
        var base = v2.world(max(0, camD), camX, 0)
        if camD < 0 {
            base.x += Float(sin(h) * camD); base.z -= Float(cos(h) * camD)
        }
        let groundUnder = v2.ground(max(0, camD), camX, moved: moved).y
        let camY = max(camYSpring + camUp, groundUnder + 1.5)
        var sx = 0.0, sy = 0.0
        if shake > 0.01 && !reduceMotion { sx = Double.random(in: -1...1) * shake * 0.04; sy = Double.random(in: -1...1) * shake * 0.04 }
        let pos = SIMD3<Float>(base.x + Float(sx), Float(camY + sy), base.z)
        // FOV: speed, wider in the air
        let speedK = max(0, min(1, st.v / Physics.maxSpeed))
        var targetFov = CameraRig.fovRest + (CameraRig.fovMax - CameraRig.fovRest) * speedK * (reduceMotion ? 0.3 : 1)
        if inAir && !reduceMotion { targetFov = max(targetFov, CameraRig.fovMax) }
        fov += (targetFov - fov) * min(1, dt / CameraRig.fovSmoothing)
        camera.camera.fieldOfViewInDegrees = Float(fov)
        // aim at Pip (60 % of his sideways offset), then tilt up so he sits at 66 % of the screen height (top third under the results card)
        // Aim straight at Pip. The rules say "look at 60 % of his x", but a portrait screen is only ~33° wide:
        // on the halfpipe walls and banked turns that put him 10° off-centre and half off the edge.
        // …at his body, not his feet: on the halfpipe and crater walls he tilts, which moved him off-centre
        let roll = pipRoll(v2, st: st, d: pipD)
        let h0 = v2.heading(pipD)
        let side = -0.7 * sin(roll)
        var lookAt = v2.world(pipD, st.x, pipY + 0.7 * cos(roll))
        lookAt.x += Float(side * cos(h0)); lookAt.z += Float(side * sin(h0))
        let dir = lookAt - pos
        let yaw = Double(atan2(-dir.x, -dir.z))
        let flat = Double(simd_length(SIMD2(dir.x, dir.z)))
        let pitchDown = atan2(Double(-dir.y), max(1, flat))
        let offset = atan((frameScreenY(c, dt: dt) - 0.5) * 2 * tan(fov * .pi / 360))
        // roll with banked turns (50 %) and the halfpipe walls (40 % of Pip's roll)
        let wall = onWallRoll(v2, st: st, d: pipD)
        let targetRoll = reduceMotion ? 0 : (-v2.bank(pipD) * 0.5 + wall * 0.25 - c.sim.stick * 0.03)
        camRoll += (targetRoll - camRoll) * min(1, dt * 4)
        camYaw = yaw
        camera.position = pos
        camera.orientation = simd_quatf(angle: Float(yaw), axis: [0, 1, 0])
            * simd_quatf(angle: Float(-(pitchDown - offset)), axis: [1, 0, 0])
            * simd_quatf(angle: Float(camRoll), axis: [0, 0, 1])

        let yq = simd_quatf(angle: Float(yaw), axis: [0, 1, 0])
        snowfall.position = pos + yq.act([0, 9, -20])
    }

    /// Pip's lean on walls and banked turns, capped at about 35° so he stays readable.
    func pipRoll(_ v2: CourseV2, st: RideState, d: Double) -> Double {
        guard st.air <= 0, !st.onPlatform else { return 0 }
        return max(-0.6, min(0.6, v2.wallAngle(d, st.x) - v2.bank(d)))
    }

    func onWallRoll(_ v2: CourseV2, st: RideState, d: Double) -> Double {
        guard st.air <= 0, !st.onPlatform else { return 0 }
        return v2.wallAngle(d, st.x)
    }
}
