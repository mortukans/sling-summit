// Ride3D+Effects.swift
// Sling Summit — sky setup, snow, trail, spray, speed lines, blob shadow, end props.
// Owner: agent 6 (docs/OWNERS.md)

import SwiftUI
import RealityKit
import Combine
import UIKit
import Metal

extension Ride3DRenderer {
    /// Sky, light and fog: the map's own look (RideLook.swift, RideAtmosphere.swift).
    func setupBackdrop() {
        atmosphere = RideAtmosphere(view: view, root: root, look: RideLook(dir: v2.artDir))
    }

    func setupEffects() {
        guard !reduceMotion else { return }
        let a = Art3D.shared
        // snow spray behind the tube
        var p = ParticleEmitterComponent()
        p.emitterShape = .box
        p.emitterShapeSize = [0.8, 0.05, 0.2]
        p.birthLocation = .volume
        p.birthDirection = .local
        p.emissionDirection = [0, 0.7, 1]
        p.speed = 2.2
        p.speedVariation = 1.0
        p.mainEmitter.birthRate = 0
        p.mainEmitter.lifeSpan = 0.5
        p.mainEmitter.lifeSpanVariation = 0.15
        p.mainEmitter.size = 0.1
        p.mainEmitter.sizeVariation = 0.05
        p.mainEmitter.sizeMultiplierAtEndOfLifespan = 2.2
        p.mainEmitter.acceleration = [0, -5, 0]
        p.mainEmitter.spreadingAngle = 0.7
        p.mainEmitter.color = .constant(.single(.white))
        p.mainEmitter.opacityCurve = .linearFadeOut
        if let t = a.texture("effects", "fx_spray_small") { p.mainEmitter.image = t }
        spray.components.set(p)
        spray.position = [0, 0.15, 0.55]
        pipRig.addChild(spray)
        root.addChild(bursts)

        // falling snow around the camera
        var s = ParticleEmitterComponent()
        s.emitterShape = .box
        s.emitterShapeSize = [26, 0.2, 46]
        s.birthLocation = .volume
        s.birthDirection = .world
        s.emissionDirection = [0, -1, 0]
        s.speed = 0.8
        s.speedVariation = 0.4
        s.mainEmitter.birthRate = v2.artDir == "stormridge" ? 0 : world == 2 ? 40 : 90      // Storm Ridge has its own snow (RideWeather)
        s.mainEmitter.lifeSpan = 5
        s.mainEmitter.size = 0.06
        s.mainEmitter.sizeVariation = 0.03
        s.mainEmitter.acceleration = [0, -0.6, 0]
        s.mainEmitter.color = .constant(.single(UIColor(white: 1, alpha: 0.9)))
        s.mainEmitter.opacityCurve = .gradualFadeInOut
        if let t = a.texture("effects", "fx_snow_mid") { s.mainEmitter.image = t }
        snowfall.components.set(s)
        root.addChild(snowfall)

        // the soft track the tube leaves in the snow
        root.addChild(trail.root)

        // wind streaks in front of the camera at speed
        var w = ParticleEmitterComponent()
        w.emitterShape = .box
        w.emitterShapeSize = [7, 9, 0.5]
        w.birthLocation = .volume
        w.birthDirection = .local
        w.emissionDirection = [0, 0, 1]
        w.speed = 38
        w.speedVariation = 6
        w.mainEmitter.birthRate = 0
        w.mainEmitter.lifeSpan = 0.22
        w.mainEmitter.size = 0.05
        w.mainEmitter.sizeVariation = 0.02
        w.mainEmitter.color = .constant(.single(UIColor(white: 1, alpha: 0.55)))
        w.mainEmitter.opacityCurve = .gradualFadeInOut
        if let t = a.texture("effects", "fx_speedline_2") ?? a.texture("effects", "fx_speedline") { w.mainEmitter.image = t }
        speedLines.components.set(w)
        speedLines.position = [0, 0, -9]
        camera.addChild(speedLines)
    }

    /// Phase 1 juice, every frame: trail behind the tube, speed lines, the 3D sling at the start.
    func updateJuice(_ c: RideController, st: RideState, ground: SIMD3<Float>, right: SIMD3<Float>, forward: SIMD3<Float>) {
        if !LaunchConfig.shared.off.contains("trail") { updateTrail(c, st: st, ground: ground, right: right) }
        checkRiders()
        lastGround = ground; lastForward = forward; lastRight = right
        updateEndProp(c, st: st)
        let kmh = st.v * 3.6
        Self.rate(speedLines, c.phase == .riding && kmh > 60 && !reduceMotion ? Float(min(160, (kmh - 60) * 4)) : 0)
        updateSling(c, forward: forward)
    }

    /// The trail lies in the snow surface, tilted with the walls and banked turns like Pip.
    func updateTrail(_ c: RideController, st: RideState, ground: SIMD3<Float>, right: SIMD3<Float>) {
        let kind = st.onPlatform ? v2.platformAt(st.d, st.x, below: st.y + 0.3, moved: moved)?.p.kind : nil
        let leaves = c.launched && st.air <= 0 && c.phase == .riding && TrailRibbon.isSnow(v2, d: st.d, x: st.x, platform: kind)
        let roll = Float(pipRoll(v2, st: st, d: st.d))
        let across = right * cos(roll) + SIMD3<Float>(0, 1, 0) * sin(roll)
        let light = atmosphere.map { TrailRibbon.light($0.look.at(st.d)) } ?? SIMD3<Float>(repeating: 1)
        trail.update(pos: ground, right: across, leaves: leaves, light: light)
    }

