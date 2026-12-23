// BoilingSteam.swift
// Sling Summit — Boiling Point: steam beside the track, bubbles and steam on the awake vents, camp fires, monkeys, flags,
// the tail and the splash of falling rocks, flowing water and lava. Everything hangs on MovingThings (agent 10).
// Vents with `on: 0` get nothing here: no bubbles and no steam is how the player sees that they sleep.
// Owner: agent 13 (docs/OWNERS.md)

import RealityKit
import UIKit

@MainActor
final class BoilingSteam {
    private weak var ride: Ride3DRenderer?
    private let things: MovingThings
    private let awake: [HazardSpot], rocks: [HazardSpot]
    private var landed = Set<String>()
    private var thundered = false
    private var lava: [ModelEntity] = []
    private var lookForLava = 0.0

    init(ride: Ride3DRenderer, things: MovingThings) {
        self.ride = ride
        self.things = things
        awake = things.course.data.hazards.filter { $0.type == "geyser" && !$0.asleep }
        rocks = things.course.data.hazards.filter { $0.name == "caveStone" || $0.name == "lavaBomb" }
        setupClouds()
        setupVents()
        setupRocks()
        setupCamps()
    }

    // MARK: steam and smoke beside the track

    private static let cards = 3, seen = 230.0

    /// Three soft cards per place instead of one, so that the steam never stops for a moment.
    private func setupClouds() {
        for kind in ["steam", "smoke"] {
            things.range[kind] = (behind: 12, ahead: Self.seen)
            things.model(kind) { [weak ride] item in
                let all = Entity()
                let light: SIMD3<Float> = ride.map { BoilingExtras.light($0, item.d ?? 0) } ?? [1, 1, 1]
                for _ in 0..<Self.cards {
                    guard let card = Art3D.shared.instance(BoilingExtras.objects, "obj_steamPuff") else { return nil }
                    RideModels.flatCards(card, tint: light * (kind == "smoke" ? 0.34 : 0.92))
                    all.addChild(card)
                }
                return all
            }
            things.motion(kind) { [weak ride] e, item, _, m in
                guard let ride, let all = e.children.first else { return }
                let away = Double(simd_distance(m.camera, item.position))
                let fade = BoilingExtras.smooth((Self.seen - away) / 40)
                let size = max(0.3, item["size"]), rise = item["rise"] * 2.4
                for (n, card) in all.children.enumerated() {
                    let p = BoilingExtras.part(m.time * 0.17 + item.dice + Double(n) / Double(Self.cards))
                    let turn = item.dice * 40 + Double(n) * 2.1
                    let dx = sin(turn + m.time * 0.5) * 0.35 * size * p, dz = cos(turn + m.time * 0.4) * 0.3 * size * p
                    let at = SIMD3<Float>(Float(dx), Float(p * rise), Float(dz))
                    // never a card right in front of the camera
                    let near = BoilingExtras.smooth((Double(simd_distance(m.camera, item.position + at)) - 2.5) / 6.5)
                    let shown = 0.66 * fade * near * BoilingExtras.smooth(p / 0.18) * (1 - BoilingExtras.smooth((p - 0.45) / 0.55))
                    card.isEnabled = shown > 0.01 && (n < 2 || away < 100)
                    guard card.isEnabled else { continue }
                    card.position = at
                    card.orientation = ride.camera.orientation * simd_quatf(angle: Float(turn + m.time * 0.12), axis: [0, 0, 1])
                    card.scale = SIMD3(repeating: Float(size * (0.45 + 0.75 * p) * 1.24))
                    card.components.set(OpacityComponent(opacity: Float(shown)))
                }
            }
        }
    }

    // MARK: awake vents

