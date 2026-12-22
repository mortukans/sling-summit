// Ride3D.swift
// Sling Summit — the 3D ride (RealityKit). Uses the 3D art package in Resources/Art3D
// (pip/, objects/, worlds/worldN/, effects/; see handoff 3d-v1 README).
//
// World coordinates follow the art brief: a track point (d, x) sits at
// (x, smoothElevation(d), −d) — metres, +Y up, downhill −Z. The same chase camera as the
// 2D renderer (6 m behind, 3.2 m up) keeps Pip at 66 % of the screen height.
//
// RideSim/RideController are untouched; this file only draws. If the art is missing or
// Pip fails to load, RideView falls back to the 2.5D SpriteKit scene.

import SwiftUI
import RealityKit
import Combine
import UIKit
import Metal

// MARK: - Asset cache (lives for the whole app session)

@MainActor
final class Art3D {
    static let shared = Art3D()
    private var protos: [String: Entity] = [:]
    private var textures: [String: TextureResource] = [:]
    private var clips: [String: Clip] = [:]
    private var missing = Set<String>()

    struct Clip { let path: [String]; let anim: AnimationResource; let loops: Bool }

    static var available: Bool {
        Bundle.main.url(forResource: "pip", withExtension: "usdz", subdirectory: "Art3D/pip") != nil
    }

    private func url(_ dir: String, _ name: String, _ ext: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Art3D/\(dir)")
    }

    func instance(_ dir: String, _ name: String) -> Entity? {
        let key = dir + "/" + name
        if let p = protos[key] { return p.clone(recursive: true) }
        guard !missing.contains(key), let u = url(dir, name, "usdz"), let e = try? Entity.load(contentsOf: u) else {
            missing.insert(key); return nil
        }
        protos[key] = e
        return e.clone(recursive: true)
    }

    /// The rider model: Pip (nil) or one of the Wardrobe riders, all on Pip's skeleton so every clip plays on them.
    func rider(_ key: String?) -> Entity? {
        if let key, let r = instance("riders", "rider_\(key)") { return r }
        return instance("pip", "pip")
    }

    /// Sling art tier for an upgrade level: t1 1–7, t2 8–15, t3 16–23, t4 24–31, t5 32+.
    static func slingTier(_ level: Int) -> Int {
        switch level { case ..<8: 1; case ..<16: 2; case ..<24: 3; case ..<32: 4; default: 5 }
    }

    func texture(_ dir: String, _ name: String) -> TextureResource? {
        let key = dir + "/" + name
        if let t = textures[key] { return t }
        guard !missing.contains(key), let u = url(dir, name, "png"),
              let t = try? TextureResource.load(contentsOf: u, withName: nil, options: .init(semantic: .color)) else {
            missing.insert(key); return nil
        }
        textures[key] = t
        return t
    }

    /// One clip per file (pip_<name>.usdz). One-shot clips hold their last frame.
    func clip(_ name: String, loops: Bool) -> Clip? {
        if let c = clips[name] { return c }
        guard !missing.contains("clip/" + name), let u = url("pip", "pip_\(name)", "usdz"),
              let root = try? Entity.load(contentsOf: u), let found = Self.firstAnimated(root, path: []) else {
            missing.insert("clip/" + name); return nil
        }
        var anim = found.1
        if loops {
            anim = anim.repeat()
        } else {
            var def = anim.definition
            def.fillMode = .forwards
            if let a = try? AnimationResource.generate(with: def) { anim = a }
        }
        let c = Clip(path: found.0, anim: anim, loops: loops)
        clips[name] = c
        return c
    }

    private static func firstAnimated(_ e: Entity, path: [String]) -> ([String], AnimationResource)? {
        if let a = e.availableAnimations.first { return (path, a) }
        for c in e.children {
            if let r = firstAnimated(c, path: path + [c.name]) { return r }
        }
        return nil
    }

    // shared meshes / materials
    private var planeMeshes: [String: MeshResource] = [:]
    func groundPlane(_ w: Float, _ d: Float) -> MeshResource {
        let k = "g\(w)x\(d)"
        if let m = planeMeshes[k] { return m }
        let m = MeshResource.generatePlane(width: w, depth: d)
        planeMeshes[k] = m
        return m
    }
    func uprightPlane(_ w: Float, _ h: Float) -> MeshResource {
        let k = "u\(w)x\(h)"
        if let m = planeMeshes[k] { return m }
        let m = MeshResource.generatePlane(width: w, height: h)
        planeMeshes[k] = m
        return m
    }

    static func unlit(_ t: TextureResource?, tint: UIColor = .white, tiled: Bool = false, transparent: Bool = false, twoSided: Bool = false) -> UnlitMaterial {
        var m = UnlitMaterial()
        if let t {
            if tiled {
                let d = MTLSamplerDescriptor()
                d.sAddressMode = .repeat; d.tAddressMode = .repeat
                d.minFilter = .linear; d.magFilter = .linear; d.mipFilter = .linear
                d.maxAnisotropy = 8
                m.color = .init(tint: tint, texture: .init(t, sampler: .init(d)))
            } else {
                m.color = .init(tint: tint, texture: .init(t))
            }
        } else {
            m.color = .init(tint: tint)
        }
        if transparent { m.blending = .transparent(opacity: 1.0) }
        if twoSided { m.faceCulling = .none }
        return m
    }
}

// MARK: - SwiftUI wrapper

struct Ride3DView: UIViewRepresentable {
    let renderer: Ride3DRenderer
    func makeUIView(context: Context) -> ARView { renderer.view }
    func updateUIView(_ uiView: ARView, context: Context) {}
}

// MARK: - Renderer

@MainActor
final class Ride3DRenderer {
    let view: ARView
    private weak var controller: RideController?
    private let course: Course
    private let world: Int          // props + track surfaces (course world)
    private let skyWorld: Int       // sky, mountains, light, fog (Free Ride time of day)
    private let reduceMotion: Bool
    private(set) var ready = false

    private let root = AnchorEntity(world: .zero)
    private let camera = PerspectiveCamera()
    private let sun = DirectionalLight()

    // Pip
    private let pipRig = Entity()
    private var pip: Entity?
    private var skinned: ModelEntity?
    private var sled: Entity?
    private var sledRestInv = matrix_identity_float4x4
    private var sledRestCaptured = false
    private var clipStarted: Double = 0
    private var shadow: ModelEntity?
    private let spray = Entity()
    private let bursts = Entity()
    private let snowfall = Entity()
    private static let pipScale: Float = 1.25

    // backdrop
    private var sky: ModelEntity?
    private var cards: [(e: ModelEntity, dist: Float, lift: Float, parallax: Float, drift: Float)] = []
    private var haze: ModelEntity?
    private var skyCard: ModelEntity?

    // track + world
    private let chunkLen = 24.0
    private var chunks: [Int: Entity] = [:]
    private var surfaceEntities: [String: Entity] = [:]
    private var objectEntities: [String: Entity] = [:]
    private var scenery: [String: Entity] = [:]
    private var finish: Entity?
    private var checkpointEntities: [String: Entity] = [:]
    private var trackMat = UnlitMaterial(), snowMat = UnlitMaterial(), iceMat = UnlitMaterial(), deepMat = UnlitMaterial()
    private var blobMat = UnlitMaterial()

    // state
    private var updateSub: Cancellable?
    private var time: Double = 0
    private var camX: Double = 0
    private var fov: Double = CameraRig.fovRest
    private var shake: Double = 0
    private var currentClip = ""
    private var overrideClip: (name: String, until: Double)? = nil
    private var boostUntil: Double = 0
    private var lastPhase: RideController.Phase = .launch

    private static let farObjects = CameraRig.farPlane          // 140 m
    // formatVersion 2 (Frostfield Summit)
    private let v2: CourseV2?
    private var mapChunks: [(e: Entity, d0: Double, d1: Double)] = []
    private var camYSpring: Double = 0
    private var camBack: Double = CameraRig.distanceBehind
    private var camUp: Double = CameraRig.height
    private var camYaw: Double = 0
    private var camRoll: Double = 0
    private var finishV2: Entity?
    private var spinners: [Entity] = []
    private var mechanics: RideMechanics3D?          // Great Wheel, oncoming trains (Ride3DMechanics.swift)
    // Phase 1 juice
    private let trail = TrailRibbon()
    private let speedLines = Entity()
    private var sling3D: ModelEntity?
    private var slingRoot: Entity?
    private var pouchIndex: Int?
    private var pouchRest: Transform?
    private static let farGround = 230.0
    // Phase 2: run endings and end props
    private var lastHit: Double = -10
    private var endingStart: Double?
    private var endingTumble = false
    private var lastGround: SIMD3<Float> = .zero
    private var lastForward: SIMD3<Float> = [0, 0, -1]
    private var lastRight: SIMD3<Float> = [1, 0, 0]
    private var endProp: Entity?
    // Bouncy rider: damped springs on top of the clips (squash/stretch, lean, wobble) and a speed bob
    private var squash = RiderSpring(k: 220, damping: 13)
    private var lean = RiderSpring(k: 90, damping: 11)
    private var wobbleYaw = RiderSpring(k: 160, damping: 9)
    private var bobPhase: Double = 0
    private var pop: Double = 0
    private var frameDt: Double = 1.0 / 60

