// RideWeather.swift
// Sling Summit — sky, lamps and weather of the maps with their own looks.json (levels 6 and up): cloud sea (Clockwork),
// volcano, smoke and ash (Boiling), driving snow, light shafts and rainbow (Storm). Sun, ambient light and fog shells are
// RideAtmosphere's; this file only adds what those maps have on top. MapStreamer creates it and calls it once per frame.
// Owner: agent 11 (docs/OWNERS.md)

import RealityKit
import UIKit
import Metal

@MainActor
final class RideWeather {
    /// Draw order for see-through things in the distance. RideAtmosphere's fog shells use orders 10–17: with one shared
    /// group, the volcano and the rainbow (20 and up) are drawn after the fog instead of vanishing in it.
    static let sortGroup = ModelSortGroup(depthPass: nil)

    /// The volcano on the horizon (boiling only), for Maps/Boiling: it follows the camera, its size is set here.
    private(set) var volcano: Entity?
    /// Its smoke column, a child of the volcano.
    private(set) var smoke: Entity?

    private let dir: String
    private let look: RideLook
    private let own: MapLooks
    private let root = Entity()
    private weak var camera: PerspectiveCamera?
    private let calm = UIAccessibility.isReduceMotionEnabled
    private var lastTime = CACurrentMediaTime()
    private var clock = 0.0

    /// Everything in the far distance sits inside this radius; the camera must see that far.
    private static let skyRadius: Float = 3800, farPlane: Float = 4200

    init(dir: String, look: RideLook, own: MapLooks, parent: Entity, textures: SharedTextures) {
        self.dir = dir
        self.look = look
        self.own = own
        parent.addChild(root)
        camera = parent.children.lazy.compactMap { $0 as? PerspectiveCamera }.first
        camera?.camera.far = Self.farPlane
        setupSky()
        setupLamps()
        if uses("cloud") { setupClouds(textures) }
        if own.volcano != nil { setupVolcano(textures) }
        if uses("rainbow") { setupRainbow(textures) }
        if uses("shafts") { setupShafts() }
        if !calm {
            if uses("snowfall") { setupFall(ash: false) }
            if uses("ash") { setupFall(ash: true) }
        }
    }

    /// Once per frame, after the camera has moved.
    func update(pipD: Double) {
        guard let s = look.skyAt(pipD) else { return }
        let now = CACurrentMediaTime(), dt = min(0.1, max(0, now - lastTime))
        lastTime = now
        if !calm { clock += dt }
        let eye = camera?.position ?? .zero
        updateSky(s, eye: eye)
        updateLamps(pipD, dt: Float(dt))
        updateClouds(s, d: pipD, eye: eye)
        updateVolcano(s, d: pipD, eye: eye)
        updateRainbow(s)
        updateShafts(s, eye: eye)
        updateFall(s, eye: eye)
    }

    // MARK: helpers

    private func uses(_ name: String) -> Bool { own.keys.contains { ($0.extra?[name] ?? 0) != 0 } }

    /// A model from the map's `objects/`, with the map's shared textures.
    private func object(_ name: String, _ textures: SharedTextures) -> Entity? {
        guard let u = Bundle.main.url(forResource: name, withExtension: "usdz", subdirectory: "Art3D/\(dir)/objects"),
              let e = try? Entity.load(contentsOf: u) else { return nil }
        textures.share(e, dir: dir)
        RideModels.forEach(e) { RideModels.noShadow($0) }
        return e
    }

    private static func smooth(_ x: Float) -> Float { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }

