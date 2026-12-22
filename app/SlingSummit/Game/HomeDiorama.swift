// HomeDiorama.swift
// Sling Summit — the 3D Base Camp behind the Home screen (Phase 2). The rider idles in the sling
// on the deck, three friends wait by the lodge, the chimney smokes and the lights sway.
// Art: Resources/Art3D/basecamp/basecamp.usdz (camera `homeCam`, locators `slingSpot`, `pipSpot`,
// `chestSpot`, `riderSpot_1…3`, a 4 s ambient loop). The free box stands on the pedestal at `chestSpot`.
// Owner: agent 4; sling, sled and rider: HomeDiorama+Gear.swift, agent 5 (docs/OWNERS.md).
// If the Base Camp file is missing, a simple set is built from the World 1 kit instead.

import SwiftUI
import RealityKit
import Combine

@MainActor
final class HomeDiorama: ObservableObject {
    let view: ARView
    let root = AnchorEntity(world: .zero)
    let camera = PerspectiveCamera()
    let rig = Entity()           // holds the rider, at pipSpot
    let slingHolder = Entity()   // holds the sling tier, at slingSpot
    var pip: Entity?
    var friends: [Entity] = []
    var friendSpots: [Transform] = []
    var sledKey: String
    var riderKey: String?
    var baseCamp = false
    var clip = ""
    var busyUntil: Double = 0
    var nextIdle: Double = 9
    var time: Double = 0
    var updateSub: Cancellable?
    let bursts = Entity()
    /// The free box: `boxSpot` stands on the pedestal, `boxBody` hops and wiggles in it.
    enum BoxState { case hidden, waiting, ready }
    let boxSpot = Entity()
    let boxBody = Entity()
    var box: FreeBoxModel?
    var boxGlow: ModelEntity?
    var boxState = BoxState.hidden
    var wiggleStart = -10.0
    var readySince = 0.0
    var camPos: SIMD3<Float> = [0.9, 3.6, -12.4]
    var camLook: SIMD3<Float> = [0, 0.377, 1.0]
    var ready = false

    static let pipScale: Float = 1.25

    /// The sling and the map's sled come with showGear, which Home calls when it appears.
    init(sledKey: String, riderKey: String? = nil) {
        self.sledKey = sledKey
        self.riderKey = riderKey
        view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableCameraGrain, .disableGroundingShadows]
        view.environment.background = .color(UIColor(red: 0x9C / 255, green: 0xCB / 255, blue: 0xF2 / 255, alpha: 1))
        view.environment.lighting.intensityExponent = 0.2
        view.scene.addAnchor(root)
        camera.camera.far = 3000
        root.addChild(camera)
        let sun = DirectionalLight()
        sun.light.color = UIColor(red: 1, green: 0.97, blue: 0.92, alpha: 1)
        sun.light.intensity = 3000
        sun.look(at: .zero, from: [4, 8, -7], relativeTo: nil)
        root.addChild(sun)
        root.addChild(bursts)
        root.addChild(slingHolder)
        root.addChild(rig)
        boxSpot.position = [1.32, 0.52, -0.95]      // until the Base Camp says better
        baseCamp = buildBaseCamp()
        ready = baseCamp || buildFallback()
        addBox()
        if ready {
            placeRider()
            for (n, l) in [("idle_home", true), ("finish_cheer", false), ("upgrade_cheer", false),
                           ("idle_home_2", false), ("idle_home_3", false), ("idle_home_4", false)] { _ = Art3D.shared.clip(n, loops: l) }
            play("idle_home", loops: true)
            addSnowfall()
        }
        aimCamera()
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

    /// Tap on the rider: a cheer.
    func poke() { play("finish_cheer", loops: false); busyUntil = time + 1.8 }

