// GearEffects.swift
// Sling Summit — the small effects on the look 3 gear of levels 6–8: steam, puffs under the vent lid, snow from the roofs,
// a glow behind the key and a warning light. The places come from 3-SLINGS-AND-SLEDS.md, in metres in the model's own space.
// GearMotion.update drives them, so they work the same in the ride, on Home and in the Wardrobe.
// Owner: agent 5 (docs/OWNERS.md)

import UIKit
import RealityKit

struct GearEffects: Component {
    enum Kind { case steam, lidPuff, roofSnow, keyGlow, warningLight }
    struct Spot { let kind: Kind; let place: SIMD3<Float> }

    static let spots: [String: [Spot]] = [
        "sling_boiling_3": [.init(kind: .steam, place: [-2.26, 1.05, 0]), .init(kind: .steam, place: [2.26, 1.05, 0])],
        "sled_boiling_3": [.init(kind: .lidPuff, place: [0, 0.42, 0.57])],
        "sling_clockwork_3": [.init(kind: .roofSnow, place: [-1.46, 3.2, 0]), .init(kind: .roofSnow, place: [1.46, 3.2, 0])],
        "sled_clockwork_3": [.init(kind: .keyGlow, place: [0, 0.26, 0.645])],            // just in front of the round plate
        "sled_stormridge_3": [.init(kind: .warningLight, place: [0, 0.24, 0.71])],       // just in front of the lamp
    ]

    let list: [Spot]
    /// One entity per spot, made on the first update: so they don't count when a page measures the model.
    private(set) var made: [Entity] = []
    private var launched: Bool?
    private var hops = 0
    private var time = 0.0

    init(_ list: [Spot]) { self.list = list }

    @MainActor static func attach(to model: Entity, file: String) {
        if let list = spots[file] { model.components.set(GearEffects(list)) }
    }

    /// Called by GearMotion.update. hops: how often the vent lid has started to hop. still: Reduce Motion: no steam, puffs
    /// or snow, and the warning light stays on.
    @MainActor static func update(_ model: Entity, dt: Double, launched: Bool, boost: Bool, hops: Int, still: Bool) {
        guard var fx = model.components[GearEffects.self] else { return }
        if fx.made.isEmpty {
            fx.made = fx.list.map { spot in
                let e = make(spot.kind)
                e.position = spot.place
                model.addChild(e)
                return e
            }
        }
        // only the moment itself: a ride that opens in the middle (tests, results) has no launch to show
        let launchNow = launched && fx.launched == false, hopNow = hops > fx.hops
        fx.launched = launched
        fx.hops = hops
        fx.time += dt
        for (spot, e) in zip(fx.list, fx.made) {
            switch spot.kind {
            case .steam: emit(e, rate: still || launched ? 0 : 4, burst: launchNow && !still ? 18 : 0)
            case .lidPuff: emit(e, rate: boost && !still ? 45 : 0, burst: hopNow && !still ? 3 : 0)
            case .roofSnow: emit(e, rate: 0, burst: launchNow && !still ? 26 : 0)
            case .keyGlow: break
            case .warningLight: e.components.set(OpacityComponent(opacity: still ? 0.6 : Float(WarningLight.brightness(at: fx.time))))
            }
        }
        model.components.set(fx)
    }

    /// Touches the emitter only when something changes.
    @MainActor private static func emit(_ e: Entity, rate: Float, burst: Int) {
        guard var p = e.components[ParticleEmitterComponent.self], p.mainEmitter.birthRate != rate || burst > 0 else { return }
        p.mainEmitter.birthRate = rate
        if burst > 0 { p.burstCount = burst; p.burst() }
        e.components.set(p)
    }

    // MARK: making them

    @MainActor private static func make(_ kind: Kind) -> Entity {
        switch kind {
        case .steam: return emitter(image: "fx_spray_large", box: [0.3, 0.1, 0.3], up: 0.8, life: 1.3, size: 0.32, grows: 2.2, alpha: 0.5)
        case .lidPuff: return emitter(image: "fx_spray_large", box: [0.18, 0.05, 0.18], up: 0.9, life: 0.55, size: 0.2, grows: 2, alpha: 0.6)
        case .roofSnow:
            let e = emitter(image: "fx_spray_small", box: [0.9, 0.1, 0.9], up: -0.3, life: 1.1, size: 0.1, grows: 1, alpha: 0.95)
            if var p = e.components[ParticleEmitterComponent.self] {
                p.mainEmitter.acceleration = [0, -3.5, 0]
                e.components.set(p)
            }
            return e
        case .keyGlow: return glow(size: 0.75, opacity: 0.55, tint: UIColor(red: 1, green: 0.72, blue: 0.36, alpha: 1))
        case .warningLight: return glow(size: 0.85, opacity: 0, tint: UIColor(red: 1, green: 0.62, blue: 0.18, alpha: 1))
        }
    }

    /// Soft puffs that rise (up > 0) or fall. They stay where they were made while the sled rides on.
    @MainActor private static func emitter(image: String, box: SIMD3<Float>, up: Float, life: Double, size: Float, grows: Float, alpha: CGFloat) -> Entity {
        var p = ParticleEmitterComponent()
        p.emitterShape = .box
        p.emitterShapeSize = box
        p.birthLocation = .volume
        p.birthDirection = .world
        p.emissionDirection = [0, up < 0 ? -1 : 1, 0]
        p.speed = abs(up)
        p.speedVariation = abs(up) * 0.5
        p.mainEmitter.birthRate = 0
        p.mainEmitter.lifeSpan = life
        p.mainEmitter.lifeSpanVariation = life * 0.25
        p.mainEmitter.size = size
        p.mainEmitter.sizeVariation = size * 0.35
        p.mainEmitter.sizeMultiplierAtEndOfLifespan = grows
        p.mainEmitter.spreadingAngle = 0.5
        p.mainEmitter.color = .constant(.single(UIColor(white: 1, alpha: alpha)))
        p.mainEmitter.opacityCurve = .linearFadeOut
        if let t = Art3D.shared.texture("effects", image) { p.mainEmitter.image = t }
        let e = Entity()
        e.components.set(p)
        return e
    }

    /// A soft round light on the back of a sled. It faces back (+Z), to the camera of the ride.
    @MainActor private static func glow(size: Float, opacity: Float, tint: UIColor) -> Entity {
        guard let t = Art3D.shared.texture("effects", "fx_glow_warm") else { return Entity() }
        let e = ModelEntity(mesh: Art3D.shared.uprightPlane(size, size), materials: [Art3D.unlit(t, tint: tint, transparent: true)])
        RideModels.noShadow(e)
        e.components.set(OpacityComponent(opacity: opacity))
        return e
    }
}