    /// White, with `alpha(across, up)` as opacity (both 0…1; up = 1 is the top of the picture).
    private static func alphaTexture(_ w: Int, _ h: Int, _ alpha: (Float, Float) -> Float) -> TextureResource? {
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        for y in 0..<h {
            for x in 0..<w {
                let a = alpha((Float(x) + 0.5) / Float(w), (Float(y) + 0.5) / Float(h))      // CGContext rows run bottom-up
                ctx.setFillColor(UIColor(white: 1, alpha: CGFloat(min(1, max(0, a)))).cgColor)
                ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        return ctx.makeImage().flatMap { try? TextureResource.generate(from: $0, options: .init(semantic: .color)) }
    }

    // MARK: sky

    private struct Layer { let e: ModelEntity; var m: UnlitMaterial; var shown: SIMD4<Float>? }
    private var pictures: [String: Layer] = [:]     // one dome per skyImage
    private var base: Layer?                        // plain horizon colour (maps without a picture)
    private var gradient: Layer?                    // sky colour, fading out towards the horizon
    private var veil: Layer?                        // thick fog hides the picture

    /// Where a picture's left edge points: turned right from straight downhill (−Z), as a share of the full circle.
    private static let turn: [String: Float] = ["clockwork": 0.288]       // its sun is painted at u = 0.62

    private func setupSky() {
        let names = Set(own.keys.compactMap(\.skyImage))
        let mesh = Self.skyMesh(turn: Self.turn[dir] ?? 0)
        guard let mesh else { return }
        func layer(_ t: TextureResource?, radius: Float, order: Int32?) -> Layer {
            var m = UnlitMaterial(applyPostProcessToneMap: false)
            if let t {
                let d = MTLSamplerDescriptor()
                d.sAddressMode = .repeat; d.tAddressMode = .clampToEdge
                d.minFilter = .linear; d.magFilter = .linear
                m.color = .init(tint: .white, texture: .init(t, sampler: .init(d)))
            }
            m.faceCulling = .none
            let e = ModelEntity(mesh: mesh, materials: [m])
            e.scale = SIMD3(repeating: radius)
            if let order { e.components.set(ModelSortGroupComponent(group: Self.sortGroup, order: order)) }
            RideModels.noShadow(e)
            root.addChild(e)
            return Layer(e: e, m: m, shown: nil)
        }
        for n in names {
            let f = n as NSString
            guard let u = Bundle.main.url(forResource: f.deletingPathExtension, withExtension: f.pathExtension, subdirectory: "Art3D/\(dir)/textures"),
                  let t = try? TextureResource.load(contentsOf: u, withName: nil, options: .init(semantic: .color, mipmapsMode: .none)) else { continue }
            pictures[n] = layer(t, radius: Self.skyRadius, order: nil)
        }
        if pictures.isEmpty {
            base = layer(nil, radius: Self.skyRadius, order: nil)
            let g = Self.alphaTexture(4, 128) { _, v in pow(max(0, sin((v - 0.5) * .pi)), 0.55) }
            if g != nil { gradient = layer(g, radius: Self.skyRadius * 0.99, order: 2) }
        } else {
            veil = layer(nil, radius: Self.skyRadius * 0.97, order: 3)
        }
    }

    private func updateSky(_ s: SkySample, eye: SIMD3<Float>) {
        for (name, l) in pictures {
            // the second picture fades in over the first; the first stays whole behind it
            let first = name == s.images.0, second = name == s.images.1 && !first && s.mix > 0.002
            var l = l
            paint(&l, [1, 1, 1], opacity: second ? s.mix : first ? 1 : 0, eye: eye)
            l.e.scale = SIMD3(repeating: Self.skyRadius * (second ? 0.98 : 1))
            if second != l.e.components.has(ModelSortGroupComponent.self) {        // over the first picture, under the fog
                if second { l.e.components.set(ModelSortGroupComponent(group: Self.sortGroup, order: 1)) } else { l.e.components.remove(ModelSortGroupComponent.self) }
            }
            pictures[name] = l
        }
        if var l = base { paint(&l, s.horizon, opacity: 1, eye: eye); base = l }
        if var l = gradient { paint(&l, s.top, opacity: 0.999, eye: eye); gradient = l }
        if var l = veil { paint(&l, s.fog, opacity: 0.92 * Self.smooth((290 - s.fogEnd) / 160), eye: eye); veil = l }
    }

    /// Colour and opacity of a sky layer; 1 = opaque, 0 = hidden.
    private func paint(_ l: inout Layer, _ c: SIMD3<Float>, opacity: Float, eye: SIMD3<Float>) {
        l.e.isEnabled = opacity > 0.002
        guard l.e.isEnabled else { return }
        l.e.position = eye
        let solid = opacity >= 1
        if solid { l.e.components.remove(OpacityComponent.self) } else { RideModels.strength(l.e, opacity) }
        let new = SIMD4<Float>(c, solid ? 1 : 0)                // a new material only for a new colour
        if let old = l.shown, simd_reduce_max(simd_abs(old - new)) < 0.008 { return }
        l.shown = new
        l.m.color = .init(tint: RideLook.color(c), texture: l.m.color.texture)
        l.m.blending = solid ? .opaque : .transparent(opacity: .init(scale: 1))
        l.m.writesDepth = solid
        l.e.model?.materials = [l.m]
    }

    /// A sphere of radius 1 seen from inside, for equirectangular pictures: the left edge is `turn` away from downhill,
    /// u grows to the right, v = 1 is straight up. v stays inside 0…1, so nothing bleeds in from the other edge.
    private static func skyMesh(turn: Float) -> MeshResource? {
        let rows = 24, segs = 48
        var pos: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = [], idx: [UInt32] = []
        for r in 0...rows {
            let v = Float(r) / Float(rows), lat = (v - 0.5) * .pi
            for j in 0...segs {
                let u = Float(j) / Float(segs), a = u * 2 * .pi
                pos.append([cos(lat) * sin(a), sin(lat), -cos(lat) * cos(a)])
                uv.append([u + turn, min(0.998, max(0.002, v))])
            }
        }
        let row = UInt32(segs + 1)
        for r in 0..<UInt32(rows) {
            for j in 0..<UInt32(segs) {
                let a = r * row + j, b = a + 1, c = a + row, d = c + 1
                idx += [a, b, c, b, d, c]
            }
        }
        var desc = MeshDescriptor(name: "sky")
        desc.positions = MeshBuffers.Positions(pos)
        desc.normals = MeshBuffers.Normals(pos.map { -$0 })
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uv)
        desc.primitives = .triangles(idx)
        return try? MeshResource.generate(from: [desc])
    }

    // MARK: lamps

    private struct Slot { let light: PointLight; var lamp: Int?; var level: Float }
    private var slots: [Slot] = []

    private func setupLamps() {
        guard !look.mapLamps.isEmpty else { return }
        for _ in 0..<4 {
            let l = PointLight()
            l.isEnabled = false
            root.addChild(l)
            slots.append(Slot(light: l, lamp: nil, level: 0))
        }
    }

    /// The nearest 4 lamps, a little ahead of Pip rather than behind him. A light fades out before it moves to another lamp.
    private func updateLamps(_ d: Double, dt: Float) {
        guard !slots.isEmpty else { return }
        let lamps = look.mapLamps
        let near = Array(lamps.indices.filter { lamps[$0].d > d - 10 && lamps[$0].d < d + 60 }
            .sorted { abs(lamps[$0].d - d - 6) < abs(lamps[$1].d - d - 6) }.prefix(slots.count))
        for i in slots.indices {
            if let l = slots[i].lamp, near.contains(l) {
                slots[i].level = min(1, slots[i].level + dt * 4)
            } else {
                slots[i].level = max(0, slots[i].level - dt * 4)
                if slots[i].level == 0 {
                    let taken = slots.compactMap(\.lamp)
                    slots[i].lamp = near.first { !taken.contains($0) }
                    if let l = slots[i].lamp {
                        let p = lamps[l]
                        slots[i].light.position = [p.pos[0], p.pos[1], p.pos[2]]
                        slots[i].light.light.color = RideLook.color(RideLook.linear(p.color))
                        slots[i].light.light.attenuationRadius = p.reach
                    }
                }
            }
            let on = slots[i].lamp != nil && slots[i].level > 0
            slots[i].light.isEnabled = on
            // the same strength as the lamps of levels 1–5 (5000 × their colour peak 2.2)
            if on, let l = slots[i].lamp { slots[i].light.light.intensity = 11000 * lamps[l].intensity * slots[i].level }
        }
    }

    // MARK: cloud sea (clockwork)

    private var sea: ModelEntity?
    private var puffs: [(e: Entity, x: Float, z: Float, y: Float, size: Float)] = []
    private var seaMiddle = SIMD3<Float>.zero

    private func setupClouds(_ textures: SharedTextures) {
        if let e = object("cloudSea", textures) {
            RideModels.forEach(e) { if sea == nil, $0.model != nil { sea = $0 } }
            // It lies still in the world, twice as wide, under the middle of the course. Following the camera would need its
            // picture moved back in every frame, and that makes a new material each time.
            if let id = CourseV2.maps.first(where: { $0.dir == dir })?.levelId, let c = CourseV2.forLevel(id) {
                seaMiddle = (c.world(0, 0, 0) + c.world(c.length, 0, 0)) / 2
            }
            if let sea, var p = sea.model?.materials.first as? PhysicallyBasedMaterial {
                p.textureCoordinateTransform.scale = [2, 2]
                sea.model?.materials = [p]
                sea.setScale([2, 1, 2], relativeTo: nil)
            }
            root.addChild(e)
        }
        guard let puff = object("cloudPuff", textures) else { return }
        for n in 0..<36 {
            let e = puff.clone(recursive: true)
            let a = Float(n) * 2.399, r = 70 + 630 * (Float(n) / 36).squareRoot()
            e.orientation = simd_quatf(angle: a, axis: [0, 1, 0])
            root.addChild(e)
            puffs.append((e, cos(a) * r, sin(a) * r, Float(n * 53 % 7) - 6, 15 + Float(n * 37 % 19)))
        }
    }

    private func updateClouds(_ s: SkySample, d: Double, eye: SIMD3<Float>) {
        guard sea != nil || !puffs.isEmpty, let under = s.extra["cloud"] else { return }
        let y = height(d) + under
        let drift = Float(clock) * 1.5
        sea?.setPosition([seaMiddle.x + drift, y, seaMiddle.z], relativeTo: nil)
        // puffs stand still in the world; whoever falls behind comes back in front
        let span: Float = 1400
        for p in puffs {
            let dx = remainder(p.x + drift - eye.x, span), dz = remainder(p.z - eye.z, span)
            let near = (dx * dx + dz * dz).squareRoot(), edge = max(abs(dx), abs(dz))
            let k = min(1, max(0, (near - 60) / 60)) * min(1, max(0, (span / 2 - edge) / 100))
            p.e.isEnabled = k > 0.01
            p.e.position = [eye.x + dx, y + p.y, eye.z + dz]
            p.e.scale = SIMD3(repeating: p.size * k)
        }
    }

    /// The map's reference height at `d` (`refY` in looks.json).
    private func height(_ d: Double) -> Float {
        guard let r = own.refY, r.y.count > 1 else { return 0 }
        let f = min(Double(r.y.count) - 1.001, max(0, d / r.step)), i = Int(f)
        return Float(r.y[i] + (r.y[i + 1] - r.y[i]) * (f - Double(i)))
    }

    // MARK: volcano and smoke (boiling)

    private var haze: Float = -1, plume: Float = -1
    /// 0 = white steam … 1 = the dark smoke of the eruption (set by Maps/Boiling).
    var smokeDark: Float = 0
    private var smokeTint = SIMD3<Float>(repeating: -1)

    private func setupVolcano(_ textures: SharedTextures) {
        guard let e = object("obj_volcano", textures) else { return }
        sort(e, order: 20)
        root.addChild(e)
        volcano = e
        if let c = object("obj_smokeColumn", textures) {
            sort(c, order: 21)
            RideModels.flatCards(c, tint: [0.9, 0.9, 0.9])
            c.position = [0, 296, 20]            // the crater
            e.addChild(c)
            smoke = c
        }
        setupHaze()
    }

    /// The foot of the mountain disappears in the haze, as everything else on the horizon does: a band of fog in front of it.
    private var hazeBand: Layer?

    private func setupHaze() {
        let low: Float = -14, high: Float = 4.5, radius: Float = 560, segs = 48
        guard let t = Self.alphaTexture(4, 64, { _, v in 1 - Self.smooth((low + v * (high - low) - 0.5) / (high - 0.5)) }) else { return }
        var pos: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = [], idx: [UInt32] = []
        for (v, lat) in [(Float(0.01), low * .pi / 180), (0.99, high * .pi / 180)] {
            for j in 0...segs {
                let a = Float(j) / Float(segs) * 2 * .pi
                pos.append([radius * sin(a), radius * tan(lat), -radius * cos(a)])
                uv.append([0.5, v])
            }
        }
        for j in 0..<UInt32(segs) {
            let a = j, b = j + 1, c = j + UInt32(segs) + 1, d = c + 1
            idx += [a, b, c, b, d, c]
        }
        var desc = MeshDescriptor(name: "haze")
        desc.positions = MeshBuffers.Positions(pos)
        desc.normals = MeshBuffers.Normals(pos.map { -simd_normalize($0) })
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uv)
        desc.primitives = .triangles(idx)
        guard let mesh = try? MeshResource.generate(from: [desc]) else { return }
        var m = UnlitMaterial(applyPostProcessToneMap: false)
        m.color = .init(tint: .white, texture: .init(t))
        m.faceCulling = .none
        let e = ModelEntity(mesh: mesh, materials: [m])
        e.components.set(ModelSortGroupComponent(group: Self.sortGroup, order: 28))      // after mountain, smoke and eruption (19–26)
        RideModels.noShadow(e)
        root.addChild(e)
        hazeBand = Layer(e: e, m: m, shown: nil)
    }