    /// Bought an upgrade: the upgrade cheer, a burst behind the sling, confetti and sparkles.
    func celebrate() {
        if Art3D.shared.clip("upgrade_cheer", loops: false) != nil { play("upgrade_cheer", loops: false); busyUntil = time + 1.6 }
        else { poke() }
        flashBurst()
        burst(image: "fx_confetti_4x2", count: 60, size: 0.12, colors: [.white])
        burst(image: "fx_trick_sparkle", count: 40, size: 0.16, colors: [UIColor(red: 1, green: 0.85, blue: 0.35, alpha: 1)])
    }

    // MARK: set

    func buildBaseCamp() -> Bool {
        let a = Art3D.shared
        guard let scene = a.instance("basecamp", "basecamp") else { return false }
        root.addChild(scene)
        // homeCam: (0.9, 3.6, −12.4) looking at (0, 0.377, 1.0), 50° vertical (the README values)
        if let cam = scene.findEntity(named: "homeCam") {
            let p = cam.position(relativeTo: nil)
            if simd_length(p) > 1 { camPos = p }
        }
        camera.camera.fieldOfViewInDegrees = 50
        addBackdrop()
        // locators: identity faces game −Z (toward the camera); yaw about +Y
        if let s = scene.findEntity(named: "slingSpot") { slingHolder.transform = Transform(matrix: s.transformMatrix(relativeTo: nil)) }
        if let p = scene.findEntity(named: "pipSpot") { rig.transform = Transform(matrix: p.transformMatrix(relativeTo: nil)) }
        else { rig.position = [0, 0, -0.32] }
        friendSpots = (1...3).compactMap { i in scene.findEntity(named: "riderSpot_\(i)").map { Transform(matrix: $0.transformMatrix(relativeTo: nil)) } }
        // the free box stands on the pedestal
        if let c = scene.findEntity(named: "chestSpot") { boxSpot.transform = Transform(matrix: c.transformMatrix(relativeTo: nil)) }
        // the 4 s ambient loop (smoke, flames, lanterns, flags, light strands)
        playAll(scene)
        placeFriends()
        return true
    }

    /// Sky and far mountains: the Summit backdrop (a 300 m shell) centred on homeCam and turned 180° to face the lodge.
    /// Unlit and not tone mapped, so it keeps the colours of backdrop_summit.jpg.
    func addBackdrop() {
        guard let shell = Art3D.shared.instance("summit", "backdrop_summit"),
              let url = Bundle.main.url(forResource: "backdrop_summit", withExtension: "jpg", subdirectory: "Art3D/summit"),
              let tex = try? TextureResource.load(contentsOf: url, withName: nil, options: .init(semantic: .color)) else { return }
        var m = UnlitMaterial(applyPostProcessToneMap: false)
        m.color = .init(texture: .init(tex))
        m.faceCulling = .none
        Self.setMaterial(m, on: shell)
        shell.position = camPos
        shell.orientation = simd_quatf(angle: .pi, axis: [0, 1, 0])
        root.addChild(shell)
    }

    static func setMaterial(_ m: UnlitMaterial, on e: Entity) {
        if var model = e.components[ModelComponent.self] {
            model.materials = Array(repeating: m, count: max(1, model.materials.count))
            e.components.set(model)
        }
        for c in e.children { setMaterial(m, on: c) }
    }

    /// Three riders the player isn't wearing hang out by the lodge.
    func placeFriends() {
        friends.forEach { $0.removeFromParent() }
        friends = []
        let keys = Skin.riderKeys.filter { $0 != riderKey }
        for (i, spot) in friendSpots.enumerated() where i < keys.count {
            guard let r = Art3D.shared.rider(keys[i]) else { continue }
            r.scale = SIMD3(repeating: Self.pipScale)
            let holder = Entity()
            holder.transform = spot
            holder.addChild(r)
            if let s = Art3D.shared.instance("pip", "sled_classic") { r.addChild(s) }
            root.addChild(holder)
            friends.append(holder)
            if let c = Art3D.shared.clip("idle_home", loops: true) {
                let ctl = (Self.find(r, path: c.path) ?? r).playAnimation(c.anim, transitionDuration: 0, startsPaused: false)
                ctl.time = Double(i) * 1.3   // out of step with each other
            }
        }
    }