    init(controller: RideController, reduceMotion: Bool) {
        self.controller = controller
        self.course = controller.course
        self.world = controller.course.theme.world
        self.skyWorld = controller.sky.world
        self.reduceMotion = reduceMotion
        self.v2 = controller.courseV2
        view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableCameraGrain, .disableGroundingShadows]
        view.environment.background = .color(Self.fogColor(skyWorld))
        view.environment.lighting.intensityExponent = skyWorld == 3 ? 0.8 : 0.1
        view.scene.addAnchor(root)

        camera.camera.fieldOfViewInDegrees = Float(CameraRig.fovRest)
        camera.camera.near = 0.1
        camera.camera.far = 1200
        if v2 != nil { camYSpring = v2!.baseY(0) }
        root.addChild(camera)

        setupLight()
        setupMaterials()
        guard setupPip() else { return }
        setupBackdrop()
        setupEffects()
        if v2 != nil { setupMapV2() }
        ready = true

        controller.onEvent = { [weak self] e in self?.effect(e) }
        updateSub = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] e in
            let dt = e.deltaTime
            MainActor.assumeIsolated { self?.frame(dt: dt) }
        }
        render(dt: 1.0 / 60)
    }

    func stop() { updateSub?.cancel(); updateSub = nil }

    // MARK: setup

    static func fogColor(_ w: Int) -> UIColor {
        switch w {
        case 2: UIColor(red: 0xF6 / 255, green: 0xD3 / 255, blue: 0xC2 / 255, alpha: 1)
        case 3: UIColor(red: 0x27 / 255, green: 0x50 / 255, blue: 0x8F / 255, alpha: 1)
        default: UIColor(red: 0xDD / 255, green: 0xEE / 255, blue: 0xFB / 255, alpha: 1)
        }
    }

    private func setupLight() {
        switch skyWorld {
        case 2:
            sun.light.color = UIColor(red: 1, green: 0.84, blue: 0.70, alpha: 1)
            sun.light.intensity = 2600
            sun.look(at: .zero, from: [5, 4, 4], relativeTo: nil)
        case 3:
            sun.light.color = UIColor(red: 0.74, green: 0.84, blue: 1, alpha: 1)
            sun.light.intensity = 1700
            sun.look(at: .zero, from: [-3, 6, 4], relativeTo: nil)
        default:
            sun.light.color = UIColor(red: 1, green: 0.98, blue: 0.94, alpha: 1)
            sun.light.intensity = 3000
            sun.look(at: .zero, from: [-4, 8, 5], relativeTo: nil)
        }
        root.addChild(sun)
    }

    private func setupMaterials() {
        let dir = "worlds/world\(world)/textures"
        let a = Art3D.shared
        trackMat = Art3D.unlit(a.texture(dir, "tex_world\(world)_packed"), tiled: true)
        snowMat = Art3D.unlit(a.texture(dir, "tex_world\(world)_snow"), tiled: true)
        iceMat = Art3D.unlit(a.texture(dir, "tex_world\(world)_ice"), tiled: true)
        deepMat = Art3D.unlit(a.texture(dir, "tex_world\(world)_deep"), tiled: true)
        blobMat = Art3D.unlit(a.texture("effects", "fx_blob_shadow"), transparent: true)
    }

    private func setupPip() -> Bool {
        let a = Art3D.shared
        guard let p = a.rider(controller?.riderKey) else { return false }
        pip = p
        p.scale = SIMD3(repeating: Self.pipScale)
        pipRig.addChild(p)
        skinned = Self.findSkinned(p)
        let key = controller?.sledKey ?? "classic"
        if let s = a.instance("pip", "sled_\(key)") ?? a.instance("pip", "sled_classic") {
            sled = s
            p.addChild(s)   // authored in Pip's space; follows the `sled` joint as a delta from the riding pose
        }
        // preload the clips used during a ride so nothing loads mid-run
        for (n, l) in Self.clipTable { _ = a.clip(n, loops: l) }
        let blob = ModelEntity(mesh: a.groundPlane(1.7, 1.3), materials: [blobMat])
        shadow = blob
        root.addChild(blob)
        root.addChild(pipRig)
        return true
    }

    private static let clipTable: [(String, Bool)] = [
        ("ride_center", true), ("ride_lean_left", true), ("ride_lean_right", true), ("pull", false),
        ("loaded_wobble", true), ("launch", false), ("air_spin", false), ("land_clean", false),
        ("wobble", true), ("boost", true), ("out_of_steam", false), ("finish_cheer", false),
        ("slide_stop", false), ("tumble", false), ("get_up_start", false), ("get_up", true), ("finish_slide", false),
    ]

    private static func findSkinned(_ e: Entity) -> ModelEntity? {
        if let m = e as? ModelEntity, !m.jointNames.isEmpty { return m }
        for c in e.children { if let r = findSkinned(c) { return r } }
        return nil
    }

    /// Model-space matrix of a joint: the product of local joint transforms along its path.
    private static func jointMatrix(_ m: ModelEntity, _ name: String) -> float4x4? {
        let names = m.jointNames, ts = m.jointTransforms
        guard let i = names.firstIndex(where: { $0 == name || $0.hasSuffix("/" + name) }), ts.count == names.count else { return nil }
        var mat = matrix_identity_float4x4
        var prefix = ""
        for part in names[i].split(separator: "/") {
            prefix = prefix.isEmpty ? String(part) : prefix + "/" + part
            if let j = names.firstIndex(of: prefix) { mat = mat * ts[j].matrix }
        }
        return mat
    }

    private func setupBackdrop() {
        let a = Art3D.shared
        let dir = "worlds/world\(skyWorld)/textures"
        let skyTex = v2?.customSky.flatMap { a.texture(v2!.artDir, $0) } ?? a.texture(dir, "tex_world\(skyWorld)_sky")
        let s = ModelEntity(mesh: .generateSphere(radius: 900),
                            materials: [Art3D.unlit(skyTex, twoSided: true)])
        s.scale = [-1, 1, 1]
        sky = s
        root.addChild(s)
        if let t = skyTex, let m = Self.skyCardMesh() {
            let card = ModelEntity(mesh: m, materials: [Art3D.unlit(t, twoSided: true)])
            skyCard = card
            root.addChild(card)
        }
        // mountain cards: far → near
        let layers: [(String, Float, Float, Float)] = [("far", 640, 0.035, 0.0), ("mid", 560, 0.02, 0.004), ("near", 480, 0.0, 0.01)]
        for (name, dist, lift, par) in layers {
            guard let t = a.texture(dir, "tex_world\(skyWorld)_mountains_\(name)") else { continue }
            let w = dist * 1.25
            let e = ModelEntity(mesh: .generatePlane(width: w, height: w / 4),
                                materials: [Art3D.unlit(t, transparent: true, twoSided: true)])
            cards.append((e, dist, lift, par, 0))
            root.addChild(e)
        }
        if skyWorld == 3 {
            for (i, name) in ["tex_world3_aurora_1", "tex_world3_aurora_2"].enumerated() {
                guard let t = a.texture(dir, name) else { continue }
                let dist: Float = 700 - Float(i) * 40
                let e = ModelEntity(mesh: .generatePlane(width: dist * 1.4, height: dist * 0.35),
                                    materials: [Art3D.unlit(t, tint: UIColor(white: 1, alpha: 0.85), transparent: true, twoSided: true)])
                cards.append((e, dist, 0.38 + Float(i) * 0.05, 0, i == 0 ? 18 : -26))
                root.addChild(e)
            }
        }
        // haze band that hides where the track and objects end
        if let img = Self.hazeImage(Self.fogColor(skyWorld)),
           let t = try? TextureResource.generate(from: img, options: .init(semantic: .color)) {
            let h = ModelEntity(mesh: .generatePlane(width: 900, height: 70), materials: [Art3D.unlit(t, transparent: true, twoSided: true)])
            haze = h
            root.addChild(h)
        }
    }

    /// A wide quad 800 m away: from 8° below the horizon to 34° above (so the deep blue starts lower on screen), showing the sky
    /// texture from its horizon line (v 0.5) up to near the zenith (v 0.08), around the sun.
    private static func skyCardMesh() -> MeshResource? {
        let dist: Float = 800, w: Float = 1400
        func y(_ deg: Float) -> Float { dist * tan(deg * .pi / 180) }
        let u0: Float = 0.10, u1: Float = 0.50
        // two bands: horizon → 34° shows the sky texture from v 0.47 to 0.08 (clouds, sun);
        // 34° → 80° carries on to the deep blue at the top of the texture (v 0), so no edge shows
        // when the summit camera looks up
        let rows: [(Float, Float)] = [(-8, 0.47), (34, 0.08), (80, 0.0)]
        var pos: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = []
        for (deg, v) in rows {
            pos.append([-w / 2, y(deg), -dist]); pos.append([w / 2, y(deg), -dist])
            // RealityKit samples with v = 0 at the bottom of the image
            uv.append([u0, 1 - v]); uv.append([u1, 1 - v])
        }
        var d = MeshDescriptor(name: "skyCard")
        d.positions = MeshBuffers.Positions(pos)
        d.normals = MeshBuffers.Normals(Array(repeating: [0, 0, 1], count: pos.count))
        d.textureCoordinates = MeshBuffers.TextureCoordinates(uv)
        d.primitives = .triangles([0, 1, 2, 1, 3, 2, 2, 3, 4, 3, 5, 4])
        return try? MeshResource.generate(from: [d])
    }

    private static func hazeImage(_ c: UIColor) -> CGImage? {
        let r = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 128))
        let img = r.image { ctx in
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                               colors: [c.withAlphaComponent(0).cgColor, c.withAlphaComponent(0.92).cgColor, c.withAlphaComponent(0.95).cgColor] as CFArray,
                               locations: [0, 0.55, 1])!
            ctx.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 128), options: [])
        }
        return img.cgImage
    }

    private func setupEffects() {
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
        s.mainEmitter.birthRate = skyWorld == 2 ? 40 : 90
        s.mainEmitter.lifeSpan = 5
        s.mainEmitter.size = 0.06
        s.mainEmitter.sizeVariation = 0.03
        s.mainEmitter.acceleration = [0, -0.6, 0]
        s.mainEmitter.color = .constant(.single(UIColor(white: 1, alpha: 0.9)))
        s.mainEmitter.opacityCurve = .gradualFadeInOut
        if let t = a.texture("effects", "fx_snow_mid") { s.mainEmitter.image = t }
        snowfall.components.set(s)
        root.addChild(snowfall)

        // the groove the tube carves in the snow
        if let t = a.texture("effects", world == 3 ? "fx_ice_scratch" : "fx_snow_groove") { trail.useMaterial(Art3D.unlit(t, tiled: true, transparent: true, twoSided: true)) }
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
    private func updateJuice(_ c: RideController, st: RideState, ground: SIMD3<Float>, right: SIMD3<Float>, forward: SIMD3<Float>) {
        trail.update(pos: ground, right: right, onGround: c.launched && st.air <= 0 && c.phase == .riding, time: time)
        lastGround = ground; lastForward = forward; lastRight = right
        updateEndProp(c, st: st)
        if var w = speedLines.components[ParticleEmitterComponent.self] {
            let kmh = st.v * 3.6
            w.mainEmitter.birthRate = c.phase == .riding && kmh > 60 && !reduceMotion ? Float(min(160, (kmh - 60) * 4)) : 0
            speedLines.components.set(w)
        }
        updateSling(c, forward: forward)
    }

    /// The sling (obj_sling: joints anchor_L, anchor_R, pouch) stands at the start; its pouch follows the pull.
    private func updateSling(_ c: RideController, forward: SIMD3<Float>) {
        if slingRoot == nil {
            let tier = Art3D.slingTier(c.slingLevel)
            guard let e = Art3D.shared.instance("sling", "obj_sling_t\(tier)") ?? Art3D.shared.instance("objects", "obj_sling") else { return }
            let holder = Entity()
            e.scale = SIMD3(repeating: Self.pipScale)
            holder.addChild(e)
            root.addChild(holder)
            slingRoot = holder
            sling3D = Self.findSkinned(e)
            if let m = sling3D, let i = m.jointNames.firstIndex(where: { $0 == "pouch" || $0.hasSuffix("/pouch") }) {
                pouchIndex = i
                pouchRest = m.jointTransforms[i]
            }
            let start: SIMD3<Float>
            if let v2 { start = v2.world(0, 0, v2.baseY(0)); holder.orientation = simd_quatf(angle: Float(-v2.heading(0)), axis: [0, 1, 0]) }
            else { start = [0, Float(course.smoothElevation(at: 0)), 0] }
            holder.position = start
        }
        guard let holder = slingRoot else { return }
        // gone once Pip is well down the slope
        holder.isEnabled = (c.state.d < 60) || !c.launched
        if let m = sling3D, let i = pouchIndex, let rest = pouchRest {
            var t = rest
            let back = c.launched ? 0 : Float(min(2.0, Double(c.pull) / 80)) / Self.pipScale
            t.translation.z += back
            var ts = m.jointTransforms
            if i < ts.count { ts[i] = t; m.jointTransforms = ts }
        }
    }

    // MARK: frame

    private func frame(dt: Double) {
        guard let c = controller else { return }
        c.tick(dt: dt)
        render(dt: dt)
    }

    private func pipState(_ c: RideController) -> RideState {
        let a = c.renderAlpha, p = c.prevState, s = c.state
        var r = s
        r.d = p.d + (s.d - p.d) * a
        r.x = p.x + (s.x - p.x) * a
        r.y = p.y + (s.y - p.y) * a
        if p.air > 0 && s.air > 0 { r.flip = p.flip + (s.flip - p.flip) * a }   // never blend across a landing
        return r
    }

    private func elev(_ d: Double) -> Double { course.smoothElevation(at: d) }

    private func render(dt: Double) {
        guard let c = controller else { return }
        time += dt
        frameDt = min(0.05, max(0.001, dt))
        let st = pipState(c)
        let pullBack = c.launched ? 0 : min(2.0, Double(c.pull) / 80)
        let pipD = st.d - pullBack
        let camD = st.d - CameraRig.distanceBehind - pullBack * 0.35
        let k = min(1, dt * 10.8)
        camX += (st.x * 0.82 - camX) * k
        shake *= pow(0.82, dt * 60)

        if let v2 {
            renderV2(c, v2, st: st, pipD: max(0, pipD), dt: dt)
            updateClip(c, st: st)
            lastPhase = c.phase
            return
        }
        updateCamera(c, st: st, pipD: pipD, camD: camD, dt: dt)
        updateChunks(camD: camD)
        updateSurfaces(camD: camD)
        updateObjects(c, st: st, camD: camD)
        updateScenery(camD: camD)
        updateMarkers(camD: camD)
        updatePip(c, st: st, pipD: pipD)
        updateClip(c, st: st)
        lastPhase = c.phase
    }

    private func updateCamera(_ c: RideController, st: RideState, pipD: Double, camD: Double, dt: Double) {
        let camY = elev(camD) + CameraRig.height
        let speedK = max(0, min(1, st.v / Physics.maxSpeed))
        let targetFov = CameraRig.fovRest + (CameraRig.fovMax - CameraRig.fovRest) * speedK * (reduceMotion ? 0.3 : 1)
        fov += (targetFov - fov) * min(1, dt / CameraRig.fovSmoothing)
        camera.camera.fieldOfViewInDegrees = Float(fov)
        // pitch so Pip's middle sits at 66 % of the screen height
        let pipMid = elev(pipD) + 0.7
        let phi = atan2(camY - pipMid, max(1, pipD - camD))
        let offset = atan((CameraRig.pipScreenY - 0.5) * 2 * tan(fov * .pi / 360))
        let pitch = phi - offset
        let roll = reduceMotion ? 0 : -c.sim.stick * 0.03
        var sx = 0.0, sy = 0.0
        if shake > 0.01 && !reduceMotion { sx = Double.random(in: -1...1) * shake * 0.04; sy = Double.random(in: -1...1) * shake * 0.04 }
        camera.position = [Float(camX + sx), Float(camY + sy), Float(-camD)]
        camera.orientation = simd_quatf(angle: Float(roll), axis: [0, 0, 1]) * simd_quatf(angle: Float(-pitch), axis: [1, 0, 0])

        // backdrop follows the camera
        let cp = camera.position
        sky?.position = cp
        skyCard?.position = [cp.x, cp.y, cp.z]
        for card in cards {
            let x = cp.x * card.parallax + card.drift * Float(sin(time * 0.05))
            let h = card.dist * 1.25 / 4
            let bottom = cp.y - card.dist * 0.075 + card.dist * card.lift
            card.e.position = [cp.x + x, bottom + h / 2, cp.z - card.dist]
        }
        if let haze {
            let hd = camD + Self.farObjects + 6
            haze.position = [cp.x, Float(elev(hd)) + 70 * 0.5 - 12, Float(-hd)]
        }
        snowfall.position = [cp.x, cp.y + 9, cp.z - 20]
    }

    // MARK: track mesh

    private func updateChunks(camD: Double) {
        let first = Int(floor((camD - 12) / chunkLen)), last = Int(floor((camD + Self.farGround) / chunkLen))
        for k in first...last where chunks[k] == nil {
            if let e = buildChunk(k) { chunks[k] = e; root.addChild(e) }
        }
        for (k, e) in chunks where k < first { e.removeFromParent(); chunks[k] = nil }
    }

    private func buildChunk(_ k: Int) -> Entity? {
        let d0 = Double(k) * chunkLen, d1 = d0 + chunkLen
        let hw = Physics.trackHalfWidth
        let e = Entity()
        if let m = grid(d0: d0, d1: d1, step: 1, xs: [-hw, 0, hw], hs: [0, 0, 0], tile: 6) {
            e.addChild(ModelEntity(mesh: m, materials: [trackMat]))
        }
        let offs: [Double] = [140, 70, 34, 16, 7, 3, 1.2, 0]
        let lift: [Double] = [26, 10, 3.6, 1.3, 0.55, 0.28, 0.12, -0.02]
        let left = offs.map { -(hw + $0) }
        let right = offs.reversed().map { hw + $0 }
        let step = 2.0
        if let m = grid(d0: d0, d1: d1, step: step, xs: left, hs: lift, tile: 6) { e.addChild(ModelEntity(mesh: m, materials: [snowMat])) }
        if let m = grid(d0: d0, d1: d1, step: step, xs: right, hs: Array(lift.reversed()), tile: 6) { e.addChild(ModelEntity(mesh: m, materials: [snowMat])) }
        return e
    }

    /// A strip of quads: columns at xs (left → right, each lifted by hs), rows every `step` metres.
    private func grid(d0: Double, d1: Double, step: Double, xs: [Double], hs: [Double], tile: Double, lift: Double = 0) -> MeshResource? {
        let cols = xs.count
        let rows = max(1, Int(((d1 - d0) / step).rounded(.up)))
        var pos: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = [], nrm: [SIMD3<Float>] = []
        pos.reserveCapacity((rows + 1) * cols)
        for r in 0...rows {
            let d = min(d1, d0 + Double(r) * step)
            let y = elev(d) + lift
            for j in 0..<cols {
                pos.append([Float(xs[j]), Float(y + hs[j]), Float(-d)])
                uv.append([Float(xs[j] / tile), Float(d / tile)])
                nrm.append([0, 1, 0])
            }
        }
        var idx: [UInt32] = []
        idx.reserveCapacity(rows * (cols - 1) * 6)
        for r in 0..<rows {
            for j in 0..<(cols - 1) {
                let a = UInt32(r * cols + j), b = a + 1, c = a + UInt32(cols), d = c + 1
                idx += [a, b, c, b, d, c]
            }
        }
        var desc = MeshDescriptor(name: "strip")
        desc.positions = MeshBuffers.Positions(pos)
        desc.normals = MeshBuffers.Normals(nrm)
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uv)
        desc.primitives = .triangles(idx)
        return try? MeshResource.generate(from: [desc])
    }

    private func updateSurfaces(camD: Double) {
        let hw = Physics.trackHalfWidth
        var seen = Set<String>()
        for s in course.surfaces where s.to > camD - 10 && s.from < camD + Self.farGround {
            seen.insert(s.id)
            guard surfaceEntities[s.id] == nil else { continue }
            let x0 = max(-hw, s.x0), x1 = min(hw, s.x1)
            guard x1 > x0, let m = grid(d0: s.from, d1: s.to, step: 1, xs: [x0, x1], hs: [0, 0], tile: 4, lift: 0.03) else { continue }
            let e = ModelEntity(mesh: m, materials: [s.type == .ice ? iceMat : deepMat])
            surfaceEntities[s.id] = e
            root.addChild(e)
        }
        for (id, e) in surfaceEntities where !seen.contains(id) { e.removeFromParent(); surfaceEntities[id] = nil }
    }

    // MARK: objects

    private static func modelName(_ k: TrackObject.Kind) -> String {
        switch k {
        case .coin: "obj_coin"; case .gem: "obj_gem"; case .goldenFlake: "obj_flake"
        case .boostPad: "obj_boostPad"; case .crystalPad: "obj_crystalPad"; case .ramp: "obj_ramp"
        case .tree: "obj_tree"; case .rock: "obj_rock"; case .snowman: "obj_snowman"
        case .log: "obj_log"; case .roller: "obj_roller"
        }
    }

    private func makeObject(_ o: TrackObject) -> Entity? {
        guard let model = Art3D.shared.instance("objects", Self.modelName(o.type)) else { return nil }
        let holder = Entity()
        holder.addChild(model)
        switch o.type {
        case .log:
            model.scale = [Float(((o.x1 ?? 0) - (o.x0 ?? 0)) * 1.04 / 6.82), 1, 1]
        case .ramp:
            model.scale = [Float((o.width ?? 3) / 3.0), 1, 1]
        default: break
        }
        if o.isObstacle {
            let r = Float(o.type == .log ? 1.0 : (Obstacles.radius[o.type.rawValue] ?? 0.8) * 2.4)
            let w = o.type == .log ? Float(((o.x1 ?? 0) - (o.x0 ?? 0)) * 1.1) : r
            let b = ModelEntity(mesh: Art3D.shared.groundPlane(w, o.type == .log ? 1.4 : r * 0.8), materials: [blobMat])
            b.position = [0, 0.03, 0]
            holder.addChild(b)
        }
        return holder
    }

    private func updateObjects(_ c: RideController, st: RideState, camD: Double) {
        let taken = c.sim.taken
        var seen = Set<String>()
        let t = st.t
        for o in course.objects(from: camD + 0.5, to: camD + Self.farObjects) {
            let hit = taken.contains(o.id)
            if hit && o.isPickup { continue }
            seen.insert(o.id)
            let e: Entity
            if let existing = objectEntities[o.id] { e = existing } else {
                guard let n = makeObject(o) else { continue }
                objectEntities[o.id] = n
                root.addChild(n)
                e = n
            }
            let x: Double = o.type == .log ? ((o.x0 ?? 0) + (o.x1 ?? 0)) / 2 : o.centreX(at: t)
            let d: Double = o.type == .ramp ? o.d + 2 : (o.type == .boostPad || o.type == .crystalPad) ? o.d + 1.5 : o.d
            var y = elev(d)
            var rot = simd_quatf(angle: 0, axis: [0, 1, 0])
            switch o.type {
            case .coin, .gem:
                y += 0.25 + (reduceMotion ? 0 : 0.12 * sin(t * 4 + o.d))
                if !reduceMotion { rot = simd_quatf(angle: Float(t * 3.1 + o.d), axis: [0, 1, 0]) }
            case .goldenFlake:
                y += 0.35 + (reduceMotion ? 0 : 0.12 * sin(t * 3 + o.d))
                if !reduceMotion { rot = simd_quatf(angle: Float(sin(t * 1.4 + o.d) * 0.5), axis: [0, 1, 0]) }
            case .boostPad, .crystalPad, .ramp:
                let g = (elev(d - 1.5) - elev(d + 1.5)) / 3
                rot = simd_quatf(angle: Float(-atan(g)), axis: [1, 0, 0])
            case .roller:
                rot = simd_quatf(angle: Float(-(x - (o.x ?? 0)) / 0.9), axis: [0, 0, 1])
            default: break
            }
            if hit && o.isObstacle {
                let side: Float = o.centreX(at: 0) > c.state.x ? -1 : 1
                rot = simd_quatf(angle: side * 1.1, axis: [0, 0, 1]) * rot
            }
            e.position = [Float(x), Float(y), Float(-d)]
            e.orientation = rot
            let z = d - camD
            var op = Float(max(0, min(1, (Self.farObjects - z) / (Self.farObjects - CameraRig.fogStart))))
            if hit && o.isObstacle { op = min(op, 0.6) }
            setOpacity(e, op)
        }
        for (id, e) in objectEntities where !seen.contains(id) { e.removeFromParent(); objectEntities[id] = nil }
    }

    private func setOpacity(_ e: Entity, _ o: Float) {
        if o >= 0.995 {
            if e.components.has(OpacityComponent.self) { e.components.remove(OpacityComponent.self) }
        } else {
            e.components.set(OpacityComponent(opacity: o))
        }
    }

    // MARK: scenery (deterministic per slot, so nothing ever jumps)

    private static func hash(_ i: Int) -> Int {
        var x = UInt64(bitPattern: Int64(i)) &* 0x9E3779B97F4A7C15
        x ^= x >> 29; x &*= 0xBF58476D1CE4E5B9; x ^= x >> 32
        return Int(x % 100_000)
    }

    private var thirdTree: String { world == 2 ? "treeBare" : world == 3 ? "crystalCluster" : "treeRound" }
    private var landmarkName: String { world == 2 ? "landmarkCabins" : world == 3 ? "landmarkObservatory" : "landmarkLodge" }

    private func prop(_ name: String) -> Entity? { Art3D.shared.instance("worlds/world\(world)", "world\(world)_\(name)") }

    private struct Placement { let key: String; let name: String; let d: Double; let x: Double; let yaw: Float; let scale: Float }

    private func placements(from d0: Double, to d1: Double) -> [Placement] {
        var out: [Placement] = []
        let hw = Physics.trackHalfWidth
        // trees and rocks, two depths on each side, a slot every 6 m
        var j = Int(floor(d0 / 6))
        while Double(j) * 6 < d1 {
            for side in [-1.0, 1.0] {
                let sIdx = side < 0 ? 0 : 1
                let h1 = Self.hash(j * 4 + sIdx), h2 = Self.hash(j * 4 + 2 + sIdx)
                let base = Double(j) * 6
                if h1 % 4 != 0 {
                    let kind = h1 % 7
                    let name = kind < 3 ? "treeTall" : kind < 6 ? "treeSmall" : thirdTree
                    out.append(.init(key: "t\(j)\(sIdx)", name: name, d: base + Double(h1 % 5), x: side * (hw + 4.5 + Double(h1 % 97) / 97 * 9),
                                     yaw: Float(h1 % 360) * .pi / 180, scale: 0.85 + Float(h1 % 31) / 31 * 0.4))
                }
                if h2 % 3 != 0 {
                    let name = h2 % 9 == 0 ? "rockLarge" : (h2 % 2 == 0 ? "treeTall" : "treeSmall")
                    out.append(.init(key: "f\(j)\(sIdx)", name: name, d: base + Double(h2 % 6), x: side * (hw + 16 + Double(h2 % 89) / 89 * 26),
                                     yaw: Float(h2 % 360) * .pi / 180, scale: 0.9 + Float(h2 % 23) / 23 * 0.6))
                }
                if h1 % 13 == 0 {
                    out.append(.init(key: "r\(j)\(sIdx)", name: "rockSmall", d: base + 3, x: side * (hw + 2.6), yaw: Float(h1 % 180) * .pi / 90, scale: 0.8))
                }
                // fences in short runs
                if j % 9 == 2 || j % 9 == 3 {
                    out.append(.init(key: "fe\(j)\(sIdx)", name: "fence", d: base + 3, x: side * (hw + 3.0), yaw: .pi / 2, scale: 1))
                }
            }
            if j % 16 == 5 { out.append(.init(key: "l\(j)", name: "lamp", d: Double(j) * 6, x: hw + 2.2, yaw: .pi, scale: 1)) }
            j += 1
        }
        // snowbanks along both edges every 3.6 m (the model extends +X from its origin)
        var b = Int(floor(d0 / 3.6))
        while Double(b) * 3.6 < d1 {
            out.append(.init(key: "bL\(b)", name: "snowbank", d: Double(b) * 3.6, x: -hw + 0.15, yaw: .pi, scale: 1))
            out.append(.init(key: "bR\(b)", name: "snowbank", d: Double(b) * 3.6 + 1.8, x: hw - 0.15, yaw: 0, scale: 1))
            b += 1
        }
        // edge markers every 12 m
        var m = Int(floor(d0 / 12))
        while Double(m) * 12 < d1 {
            out.append(.init(key: "mL\(m)", name: "trackMarker", d: Double(m) * 12, x: -hw - 0.6, yaw: 0, scale: 1.1))
            out.append(.init(key: "mR\(m)", name: "trackMarker", d: Double(m) * 12 + 6, x: hw + 0.6, yaw: 0, scale: 1.1))
            m += 1
        }
        // a sign at the start and one landmark per stretch
        if d0 < 20 && d1 > 20 { out.append(.init(key: "sign", name: "sign", d: 20, x: -hw - 2.4, yaw: .pi / 6, scale: 1.1)) }
        let marks: [Double] = course.endless ? stride(from: 240.0, through: d1 + 400, by: 420).map { $0 } : [max(90, course.length * 0.45)]
        for (i, md) in marks.enumerated() where md >= d0 && md < d1 {
            let side: Double = i % 2 == 0 ? 1 : -1
            out.append(.init(key: "lm\(i)", name: landmarkName, d: md, x: side * (hw + 20), yaw: Float(side) * -.pi / 5, scale: 1))
        }
        return out
    }

    private func updateScenery(camD: Double) {
        var seen = Set<String>()
        for p in placements(from: camD - 6, to: camD + Self.farObjects + 10) {
            seen.insert(p.key)
            let e: Entity
            if let existing = scenery[p.key] { e = existing } else {
                guard let n = prop(p.name) else { continue }
                n.position = [Float(p.x), Float(elev(p.d)), Float(-p.d)]
                n.orientation = simd_quatf(angle: p.yaw, axis: [0, 1, 0])
                n.scale = SIMD3(repeating: p.scale)
                scenery[p.key] = n
                root.addChild(n)
                e = n
            }
            let z = p.d - camD
            setOpacity(e, Float(max(0, min(1, (Self.farObjects + 10 - z) / 45))))
        }
        for (k, e) in scenery where !seen.contains(k) { e.removeFromParent(); scenery[k] = nil }
    }

    private func updateMarkers(camD: Double) {
        let hw = Physics.trackHalfWidth
        var seen = Set<String>()
        for (i, cp) in course.checkpoints.enumerated() where cp > camD - 4 && cp < camD + Self.farObjects {
            for side in [-1.0, 1.0] {
                let key = "\(i)\(side)"
                seen.insert(key)
                if checkpointEntities[key] == nil, let e = Art3D.shared.instance("objects", "obj_checkpoint") {
                    e.position = [Float(side * (hw + 0.5)), Float(elev(cp)), Float(-cp)]
                    e.orientation = simd_quatf(angle: side < 0 ? 0 : .pi, axis: [0, 1, 0])
                    checkpointEntities[key] = e
                    root.addChild(e)
                }
                if let e = checkpointEntities[key] { setOpacity(e, Float(max(0, min(1, (Self.farObjects - (cp - camD)) / 60)))) }
            }
        }
        for (k, e) in checkpointEntities where !seen.contains(k) { e.removeFromParent(); checkpointEntities[k] = nil }

        guard !course.endless else { return }
        let fd = course.length
        if fd > camD - 6 && fd < camD + Self.farObjects + 20 {
            if finish == nil, let e = Art3D.shared.instance("objects", "obj_finishArch") {
                e.position = [0, Float(elev(fd)), Float(-fd)]
                finish = e
                root.addChild(e)
            }
            if let f = finish { setOpacity(f, Float(max(0, min(1, (Self.farObjects + 20 - (fd - camD)) / 60)))) }
        } else if let f = finish {
            f.removeFromParent(); finish = nil
        }
    }

    // MARK: Pip

    private func updatePip(_ c: RideController, st: RideState, pipD: Double) {
        var up = 0.0
        if st.air > 0 && st.airTotal > 0 {
            let p = 1 - st.air / st.airTotal
            let hmax = min(3.0, Physics.gravity * st.airTotal * st.airTotal / 8)
            up = 4 * hmax * p * (1 - p)
        }
        let ground = elev(pipD)
        let g = (elev(pipD - 1) - elev(pipD + 1)) / 2
        let pitch = st.air > 0 ? -atan(g) * 0.4 : -atan(g)
        let yaw = reduceMotion ? 0 : -c.sim.stick * 0.22
        pipRig.position = [Float(st.x), Float(ground + up), Float(-pipD)]
        pipRig.orientation = simd_quatf(angle: Float(yaw), axis: [0, 1, 0]) * simd_quatf(angle: Float(pitch), axis: [1, 0, 0])
        if !c.launched {
            let k = Float(min(1, c.pull / 160))
            pipRig.scale = [1 + k * 0.03, 1 - k * 0.08, 1]
        } else {
            pipRig.scale = [1, 1, 1]
        }
        // sled follows the rig's `sled` joint (launch, spin, wobble)
        if let m = skinned, let s = sled, let p = pip, let cur = Self.jointMatrix(m, "sled") {
            if !sledRestCaptured {
                // the joint's own orientation is not the mesh's: measure it once in the plain riding pose
                if currentClip == "ride_center" && time - clipStarted > 0.15 {
                    sledRestInv = cur.inverse
                    sledRestCaptured = true
                }
                s.transform = .identity
            } else {
                let toRoot = m.transformMatrix(relativeTo: p)
                s.transform = Transform(matrix: toRoot * (cur * sledRestInv) * toRoot.inverse)
            }
        }
        updateJuice(c, st: st, ground: [Float(st.x), Float(ground + 0.04), Float(-pipD)], right: [1, 0, 0], forward: [0, 0, -1])
        if let b = shadow {
            b.position = [Float(st.x), Float(ground + 0.03), Float(-pipD)]
            let k = Float(1 - min(0.6, up / 4))
            b.scale = [k * Self.pipScale, 1, k * Self.pipScale]
            b.orientation = simd_quatf(angle: Float(-atan(g)), axis: [1, 0, 0])
        }
        if var p = spray.components[ParticleEmitterComponent.self] {
            let on = c.launched && st.air <= 0 && c.phase == .riding
            p.mainEmitter.birthRate = on ? Float(min(220, max(0, st.v) * 9)) * (c.rocketActive ? 1.6 : 1) : 0
            spray.components.set(p)
        }
    }

    private func updateClip(_ c: RideController, st: RideState) {
        if lastPhase == .launch && c.phase == .riding { overrideClip = ("launch", time + 0.45) }
        let (name, loops) = desiredClip(c, st: st)
        guard name != currentClip, let pip, let clip = Art3D.shared.clip(name, loops: loops) else { return }
        let target = Self.find(pip, path: clip.path) ?? pip
        target.playAnimation(clip.anim, transitionDuration: reduceMotion ? 0.05 : 0.2, startsPaused: false)
        currentClip = name
        clipStarted = time
    }

    private static func find(_ e: Entity, path: [String]) -> Entity? {
        var cur = e
        for name in path {
            guard let next = cur.children.first(where: { $0.name == name }) else { return nil }
            cur = next
        }
        return cur
    }

    private func desiredClip(_ c: RideController, st: RideState) -> (String, Bool) {
        switch c.phase {
        case .launch:
            return c.loaded ? ("loaded_wobble", true) : (c.pull > 6 ? ("pull", false) : ("ride_center", true))
        case .secondPushOffer, .results:
            // a hit just before the stop: tip off the tube, roll, get up; otherwise slide to a stop and shrug
            let e = endingElapsed(c)
            if endingTumble {
                if e < 1.58 { return ("tumble", false) }
                if e < 2.5 { return ("get_up_start", false) }
                return ("get_up", true)
            }
            return Art3D.shared.clip("slide_stop", loops: false) != nil ? ("slide_stop", false) : ("out_of_steam", false)
        case .levelComplete:
            if endingElapsed(c) < 1.21, Art3D.shared.clip("finish_slide", loops: false) != nil { return ("finish_slide", false) }
            return ("finish_cheer", false)
        default:
            endingStart = nil
        }
        if let o = overrideClip, time < o.until { return (o.name, false) }
        // tucked while turning over; opens back up to the riding pose as it comes upright
        if st.air > 0 && abs(remainder(st.flip, 2 * .pi)) > 0.5 { return ("boost", true) }
        if st.air > 0 && st.trickDone { return ("air_spin", false) }
        if st.wobble > 0 { return ("wobble", true) }
        if c.rocketActive || time < boostUntil { return ("boost", true) }
        let s = c.sim.stick
        if s < -0.3 { return ("ride_lean_left", true) }
        if s > 0.3 { return ("ride_lean_right", true) }
        return ("ride_center", true)
    }

    /// Seconds since the run started ending (first frame of results / level complete); decides tumble vs slide once.
    private func endingElapsed(_ c: RideController) -> Double {
        if endingStart == nil {
            endingStart = time
            endingTumble = (c.state.crashed || time - lastHit < 2.0) && Art3D.shared.clip("tumble", loops: false) != nil
        }
        return time - (endingStart ?? time)
    }

    /// At the end of a run, one of the world's big funny props pops up a little way down the slope.
    private func updateEndProp(_ c: RideController, st: RideState) {
        let ended = c.phase == .results || c.phase == .levelComplete
        guard ended else {
            if c.phase == .riding, let e = endProp { e.removeFromParent(); endProp = nil }
            return
        }
        guard endProp == nil else { return }
        let names: [String]
        switch v2?.artDir {
        case "harbor": names = ["harbor_buoys", "harbor_iceberg"]
        case "timber": names = ["pinewood_logpile", "pinewood_pinecone"]
        case "aurora": names = ["aurora_geode", "aurora_telescope"]
        case "summit": names = ["frostfield_snowball", "frostfield_pip_sculpture"]
        default:
            switch world {
            case 2: names = ["pinewood_logpile", "pinewood_pinecone"]
            case 3: names = ["aurora_geode", "aurora_telescope"]
            default: names = ["frostfield_snowball", "frostfield_pip_sculpture"]
            }
        }
        guard let e = Art3D.shared.instance("endprops", "endprop_\(names.randomElement()!)") else { return }
        let ahead: Float = 16, side: Float = st.x > 0 ? -4.5 : 4.5
        var at = lastGround + lastForward * ahead + lastRight * side
        // sit it on the ground where it lands
        let dAhead = st.d + Double(ahead)
        if let v2 {
            let x = st.x + Double(side)
            at = v2.world(dAhead, x, v2.ground(dAhead, x).y)
        } else {
            at.y = Float(course.smoothElevation(at: dAhead))
        }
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

    // MARK: effects

    private func effect(_ e: RideEvent) {
        switch e {
        case .hit:
            lastHit = time
            squash.v += 4; wobbleYaw.v += Double.random(in: 0...1) > 0.5 ? 7 : -7
            shake = 8
            burst(color: .white, count: 26, image: "fx_hit_puff_2x2", size: 0.35)
        case .coin:
            pop = max(pop, 1)
            burst(color: UIColor(red: 1, green: 0.82, blue: 0.3, alpha: 1), count: 8, image: "fx_coin_sparkle", size: 0.18)
        case .flake, .gem:
            burst(color: UIColor(red: 1, green: 0.86, blue: 0.35, alpha: 1), count: 30, image: "fx_flake_burst", size: 0.25)
        case .pad:
            boostUntil = time + 0.8
            burst(color: UIColor(red: 0.3, green: 0.68, blue: 1, alpha: 1), count: 24, image: "fx_trick_sparkle", size: 0.2)
        case .crystal:
            boostUntil = time + 1.0
            burst(color: UIColor(red: 0.7, green: 0.45, blue: 1, alpha: 1), count: 30, image: "fx_trick_sparkle", size: 0.22)
        case .trickLanded:
            overrideClip = ("land_clean", time + 0.35)
            shake = 4
            burst(color: UIColor(red: 1, green: 0.9, blue: 0.5, alpha: 1), count: 20, image: "fx_trick_sparkle", size: 0.22)
        case .jump, .kicker:
            squash.v -= 3.2          // stretch on takeoff
            shake = 2
        case .landed(let kind, let air):
            squash.v += min(7, 1.6 + air * 3.2) * (kind == .hard ? 1.4 : 1)
            if kind == .hard { wobbleYaw.v += Double.random(in: 0...1) > 0.5 ? 5 : -5 }
        case .flipLanded(let n):
            squash.v += 5
            overrideClip = ("land_clean", time + 0.35)
            shake = 5
            burst(color: UIColor(red: 1, green: 0.85, blue: 0.35, alpha: 1), count: 30 + 10 * abs(n), image: "fx_trick_sparkle", size: 0.26)
        case .crash:
            shake = 14
            squash.v += 6
            burst(color: .white, count: 50, image: "fx_hit_puff_2x2", size: 0.55)
        case .finish:
            burst(color: UIColor(red: 0.2, green: 0.9, blue: 0.66, alpha: 1), count: 40, image: "fx_trick_sparkle", size: 0.25)
        default: break
        }
    }

    private func burst(color: UIColor, count: Int, image: String, size: Float, at: SIMD3<Float>? = nil) {
        guard !reduceMotion else { return }
        let b = Entity()
        var p = ParticleEmitterComponent()
        p.emitterShape = .sphere
        p.emitterShapeSize = [0.3, 0.3, 0.3]
        p.birthDirection = .normal
        p.speed = 3.2
        p.speedVariation = 1.2
        p.burstCount = count
        p.mainEmitter.birthRate = 0
        p.mainEmitter.lifeSpan = 0.55
        p.mainEmitter.size = size
        p.mainEmitter.sizeVariation = size * 0.4
        p.mainEmitter.sizeMultiplierAtEndOfLifespan = 0.3
        p.mainEmitter.acceleration = [0, -3, 0]
        p.mainEmitter.color = .constant(.single(color))
        p.mainEmitter.opacityCurve = .linearFadeOut
        if let t = Art3D.shared.texture("effects", image) { p.mainEmitter.image = t }
        p.burst()
        b.components.set(p)
        b.position = at ?? pipRig.position + [0, 0.8, 0]
        bursts.addChild(b)
        // tidy up once the particles are gone
        Task { @MainActor [weak b] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            b?.removeFromParent()
        }
    }
}