    private func updateVolcano(_ s: SkySample, d: Double, eye: SIMD3<Float>) {
        guard let volcano, let v = own.volcano, v.scale.count == 2 else { return }
        volcano.isEnabled = s.fogEnd > 140               // not from inside the Lava Tube
        if var h = hazeBand { paint(&h, s.fog, opacity: volcano.isEnabled ? 0.97 : 0, eye: eye); hazeBand = h }
        guard volcano.isEnabled else { return }
        let grow = Self.smooth(Float(d / 2300))
        volcano.position = eye + [Float(sin(v.bearing) * v.distance), -48, Float(-cos(v.bearing) * v.distance)]
        volcano.scale = SIMD3(repeating: Float(v.scale[0]) + Float(v.scale[1] - v.scale[0]) * grow)
        // how much of the haze in front of it is left; it clears as the smoke grows
        let k = s.extra["smoke"] ?? 0, clear = 0.58 + 0.2 * k
        if abs(clear - haze) > 0.005 { haze = clear; fade(volcano, clear, except: smoke) }
        if let smoke {
            smoke.scale = SIMD3(repeating: 0.45 + 0.9 * k)
            smoke.orientation = simd_quatf(angle: 0.03 * Float(sin(clock * 0.2)), axis: [0, 0, 1])
            let o = 0.55 + 0.4 * k
            // the light at this place, dimmed and browned as the volcano erupts
            let l = look.at(d), sum: SIMD3<Float> = l.ambient * 0.75 + l.sun * 0.3
            let light = simd_min(sum, SIMD3<Float>(repeating: 0.95))
            let shade = simd_mix(SIMD3<Float>(repeating: 1), SIMD3<Float>(0.13, 0.105, 0.11), SIMD3<Float>(repeating: smokeDark))
            let tint: SIMD3<Float> = light * shade
            if simd_reduce_max(simd_abs(tint - smokeTint)) > 0.01 { smokeTint = tint; RideModels.flatCards(smoke, tint: tint); plume = -1 }
            if abs(o - plume) > 0.005 { plume = o; fade(smoke, o) }
        }
    }