    /// A simple set from the World 1 kit, for when basecamp.usdz is missing.
    func buildFallback() -> Bool {
        let a = Art3D.shared
        let tex = "worlds/world1/textures"
        let sky = ModelEntity(mesh: .generateSphere(radius: 900), materials: [Art3D.unlit(a.texture(tex, "tex_world1_sky"), twoSided: true)])
        sky.scale = [-1, 1, 1]
        root.addChild(sky)
        let ground = ModelEntity(mesh: .generatePlane(width: 240, depth: 240), materials: [Art3D.unlit(a.texture(tex, "tex_world1_snow"))])
        ground.position = [0, 0, 60]
        root.addChild(ground)
        for (n, p) in [("landmarkLodge", SIMD3<Float>(7.5, 0, 9)), ("treeTall", [-5.5, 0, 6]), ("treeTall", [-8, 0, 11]), ("treeSmall", [-4.2, 0, 2.5])] {
            if let e = a.instance("worlds/world1", "world1_\(n)") { e.position = p; root.addChild(e) }
        }
        camPos = [0, 3.4, -12.5]
        camLook = [0, 1.5, 1.5]
        camera.camera.fieldOfViewInDegrees = 40
        rig.position = [0, 0, -0.32]
        boxSpot.position = [1.32, 0, -0.95]
        return a.rider(nil) != nil
    }

    func addSnowfall() {
        var s = ParticleEmitterComponent()
        s.emitterShape = .box
        s.emitterShapeSize = [16, 0.2, 18]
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
        if let t = Art3D.shared.texture("effects", "fx_snow_mid") { s.mainEmitter.image = t }
        let snowfall = Entity()
        snowfall.components.set(s)
        snowfall.position = [0, 7, 2]
        root.addChild(snowfall)
    }

    /// Plays every animation found in the tree, looping (the Base Camp ambient loop).
    func playAll(_ e: Entity) {
        for a in e.availableAnimations { e.playAnimation(a.repeat(), transitionDuration: 0, startsPaused: false) }
        for c in e.children { playAll(c) }
    }

    // MARK: animation

    func aimCamera(sway: Float = 0) {
        camera.look(at: camLook, from: camPos + [sway, sway * 0.3, 0], relativeTo: nil)
    }

    func frame(_ dt: Double) {
        time += dt
        if time > busyUntil {
            if clip != "idle_home" { play("idle_home", loops: true) }
            // every so often, one of the extra home idles (yawn, point at the sky, knock on the tube)
            if time > nextIdle {
                let n = ["idle_home_2", "idle_home_3", "idle_home_4"].randomElement()!
                if Art3D.shared.clip(n, loops: false) != nil { play(n, loops: false); busyUntil = time + 3.0 }
                nextIdle = time + Double.random(in: 9...15)
            }
        }
        moveBox()
        updateGear(dt)
        // a slow breath of the camera so the scene feels alive
        if !UIAccessibility.isReduceMotionEnabled { aimCamera(sway: Float(sin(time * 0.25)) * 0.1) }
    }

    // MARK: free box

    /// The box on the pedestal: identity rotation in `chestSpot`, scale 0.95, raised by 0.045 m. Hidden until setBox.
    func addBox() {
        root.addChild(boxSpot)
        guard ready, let m = FreeBoxModel() else { return }
        box = m
        boxBody.addChild(m.entity)
        boxBody.scale = SIMD3(repeating: 0.95)
        boxBody.position = [0, 0.045, 0]
        boxSpot.addChild(boxBody)
        boxSpot.isEnabled = false
        guard let t = Art3D.shared.texture("effects", "fx_glow_gold") else { return }
        let glow = ModelEntity(mesh: .generatePlane(width: 2.3, height: 2.3), materials: [Art3D.unlit(t, transparent: true, twoSided: true)])
        let middle = boxSpot.position(relativeTo: nil) + [0, 0.3, 0]
        glow.look(at: camPos, from: middle + simd_normalize(middle - camPos) * 0.55, relativeTo: nil)
        glow.isEnabled = false
        root.addChild(glow)
        boxGlow = glow
    }

