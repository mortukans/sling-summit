// RideAtmosphere.swift
// Sling Summit — the sun with real shadows, ambient light, backdrop domes, distance fog, lamps, night light.
// Owner: agent 6 (docs/OWNERS.md)

import RealityKit
import UIKit

// MARK: - Model helpers

enum RideModels {
    static func forEach(_ e: Entity, _ f: (ModelEntity) -> Void) {
        if let m = e as? ModelEntity { f(m) }
        for c in e.children { forEach(c, f) }
    }

    /// Gold reads brown when a metal has nothing to reflect (fix 6): render it as a bright, non-metal gold.
    static func matteMetal(_ e: Entity) {
        forEach(e) { m in
            guard var model = m.model else { return }
            for i in model.materials.indices {
                guard var p = model.materials[i] as? PhysicallyBasedMaterial else { continue }
                p.metallic = .init(scale: 0, texture: nil)
                model.materials[i] = p
            }
            m.model = model
        }
    }

    /// Every material writes depth unless told otherwise, see-through ones too: a glow then hides the fog behind it (a clear
    /// square in the haze) and a fog shell hides the volcano. This makes the see-through parts of `e` hide nothing and,
    /// with `order`, draws them after the fog shells (10–17).
    @MainActor static func seeThrough(_ e: Entity, order: Int32?) {
        forEach(e) { m in
            guard var model = m.model else { return }
            var clear = 0
            for i in model.materials.indices {
                if var p = model.materials[i] as? PhysicallyBasedMaterial, case .transparent = p.blending {
                    p.writesDepth = false
                    model.materials[i] = p
                    clear += 1
                } else if var u = model.materials[i] as? UnlitMaterial, case .transparent = u.blending {
                    u.writesDepth = false
                    model.materials[i] = u
                    clear += 1
                }
            }
            guard clear > 0 else { return }
            m.model = model
            if let order, clear == model.materials.count { m.components.set(ModelSortGroupComponent(group: RideWeather.sortGroup, order: order)) }
        }
    }

    /// Flat cards of smoke and steam: a lit material still reflects the sky where the picture is clear, which shows the
    /// card's edges. These get their light through `tint` (linear RGB).
    @MainActor static func flatCards(_ e: Entity, tint: SIMD3<Float>) {
        forEach(e) { m in
            guard var model = m.model else { return }
            model.materials = model.materials.map { old -> any Material in
                var u = UnlitMaterial(applyPostProcessToneMap: false)
                var t: MaterialParameters.Texture?
                if let p = old as? PhysicallyBasedMaterial { t = p.baseColor.texture } else if let o = old as? UnlitMaterial {
                    t = o.color.texture
                    u.blending = o.blending
                }
                if case .opaque = u.blending { u.blending = .transparent(opacity: .init(scale: 1)) }
                u.color = .init(tint: RideLook.color(tint), texture: t)
                u.faceCulling = .none
                u.writesDepth = false
                return u
            }
            m.model = model
        }
    }

    /// The strength of a see-through model without making new materials.
    static func strength(_ e: Entity, _ o: Float) {
        if let old = e.components[OpacityComponent.self]?.opacity, abs(old - o) < 0.004 { return }
        e.components.set(OpacityComponent(opacity: o))
    }

    /// Sky, fog and effect geometry must not block the sun.
    static func noShadow(_ e: Entity) { e.components.set(DynamicLightShadowComponent(castsShadow: false)) }
}

// MARK: - Atmosphere: sun, ambient, backdrop, fog, lamps