    // MARK: rainbow (stormridge)

    private var rainbow: Entity?
    private var bow: Float = -1

    private struct Placements: Decodable {
        struct Item: Decodable { let kind: String; let pos: [Float]; let yaw: Float; let scale: Float }
        let placements: [Item]
    }

    /// Placed where objects.json says; everything else in that file belongs to Maps/Storm.
    private func setupRainbow(_ textures: SharedTextures) {
        guard let u = Bundle.main.url(forResource: "objects", withExtension: "json", subdirectory: "Art3D/\(dir)/objects"),
              let data = try? Data(contentsOf: u), let list = try? JSONDecoder().decode(Placements.self, from: data),
              let at = list.placements.first(where: { $0.kind == "rainbow" }), at.pos.count == 3,
              let e = object("rainbow", textures) else { return }
        RideModels.forEach(e) { m in
            guard var model = m.model else { return }
            model.materials = model.materials.map { old -> any Material in
                var u = UnlitMaterial(applyPostProcessToneMap: false)
                if let t = (old as? PhysicallyBasedMaterial)?.baseColor.texture { u.color = .init(tint: .white, texture: t) }
                u.faceCulling = .none
                u.writesDepth = false
                return u
            }
            m.model = model
        }
        sort(e, order: 22)
        e.position = [at.pos[0], at.pos[1], at.pos[2]]
        e.orientation = simd_quatf(angle: at.yaw, axis: [0, 1, 0])
        e.scale = SIMD3(repeating: at.scale)
        e.isEnabled = false
        root.addChild(e)
        rainbow = e
    }