// MARK: - formatVersion 2 maps: Frostfield Summit, Frozen Harbor, Timber Mill Run, Crystal Observatory (TRACK-V2-RULES.md § 4)

extension Ride3DRenderer {
    private static let v2Ahead = 160.0, v2Behind = 30.0

    /// The static map chunks (100 m of d each) sit at the world origin; they are loaded once and culled by d.
    fileprivate func setupMapV2() {
        guard let v2 else { return }
        // night maps: the chunks carry emissive crystals and lamps; a soft rim light keeps Pip readable
        if skyWorld == 3 {
            let rim = PointLight()
            rim.light.color = UIColor(red: 0.75, green: 0.9, blue: 1, alpha: 1)
            rim.light.intensity = 9000
            rim.light.attenuationRadius = 9
            rim.position = [0, 2.4, 2.2]
            pipRig.addChild(rim)
        }
        for i in 0..<20 {
            let name = v2.chunkPrefix + String(format: "%02d", i)
            guard let e = Art3D.shared.instance("\(v2.artDir)/map", name) else { break }
            let d0 = Double(i) * 100, d1 = min(v2.data.courseEnd, d0 + 100)
            e.isEnabled = false
            root.addChild(e)
            mapChunks.append((e, d0, d1))
        }
        mechanics = RideMechanics3D(course: v2, root: root)
    }

