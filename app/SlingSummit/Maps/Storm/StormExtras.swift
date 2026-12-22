// StormExtras.swift
// Sling Summit — level 8, Storm Ridge: what the shared systems can't do. Flags, turbines, bridges, rings and bolts move in
// MovingThings; sky, snowfall, light shafts and rainbow are in RideWeather. Here: the cloud sea, wind you can see
// (StormWind), whiteout, lamp glow and lightning flashes (StormSky), chimney smoke, and the moment in the sun.
// Owner: agent 14 (docs/OWNERS.md)

import RealityKit
import UIKit

@MainActor
final class StormExtras: MapExtras {
    private let root = Entity()
    private var wind: StormWind?
    private var sky: StormSky?
    private var lastD: Double?
    private var sunshine = false

    func load(in ride: Ride3DRenderer) {
        ride.root.addChild(root)
        ride.snowfall.isEnabled = false                 // the calm snow of levels 1–5; RideWeather has this map's own
        guard let things = ride.mechanics?.things else { return }
        let course = ride.v2
        things.remove(kind: "rainbow")                  // RideWeather draws it
        // the mountains of the earlier levels: from the last ridge on, first seen through more than 340 m of storm
        things.range["static"] = (behind: 600, ahead: (course.data.marks["finishArch"] ?? 2802.25) - (course.data.marks["last"] ?? 2450.75) - 130)
        cloudSea(things, course)
        glow(things, course)
        smoke(things, course, calm: ride.reduceMotion)

        wind = StormWind(course: course, root: root, calm: ride.reduceMotion)
        if let look = ride.atmosphere?.look { sky = StormSky(look: look, course: course, root: root, camera: ride.camera) }
        // An item that is always near: its motion runs in every drawn frame, also before the launch and in frozen test rides
        // (`-at`), where update(_:in:) is not called.
        things.range["stormAir"] = (behind: .infinity, ahead: .infinity)
        things.model("stormAir") { _ in Entity() }
        things.motion("stormAir") { [weak self, weak ride] _, _, _, m in
            guard let self, let ride else { return }
            self.draw(m, ride)
        }
        things.add(.init(key: "stormAir", kind: "stormAir", model: nil, position: .zero))
    }

    func update(_ frame: RideFrame, in ride: Ride3DRenderer) {
        let from = lastD ?? frame.d
        lastD = frame.d
        if frame.d < 100 { sunshine = false }           // a new ride
        guard !sunshine, StormAir.reachesSunshine(from: from, to: frame.d, inAir: frame.inAir) else { return }
        sunshine = true
        GameEvents.shared.post(.bigMoment("sunshine"))
    }

    func unload() {
        sky?.unload()
        sky = nil
        wind = nil
        root.removeFromParent()
    }

    private func draw(_ m: MovingThings.Moment, _ ride: Ride3DRenderer) {
        guard let sky else { return }
        let clear = sky.update(m) { at in
            ride.burst(color: UIColor(red: 0.78, green: 0.87, blue: 1, alpha: 1), count: 34, image: "fx_trick_sparkle", size: 0.24, at: at + [0, 0.4, 0])
            ride.burst(color: .white, count: 24, image: "fx_hit_puff_2x2", size: 0.7, at: at + [0, 0.3, 0])
            if !ride.reduceMotion { ride.shake = max(ride.shake, 4) }
        }
        wind?.update(m, storm: 1 - clear)
    }

    // MARK: things from objects.json

    /// 108 puffs. They come while Pip is inside the cloud, stay above the landing deck and drift slowly along +x.
    private func cloudSea(_ things: MovingThings, _ course: CourseV2) {
        let lip = course.data.marks["bigLip"] ?? 2231, end = course.data.marks["bigEnd"] ?? 2378.75
        things.motion("cloudsea") { e, _, _, m in
            let since = m.secondsSince(lip) ?? 0        // ask in every frame: the clock starts when Pip passes the lip
            let shown = StormAir.cloudSea(m.d, lip: lip, end: end)
            e.isEnabled = shown > 0.01
            guard e.isEnabled else { return }
            if !m.reduceMotion { e.position.x += Float(0.7 * min(15, since)) }
            if shown < 0.995 {
                e.components.set(OpacityComponent(opacity: Float(shown)))
            } else if e.components.has(OpacityComponent.self) {
                e.components.remove(OpacityComponent.self)
            }
        }
    }

    /// Bolt, strike ring and camp fire shine by themselves; as loaded they are no brighter than the snow.
    private func glow(_ things: MovingThings, _ course: CourseV2) {
        let folder = MovingThings.folder(course)
        let bright: [(kind: String, model: String, strength: Float)] = [("bolt", "lightning_bolt", 6), ("ring", "strike_ring", 2), ("fire", "campfire", 3)]
        for (kind, model, strength) in bright {
            things.model(kind) { _ in
                guard let e = Art3D.shared.instance(folder, model) else { return nil }
                RideModels.forEach(e) { part in
                    guard var body = part.model else { return }
                    for i in body.materials.indices {
                        guard var p = body.materials[i] as? PhysicallyBasedMaterial else { continue }
                        p.emissiveIntensity = strength
                        body.materials[i] = p
                    }
                    part.model = body
                }
                return e
            }
        }
    }

    /// Nine chimneys: smoke that leaves with the wind of its place.
    private func smoke(_ things: MovingThings, _ course: CourseV2, calm: Bool) {
        let puff = StormWind.softTexture(flat: 1)
        things.model("smoke") { [weak things] item in
            guard !calm, let d = item.d else { return nil }
            let h = course.heading(d), blow = (things?.wind(d) ?? 0) * 5
            let v = SIMD3<Float>(Float(cos(h) * blow), 1.3, Float(sin(h) * blow))
            var p = ParticleEmitterComponent()
            p.emitterShape = .sphere
            p.emitterShapeSize = [0.15, 0.15, 0.15]
            p.birthDirection = .world
            p.emissionDirection = simd_normalize(v)
            p.speed = simd_length(v)
            p.speedVariation = 0.3
            p.mainEmitter.birthRate = 7
            p.mainEmitter.lifeSpan = 2.8
            p.mainEmitter.size = 0.9
            p.mainEmitter.sizeVariation = 0.2
            p.mainEmitter.sizeMultiplierAtEndOfLifespan = 5
            p.mainEmitter.spreadingAngle = 0.15
            p.mainEmitter.color = .constant(.single(UIColor(red: 0.55, green: 0.58, blue: 0.64, alpha: 0.45)))
            p.mainEmitter.opacityCurve = .gradualFadeInOut
            if let puff { p.mainEmitter.image = puff }
            let e = Entity()
            e.components.set(p)
            return e
        }
        things.motion("smoke") { _, _, _, _ in }        // the particles move by themselves
    }
}