    /// Exactly one rider is in the scene, always (review of build 14, fault 2). Test builds count once a second.
    func checkRiders() {
        #if DEBUG || TESTER_MAX
        guard Int(time) != Self.ridersCheckedAt, !LaunchConfig.shared.off.contains("pip") else { return }
        Self.ridersCheckedAt = Int(time)
        let n = countRiders(root)
        guard n > 1 || (n == 0 && controller?.phase == .riding) else { return }
        NSLog("%@", "SlingSummit: \(n) riders in the ride on \(v2.artDir) at \(Int(controller?.state.d ?? 0)) m, expected 1")
        assertionFailure("\(n) riders in the ride, expected 1")
        #endif
    }

    #if DEBUG || TESTER_MAX
    static var ridersCheckedAt = -1

    /// Visible riders: Pip himself, any other model on the rider skeleton, and statues of Pip.
    func countRiders(_ e: Entity) -> Int {
        guard e.isEnabled else { return 0 }
        let skeleton = (e as? ModelEntity)?.jointNames.contains { $0 == "sled" || $0.hasSuffix("/sled") } ?? false
        if e === pip || skeleton || e.name.hasPrefix("rider_") || e.name.contains("pip_sculpture") { return 1 }
        return e.children.reduce(0) { $0 + countRiders($1) }
    }
    #endif

    /// At the end of a run, one of the world's big funny props pops up a little way down the slope.
    func updateEndProp(_ c: RideController, st: RideState) {
        let ended = c.phase == .results || c.phase == .levelComplete
        guard ended else {
            if c.phase == .riding, let e = endProp { e.removeFromParent(); endProp = nil }
            return
        }
        guard endProp == nil else { return }
        let names: [String]
        switch v2.artDir {
        case "harbor": names = ["harbor_buoys", "harbor_iceberg"]
        case "timber": names = ["pinewood_logpile", "pinewood_pinecone"]
        case "aurora": names = ["aurora_geode", "aurora_telescope"]
        case "summit": names = ["frostfield_snowball"]      // never the Pip sculpture: it looks like a second rider
        default:
            switch world {
            case 2: names = ["pinewood_logpile", "pinewood_pinecone"]
            case 3: names = ["aurora_geode", "aurora_telescope"]
            default: names = ["frostfield_snowball"]
            }
        }
        guard let e = Art3D.shared.instance("endprops", "endprop_\(names.randomElement()!)") else { return }
        let ahead: Float = 16, side: Float = st.x > 0 ? -4.5 : 4.5
        // sit it on the ground where it lands
        let dAhead = st.d + Double(ahead)
        let x = st.x + Double(side)
        let at = v2.world(dAhead, x, v2.ground(dAhead, x, moved: moved).y)
        e.position = at
        // the display side faces +Z: turn it toward the chase camera (behind the rider)
        e.orientation = simd_quatf(angle: atan2(-lastForward.x, -lastForward.z), axis: [0, 1, 0])
        root.addChild(e)
        endProp = e
        guard !reduceMotion else { return }
        let final = e.transform
        e.scale = SIMD3(repeating: 0.05)
        e.position = at - [0, 1, 0]
        e.move(to: final, relativeTo: e.parent, duration: 0.5, timingFunction: .easeOut)
        burst(color: .white, count: 40, image: "fx_hit_puff_2x2", size: 0.6, at: at + [0, 1, 0])
    }

    /// Trail, blob shadow and snow spray under the rider, every frame (called at the end of updatePipV2).
    func updateGround(_ c: RideController, _ v2: CourseV2, st: RideState, pipD: Double, pipY: Double) {
        let inAir = st.air > 0
        let h = v2.heading(pipD)
        do {
            let g0 = v2.ground(pipD, st.x, below: pipY + 0.2, moved: moved)
            let gy0 = g0.y + (g0.p == nil ? v2.vis(pipD, st.x) : 0)
            updateJuice(c, st: st, ground: v2.world(pipD, st.x, gy0 + 0.04), right: [Float(cos(h)), 0, Float(sin(h))], forward: [Float(sin(h)), 0, Float(-cos(h))])
        }
        if let b = shadow {
            let g = v2.ground(pipD, st.x, below: pipY + 0.2, moved: moved)
            let gy = g.y + (g.p == nil ? v2.vis(pipD, st.x) : 0)
            let above = max(0, pipY - gy)
            b.position = v2.world(pipD, st.x, gy + 0.03)
            let k = Float(1 - min(0.7, above / 6))
            b.scale = [k * Self.pipScale, 1, k * Self.pipScale]
            b.orientation = yawQ(h) * simd_quatf(angle: Float(atan(slopeV2(v2, pipD, st.x, gy))), axis: [1, 0, 0])
        }
        let on = c.launched && !inAir && c.phase == .riding
        Self.rate(spray, on ? Float(min(220, max(0, st.v) * 9)) * (c.rocketActive ? 1.6 : 1) : 0)
    }

    /// Writes an emitter only when its rate has really changed: every write costs work on the graphics chip.
    static func rate(_ e: Entity, _ r: Float) {
        guard var p = e.components[ParticleEmitterComponent.self] else { return }
        let old = p.mainEmitter.birthRate
        guard abs(old - r) > 8 || (r == 0) != (old == 0) else { return }
        p.mainEmitter.birthRate = r
        e.components.set(p)
    }
}