    fileprivate func renderV2(_ c: RideController, _ v2: CourseV2, st: RideState, pipD: Double, dt: Double) {
        shake *= pow(0.82, dt * 60)
        // Pip's world position
        let onBase = st.air <= 0 && !st.onPlatform
        let lift = onBase ? v2.vis(pipD, st.x) : 0
        let pipY = (c.launched ? st.y : v2.baseY(pipD)) + lift
        updateCameraV2(c, v2, st: st, pipD: pipD, pipY: pipY, dt: dt)
        for ch in mapChunks { ch.e.isEnabled = ch.d1 > pipD - Self.v2Behind && ch.d0 < pipD + Self.v2Ahead }
        updateObjectsV2(c, v2, st: st, pipD: pipD)
        updateSceneryV2(v2, pipD: pipD)
        updateFinishV2(v2, pipD: pipD)
        mechanics?.update(c, st: st, pipD: pipD, dt: dt)
        updatePipV2(c, v2, st: st, pipD: pipD, pipY: pipY)
    }

    private func yawQ(_ heading: Double) -> simd_quatf { simd_quatf(angle: Float(-heading), axis: [0, 1, 0]) }

    private func updateCameraV2(_ c: RideController, _ v2: CourseV2, st: RideState, pipD: Double, pipY: Double, dt: Double) {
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
        let groundUnder = v2.ground(max(0, camD), camX).y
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
        // aim at Pip (60 % of his sideways offset), then tilt up so he sits at 66 % of the screen height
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
        let offset = atan((CameraRig.pipScreenY - 0.5) * 2 * tan(fov * .pi / 360))
        // roll with banked turns (50 %) and the halfpipe walls (40 % of Pip's roll)
        let wall = onWallRoll(v2, st: st, d: pipD)
        let targetRoll = reduceMotion ? 0 : (-v2.bank(pipD) * 0.5 + wall * 0.25 - c.sim.stick * 0.03)
        camRoll += (targetRoll - camRoll) * min(1, dt * 4)
        camYaw = yaw
        camera.position = pos
        camera.orientation = simd_quatf(angle: Float(yaw), axis: [0, 1, 0])
            * simd_quatf(angle: Float(-(pitchDown - offset)), axis: [1, 0, 0])
            * simd_quatf(angle: Float(camRoll), axis: [0, 0, 1])

        // backdrop: around the camera, turned with its heading
        sky?.position = pos
        let yq = simd_quatf(angle: Float(yaw), axis: [0, 1, 0])
        skyCard?.position = pos
        skyCard?.orientation = yq
        for card in cards {
            let hgt = card.dist * 1.25 / 4
            let bottom = pos.y - card.dist * 0.075 + card.dist * card.lift
            let side = card.drift * Float(sin(time * 0.05))
            card.e.position = pos + yq.act([side, bottom + hgt / 2 - pos.y, -card.dist])
            card.e.orientation = yq
        }
        if let haze {
            let hd: Float = Float(Self.v2Ahead) + 10
            haze.position = pos + yq.act([0, Float(v2.baseY(min(v2.data.courseEnd, pipD + Self.v2Ahead))) - pos.y + 70 * 0.5 - 12, -hd])
            haze.orientation = yq
        }
        snowfall.position = pos + yq.act([0, 9, -20])
    }