    private func setupVents() {
        let calm = ride?.reduceMotion ?? false
        for h in awake {
            var b = MovingThings.Item(key: h.id + "#bubbles", kind: "ventBubbles", model: nil, hazard: h.id, d: h.d,
                                      position: things.course.world(h.d, h.x, h.y + 0.06))
            b.numbers = ["big": h.big ?? 0]
            things.add(b)
            guard !calm else { continue }
            var s = MovingThings.Item(key: h.id + "#steam", kind: "ventSteam", model: nil, hazard: h.id, d: h.d,
                                      position: things.course.world(h.d, h.x, h.y))
            s.numbers = ["big": h.big ?? 0]
            things.add(s)
        }
        things.range["ventBubbles"] = (behind: 10, ahead: 120)
        things.model("ventBubbles") { _ in
            let all = Entity()
            for _ in 0..<6 {
                guard let e = Art3D.shared.instance(BoilingExtras.objects, "obj_bubble") else { return nil }
                RideModels.forEach(e) { RideModels.noShadow($0) }
                all.addChild(e)
            }
            return all
        }
        things.motion("ventBubbles") { e, item, _, m in
            guard let all = e.children.first else { return }
            let big = item["big"] > 0, pool = (big ? 2.3 : 1.35) * 0.62
            for (n, bubble) in all.children.enumerated() {
                let run = m.time * (1.1 + Double(n) * 0.13) + Double(n) * 0.37 + item.dice
                let p = BoilingExtras.part(run)                          // grows, then bursts, then somewhere else
                let a = Double(n) * 2.4 + run.rounded(.down), r = pool * (Double(n % 3) / 2.4 + 0.15)
                bubble.position = [Float(cos(a) * r), 0, Float(sin(a) * r)]
                let size = (p < 0.85 ? p : (1 - p) * 5.6) * 0.42 * (big ? 1.7 : 1)
                bubble.scale = SIMD3(repeating: Float(max(0.01, size)))
            }
        }
        things.model("ventSteam") { [weak ride] item in
            guard let ride else { return nil }
            let k: Float = item["big"] > 0 ? 2 : 1
            var p = ParticleEmitterComponent()
            p.emitterShape = .box
            p.emitterShapeSize = [1.2 * k, 0.5, 1.2 * k]
            p.birthLocation = .volume
            p.birthDirection = .world
            p.emissionDirection = [0, 1, 0]
            p.speed = 1.4
            p.speedVariation = 0.7
            p.mainEmitter.birthRate = 5
            p.mainEmitter.lifeSpan = 1.7
            p.mainEmitter.lifeSpanVariation = 0.4
            p.mainEmitter.size = 1.1 * k
            p.mainEmitter.sizeVariation = 0.4 * k
            p.mainEmitter.sizeMultiplierAtEndOfLifespan = 1.9
            p.mainEmitter.spreadingAngle = 0.7
            p.mainEmitter.color = .constant(.single(RideLook.color(BoilingExtras.light(ride, item.d ?? 0), alpha: 0.7)))
            p.mainEmitter.opacityCurve = .gradualFadeInOut
            if let t = BoilingExtras.puff { p.mainEmitter.image = t }
            let e = Entity()
            e.components.set(p)
            return e
        }
        let list = things
        things.motion("ventSteam") { [weak list] e, item, now, _ in
            guard let list, let id = item.hazard, let cloud = e.children.first else { return }
            let high = list.entity(id + "#plume")?.scale.y ?? 1, blows = (now?.burst ?? 0) > 0.5
            e.position.y += high * (blows ? 0.8 : 0.65)
            let k: Float = item["big"] > 0 ? 2 : 1
            Self.set(cloud, rate: blows ? 34 : 6, size: (blows ? 2.4 : 1.1) * k)
        }
    }

    /// Only touches the emitter when something changes.
    private static func set(_ e: Entity, rate: Float, size: Float) {
        guard var p = e.components[ParticleEmitterComponent.self], p.mainEmitter.birthRate != rate || p.mainEmitter.size != size else { return }
        p.mainEmitter.birthRate = rate
        p.mainEmitter.size = size
        e.components.set(p)
    }

    // MARK: falling rocks