    private func updateRainbow(_ s: SkySample) {
        guard let rainbow else { return }
        let o = 0.55 * (s.extra["rainbow"] ?? 0)
        rainbow.isEnabled = o > 0.01
        if rainbow.isEnabled, abs(o - bow) > 0.005 { bow = o; fade(rainbow, o) }
    }

    // MARK: light shafts (stormridge)

    private var shafts: [(e: ModelEntity, azimuth: Float, tilt: Float)] = []
    private var shaftMaterial = UnlitMaterial()
    private var shaftGlow: Float = -1

    private func setupShafts() {
        let t = Self.alphaTexture(32, 64) { x, y in
            let side = sin(x * .pi)
            return side * side * Self.smooth(y * 3) * Self.smooth((1 - y) * 4)
        }
        guard let t else { return }
        shaftMaterial = UnlitMaterial(applyPostProcessToneMap: false)
        shaftMaterial.color = .init(tint: RideLook.color([0.62, 0.74, 0.92]), texture: .init(t))
        shaftMaterial.faceCulling = .none
        shaftMaterial.writesDepth = false
        for (i, a) in [Float(-0.62), -0.24, 0.2, 0.66].enumerated() {
            let e = ModelEntity(mesh: .generatePlane(width: 13 + Float(i % 3) * 5, height: 120), materials: [shaftMaterial])
            RideModels.noShadow(e)
            sort(e, order: Int32(30 + i))
            root.addChild(e)
            shafts.append((e, a, 0.35 + Float(i % 2) * 0.1))
        }
    }