    var hasBox: Bool { box != nil }
    /// Top of the bow and foot of the pedestal, for the bubble and the tap area on screen.
    var boxTop: SIMD3<Float> { boxSpot.position(relativeTo: nil) + [0, 0.045 + FreeBoxModel.height * 0.95, 0] }
    var boxFoot: SIMD3<Float> { let p = boxSpot.position(relativeTo: nil); return [p.x, 0, p.z] }

    func setBox(_ s: BoxState) {
        guard s != boxState else { return }
        boxState = s
        readySince = time
        boxSpot.isEnabled = s != .hidden
        boxGlow?.isEnabled = s == .ready
    }

    /// Tapped while it is waiting.
    func wiggleBox() { wiggleStart = time }

    func moveBox() {
        guard box != nil, boxState != .hidden else { return }
        let calm = UIAccessibility.isReduceMotionEnabled
        var up = 0.0
        if boxState == .ready && !calm {
            let t = (time - readySince).truncatingRemainder(dividingBy: 4)      // a small hop every 4 s
            if t < 0.45 { up = 0.13 * sin(.pi * t / 0.45) }
        }
        let w = time - wiggleStart
        let turn = w < 0.6 ? 0.11 * sin(w * 2 * .pi * 5) * (1 - w / 0.6) : 0
        boxBody.position = [0, 0.045 + Float(up), 0]
        boxBody.orientation = simd_quatf(angle: Float(turn), axis: [0, 0, 1])
        if boxState == .ready { boxGlow?.components.set(OpacityComponent(opacity: calm ? 0.6 : 0.6 + 0.15 * Float(sin(time * 2)))) }
    }

    /// Where a point of the scene is on screen, for a view of this size (the camera's own small sway is left out).
    func screenPoint(_ p: SIMD3<Float>, in size: CGSize) -> CGPoint {
        let forward = simd_normalize(camLook - camPos)
        let right = simd_normalize(simd_cross(forward, [0, 1, 0])), up = simd_cross(right, forward)
        let d = p - camPos
        let halfHeight = tan(camera.camera.fieldOfViewInDegrees * .pi / 360) * max(0.1, simd_dot(d, forward))
        let scale = CGFloat(1 / halfHeight) * size.height / 2
        return CGPoint(x: size.width / 2 + CGFloat(simd_dot(d, right)) * scale, y: size.height / 2 - CGFloat(simd_dot(d, up)) * scale)
    }

    static func find(_ e: Entity, path: [String]) -> Entity? {
        var cur = e
        for name in path {
            guard let next = cur.children.first(where: { $0.name == name }) else { return nil }
            cur = next
        }
        return cur
    }

    func play(_ name: String, loops: Bool) {
        guard let p = pip, let c = Art3D.shared.clip(name, loops: loops) else { return }
        (Self.find(p, path: c.path) ?? p).playAnimation(c.anim, transitionDuration: 0.25, startsPaused: false)
        clip = name
    }

    /// fx_upgrade_burst: a flash behind the sling that grows and fades.
    func flashBurst() {
        guard !UIAccessibility.isReduceMotionEnabled, let t = Art3D.shared.texture("effects", "fx_upgrade_burst") else { return }
        let e = ModelEntity(mesh: .generatePlane(width: 4, height: 4), materials: [Art3D.unlit(t, transparent: true, twoSided: true)])
        let at = rig.position + [0, 1.6, 1.2]
        e.look(at: camPos, from: at, relativeTo: nil)
        e.scale = SIMD3(repeating: 0.2)
        bursts.addChild(e)
        var big = e.transform
        big.scale = SIMD3(repeating: 1.4)
        e.move(to: big, relativeTo: e.parent, duration: 0.5, timingFunction: .easeOut)
        Task { @MainActor [weak e] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            e?.removeFromParent()
        }
    }

    func burst(image: String, count: Int, size: Float, colors: [UIColor]) {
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
        e.position = rig.position + [0, 1.6, 0]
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