@MainActor
final class RideAtmosphere {
    let look: RideLook
    private let view: ARView
    private let sun = DirectionalLight()
    private var heading: Double?
    private var lastTime: Double?
    private var domes: [String: (e: ModelEntity, m: UnlitMaterial)] = [:]
    private var domeOpacity: [String: Float] = [:]      // 1 = the opaque back dome
    private var shells: [(e: ModelEntity, m: UnlitMaterial)] = []
    private var aurora: [(e: ModelEntity, dist: Float, lift: Float, drift: Float)] = []
    private var lamps: [PointLight] = []
    private let pipLight = PointLight()
    private var envColor: SIMD3<Float>?
    private var envPending = false
    private static var environments: [String: Task<EnvironmentResource?, Never>] = [:]
    private static var recent: [String] = []            // the last few stay: each one costs memory on the graphics chip
    private var fogColor: SIMD3<Float>?
    private let sortGroup = RideWeather.sortGroup      // one group with the weather: rainbow and volcano draw after the fog

    /// Distance fog: transparent shells around the camera, each covering only what lies beyond its radius.
    private static let shellRadii: [Float] = [290, 260, 230, 200, 170, 140, 110, 80]
    private static let shellOpacity: [Float] = [0.7, 0.5, 0.38, 0.28, 0.2, 0.14, 0.1, 0.07]

    init(view: ARView, root: Entity, look: RideLook) {
        self.view = view
        self.look = look
        sun.shadow = DirectionalLightComponent.Shadow(maximumDistance: 55, depthBias: 0.5)   // a larger bias loses Pip's shadow while he sits on the snow
        root.addChild(sun)
        for name in look.backdropNames { if let d = Self.dome(name) { domes[name] = d; root.addChild(d.e) } }
        if let grad = Self.fogGradient() {
            for (i, r) in Self.shellRadii.enumerated() {
                guard let mesh = Self.shellMesh(radius: r) else { continue }
                var m = UnlitMaterial(applyPostProcessToneMap: false)
                m.color = .init(tint: .white, texture: VeilTexture.clamped(grad))
                m.blending = .transparent(opacity: .init(scale: Self.shellOpacity[i]))
                m.faceCulling = .none
                m.writesDepth = false               // the volcano and the rainbow behind it are drawn later
                let e = ModelEntity(mesh: mesh, materials: [m])
                e.components.set(ModelSortGroupComponent(group: sortGroup, order: Int32(10 + i)))
                RideModels.noShadow(e)
                root.addChild(e)
                shells.append((e, m))
            }
        }
        if look.dir == "aurora" { addAurora(root) }
        for _ in 0..<4 {
            let l = PointLight()
            l.isEnabled = false
            root.addChild(l)
            lamps.append(l)
        }
        // cold blue; the Lava Tube is lit warm (#FFD2A0)
        pipLight.light.color = look.dir == "boiling" ? UIColor(red: 1, green: 0.82, blue: 0.63, alpha: 1) : UIColor(red: 0.75, green: 0.9, blue: 1, alpha: 1)
        pipLight.light.attenuationRadius = 9
        root.addChild(pipLight)
        update(d: 0, heading: 0, pip: .zero, camera: .zero, yaw: 0, time: 0)
    }

    func leaveOut(_ off: Set<String>) {
        if off.contains("fog") { for s in shells { s.e.removeFromParent() } }
        if off.contains("shadow") { sun.shadow = nil }
        if off.contains("sky") { for d in domes.values { d.e.removeFromParent() } }
    }