    /// They hang 75 m away (in front of the fog), always in the same direction of the world.
    private func updateShafts(_ s: SkySample, eye: SIMD3<Float>) {
        guard !shafts.isEmpty else { return }
        let o = 0.2 * (s.extra["shafts"] ?? 0)
        if abs(o - shaftGlow) > 0.004 {
            shaftGlow = o
            shaftMaterial.blending = .transparent(opacity: .init(scale: o))
            for f in shafts { f.e.model?.materials = [shaftMaterial] }
        }
        for f in shafts {
            f.e.isEnabled = o > 0.005
            f.e.position = eye + [75 * sin(f.azimuth), 34, -75 * cos(f.azimuth)]
            f.e.orientation = simd_quatf(angle: -f.azimuth, axis: [0, 1, 0]) * simd_quatf(angle: f.tilt, axis: [0, 0, 1])
        }
    }

    // MARK: falling snow and ash

    private var falls: [(e: Entity, name: String, most: Float)] = []

    private func setupFall(ash: Bool) {
        var p = ParticleEmitterComponent()
        p.emitterShape = .box
        p.emitterShapeSize = [30, 0.2, 46]
        p.birthLocation = .volume
        p.birthDirection = .world
        p.emissionDirection = ash ? [0.1, -1, 0] : [0.35, -1, 0.15]
        p.speed = ash ? 1.2 : 4.5
        p.speedVariation = ash ? 0.5 : 1.5
        p.mainEmitter.birthRate = 0
        p.mainEmitter.lifeSpan = ash ? 6 : 3
        p.mainEmitter.size = ash ? 0.05 : 0.07
        p.mainEmitter.sizeVariation = 0.03
        p.mainEmitter.acceleration = ash ? [0.1, -0.2, 0] : [0.8, -1.2, 0]
        p.mainEmitter.color = .constant(.single(ash ? UIColor(white: 0.22, alpha: 0.9) : UIColor(white: 1, alpha: 0.9)))
        p.mainEmitter.opacityCurve = .gradualFadeInOut
        if let t = Art3D.shared.texture("effects", "fx_snow_mid") { p.mainEmitter.image = t }
        let e = Entity()
        e.components.set(p)
        root.addChild(e)
        falls.append((e, ash ? "ash" : "snowfall", ash ? 150 : 380))
    }

