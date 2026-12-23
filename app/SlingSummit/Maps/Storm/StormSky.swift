// StormSky.swift
// Sling Summit — level 8: thick fog close to Pip (whiteout, and the cloud he flies through at 2,240 m), the glow of the
// lamps that shows the way through it, and the flash of a lightning strike.
// Owner: agent 14 (docs/OWNERS.md)

import RealityKit
import UIKit

@MainActor
final class StormSky {
    private let look: RideLook
    private let course: CourseV2
    private let camera: Entity
    private let lamps: [MapLamp]

    private var shells: [ModelEntity] = []
    private var shown: [Float] = []
    private var fogColor = SIMD3<Float>(repeating: -1)

    private var halos: [ModelEntity] = []
    private var haloMaterial = UnlitMaterial(applyPostProcessToneMap: false)
    private var haloOpacity: Float = -1

    private let bolts: [HazardSpot]
    private var struck = Set<String>()
    private let light = PointLight()
    private let flash = ModelEntity()
    private var flashOpacity: Float = 0

    init(look: RideLook, course: CourseV2, root: Entity, camera: Entity) {
        self.look = look
        self.course = course
        self.camera = camera
        lamps = look.mapLamps.sorted { $0.d < $1.d }
        bolts = course.data.hazards.filter { $0.name == "lightning" }

        // Draw order, together with RideWeather's: these after the sky (3), the lamps after all fog (10–17), the flash last.
        let ball = MeshResource.generateSphere(radius: 1)
        for (i, r) in StormAir.shellRadii.enumerated() {
            let e = ModelEntity(mesh: ball, materials: [])
            e.scale = SIMD3(repeating: Float(r))
            prepare(e, order: Int32(9 - i))
            root.addChild(e)
            shells.append(e)
            shown.append(0)
        }

        if let t = Art3D.shared.texture("effects", "fx_glow_warm") {
            haloMaterial.writesDepth = false
            haloMaterial.blending = .transparent(opacity: .init(scale: 1))
            haloMaterial.color = .init(tint: UIColor(red: 1, green: 0.82, blue: 0.48, alpha: 1), texture: .init(t))
            for i in 0..<24 {
                let e = ModelEntity(mesh: Art3D.shared.uprightPlane(1, 1), materials: [])
                prepare(e, order: Int32(40 + i))
                root.addChild(e)
                halos.append(e)
            }
        }

        light.light.color = UIColor(red: 0.72, green: 0.82, blue: 1, alpha: 1)
        light.light.attenuationRadius = 60
        light.isEnabled = false
        root.addChild(light)
        flash.model = ModelComponent(mesh: .generatePlane(width: 1.5, height: 1.5), materials: [])
        flash.position = [0, 0, -0.3]
        prepare(flash, order: 90)
        camera.addChild(flash)
    }

    func unload() { flash.removeFromParent() }

    /// Every drawn frame. Returns how clear the sky is (0 = storm, 1 = sun). `onStrike`: a bolt hits the snow there.
    func update(_ m: MovingThings.Moment, onStrike: (SIMD3<Float>) -> Void) -> Double {
        guard let s = look.skyAt(m.d) else { return 0 }
        let clear = StormAir.clear(s)
        updateFog(s.fog, StormAir.density(look.own?.keys ?? [], m.d), eye: m.camera)
        updateLamps(m, clear: clear)
        updateLightning(m, onStrike)
        return clear
    }

    // MARK: fog close to Pip

    private func updateFog(_ color: SIMD3<Float>, _ density: Double, eye: SIMD3<Float>) {
        let opacity = StormAir.shells(density: density).map(Float.init)
        let recolor = simd_reduce_max(simd_abs(color - fogColor)) > 0.008
        if recolor { fogColor = color }
        for (i, e) in shells.enumerated() {
            e.isEnabled = opacity[i] > 0.004
            guard e.isEnabled else { shown[i] = 0; continue }
            e.position = eye
            RideModels.strength(e, opacity[i])
            guard recolor || shown[i] == 0 else { continue }     // a new material only for a new colour
            shown[i] = 1
            e.model?.materials = [Self.plain(RideLook.color(color), 1)]
        }
    }

    // MARK: lamps

    /// A soft glow around the next lamps. It is drawn over the fog, so in the whiteout the lamps are what you see first.
    private func updateLamps(_ m: MovingThings.Moment, clear: Double) {
        guard !halos.isEmpty else { return }
        let o = Float(0.5 * (1 - 0.6 * clear))
        if abs(o - haloOpacity) > 0.01 {
            haloOpacity = o
            for e in halos {
                if e.model?.materials.isEmpty == true { e.model?.materials = [haloMaterial] }
                RideModels.strength(e, o)
            }
        }
        let first = lamps.firstIndex { $0.d > m.d - 6 } ?? lamps.count
        for (i, e) in halos.enumerated() {
            let n = first + i
            e.isEnabled = n < lamps.count && lamps[n].d < m.d + 150
            guard e.isEnabled else { continue }
            let l = lamps[n], at = SIMD3<Float>(l.pos[0], l.pos[1], l.pos[2])
            e.position = at + simd_normalize(m.camera - at) * 0.35          // in front of the lantern's glass
            e.orientation = camera.orientation
            e.scale = SIMD3(repeating: 1.1 + 0.17 * l.reach)
        }
    }

    // MARK: lightning

    /// Everything follows the strike's own clock, so a frozen test ride shows it as it is at that moment.
    private func updateLightning(_ m: MovingThings.Moment, _ onStrike: (SIMD3<Float>) -> Void) {
        var glow = 0.0
        for b in bolts where abs(b.d - m.d) < 70 {
            guard let now = m.hazard(b.id), now.locked else { struck.remove(b.id); continue }
            let t = StormAir.strikeLead - now.eta                           // seconds since the strike
            guard t >= 0, t < 0.3 else { continue }
            let at = course.world(b.d, b.x, b.y)
            if struck.insert(b.id).inserted { onStrike(at) }
            if 1 - t / 0.3 > glow {
                glow = 1 - t / 0.3
                light.position = at + [0, 2.5, 0]
            }
        }
        light.isEnabled = glow > 0
        light.light.intensity = Float(150_000 * glow)
        // the whole picture goes a little lighter for a moment; not with Reduce Motion
        let o = m.reduceMotion ? 0 : Float(0.18 * glow)
        flash.isEnabled = o > 0.004
        if !flash.isEnabled { flashOpacity = 0 } else if abs(o - flashOpacity) > 0.004 {
            flashOpacity = o
            if flash.model?.materials.isEmpty == true { flash.model?.materials = [Self.plain(UIColor(red: 0.86, green: 0.91, blue: 1, alpha: 1), 1)] }
            RideModels.strength(flash, o)
        }
    }

    // MARK: building blocks

    private func prepare(_ e: ModelEntity, order: Int32) {
        e.components.set(ModelSortGroupComponent(group: RideWeather.sortGroup, order: order))
        e.isEnabled = false
        RideModels.noShadow(e)
    }

    private static func plain(_ color: UIColor, _ opacity: Float) -> UnlitMaterial {
        var m = UnlitMaterial(applyPostProcessToneMap: false)
        m.color = .init(tint: color)
        m.blending = .transparent(opacity: .init(scale: opacity))
        m.faceCulling = .none
        m.writesDepth = false               // the fog further away goes on behind it
        return m
    }
}
