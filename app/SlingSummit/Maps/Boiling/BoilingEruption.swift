// BoilingEruption.swift
// Sling Summit — Boiling Point's big moment: at 2,099 m, while Pip flies over the crater, the volcano erupts and goes on
// until the finish. Volcano and smoke column belong to RideWeather; this adds the lava fountain, glowing stones, new smoke,
// the glow on mountain and sky, sparks in the air, one flash and one shake.
// Owner: agent 13 (docs/OWNERS.md)

import RealityKit
import UIKit

@MainActor
final class BoilingEruption {
    private weak var ride: Ride3DRenderer?
    /// Follows the volcano: positions in here are the volcano's own metres (its crater is 296 up).
    private let root = Entity()
    private var fountain: Entity?
    private var stones: [(e: ModelEntity, dice: SIMD3<Double>)] = []
    private var clouds: [(e: ModelEntity, start: Double)] = []
    private var glows: [(e: ModelEntity, most: Double)] = []
    private var flash: ModelEntity?
    private let sparks = Entity()
    private var strength = 0.0, sinceStart = 0.0, smokeShown = 0.0

    init(ride: Ride3DRenderer) {
        self.ride = ride
        root.isEnabled = false
        ride.root.addChild(root)
        setupGlow()
        setupFountain()
        setupStones()
        setupClouds()
        setupFlash(ride)
        setupSparks(ride)
    }

    func remove() {
        root.removeFromParent()
        flash?.removeFromParent()
        sparks.removeFromParent()
    }

    // MARK: setup. Everything exists from the start of the ride, so that the big moment costs no frame.

    /// Behind the fog shells there would be nothing to see: drawn after them, with the volcano (20) and its smoke (21).
    private func add(_ e: ModelEntity, order: Int32, to parent: Entity) {
        e.components.set(ModelSortGroupComponent(group: RideWeather.sortGroup, order: order))
        RideModels.noShadow(e)
        parent.addChild(e)
    }

    private static func plain(_ color: UIColor, _ t: TextureResource?, opacity: Float) -> UnlitMaterial {
        var m = UnlitMaterial(applyPostProcessToneMap: false)
        m.color = .init(tint: color, texture: t.map { MaterialParameters.Texture($0) })
        m.blending = .transparent(opacity: .init(scale: opacity))
        m.faceCulling = .none
        m.writesDepth = false
        return m
    }

    private static let round: (Double, Double) -> Double = { x, y in
        let r = hypot(x - 0.5, y - 0.5) * 2
        return r >= 1 ? 0 : (1 - r) * (1 - r)
    }

    private func setupGlow() {
        guard let t = BoilingExtras.alphaTexture(64, 64, Self.round) else { return }
        // the sky behind the mountain, the summit itself, the smoke above it
        let list: [(size: SIMD2<Float>, at: SIMD3<Float>, order: Int32, most: Double)] = [
            ([1000, 760], [0, 330, -90], 19, 0.6), ([330, 230], [0, 285, 60], 22, 0.75), ([260, 330], [10, 370, 62], 24, 0.7),
        ]
        for g in list {
            let color = UIColor(red: 1, green: 0.42, blue: 0.13, alpha: 1)
            let e = ModelEntity(mesh: .generatePlane(width: g.size.x, height: g.size.y), materials: [Self.plain(color, t, opacity: 1)])
            e.position = g.at
            add(e, order: g.order, to: root)
            glows.append((e, g.most))
        }
    }

    private func setupFountain() {
        guard let e = Art3D.shared.instance(BoilingExtras.objects, "obj_lavaFountain") else { return }
        let holder = Entity()
        holder.addChild(e)
        holder.position = [0, 292, 30]
        root.addChild(holder)
        RideModels.forEach(e) { m in
            let t = (m.model?.materials.first as? PhysicallyBasedMaterial)?.baseColor.texture
            var u = UnlitMaterial(applyPostProcessToneMap: false)
            u.color = .init(tint: UIColor(red: 1, green: 0.82, blue: 0.56, alpha: 1), texture: t)
            u.blending = .transparent(opacity: .init(scale: 0.999))      // see-through things are drawn after the fog
            u.writesDepth = false
            m.model?.materials = [u]
            m.components.set(ModelSortGroupComponent(group: RideWeather.sortGroup, order: 25))
            RideModels.noShadow(m)
        }
        fountain = holder
    }