    /// Lava bombs drag a tail of smoke and sparks; it stays where it was made while the bomb flies on.
    private func setupRocks() {
        guard let ride, !ride.reduceMotion else { return }
        for h in rocks where h.name == "lavaBomb" {
            things.add(.init(key: h.id + "#tail", kind: "bombTail", model: nil, hazard: h.id, d: h.d, position: things.course.world(h.d, h.x, h.y)))
        }
        things.model("bombTail") { _ in
            var p = ParticleEmitterComponent()
            p.emitterShape = .sphere
            p.emitterShapeSize = [0.5, 0.5, 0.5]
            p.birthDirection = .normal
            p.speed = 0.6
            p.mainEmitter.birthRate = 0
            p.mainEmitter.lifeSpan = 0.8
            p.mainEmitter.size = 1.1
            p.mainEmitter.sizeVariation = 0.4
            p.mainEmitter.sizeMultiplierAtEndOfLifespan = 1.8
            p.mainEmitter.color = .evolving(start: .single(UIColor(red: 1, green: 0.55, blue: 0.15, alpha: 0.95)),
                                            end: .single(UIColor(red: 0.2, green: 0.17, blue: 0.17, alpha: 0.6)))
            p.mainEmitter.opacityCurve = .linearFadeOut
            if let t = BoilingExtras.puff { p.mainEmitter.image = t }
            let e = Entity()
            e.components.set(p)
            return e
        }
        let list = things
        things.motion("bombTail") { [weak list] e, item, _, _ in
            guard let list, let id = item.hazard, let tail = e.children.first else { return }
            let bomb = list.entity(id + "#rock"), flies = bomb?.isEnabled == true && (bomb?.position.y ?? 0) > item.position.y + 0.5
            if let bomb { e.position = bomb.position + [0, 1, 0] }
            Self.set(tail, rate: flies ? 42 : 0, size: 1.1)
        }
    }

    // MARK: camps and monkeys

    private func setupCamps() {
        let calm = ride?.reduceMotion ?? false
        let glow = BoilingExtras.alphaTexture(32, 32) { x, y in
            let r = hypot(x - 0.5, y - 0.5) * 2
            return pow(max(0, 1 - r), 1.6)
        }
        things.model("fire") { item in
            let size = Float(item["size"])
            let e = Entity()
            var m = UnlitMaterial(applyPostProcessToneMap: false)
            m.color = .init(tint: UIColor(red: 1, green: 0.62, blue: 0.24, alpha: 1), texture: glow.map { MaterialParameters.Texture($0) })
            m.blending = .transparent(opacity: .init(scale: 0.8))
            m.faceCulling = .none
            m.writesDepth = false
            let light = ModelEntity(mesh: .generatePlane(width: size * 3.4, height: size * 3.4), materials: [m])
            light.position = [0, size * 0.7, 0]
            RideModels.noShadow(light)
            RideModels.seeThrough(light, order: 46)
            e.addChild(light)
            guard !calm else { return e }
            var p = ParticleEmitterComponent()
            p.emitterShape = .sphere
            p.emitterShapeSize = SIMD3(repeating: size * 0.35)
            p.birthLocation = .volume
            p.birthDirection = .world
            p.emissionDirection = [0, 1, 0]
            p.speed = Float(item["rise"])
            p.speedVariation = 0.4
            p.mainEmitter.birthRate = 26
            p.mainEmitter.lifeSpan = 0.7
            p.mainEmitter.lifeSpanVariation = 0.2
            p.mainEmitter.size = size * 0.9
            p.mainEmitter.sizeVariation = size * 0.3
            p.mainEmitter.sizeMultiplierAtEndOfLifespan = 0.25
            p.mainEmitter.color = .evolving(start: .single(UIColor(red: 1, green: 0.84, blue: 0.36, alpha: 1)),
                                            end: .single(UIColor(red: 0.95, green: 0.27, blue: 0.06, alpha: 0.8)))
            p.mainEmitter.opacityCurve = .linearFadeOut
            if let t = BoilingExtras.puff { p.mainEmitter.image = t }
            let flames = Entity()
            flames.components.set(p)
            e.addChild(flames)
            return e
        }
        things.motion("fire") { [weak ride] e, item, _, m in
            guard let ride, let light = e.children.first?.children.first else { return }
            light.orientation = ride.camera.orientation
            let k = 1 + 0.08 * sin(m.time * 13) + 0.06 * sin(m.time * 29)
            light.scale = SIMD3(repeating: Float(k))
        }
        // They sit in the hot water: slow breathing, and they bounce when Pip comes by.
        things.motion("monkey") { e, item, _, m in
            let phase = item.dice * 9, near = max(0, 1 - abs((item.d ?? 0) - m.d) / 40)
            let float = 0.05 * sin(m.time * 1.4 + phase), hop = near * 0.12 * abs(sin(m.time * 5 + phase))
            e.position.y += Float(float + hop)
            e.orientation *= simd_quatf(angle: Float(0.05 * sin(m.time * 1.1 + phase)), axis: [0, 0, 1])
        }
        things.motion("campFlag") { e, item, _, m in
            let phase = item.dice * 9
            e.orientation *= simd_quatf(angle: Float(0.25 * sin(m.time * 2.2 + phase)), axis: [0, 1, 0])
            e.scale.z *= Float(1 + 0.8 * sin(m.time * 5 + phase))         // its folds
        }
    }