    /// Pip's lean on walls and banked turns, capped at about 35° so he stays readable.
    private func pipRoll(_ v2: CourseV2, st: RideState, d: Double) -> Double {
        guard st.air <= 0, !st.onPlatform else { return 0 }
        return max(-0.6, min(0.6, v2.wallAngle(d, st.x) - v2.bank(d)))
    }

    private func onWallRoll(_ v2: CourseV2, st: RideState, d: Double) -> Double {
        guard st.air <= 0, !st.onPlatform else { return 0 }
        return v2.wallAngle(d, st.x)
    }

    // MARK: objects

    private func modelV2(_ t: String) -> (dir: String, name: String)? {
        switch t {
        case "ring": ("\(v2?.artDir ?? "aurora")/objects", "obj_ring")
        case "roller": ("objects", "obj_roller")
        case "coin": ("objects", "obj_coin"); case "gem": ("objects", "obj_gem"); case "goldenFlake": ("objects", "obj_flake")
        case "boostPad": ("objects", "obj_boostPad"); case "crystalPad": ("objects", "obj_crystalPad")
        case "tree": ("objects", "obj_tree"); case "rock": ("objects", "obj_rock"); case "snowman": ("objects", "obj_snowman")
        case "log": ("objects", "obj_log"); case "chimney": ("summit/objects", "obj_chimney")
        case "target": ("summit/objects", "obj_target")
        default: nil
        }
    }