    private func setupStones() {
        guard let t = BoilingExtras.alphaTexture(32, 32, { x, y in min(1, Self.round(x, y) * 2.2) }) else { return }
        let mesh = MeshResource.generatePlane(width: 1, height: 1)
        let materials = [Self.plain(UIColor(red: 1, green: 0.55, blue: 0.16, alpha: 1), t, opacity: 1),
                         Self.plain(UIColor(red: 1, green: 0.8, blue: 0.42, alpha: 1), t, opacity: 1)]
        for n in 0..<36 {
            let e = ModelEntity(mesh: mesh, materials: [materials[n % 2]])
            add(e, order: 26, to: root)
            let a = BoilingExtras.part(Double(n) * 0.618), b = BoilingExtras.part(Double(n) * 0.755), c = BoilingExtras.part(Double(n) * 0.57)
            stones.append((e, SIMD3(a, b, c)))
        }
    }

    private func setupClouds() {
        guard let t = BoilingExtras.puff else { return }
        let m = Self.plain(UIColor(red: 0.36, green: 0.32, blue: 0.33, alpha: 1), t, opacity: 1)
        let mesh = MeshResource.generatePlane(width: 1, height: 1)
        let count = 12
        for n in 0..<count {
            let e = ModelEntity(mesh: mesh, materials: [m])
            add(e, order: 23, to: root)
            clouds.append((e, Double(n) / Double(count)))
        }
    }

    private func setupFlash(_ ride: Ride3DRenderer) {
        guard !ride.reduceMotion else { return }
        let m = Self.plain(UIColor(red: 1, green: 0.69, blue: 0.4, alpha: 1), nil, opacity: 1)
        let e = ModelEntity(mesh: .generatePlane(width: 1.6, height: 1.6), materials: [m])
        e.position = [0, 0, -0.3]
        e.isEnabled = false
        add(e, order: 90, to: ride.camera)
        flash = e
    }

    /// Glowing flakes between the ash (the ash itself falls in RideWeather).
    private func setupSparks(_ ride: Ride3DRenderer) {
        guard !ride.reduceMotion else { return }
        var p = ParticleEmitterComponent()
        p.emitterShape = .box
        p.emitterShapeSize = [20, 3, 28]
        p.birthLocation = .volume
        p.birthDirection = .world
        p.emissionDirection = [0.2, -1, 0.15]
        p.speed = 2.2
        p.speedVariation = 0.8
        p.mainEmitter.birthRate = 0
        p.mainEmitter.lifeSpan = 3.5
        p.mainEmitter.size = 0.07
        p.mainEmitter.sizeVariation = 0.03
        p.mainEmitter.color = .evolving(start: .single(UIColor(red: 1, green: 0.72, blue: 0.3, alpha: 1)),
                                        end: .single(UIColor(red: 0.95, green: 0.3, blue: 0.08, alpha: 1)))
        p.mainEmitter.opacityCurve = .gradualFadeInOut
        if let t = Art3D.shared.texture("effects", "fx_snow_mid") { p.mainEmitter.image = t }
        sparks.components.set(p)
        ride.root.addChild(sparks)
    }

    // MARK: every frame