    /// Every frame: `d` = Pip's course distance, `heading` = the course heading there, `yaw` = the camera's.
    func update(d: Double, heading h: Double, pip: SIMD3<Float>, camera: SIMD3<Float>, yaw: Double, time: Double) {
        let s = look.at(d)
        // sun: from behind the camera (the course heading, smoothed over ~0.6 s; a restart snaps), over Pip so the
        // shadow map stays sharp around him
        let dt = min(0.1, max(0, time - (lastTime ?? time)))
        lastTime = time
        let hs = heading.map { abs(remainder(h - $0, 2 * .pi)) > 0.5 ? h : $0 + remainder(h - $0, 2 * .pi) * (1 - exp(-dt / 0.6)) } ?? h
        heading = hs
        // From the chase camera Pip hides a shadow cast straight ahead of him: the sun sits lower and more to the
        // side than the keys say, and shines stronger so level snow keeps its calibrated brightness.
        let key = simd_normalize(s.from), slant = simd_normalize(s.from * [1.4, 0.75, 0.67])
        let from = simd_quatf(angle: Float(-hs), axis: [0, 1, 0]).act(slant)
        sun.look(at: pip, from: pip + from * 20, relativeTo: nil)
        let keep = 1 - s.indoor
        let sunLin = s.sun * keep * (key.y / slant.y)
        let peak = max(sunLin.x, sunLin.y, sunLin.z, 0.0001)
        sun.light.color = RideLook.color(sunLin / peak)
        sun.light.intensity = peak * 3.3 * RideLook.luxPerSun
        // ambient: image-based light in the ambient colour, its strength through the exponent
        let tint = s.ambientTint, ambPeak = s.ambientPeak * keep
        if !envPending, envColor.map({ simd_reduce_max(simd_abs($0 - tint)) > 0.03 }) ?? true {
            envPending = true
            envColor = tint
            Task { [weak self] in
                let env = await Self.environment(tint)
                guard let self else { return }
                if let env { self.view.environment.lighting.resource = env }
                self.envPending = false
            }
        }
        view.environment.lighting.intensityExponent = RideLook.ambientExponent + log2(ambPeak)
        updateFog(s.fog, opacity: s.shellOpacity(Self.shellRadii) ?? Self.shellOpacity)
        updateDomes(s, camera: camera)
        updateAurora(camera: camera, yaw: yaw, time: time)
        updateLamps(s, d: d, pip: pip, heading: hs)
    }

    private func updateFog(_ fog: SIMD3<Float>, opacity: [Float]) {
        let recolour = fogColor.map({ simd_reduce_max(simd_abs($0 - fog)) > 0.006 }) ?? true      // each repaint makes 8 new materials
        if look.own != nil {                                    // levels 6 and up: the fog also gets thicker and thinner
            for i in shells.indices {
                shells[i].e.isEnabled = opacity[i] > 0.004
                RideModels.strength(shells[i].e, opacity[i])
            }
        }
        guard recolour else { return }
        fogColor = fog
        let c = RideLook.color(fog)
        view.environment.background = .color(c)
        for i in shells.indices {
            shells[i].m.color = .init(tint: c, texture: shells[i].m.color.texture)
            shells[i].m.blending = .transparent(opacity: .init(scale: look.own != nil ? 1 : opacity[i]))
            shells[i].e.model?.materials = [shells[i].m]
        }
    }

    private func updateDomes(_ s: LookSample, camera: SIMD3<Float>) {
        for (name, d) in domes {
            let a = name == s.backdrops.0 && s.mix < 0.999, b = name == s.backdrops.1 && name != s.backdrops.0 && s.mix > 0.001
            d.e.isEnabled = a || b
            guard a || b else { continue }
            d.e.position = camera                       // follows the camera, never turns
            let opacity: Float = b ? s.mix : 1
            guard abs((domeOpacity[name] ?? -1) - opacity) > 0.004 else { continue }
            domeOpacity[name] = opacity
            // the blended dome sits just inside the other one and draws after it
            d.e.scale = SIMD3(repeating: b ? 0.98 : 1)
            var m = d.m
            if b {
                m.blending = .transparent(opacity: .init(scale: opacity))
                m.writesDepth = false
                d.e.components.set(ModelSortGroupComponent(group: sortGroup, order: 0))
            } else {
                d.e.components.remove(ModelSortGroupComponent.self)
            }
            d.e.model?.materials = [m]
        }
        for sh in shells { sh.e.position = camera }
    }