    /// Slope (dy/dd) of the surface an object stands on: a platform's own slope or the base ground.
    private func slopeV2(_ v2: CourseV2, _ d: Double, _ x: Double, _ y: Double) -> Double {
        if let p = v2.platformAt(d, x), abs(p.top - y) < 0.3 { return (p.p.y1 - p.p.y0) / (p.p.d1 - p.p.d0) }
        return (v2.baseY(d + 0.5) - v2.baseY(d - 0.5))
    }

    private func makeObjectV2(_ o: CourseV2Data.Object) -> Entity? {
        let holder = Entity()
        if o.type == "kicker" {
            guard o.style != "skijump" else { return holder }      // the ski-jump deck is part of the map
            let wide = (o.width ?? 3) > 6.5
            guard let m = Art3D.shared.instance("summit/objects", wide ? "obj_kickerWide" : "obj_kicker") else { return nil }
            m.scale = [Float((o.width ?? 3) / (wide ? 12 : 3)), Float(o.lipHeight ?? 1), Float((o.rampLength ?? 4) / 4)]
            holder.addChild(m)
            return holder
        }
        guard let k = modelV2(o.type), let m = Art3D.shared.instance(k.dir, k.name) else { return nil }
        holder.addChild(m)
        if o.type == "log", let x0 = o.x0, let x1 = o.x1 { m.scale = [Float((x1 - x0) * 1.04 / 6.82), 1, 1] }
        if let r = TrackV2.radius[o.type] {
            let w = Float(r * 2.4)
            let b = ModelEntity(mesh: Art3D.shared.groundPlane(w, w * 0.8), materials: [blobMat])
            b.position = [0, 0.03, 0]
            holder.addChild(b)
        }
        return holder
    }

