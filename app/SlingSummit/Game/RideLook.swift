// RideLook.swift
// Sling Summit — how the 3D ride looks (designer build 12: TASKS fixes 1–3, 6, 7; MAPS step 2 and Performance).
//   RideLook        light, fog and sky along a map: `Art3D/looks.json` keys, or one fixed look per map
//   RideAtmosphere  the sun with real shadows, ambient light, backdrop domes, distance fog, lamps, Pip's night light
//   MapStreamer     loads only the map chunks near Pip, with one shared copy of each texture, and the start apron
// Ride3D owns one of each and calls `update` every frame.

import RealityKit
import UIKit

// MARK: - Look data

/// One key of `looks.json`. `sun` and `ambient` are relative: 3.3 / 0.6 is Frostfield Summit's calibrated light.
struct LookKey: Decodable {
    let d: Double
    let backdrops: [String]
    let mix: Float
    let sun: Float
    let sunColor: String
    let ambient: Float
    let ambientColor: String
    let fog: String
    let from: [Float]
}

/// The look at one point of a ride. Colours are linear RGB.
struct LookSample {
    var backdrops: (String, String)
    var mix: Float
    var sun: SIMD3<Float>          // sun colour × relative strength
    var ambient: SIMD3<Float>      // ambient colour × relative strength
    var fog: SIMD3<Float>
    var from: SIMD3<Float>         // where the sun sits, track frame: +X right, +Y up, +Z behind
    var indoor: Float = 0          // 0 outside … 1 deep in a tunnel / hollow (MAPS step 2)
    var cave: Float = 0            // Aurora's crystal cave: Pip gets a stronger follow light
    var night: Float { (backdrops.0 == "aurora" ? 1 - mix : 0) + (backdrops.1 == "aurora" ? mix : 0) }
    /// The ambient light as a colour (peak 1, for the light map) and a strength (for its exponent).
    var ambientTint: SIMD3<Float> { ambient / ambientPeak }
    var ambientPeak: Float { max(ambient.x, ambient.y, ambient.z, 0.0001) }
}

struct RideLook {
    let dir: String
    let keys: [LookKey]
    let lamps: [Lamp]
    private let indoor: [(d0: Double, d1: Double, drop: Float)]
    private let cave: ClosedRange<Double>?

    struct Lamp: Decodable {
        let d: Double, p: [Float]
        let r: Float?, color: [Float]?
    }

    /// Calibration: the relative look → RealityKit units. A relative sun of 3.3 is 2600 lux; a relative ambient
    /// of 0.6 is the image-based light at exponent 0. Measured on the CI simulator: lit snow renders as
    /// tonemap(albedo × (ambient + lux × N·L / 2000)), with RealityKit's filmic tone map.
    static let luxPerSun: Float = 2600 / 3.3
    static let ambientExponent: Float = 0

    /// Per-sky trims (linear RGB) on top of the relative keys, solved so each level's sunlit and shaded track
    /// land on the target pixels of TASKS fix 1 through that tone map. A key's trim blends with its backdrop mix.
    private static let sunTrim: [String: SIMD3<Float>] = [
        "summit": [1.00, 1.17, 1.70], "harbor": [1.05, 1.25, 1.43], "timber": [1.74, 1.32, 0.55], "aurora": [2.29, 1.78, 0.85],
    ]
    private static let ambientTrim: [String: SIMD3<Float>] = [
        "summit": [0.79, 0.77, 0.87], "harbor": [0.68, 0.71, 0.69], "timber": [0.77, 0.74, 0.92], "aurora": [1.50, 1.17, 0.78],
    ]

    /// One fixed look for maps that do not change along the ride.
    private static let fixed: [String: LookKey] = [
        "summit": .init(d: 0, backdrops: ["summit", "summit"], mix: 0, sun: 3.3, sunColor: "#FFF0DC", ambient: 0.6,
                        ambientColor: "#BFD8FF", fog: "#CFE3F6", from: [-5, 8, 6]),
        "harbor": .init(d: 0, backdrops: ["harbor", "harbor"], mix: 0, sun: 3.3, sunColor: "#FFE8C8", ambient: 0.6,
                        ambientColor: "#E2F2FF", fog: "#D6E8EE", from: [6, 7, 6]),
    ]