    /// Crystal Observatory keeps its moving aurora, at about 40 %, in front of the backdrop.
    private func addAurora(_ root: Entity) {
        let dir = "worlds/world3/textures"
        for (i, name) in ["tex_world3_aurora_1", "tex_world3_aurora_2"].enumerated() {
            guard let t = Art3D.shared.texture(dir, name) else { continue }
            let dist: Float = 280 - Float(i) * 16
            var m = UnlitMaterial(applyPostProcessToneMap: false)
            m.color = .init(tint: .white, texture: .init(t))
            m.blending = .transparent(opacity: .init(scale: 0.4))
            m.writesDepth = false
            m.faceCulling = .none
            let e = ModelEntity(mesh: .generatePlane(width: dist * 1.4, height: dist * 0.35), materials: [m])
            e.components.set(ModelSortGroupComponent(group: sortGroup, order: Int32(1 + i)))
            RideModels.noShadow(e)
            root.addChild(e)
            aurora.append((e, dist, 0.38 + Float(i) * 0.05, i == 0 ? 18 : -26))
        }
    }

    private func updateAurora(camera: SIMD3<Float>, yaw: Double, time: Double) {
        guard !aurora.isEmpty else { return }
        let q = simd_quatf(angle: Float(yaw), axis: [0, 1, 0])
        for a in aurora {
            let h = a.dist * 0.35
            let side = a.drift * a.dist / 700 * Float(sin(time * 0.05))
            a.e.position = camera + q.act([side, a.dist * (a.lift - 0.075) + h / 2, -a.dist])
            a.e.orientation = q
        }
    }

    /// The nearest 4 lamps light up indoors and at night; Pip carries a soft light at night and in the cave.
    private func updateLamps(_ s: LookSample, d: Double, pip: SIMD3<Float>, heading: Double) {
        let on = max(min(1, s.indoor * 4), s.night)
        let near = on > 0.01 ? look.lamps.filter { abs($0.d - d) < 45 }.sorted { abs($0.d - d) < abs($1.d - d) }.prefix(lamps.count) : []
        for (i, l) in lamps.enumerated() {
            guard i < near.count, near[i].p.count == 3 else { l.isEnabled = false; continue }
            let lamp = near[i]
            let c = lamp.color ?? [2.2, 1.5, 0.7]
            let peak = max(c.max() ?? 1, 0.01)
            l.isEnabled = true
            l.position = [lamp.p[0], lamp.p[1], lamp.p[2]]
            l.light.color = UIColor(red: CGFloat(c[0] / peak), green: CGFloat(c[1] / peak), blue: CGFloat(c[2] / peak), alpha: 1)
            l.light.intensity = 5000 * peak * on
            l.light.attenuationRadius = lamp.r ?? 14
        }
        let glow = max(s.night * 0.6, s.cave)
        pipLight.isEnabled = glow > 0.01
        pipLight.light.intensity = 9000 * glow
        pipLight.position = pip + simd_quatf(angle: Float(-heading), axis: [0, 1, 0]).act([0, 2.4, 2.2])
    }

    // MARK: building blocks

    /// `<name>/backdrop_<name>.usdz` (a 300 m shell) with its `.jpg` on an unlit material that skips tone mapping,
    /// so the sky keeps the designer's colours and fades into the fog colour below the horizon.
    private static func dome(_ name: String) -> (e: ModelEntity, m: UnlitMaterial)? {
        let dir = "Art3D/\(name)"
        guard let u = Bundle.main.url(forResource: "backdrop_\(name)", withExtension: "usdz", subdirectory: dir),
              let root = try? Entity.load(contentsOf: u) else { return nil }
        var mesh: MeshResource?
        RideModels.forEach(root) { if mesh == nil { mesh = $0.model?.mesh } }
        guard let mesh, let t = Bundle.main.url(forResource: "backdrop_\(name)", withExtension: "jpg", subdirectory: dir)
            .flatMap({ try? TextureResource.load(contentsOf: $0, withName: nil, options: .init(semantic: .color, mipmapsMode: .none)) }) else { return nil }
        var m = UnlitMaterial(applyPostProcessToneMap: false)
        m.color = .init(tint: .white, texture: VeilTexture.clamped(t, aroundU: true))
        m.faceCulling = .none
        let e = ModelEntity(mesh: mesh, materials: [m])
        RideModels.noShadow(e)
        return (e, m)
    }