    // MARK: every frame

    func draw(_ m: MovingThings.Moment) {
        guard let ride else { return }
        splash(m, ride)
        guard !m.reduceMotion else { return }
        // The water in the jets turns around its axis. Not upwards: the picture fades out at its top, and running along
        // the height would bring its solid foot round to the top as a hard band.
        for h in awake where h.d > m.d - 20 && h.d < m.d + 110 {
            if let e = things.entity(h.id + "#plume") { Self.swirl(e, by: m.time * 0.3) }
        }
        flowLava(m, ride)
    }

    private func splash(_ m: MovingThings.Moment, _ ride: Ride3DRenderer) {
        for h in rocks where h.d > m.d - 10 && h.d < m.d + 90 {
            guard let now = m.hazard(h.id), now.locked, now.eta < 0.3 else { landed.remove(h.id); continue }
            guard landed.insert(h.id).inserted, now.eta > -0.3 else { continue }
            let at = things.course.world(h.d, h.x, h.y + 0.3), hot = h.name == "lavaBomb"
            let dust = hot ? BoilingExtras.light(ride, h.d) : SIMD3<Float>(0.13, 0.1, 0.09)
            ride.burst(color: RideLook.color(dust), count: 26, image: "fx_hit_puff_2x2", size: 0.6, at: at)
            if hot { ride.burst(color: UIColor(red: 1, green: 0.5, blue: 0.12, alpha: 1), count: 22, image: "fx_trick_sparkle", size: 0.3, at: at) }
            if h.d - m.d < 20 { ride.shake = max(ride.shake, hot ? 4 : 3) }
        }
        // Old Thunder: the ground trembles when the big one starts
        if !thundered, let h = awake.first(where: { $0.big != nil }), h.d - m.d < 45, h.d > m.d, (m.hazard(h.id)?.burst ?? 0) > 0.5 {
            thundered = true
            ride.shake = max(ride.shake, 7)
        }
    }

    /// The lava river beside the last run (chunks 20–24) creeps downhill, about 25 cm a second.
    private func flowLava(_ m: MovingThings.Moment, _ ride: Ride3DRenderer) {
        guard m.d > 1850 else { return }
        lookForLava -= m.dt
        if lookForLava <= 0 {
            lookForLava = 1
            lava = ride.root.children.compactMap { $0.findEntity(named: "lava") as? ModelEntity }
        }
        for e in lava { Self.slide(e, by: -m.time * 0.03, scale: 1) }
    }

    /// Turns the picture of a model around it.
    private static func swirl(_ e: Entity, by u: Double) {
        let offset = Float(BoilingExtras.part(u))
        RideModels.forEach(e) { m in
            guard var model = m.model else { return }
            for i in model.materials.indices {
                guard var p = model.materials[i] as? PhysicallyBasedMaterial else { continue }
                p.textureCoordinateTransform.offset = [offset, 0]
                model.materials[i] = p
            }
            m.model = model
        }
    }

    /// Moves the picture of a model along its height.
    private static func slide(_ e: Entity, by v: Double, scale: Float) {
        let offset = Float(BoilingExtras.part(v))
        RideModels.forEach(e) { m in
            guard var model = m.model else { return }
            for i in model.materials.indices {
                guard var p = model.materials[i] as? PhysicallyBasedMaterial else { continue }
                p.textureCoordinateTransform.offset = [0, offset]
                p.textureCoordinateTransform.scale = [1, scale]
                model.materials[i] = p
            }
            m.model = model
        }
    }
}
