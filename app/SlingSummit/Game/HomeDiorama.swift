// HomeDiorama.swift
// Sling Summit — the 3D Base Camp behind the Home screen (Phase 2). Pip idles in the sling at
// the top of the mountain; tap him and he cheers; an upgrade sets off a celebration.
// Built from the 3D package's props until the designer's Base Camp (`homeCam`, `pipSpot`,
// `slingSpot` locators) arrives; then `buildSet()` loads that file instead.

import SwiftUI
import RealityKit
import Combine

@MainActor
final class HomeDiorama: ObservableObject {
    let view: ARView
    private let root = AnchorEntity(world: .zero)
    private let camera = PerspectiveCamera()
    private let rig = Entity()
    private var pip: Entity?
    private var sledKey: String
    private var clip = ""
    private var cheerUntil: Double = 0
    private var time: Double = 0
    private var updateSub: Cancellable?
    private let bursts = Entity()
    private(set) var ready = false

    init(sledKey: String) {
        self.sledKey = sledKey
        view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableCameraGrain, .disableGroundingShadows]
        view.environment.background = .color(UIColor(red: 0xDD / 255, green: 0xEE / 255, blue: 0xFB / 255, alpha: 1))
        view.environment.lighting.intensityExponent = 0.2
        view.scene.addAnchor(root)
        camera.camera.fieldOfViewInDegrees = 40
        camera.camera.far = 1500
        camera.look(at: [0, 1.5, -1.5], from: [0, 3.4, 12.5], relativeTo: nil)
        root.addChild(camera)
        let sun = DirectionalLight()
        sun.light.color = UIColor(red: 1, green: 0.97, blue: 0.92, alpha: 1)
        sun.light.intensity = 3200
        sun.look(at: .zero, from: [-4, 7, 6], relativeTo: nil)
        root.addChild(sun)
        root.addChild(bursts)
        ready = buildSet()
        resume()
    }

    func resume() {
        guard ready, updateSub == nil else { return }
        updateSub = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] e in
            let dt = e.deltaTime
            MainActor.assumeIsolated { self?.frame(dt) }
        }
    }

    func stop() { updateSub?.cancel(); updateSub = nil }

    /// The equipped sled changed in the Wardrobe.
    func setSled(_ key: String) {
        guard key != sledKey, let p = pip else { return }
        sledKey = key
        p.children.filter { $0.name == "homeSled" }.forEach { $0.removeFromParent() }
        attachSled(to: p)
    }

    /// Tap on Pip: a cheer.
    func poke() { play("finish_cheer", loops: false); cheerUntil = time + 1.8 }

    /// Bought an upgrade: cheer, confetti and sparkles around Pip.
    func celebrate() {
        poke()
        burst(image: "fx_confetti_4x2", count: 60, size: 0.12, colors: [.white])
        burst(image: "fx_trick_sparkle", count: 40, size: 0.16, colors: [UIColor(red: 1, green: 0.85, blue: 0.35, alpha: 1)])
    }

    // MARK: set

    private func buildSet() -> Bool {
        let a = Art3D.shared
        // sky and far mountains
        let tex = "worlds/world1/textures"
        let sky = ModelEntity(mesh: .generateSphere(radius: 900), materials: [Art3D.unlit(a.texture(tex, "tex_world1_sky"), twoSided: true)])
        sky.scale = [-1, 1, 1]
        root.addChild(sky)
        for (name, dist, lift) in [("far", 420 as Float, 0.02 as Float), ("mid", 300, 0.0), ("near", 210, -0.02)] {
            guard let t = a.texture(tex, "tex_world1_mountains_\(name)") else { continue }
            let w = dist * 1.6
            let e = ModelEntity(mesh: .generatePlane(width: w, height: w / 4), materials: [Art3D.unlit(t, transparent: true, twoSided: true)])
            e.position = [0, w / 8 - dist * 0.12 + dist * lift, -dist]
            root.addChild(e)
        }
        // the summit: a snowy ridge, the packed launch deck and the drop in front
        let snow = Art3D.unlit(a.texture(tex, "tex_world1_snow"), tiled: true)
        let ground = ModelEntity(mesh: tiledPlane(240, 240, tile: 6), materials: [snow])
        ground.position = [0, 0, -60]
        root.addChild(ground)
        let deck = ModelEntity(mesh: tiledPlane(5, 14, tile: 4), materials: [Art3D.unlit(a.texture(tex, "tex_world1_packed"), tiled: true)])
        deck.position = [0, 0.01, -2]
        root.addChild(deck)

        // props (the World 1 kit): lodge, pines, fence, lamps, sign, markers
        func prop(_ n: String, _ p: SIMD3<Float>, yaw: Float = 0, s: Float = 1) {
            guard let e = a.instance("worlds/world1", "world1_\(n)") else { return }
            e.position = p; e.orientation = simd_quatf(angle: yaw, axis: [0, 1, 0]); e.scale = SIMD3(repeating: s)
            root.addChild(e)
        }
        prop("landmarkLodge", [-7.5, 0, -9], yaw: 0.5)
        prop("treeTall", [5.5, 0, -6], s: 1.2); prop("treeTall", [8, 0, -11], s: 1.4); prop("treeSmall", [4.2, 0, -2.5])
        prop("treeRound", [-4.4, 0, -2.2], s: 0.9); prop("treeTall", [-11, 0, -16], s: 1.5); prop("treeSmall", [11, 0, -4])
        prop("treeTall", [2.5, 0, -24], s: 1.3); prop("treeSmall", [-2, 0, -28])
        prop("fence", [-3.2, 0, 1.2], yaw: .pi / 2); prop("fence", [3.2, 0, 1.2], yaw: .pi / 2)
        prop("lamp", [2.6, 0, -0.5], yaw: -.pi / 2); prop("lamp", [-2.6, 0, -4], yaw: .pi / 2)
        prop("sign", [3.4, 0, 1.6], yaw: -0.6, s: 1.1)
        prop("rockSmall", [-2.8, 0, 2.4], yaw: 0.8); prop("trackMarker", [1.9, 0, -6]); prop("trackMarker", [-1.9, 0, -6])

        // the sling, turned to face the camera, with Pip in the pouch
        let holder = Entity()
        holder.orientation = simd_quatf(angle: .pi, axis: [0, 1, 0])
        root.addChild(holder)
        if let sling = a.instance("objects", "obj_sling") {
            sling.scale = SIMD3(repeating: 1.25)
            holder.addChild(sling)
        }
        guard let p = a.instance("pip", "pip") else { return false }
        p.scale = SIMD3(repeating: 1.25)
        rig.addChild(p)
        holder.addChild(rig)
        pip = p
        attachSled(to: p)
        let blob = ModelEntity(mesh: a.groundPlane(1.9, 1.5), materials: [Art3D.unlit(a.texture("effects", "fx_blob_shadow"), transparent: true)])
        blob.position = [0, 0.02, 0]
        holder.addChild(blob)
        for (n, l) in [("idle_home", true), ("finish_cheer", false), ("wardrobe_pose", true)] { _ = a.clip(n, loops: l) }
        play("idle_home", loops: true)

        // gentle snowfall
        var s = ParticleEmitterComponent()
        s.emitterShape = .box
        s.emitterShapeSize = [16, 0.2, 14]
        s.birthLocation = .volume
        s.birthDirection = .world
        s.emissionDirection = [0, -1, 0]
        s.speed = 0.6
        s.mainEmitter.birthRate = UIAccessibility.isReduceMotionEnabled ? 0 : 60
        s.mainEmitter.lifeSpan = 7
        s.mainEmitter.size = 0.05
        s.mainEmitter.sizeVariation = 0.025
        s.mainEmitter.acceleration = [0, -0.3, 0]
        s.mainEmitter.color = .constant(.single(UIColor(white: 1, alpha: 0.95)))
        s.mainEmitter.opacityCurve = .gradualFadeInOut
        if let t = a.texture("effects", "fx_snow_mid") { s.mainEmitter.image = t }
        let snowfall = Entity()
        snowfall.components.set(s)
        snowfall.position = [0, 7, -2]
        root.addChild(snowfall)
        return true
    }

    private func attachSled(to p: Entity) {
        guard let s = Art3D.shared.instance("pip", "sled_\(sledKey)") ?? Art3D.shared.instance("pip", "sled_classic") else { return }
        s.name = "homeSled"
        p.addChild(s)
    }

    private func tiledPlane(_ w: Float, _ d: Float, tile: Float) -> MeshResource {
        var desc = MeshDescriptor(name: "plane")
        desc.positions = MeshBuffers.Positions([[-w / 2, 0, -d / 2], [w / 2, 0, -d / 2], [-w / 2, 0, d / 2], [w / 2, 0, d / 2]])
        desc.normals = MeshBuffers.Normals([[0, 1, 0], [0, 1, 0], [0, 1, 0], [0, 1, 0]])
        desc.textureCoordinates = MeshBuffers.TextureCoordinates([[0, 0], [w / tile, 0], [0, d / tile], [w / tile, d / tile]])
        desc.primitives = .triangles([0, 2, 1, 1, 2, 3])
        return (try? MeshResource.generate(from: [desc])) ?? .generatePlane(width: w, depth: d)
    }

    // MARK: animation

    private func frame(_ dt: Double) {
        time += dt
        if clip != "idle_home" && time > cheerUntil { play("idle_home", loops: true) }
        // a slow breath of the camera so the scene feels alive
        if !UIAccessibility.isReduceMotionEnabled {
            let k = Float(sin(time * 0.25)) * 0.12
            camera.look(at: [0, 1.5, -1.5], from: [k, 3.4 + k * 0.3, 12.5], relativeTo: nil)
        }
    }

    private func play(_ name: String, loops: Bool) {
        guard let p = pip, let c = Art3D.shared.clip(name, loops: loops) else { return }
        var target: Entity = p
        for n in c.path { if let next = target.children.first(where: { $0.name == n }) { target = next } }
        target.playAnimation(c.anim, transitionDuration: 0.25, startsPaused: false)
        clip = name
    }

    private func burst(image: String, count: Int, size: Float, colors: [UIColor]) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        var p = ParticleEmitterComponent()
        p.emitterShape = .sphere
        p.emitterShapeSize = [0.4, 0.4, 0.4]
        p.birthDirection = .normal
        p.speed = 3.5
        p.speedVariation = 1.5
        p.burstCount = count
        p.mainEmitter.birthRate = 0
        p.mainEmitter.lifeSpan = 1.4
        p.mainEmitter.size = size
        p.mainEmitter.sizeVariation = size * 0.4
        p.mainEmitter.acceleration = [0, -4, 0]
        p.mainEmitter.color = .constant(.single(colors.first ?? .white))
        p.mainEmitter.opacityCurve = .linearFadeOut
        if let t = Art3D.shared.texture("effects", image) { p.mainEmitter.image = t }
        p.burst()
        let e = Entity()
        e.components.set(p)
        e.position = [0, 1.6, 0]
        bursts.addChild(e)
        Task { @MainActor [weak e] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            e?.removeFromParent()
        }
    }
}

struct HomeDioramaView: UIViewRepresentable {
    let diorama: HomeDiorama
    func makeUIView(context: Context) -> ARView { diorama.view }
    func updateUIView(_ uiView: ARView, context: Context) {}
}