    /// Indoor stretches (MAPS step 2): ambient and sun drop by `drop`, the nearest lamps come on.
    private static let indoorZones: [String: [(Double, Double, Float)]] = [
        "express": [(170, 320, 0.72), (790, 854, 0.40), (1543, 1631, 0.72)],
        "timber": [(169, 265, 0.35)],
    ]
    private static let caves: [String: ClosedRange<Double>] = ["aurora": 96...238]

    /// `still`: hold the map's first look the whole ride (Free Ride borrows a map's sky, not its course).
    init(dir: String, still: Bool = false) {
        self.dir = dir
        let all = Self.json([String: [LookKey]].self, "looks", in: "Art3D")
        let k = all?[dir] ?? [Self.fixed[dir] ?? Self.fixed["summit"]!]
        keys = still ? Array(k.prefix(1)) : k
        lamps = still ? [] : Self.json([Lamp].self, "\(dir)_lamps", in: "Art3D/\(dir)") ?? []
        indoor = still ? [] : (Self.indoorZones[dir] ?? []).map { (d0: $0.0, d1: $0.1, drop: $0.2) }
        cave = still ? nil : Self.caves[dir]
    }

    /// Free Ride and the older courses: the look of the map that shares their world.
    init(world: Int) { self.init(dir: world == 2 ? "timber" : world == 3 ? "aurora" : "summit", still: true) }

    /// All backdrops this ride can show.
    var backdropNames: [String] { Array(Set(keys.flatMap(\.backdrops))).sorted() }

    /// The two neighbouring keys blended at `d` (designer's `lookBlend`). When the backdrop pair changes
    /// between two keys, the first key's pair and mix hold until the next key.
    func at(_ d: Double) -> LookSample {
        let i = max(0, (keys.firstIndex { $0.d > d } ?? keys.count) - 1), j = min(keys.count - 1, i + 1)
        let a = keys[i], b = keys[j]
        let t = Float(min(1, max(0, (d - a.d) / max(1, b.d - a.d))))
        func lerp(_ x: SIMD3<Float>, _ y: SIMD3<Float>) -> SIMD3<Float> { x + (y - x) * t }
        let pair = (a.backdrops.first ?? dir, a.backdrops.last ?? dir)
        let mix = a.backdrops == b.backdrops ? a.mix + (b.mix - a.mix) * t : a.mix
        var s = LookSample(
            backdrops: pair, mix: mix,
            sun: lerp(Self.linear(a.sunColor) * a.sun, Self.linear(b.sunColor) * b.sun) / 3.3,
            ambient: lerp(Self.linear(a.ambientColor) * a.ambient, Self.linear(b.ambientColor) * b.ambient) / 0.6,
            fog: lerp(Self.linear(a.fog), Self.linear(b.fog)),
            from: lerp(Self.vec(a.from), Self.vec(b.from)))
        let one = SIMD3<Float>(repeating: 1)
        s.sun *= (Self.sunTrim[pair.0] ?? one) * (1 - mix) + (Self.sunTrim[pair.1] ?? one) * mix
        s.ambient *= (Self.ambientTrim[pair.0] ?? one) * (1 - mix) + (Self.ambientTrim[pair.1] ?? one) * mix
        // soft 8 m edges so tunnel mouths fade instead of switching
        for z in indoor where d > z.d0 - 8 && d < z.d1 + 8 {
            s.indoor = max(s.indoor, Float(min(1, (d - z.d0 + 8) / 16, (z.d1 + 8 - d) / 16)) * z.drop)
        }
        if let c = cave, d > c.lowerBound - 8, d < c.upperBound + 8 {
            s.cave = Float(min(1, (d - c.lowerBound + 8) / 16, (c.upperBound + 8 - d) / 16))
        }
        return s
    }