    func draw(_ m: MovingThings.Moment, erupted: Bool) {
        guard let ride else { return }
        if erupted, sinceStart == 0 { start(ride) }
        guard erupted else { return }
        sinceStart += m.dt
        strength = min(1, strength + m.dt * 2.5)
        flicker(ride)
        guard let volcano = ride.map?.weather?.volcano else { return }
        root.isEnabled = volcano.isEnabled
        root.transform = volcano.transform
        let t = m.time, s = strength
        let shine = s * (0.85 + 0.15 * sin(t * 7))
        for g in glows { g.e.components.set(OpacityComponent(opacity: Float(g.most * shine))) }
        let high = s * (0.62 + 0.2 * sin(t * 5.3) + 0.12 * sin(t * 13))
        fountain?.scale = [0.62, Float(max(0.01, high)), 1]
        for stone in stones { fly(stone.e, stone.dice, t) }
        for c in clouds { rise(c.e, c.start, t) }
        darken(ride)
    }

    private func start(_ ride: Ride3DRenderer) {
        if !ride.reduceMotion { ride.shake = max(ride.shake, 14) }
        guard var p = sparks.components[ParticleEmitterComponent.self] else { return }
        p.mainEmitter.birthRate = 16
        sparks.components.set(p)
    }

    /// One soft flash that is gone after 1.3 s, and the box of sparks in front of the camera.
    private func flicker(_ ride: Ride3DRenderer) {
        if let flash {
            let left = 1 - sinceStart / 1.3
            flash.isEnabled = left > 0
            if left > 0 { flash.components.set(OpacityComponent(opacity: Float(0.5 * left * left))) }
        }
        var ahead = ride.camera.orientation.act([0, 0, -1])
        ahead.y = 0
        sparks.position = ride.camera.position + ahead * 17 + [0, 7, 0]
    }

    /// A stone on its arc out of the crater: up to 7 s, then again.
    private func fly(_ e: ModelEntity, _ dice: SIMD3<Double>, _ time: Double) {
        let p = BoilingExtras.part(time * (0.16 + 0.1 * dice.y) + dice.x), t = p * 7
        let a = (dice.y - 0.5) * 1.5
        let x = sin(a) * t * 15
        let up = (44 + 22 * dice.z) * cos(a)
        let y = 290 + t * up - 8.5 * t * t
        e.position = [Float(x), Float(y), 34]
        let size = (4.4 + 6.8 * dice.z * dice.z) * (1 - 0.5 * p) * strength
        e.scale = SIMD3(repeating: Float(max(0.01, size)))
        e.components.set(OpacityComponent(opacity: Float(1 - p * p)))
    }

    /// Dark smoke that rises, drifts to the side and spreads.
    private func rise(_ e: ModelEntity, _ start: Double, _ time: Double) {
        let p = BoilingExtras.part(time * 0.06 + start)
        let x = sin(start * 50) * 20 * p + p * p * 75
        e.position = [Float(x), Float(300 + p * 400), Float(24 + start * 4)]
        e.orientation = simd_quatf(angle: Float(start * 40 + time * 0.1), axis: [0, 0, 1])
        e.scale = SIMD3(repeating: Float((60 + p * 290) * (0.4 + 0.6 * strength)))
        let shown = BoilingExtras.smooth(p / 0.08) * (1 - BoilingExtras.smooth((p - 0.5) / 0.5))
        e.components.set(OpacityComponent(opacity: Float(0.85 * shown * strength)))
    }

    /// The smoke column of RideWeather turns from white to dark. Its opacity stays RideWeather's.
    private func darken(_ ride: Ride3DRenderer) {
        guard strength - smokeShown > 0.1 || (strength == 1 && smokeShown < 1), let smoke = ride.map?.weather?.smoke else { return }
        smokeShown = strength
        let k = CGFloat(strength), c = UIColor(red: 1 - 0.6 * k, green: 1 - 0.64 * k, blue: 1 - 0.63 * k, alpha: 1)
        RideModels.forEach(smoke) { m in
            guard var model = m.model else { return }
            for i in model.materials.indices {
                guard var p = model.materials[i] as? PhysicallyBasedMaterial else { continue }
                p.baseColor.tint = c
                model.materials[i] = p
            }
            m.model = model
        }
    }
}