    private func updateFall(_ s: SkySample, eye: SIMD3<Float>) {
        guard !falls.isEmpty else { return }
        // a box above and ahead of the camera, turned with it
        var ahead = camera?.orientation.act([0, 0, -1]) ?? [0, 0, -1]
        ahead.y = 0
        let q = simd_quatf(angle: atan2(-ahead.x, -ahead.z), axis: [0, 1, 0])
        for f in falls {
            f.e.position = eye + q.act([0, 9, -20])
            f.e.orientation = q
            let rate = f.most * (s.extra[f.name] ?? 0)
            f.e.isEnabled = rate > 0            // or old flakes follow Pip into the sun
            guard var p = f.e.components[ParticleEmitterComponent.self], abs(p.mainEmitter.birthRate - rate) > 2 || (rate == 0 && p.mainEmitter.birthRate > 0) else { continue }
            p.mainEmitter.birthRate = rate
            f.e.components.set(p)
        }
    }

    // MARK: see-through models

    private func sort(_ e: Entity, order: Int32) {
        RideModels.forEach(e) { $0.components.set(ModelSortGroupComponent(group: Self.sortGroup, order: order)) }
    }

    /// Sets the opacity of a whole model and keeps an opacity picture if its material has one.
    private func fade(_ e: Entity, _ opacity: Float, except skip: Entity? = nil) {
        if let skip, e === skip { return }
        if let m = e as? ModelEntity, var model = m.model {
            for i in model.materials.indices {
                if var p = model.materials[i] as? PhysicallyBasedMaterial {
                    if case .transparent(var o) = p.blending { o.scale = opacity; p.blending = .transparent(opacity: o) } else {
                        p.blending = .transparent(opacity: .init(scale: opacity))
                    }
                    model.materials[i] = p
                } else if var u = model.materials[i] as? UnlitMaterial {
                    u.blending = .transparent(opacity: .init(scale: opacity))
                    model.materials[i] = u
                }
            }
            m.model = model
        }
        for c in e.children { fade(c, opacity, except: skip) }
    }
}