    private func updateObjectsV2(_ c: RideController, _ v2: CourseV2, st: RideState, pipD: Double) {
        let taken = c.sim.taken
        let t = st.t
        var seen = Set<String>()
        for o in v2.objects(between: pipD - 8, pipD + Self.farObjects) {
            let hit = taken.contains(o.id)
            let pickup = o.type == "coin" || o.type == "gem" || o.type == "goldenFlake"
            if hit && pickup { continue }
            seen.insert(o.id)
            let e: Entity
            if let existing = objectEntities[o.id] { e = existing } else {
                guard let n = makeObjectV2(o) else { continue }
                objectEntities[o.id] = n
                root.addChild(n)
                e = n
            }
            var d = o.d, y = o.y
            var rot = yawQ(v2.heading(o.d))
            switch o.type {
            case "coin", "gem":
                y += -0.3 + (reduceMotion ? 0 : 0.12 * sin(t * 4 + o.d))
                if !reduceMotion { rot = rot * simd_quatf(angle: Float(t * 3.1 + o.d), axis: [0, 1, 0]) }
            case "goldenFlake":
                y += -0.25 + (reduceMotion ? 0 : 0.12 * sin(t * 3 + o.d))
                if !reduceMotion { rot = rot * simd_quatf(angle: Float(sin(t * 1.4 + o.d) * 0.5), axis: [0, 1, 0]) }
            case "boostPad", "crystalPad":
                d = o.d + 1.5
                rot = rot * simd_quatf(angle: Float(atan(slopeV2(v2, d, o.x, o.y))), axis: [1, 0, 0])
            case "kicker":
                let rl = o.rampLength ?? 4
                d = o.d - rl / 2
                y = v2.ground(d, o.x, below: o.y + 0.3).y
                rot = rot * simd_quatf(angle: Float(atan(slopeV2(v2, d, o.x, y))), axis: [1, 0, 0])
            case "target":
                rot = rot * simd_quatf(angle: Float(atan(slopeV2(v2, o.d, o.x, o.y))), axis: [1, 0, 0])
                y += 0.02
            case "ring":
                break   // upright, yaw only (map review note 1); origin = ring centre
            default: break
            }
            if hit && TrackV2.radius[o.type] != nil {
                let side: Float = o.x > st.x ? -1 : 1
                rot = rot * simd_quatf(angle: side * 1.1, axis: [0, 0, 1])
            }
            let ox = o.type == "log" ? ((o.x0 ?? 0) + (o.x1 ?? 0)) / 2 : o.x
            e.position = v2.world(d, ox, y)
            e.orientation = rot
            let z = o.d - pipD
            var op = Float(max(0, min(1, (Self.farObjects - z) / (Self.farObjects - CameraRig.fogStart))))
            if hit && TrackV2.radius[o.type] != nil { op = min(op, 0.6) }
            setOpacity(e, op)
        }
        for (id, e) in objectEntities where !seen.contains(id) { e.removeFromParent(); objectEntities[id] = nil }
    }

    private func updateSceneryV2(_ v2: CourseV2, pipD: Double) {
        var seen = Set<String>()
        for (i, s) in v2.data.scenery.enumerated() where s.d > pipD - Self.v2Behind && s.d < pipD + Self.v2Ahead {
            let key = "v2s\(i)"
            seen.insert(key)
            if scenery[key] == nil {
                let prefix = String(s.asset.split(separator: "_", maxSplits: 1).first ?? "world1")
                let dir = prefix.hasPrefix("world") ? "worlds/\(prefix)" : "\(v2.artDir)/assets"
                guard let model = Art3D.shared.instance(dir, s.asset), s.pos.count == 3 else { continue }
                let n: Entity
                if s.asset == "timber_waterwheel" {
                    // turns about its hub (0, 6.9, 0), axle across the track (map review note)
                    n = Entity()
                    let hub = Entity()
                    hub.position = [0, 6.9, 0]
                    model.position = [0, -6.9, 0]
                    hub.addChild(model)
                    n.addChild(hub)
                    spinners.append(hub)
                } else { n = model }
                n.position = [Float(s.pos[0]), Float(s.pos[1]), Float(s.pos[2])]
                n.orientation = simd_quatf(angle: Float(s.yaw), axis: [0, 1, 0])
                n.scale = SIMD3(repeating: Float(s.scale))
                scenery[key] = n
                root.addChild(n)
            }
            if let e = scenery[key] { setOpacity(e, Float(max(0, min(1, (Self.v2Ahead - (s.d - pipD)) / 40)))) }
        }
        for (k, e) in scenery where !seen.contains(k) { e.removeFromParent(); scenery[k] = nil }
        spinners.removeAll { $0.parent?.parent == nil }
        if !reduceMotion {
            for h in spinners { h.orientation = simd_quatf(angle: Float(-time * 0.25 * 2 * .pi), axis: [1, 0, 0]) }
        }
    }