    // MARK: helpers

    private static func json<T: Decodable>(_ type: T.Type, _ name: String, in dir: String) -> T? {
        guard let u = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: dir),
              let d = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(type, from: d)
    }

    private static func vec(_ a: [Float]) -> SIMD3<Float> { a.count == 3 ? [a[0], a[1], a[2]] : [-5, 8, 6] }

    /// "#RRGGBB" → linear RGB.
    static func linear(_ hex: String) -> SIMD3<Float> {
        let v = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0xFFFFFF
        return [toLinear(Float(v >> 16 & 255) / 255), toLinear(Float(v >> 8 & 255) / 255), toLinear(Float(v & 255) / 255)]
    }
    static func toLinear(_ c: Float) -> Float { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    static func toSRGB(_ c: Float) -> Float { let x = max(0, min(1, c)); return x <= 0.0031308 ? x * 12.92 : 1.055 * pow(x, 1 / 2.4) - 0.055 }
    static func color(_ lin: SIMD3<Float>, alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat(toSRGB(lin.x)), green: CGFloat(toSRGB(lin.y)), blue: CGFloat(toSRGB(lin.z)), alpha: alpha)
    }
}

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
    private var fogColor: SIMD3<Float>?
    private let sortGroup = ModelSortGroup(depthPass: nil)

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
                m.color = .init(tint: .white, texture: .init(grad))
                m.blending = .transparent(opacity: .init(scale: Self.shellOpacity[i]))
                m.faceCulling = .none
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
        pipLight.light.color = UIColor(red: 0.75, green: 0.9, blue: 1, alpha: 1)
        pipLight.light.attenuationRadius = 9
        root.addChild(pipLight)
        update(d: 0, heading: 0, pip: .zero, camera: .zero, yaw: 0, time: 0)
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
        if !envPending, envColor.map({ simd_reduce_max(simd_abs($0 - tint)) > 0.015 }) ?? true {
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
        updateFog(s.fog)
        updateDomes(s, camera: camera)
        updateAurora(camera: camera, yaw: yaw, time: time)
        updateLamps(s, d: d, pip: pip, heading: hs)
    }

    private func updateFog(_ fog: SIMD3<Float>) {
        guard fogColor.map({ simd_reduce_max(simd_abs($0 - fog)) > 0.002 }) ?? true else { return }
        fogColor = fog
        let c = RideLook.color(fog)
        view.environment.background = .color(c)
        for i in shells.indices {
            shells[i].m.color = .init(tint: c, texture: shells[i].m.color.texture)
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
        m.color = .init(tint: .white, texture: .init(t))
        m.faceCulling = .none
        let e = ModelEntity(mesh: mesh, materials: [m])
        RideModels.noShadow(e)
        return (e, m)
    }

    /// Starts building the light maps of every map's opening look (Art3D does this at launch), so a ride
    /// starts in its own light instead of RealityKit's default.
    static func prewarm() {
        for dir in ["summit", "harbor", "timber", "aurora", "express"] {
            let tint = RideLook(dir: dir, still: true).at(0).ambientTint
            Task { _ = await environment(tint) }
        }
    }

    /// Image-based light: the ambient colour from above, a little darker from below. One per colour, kept.
    static func environment(_ tint: SIMD3<Float>) async -> EnvironmentResource? {
        let key = "\(Int(tint.x * 128))-\(Int(tint.y * 128))-\(Int(tint.z * 128))"
        if let t = environments[key] { return await t.value }
        let t = Task { await makeEnvironment(tint) }
        environments[key] = t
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

    /// White, opaque below the horizon, fading out by 14° above it (image top = v 1).
    private static func fogGradient() -> TextureResource? {
        let r = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 64))
        let img = r.image { ctx in
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                               colors: [UIColor.white.cgColor, UIColor(white: 1, alpha: 0).cgColor] as CFArray, locations: [0, 1])!
            ctx.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 64), options: [])
        }
        return img.cgImage.flatMap { try? TextureResource.generate(from: $0, options: .init(semantic: .color)) }
    }

    /// A band of a sphere from straight down to 14° above the horizon; v carries the fog strength.
    private static func shellMesh(radius: Float) -> MeshResource? {
        let lats: [Float] = [-90, -55, -30, -15, -6, -2, 0, 2, 4, 7, 10, 14]
        let segs = 32
        var pos: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = [], idx: [UInt32] = []
        for lat in lats {
            let a = lat * .pi / 180
            let k = lat <= -2 ? Float(1) : max(0, 1 - (lat + 2) / 16)
            for j in 0...segs {
                let b = Float(j) / Float(segs) * 2 * .pi
                pos.append([radius * cos(a) * sin(b), radius * sin(a), radius * cos(a) * cos(b)])
                uv.append([Float(j) / Float(segs), k * k * (3 - 2 * k)])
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

// MARK: - Map chunks: streaming and shared textures

/// Every chunk USDZ carries its own copy of the same textures (fix 2). After loading, materials point at one
/// shared `TextureResource` per file in `Art3D/textures`. Anything that does not match keeps its own texture.
@MainActor
final class SharedTextures {
    private var cache: [String: TextureResource] = [:]
    private var missing = Set<String>()

    private func texture(_ file: String) -> TextureResource? {
        if let t = cache[file] { return t }
        guard !missing.contains(file),
              let u = Bundle.main.url(forResource: file, withExtension: "jpg", subdirectory: "Art3D/textures"),
              let t = try? TextureResource.load(contentsOf: u, withName: nil, options: .init(semantic: .color)) else {
            missing.insert(file); return nil
        }
        cache[file] = t
        return t
    }

    /// Chunk material name → shared base colour (and emissive) file, read from the USDZ materials with usd-core.
    private static func files(_ dir: String, _ material: String) -> (base: String, emissive: String?)? {
        let generic = ["track_packed": "packed_v2", "terrain_snow": "snow_v2", "snowbank": "snowbank_v2", "ice": "ice_v2",
                       "cliff_ice_rock": "cliff_v2", "deep_snow": "deep_v2", "halfpipe_wall": "wall_v2", "lake_ice": "lake_v2"]
        if let s = generic[material] { return ("tex_\(dir)_\(s)", nil) }
        switch (dir, material) {
        case ("timber", "strips"): return ("tex_timber_paint", nil)
        case ("timber", "glow"): return ("tex_timber_paint", "tex_timber_paint")
        case ("timber", _) where material.hasPrefix("sign") || material.hasPrefix("world2_"): return ("tex_timber_\(material)", nil)
        case ("express", "strips"): return ("tex_express_trees", nil)
        case ("express", "props"): return ("tex_express_atlas", "tex_express_emissive")
        case ("aurora", "aurora_road_top"), ("aurora", "star_stream"): return ("tex_aurora_road", nil)
        default: return nil
        }
    }

    /// Returns how many materials now use a shared texture.
    @discardableResult
    func share(_ root: Entity, dir: String) -> Int {
        var shared = 0
        RideModels.forEach(root) { m in
            guard var model = m.model else { return }
            // a material's name, or else the name of the mesh part (USD GeomSubset) drawn with it
            var parts: [Int: String] = [:]
            for mm in model.mesh.contents.models { for part in mm.parts { parts[part.materialIndex] = part.id } }
            var changed = false
            for i in model.materials.indices {
                guard var p = model.materials[i] as? PhysicallyBasedMaterial else { continue }
                let own = p.name ?? ""
                let name = String((own.isEmpty ? parts[i] ?? "" : own).split(separator: "/").last ?? "")
                guard let f = Self.files(dir, name) else { continue }
                if var t = p.baseColor.texture, let s = texture(f.base) { t.resource = s; p.baseColor.texture = t; changed = true; shared += 1 }
                if let e = f.emissive, var t = p.emissiveColor.texture, let s = texture(e) { t.resource = s; p.emissiveColor.texture = t; changed = true }
                model.materials[i] = p
            }
            if changed { m.model = model }
        }
        return shared
    }
}

/// Loads only the chunks from 100 m behind Pip to 300 m ahead (MAPS Performance). Chunks Pip is about to reach
/// load at once; the rest load in the background. Works for any map folder: `<dir>/map/chunks.json`, or
/// `<prefix>NN.usdz` every 100 m.
@MainActor
final class MapStreamer {
    private struct Chunk { let url: URL; let d0: Double; let d1: Double }
    private struct Spec: Decodable { let file: String; let d0: Double; let d1: Double }
    private let dir: String
    private let parent: Entity
    private let chunks: [Chunk]
    private let textures = SharedTextures()
    private var live: [Int: Entity] = [:]
    private var loading = Set<Int>()
    private var apron: Entity?
    private var lastD = 0.0
    private static let behind = 100.0, ahead = 300.0

    init(dir: String, prefix: String, courseEnd: Double, parent: Entity) {
        self.dir = dir
        self.parent = parent
        let sub = "Art3D/\(dir)/map"
        if let u = Bundle.main.url(forResource: "chunks", withExtension: "json", subdirectory: sub),
           let data = try? Data(contentsOf: u), let specs = try? JSONDecoder().decode([Spec].self, from: data) {
            chunks = specs.compactMap { s in
                let name = (s.file as NSString).deletingPathExtension
                return Bundle.main.url(forResource: name, withExtension: "usdz", subdirectory: sub).map { Chunk(url: $0, d0: s.d0, d1: s.d1) }
            }
        } else {
            var out: [Chunk] = []
            while let u = Bundle.main.url(forResource: prefix + String(format: "%02d", out.count), withExtension: "usdz", subdirectory: sub) {
                let d0 = Double(out.count) * 100
                out.append(Chunk(url: u, d0: d0, d1: min(courseEnd, d0 + 100)))
            }
            chunks = out
        }
        // fix 7: the slope behind the sling, at the origin with the map
        if let u = Bundle.main.url(forResource: "\(dir)_start_apron", withExtension: "usdz", subdirectory: "Art3D/\(dir)"),
           let e = try? Entity.load(contentsOf: u) {
            textures.share(e, dir: dir)
            parent.addChild(e)
            apron = e
        }
    }

    var isEmpty: Bool { chunks.isEmpty }

    func update(pipD: Double) {
        lastD = pipD
        for (i, c) in chunks.enumerated() where live[i] == nil && wanted(c, pipD) {
            if c.d1 > pipD - 20 && c.d0 < pipD + 120 {
                if let e = try? Entity.load(contentsOf: c.url) { add(i, e) }       // needed now (start, restart, jump)
            } else if !loading.contains(i) {
                loading.insert(i)
                let url = c.url
                Task { [weak self] in
                    let e = try? await Entity(contentsOf: url)
                    self?.loaded(i, e)
                }
            }
        }
        for (i, e) in live where !wanted(chunks[i], pipD, slack: 20) { e.removeFromParent(); live[i] = nil }
        apron?.isEnabled = pipD < 150
    }

    private func wanted(_ c: Chunk, _ d: Double, slack: Double = 0) -> Bool {
        c.d1 > d - Self.behind - slack && c.d0 < d + Self.ahead + slack
    }

    private func loaded(_ i: Int, _ e: Entity?) {
        loading.remove(i)
        guard let e, live[i] == nil, wanted(chunks[i], lastD, slack: 20) else { return }
        add(i, e)
    }

    private func add(_ i: Int, _ e: Entity) {
        textures.share(e, dir: dir)
        // tunnels and buildings are authored double-sided: never see the sky through a wall from inside
        RideModels.forEach(e) { m in
            guard m.name.hasPrefix("structures"), var model = m.model else { return }
            for k in model.materials.indices {
                guard var p = model.materials[k] as? PhysicallyBasedMaterial else { continue }
                p.faceCulling = .none
                model.materials[k] = p
            }
            m.model = model
        }
        parent.addChild(e)
        live[i] = e
    }
}