    /// Builds the light map of one map's opening look (the loading screen asks for it), so a ride starts in its own light
    /// instead of RealityKit's default. Only this one: making a light map is heavy work for the graphics chip.
    static func prepare(map dir: String) {
        let tint = RideLook(dir: dir, still: true).at(0).ambientTint
        Task { _ = await environment(tint) }
    }

    /// The light of this place is in the scene (RideView waits for it before it shows the ride).
    var lit: Bool { !envPending }

    /// Image-based light: the ambient colour from above, a little darker from below. One per colour; the last four are kept.
    static func environment(_ exact: SIMD3<Float>) async -> EnvironmentResource? {
        // steps of 1/32: neighbouring colours share one light map
        let tint = (exact * 32).rounded(.toNearestOrAwayFromZero) / 32
        let key = "\(Int(tint.x * 128))-\(Int(tint.y * 128))-\(Int(tint.z * 128))"
        recent.removeAll { $0 == key }
        recent.append(key)
        if let t = environments[key] { return await t.value }
        let t = Task { await makeEnvironment(tint) }
        environments[key] = t
        while recent.count > 4 { environments[recent.removeFirst()] = nil }
        return await t.value
    }

    private static func makeEnvironment(_ tint: SIMD3<Float>) async -> EnvironmentResource? {
        let w = 64, h = 32
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        for y in 0..<h {
            let below = Float(min(1, max(0, Double(h / 2 + 2 - y) / 4)))
            ctx.setFillColor(RideLook.color(tint * (1 - 0.35 * below)).cgColor)
            ctx.fill(CGRect(x: 0, y: y, width: w, height: 1))     // CGContext rows run bottom-up
        }
        guard let img = ctx.makeImage() else { return nil }
        return try? await EnvironmentResource(equirectangular: img)
    }

    /// The part of the fog texture the shells use. Its first and last rows are never touched.
    private static let fogV: (clear: Float, full: Float) = (0.04, 0.96)

    /// White everywhere, opaque below the horizon, fading out by 14° above it.
    /// Build 14's grey wall came from here: at v = 1 the repeating sampler mixed the opaque edge with the invisible
    /// one, whose colour was black, so everything lower than 2° under the horizon turned darker by a straight line.
    private static func fogGradient() -> TextureResource? {
        VeilTexture.make(width: 4, height: 128) { _, v in (v - fogV.clear) / (fogV.full - fogV.clear) }
    }

    /// A band of a sphere from straight down to 14° above the horizon; v carries the fog strength.
    private static func shellMesh(radius: Float) -> MeshResource? {
        let lats: [Float] = [-90, -55, -30, -15, -6, -2, 0, 2, 4, 7, 10, 14]
        let segs = 32
        var pos: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = [], idx: [UInt32] = []
        for lat in lats {
            let a = lat * .pi / 180
            let k = lat <= -2 ? Float(1) : max(0, 1 - (lat + 2) / 16)
            let ease: Float = k * k * (3 - 2 * k)
            let v: Float = fogV.clear + (fogV.full - fogV.clear) * ease
            for j in 0...segs {
                let b = Float(j) / Float(segs) * 2 * .pi
                pos.append([radius * cos(a) * sin(b), radius * sin(a), radius * cos(a) * cos(b)])
                uv.append([0.5, v])
            }
        }
        let row = UInt32(segs + 1)
        for r in 0..<UInt32(lats.count - 1) {
            for j in 0..<UInt32(segs) {
                let a = r * row + j, b = a + 1, c = a + row, d = c + 1
                idx += [a, c, b, b, c, d]
            }
        }
        var desc = MeshDescriptor(name: "fogShell")
        desc.positions = MeshBuffers.Positions(pos)
        desc.normals = MeshBuffers.Normals(pos.map { -simd_normalize($0) })
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uv)
        desc.primitives = .triangles(idx)
        return try? MeshResource.generate(from: [desc])
    }
}