    private func updateFinishV2(_ v2: CourseV2, pipD: Double) {
        let fd = controller?.course.length ?? v2.length
        if fd > pipD - 10 && fd < pipD + Self.v2Ahead {
            if finishV2 == nil, let e = Art3D.shared.instance("objects", "obj_finishArch") {
                e.position = v2.world(fd, 0, v2.baseY(fd))
                e.orientation = yawQ(v2.heading(fd))
                finishV2 = e
                root.addChild(e)
            }
        } else if let f = finishV2 { f.removeFromParent(); finishV2 = nil }
    }

    // MARK: Pip

    private func updatePipV2(_ c: RideController, _ v2: CourseV2, st: RideState, pipD: Double, pipY: Double) {
        let inAir = st.air > 0
        let h = v2.heading(pipD)
        let pitch: Double
        if inAir {
            pitch = atan2(st.vy, max(0.1, st.vd)) * 0.6
        } else if st.onPlatform, let p = v2.platformAt(pipD, st.x) {
            pitch = atan((p.p.y1 - p.p.y0) / (p.p.d1 - p.p.d0))
        } else {
            pitch = atan((v2.baseY(pipD + 1) - v2.baseY(pipD - 1)) / 2)
        }
        let roll = pipRoll(v2, st: st, d: pipD)
        let steerYaw = reduceMotion ? 0 : -c.sim.stick * 0.22
        // secondary motion: lean into turns, wobble after knocks, bob with speed over the snow
        let dt = frameDt
        let live = c.phase == .riding && !reduceMotion
        lean.step(dt, target: live ? -c.sim.stick * 0.28 : 0)
        wobbleYaw.step(dt, target: 0)
        squash.step(dt, target: 0)
        pop = max(0, pop - dt * 6)
        var bob = 0.0, bobPitch = 0.0
        if live && !inAir {
            bobPhase += dt * (5 + st.v * 0.45)
            let amp = min(1, st.v / 14)
            bob = abs(sin(bobPhase)) * 0.045 * amp
            bobPitch = sin(bobPhase * 0.5) * 0.05 * amp
        }
        let base = yawQ(h) * simd_quatf(angle: Float(steerYaw + wobbleYaw.x * 0.12), axis: [0, 1, 0])
            * simd_quatf(angle: Float(pitch + bobPitch), axis: [1, 0, 0]) * simd_quatf(angle: Float(roll + lean.x), axis: [0, 0, 1])
        // the flip turns the rider about the body's middle, not the feet (front flip = nose down)
        let flipQ = simd_quatf(angle: Float(-st.flip), axis: [1, 0, 0])
        let full = base * flipQ
        let mid: SIMD3<Float> = [0, 0.62 * Self.pipScale, 0]
        pipRig.position = v2.world(pipD, st.x, pipY + bob) + base.act(mid) - full.act(mid)
        pipRig.orientation = full
        if !c.launched {
            let k = Float(min(1, c.pull / 160))
            pipRig.scale = [1 + k * 0.03, 1 - k * 0.08, 1]
        } else {
            let q = Float(max(-0.6, min(1, squash.x)))
            let p = Float(sin(min(1, pop) * .pi) * 0.05)
            pipRig.scale = [1 + q * 0.14 + p, 1 - q * 0.24 + p, 1 + q * 0.14 + p]
        }
        if let m = skinned, let s = sled, let p = pip, let cur = Self.jointMatrix(m, "sled") {
            if !sledRestCaptured {
                if currentClip == "ride_center" && time - clipStarted > 0.15 { sledRestInv = cur.inverse; sledRestCaptured = true }
                s.transform = .identity
            } else {
                let toRoot = m.transformMatrix(relativeTo: p)
                s.transform = Transform(matrix: toRoot * (cur * sledRestInv) * toRoot.inverse)
            }
        }
        do {
            let g0 = v2.ground(pipD, st.x, below: pipY + 0.2)
            let gy0 = g0.y + (g0.p == nil ? v2.vis(pipD, st.x) : 0)
            updateJuice(c, st: st, ground: v2.world(pipD, st.x, gy0 + 0.04), right: [Float(cos(h)), 0, Float(sin(h))], forward: [Float(sin(h)), 0, Float(-cos(h))])
        }
        if let b = shadow {
            let g = v2.ground(pipD, st.x, below: pipY + 0.2)
            let gy = g.y + (g.p == nil ? v2.vis(pipD, st.x) : 0)
            let above = max(0, pipY - gy)
            b.position = v2.world(pipD, st.x, gy + 0.03)
            let k = Float(1 - min(0.7, above / 6))
            b.scale = [k * Self.pipScale, 1, k * Self.pipScale]
            b.orientation = yawQ(h) * simd_quatf(angle: Float(atan(slopeV2(v2, pipD, st.x, gy))), axis: [1, 0, 0])
            b.isEnabled = above < 12
        }
        if var p = spray.components[ParticleEmitterComponent.self] {
            let on = c.launched && !inAir && c.phase == .riding
            p.mainEmitter.birthRate = on ? Float(min(220, max(0, st.v) * 9)) * (c.rocketActive ? 1.6 : 1) : 0
            spray.components.set(p)
        }
    }
}


// MARK: - Snow groove trail

/// A soft groove ribbon behind the tube: points every 0.5 m on the ground; a jump starts a new
/// segment, and old segments fade out.
@MainActor
final class TrailRibbon {
    let root = Entity()
    private var edges: [(SIMD3<Float>, SIMD3<Float>)] = []
    private var current: ModelEntity?
    private var old: [(e: ModelEntity, born: Double)] = []
    private var last: SIMD3<Float>?
    private var material: UnlitMaterial

    init() {
        let r = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 4))
        let img = r.image { ctx in
            let c1 = UIColor(red: 0.55, green: 0.66, blue: 0.82, alpha: 0)
            let c2 = UIColor(red: 0.55, green: 0.66, blue: 0.82, alpha: 0.5)
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [c1.cgColor, c2.cgColor, c2.cgColor, c1.cgColor] as CFArray, locations: [0, 0.35, 0.65, 1])!
            ctx.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 32, y: 0), options: [])
        }
        var m = UnlitMaterial()
        if let cg = img.cgImage, let t = try? TextureResource.generate(from: cg, options: .init(semantic: .color)) {
            m.color = .init(tint: .white, texture: .init(t))
        } else {
            m.color = .init(tint: UIColor(red: 0.55, green: 0.66, blue: 0.82, alpha: 0.35))
        }
        m.blending = .transparent(opacity: 1.0)
        m.faceCulling = .none
        material = m
    }

    /// The designer's groove texture (tileable along V, alpha edges) replaces the plain gradient.
    func useMaterial(_ m: UnlitMaterial) {
        material = m
        vScale = 0.5
    }
    private var vScale: Float = 1

    func update(pos: SIMD3<Float>, right: SIMD3<Float>, onGround: Bool, time: Double) {
        // fade and drop old segments
        old.removeAll { item in
            let age = time - item.born
            if age > 3 { item.e.removeFromParent(); return true }
            item.e.components.set(OpacityComponent(opacity: Float(max(0, 1 - age / 3))))
            return false
        }
        guard onGround else {
            if let cur = current { old.append((cur, time)); current = nil }
            edges.removeAll(); last = nil
            return
        }
        if let l = last, simd_distance(l, pos) < 0.5 { return }
        if let l = last, simd_distance(l, pos) > 6 { // teleport (restart, second push): start fresh
            if let cur = current { old.append((cur, time)); current = nil }
            edges.removeAll()
        }
        last = pos
        let half = right * 0.45
        edges.append((pos - half, pos + half))
        if edges.count > 90 { edges.removeFirst(edges.count - 90) }
        guard edges.count >= 2 else { return }
        var p: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = [], n: [SIMD3<Float>] = [], idx: [UInt32] = []
        for (i, e) in edges.enumerated() {
            p.append(e.0); p.append(e.1)
            let v = Float(i) * 0.5 * vScale
            uv.append([0, v]); uv.append([1, v])
            n.append([0, 1, 0]); n.append([0, 1, 0])
            if i > 0 {
                let a = UInt32((i - 1) * 2), b = a + 1, c = a + 2, d = a + 3
                idx += [a, c, b, b, c, d]
            }
        }
        var desc = MeshDescriptor(name: "trail")
        desc.positions = MeshBuffers.Positions(p)
        desc.normals = MeshBuffers.Normals(n)
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uv)
        desc.primitives = .triangles(idx)
        guard let mesh = try? MeshResource.generate(from: [desc]) else { return }
        if let cur = current { cur.model?.mesh = mesh } else {
            let e = ModelEntity(mesh: mesh, materials: [material])
            root.addChild(e)
            current = e
        }
    }
}

/// A damped spring (unit mass) for the rider's secondary motion.
struct RiderSpring {
    var x = 0.0, v = 0.0
    let k: Double, damping: Double
    init(k: Double, damping: Double) { self.k = k; self.damping = damping }
    mutating func step(_ dt: Double, target: Double) {
        // two half steps keep it stable at low frame rates
        for _ in 0..<2 {
            let h = dt / 2
            v += (k * (target - x) - damping * v) * h
            x += v * h
        }
    }
}
