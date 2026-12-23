// Ride3D.swift
// Sling Summit — the 3D ride (RealityKit): the renderer, its state and the frame loop. The parts live in
// Ride3D+Rider, +Sling, +Bursts (agent 5), +Effects, +Camera, +Objects (agent 6), Ride3DMechanics (10), MapStreamer (11).
// Owner: lead (docs/OWNERS.md). Stored properties must stay in this class; everything that draws belongs in a part.
//
// World coordinates: a track point (d, x) at height y sits at CourseV2.world(d, x, y) — metres, +Y up, downhill −Z.

import SwiftUI
import RealityKit
import Combine
import UIKit
import Metal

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
    weak var controller: RideController?
    let course: Course
    let world: Int          // course world: decides snow density, trail texture, end props
    let reduceMotion: Bool

    let root = AnchorEntity(world: .zero)
    let camera = PerspectiveCamera()
    var atmosphere: RideAtmosphere?      // sun, ambient, backdrop, fog, lamps (RideLook.swift)

    // Pip
    let pipRig = Entity()
    var pip: Entity?
    var skinned: ModelEntity?
    var sled: Entity?
    var sledRestInv = matrix_identity_float4x4
    var sledRestCaptured = false
    var clipStarted: Double = 0
    var shadow: ModelEntity?
    let spray = Entity()
    let bursts = Entity()
    let snowfall = Entity()
    static let pipScale: Float = 1.25

    // track + world
    var objectEntities: [String: Entity] = [:]
    var scenery: [String: Entity] = [:]
    var blobMat = UnlitMaterial()

    // state
    var updateSub: Cancellable?
    /// Called once, when the first frames of the scene are on the screen (RideView takes the mountain's picture away).
    var onShown: (() -> Void)?
    private var shownFrames = 0, shownTime = 0.0
    var time: Double = 0
    var camX: Double = 0
    var fov: Double = CameraRig.fovRest
    var shake: Double = 0
    var rampNow: (up: Double, slope: Double) = (0, 0)      // the kicker ramp Pip is on (CourseV2.rampLift)
    var currentClip = ""
    var overrideClip: (name: String, until: Double)? = nil
    var boostUntil: Double = 0
    var lastPhase: RideController.Phase = .launch

    static let farObjects = CameraRig.farPlane          // 140 m
    let v2: CourseV2
    /// The special things of one map (levels 6–8); nil on maps without any.
    var extras: MapExtras?
    var map: MapStreamer?
    var camYSpring: Double = 0
    var camBack: Double = CameraRig.distanceBehind
    var camUp: Double = CameraRig.height
    var camYaw: Double = 0
    var camRoll: Double = 0
    var screenY = CameraRig.pipScreenY  // where Pip sits on screen (from the top)
    var finishV2: Entity?
    var spinners: [Entity] = []
    var mechanics: RideMechanics3D?          // Great Wheel, oncoming trains (Ride3DMechanics.swift)
    // Phase 1 juice
    let trail = TrailRibbon()
    let speedLines = Entity()
    var sling3D: ModelEntity?
    var slingRoot: Entity?
    var pouchIndex: Int?
    var pouchRest: Transform?
    // Phase 2: run endings and end props
    var lastHit: Double = -10
    var endingStart: Double?
    var endingTumble = false
    var lastGround: SIMD3<Float> = .zero
    var lastForward: SIMD3<Float> = [0, 0, -1]
    var lastRight: SIMD3<Float> = [1, 0, 0]
    var endProp: Entity?
    // Bouncy rider: damped springs on top of the clips (squash/stretch, lean, wobble) and a speed bob
    var squash = RiderSpring(k: 220, damping: 13)
    var lean = RiderSpring(k: 90, damping: 11)
    var wobbleYaw = RiderSpring(k: 160, damping: 9)
    var bobPhase: Double = 0
    var pop: Double = 0
    var frameDt: Double = 1.0 / 60

    /// nil when the course or the rider can't be loaded: RideView then shows a message.
    init?(controller: RideController, reduceMotion: Bool) {
        guard let v2 = controller.courseV2 else { return nil }
        self.controller = controller
        self.course = controller.course
        self.world = controller.course.theme.world
        self.reduceMotion = reduceMotion
        self.v2 = v2
        view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableCameraGrain, .disableGroundingShadows]
        view.scene.addAnchor(root)

        camera.camera.fieldOfViewInDegrees = Float(CameraRig.fovRest)
        camera.camera.near = 0.1
        camera.camera.far = 1200
        camYSpring = v2.baseY(0)
        root.addChild(camera)

        setupMaterials()
        guard setupPip() else { return nil }
        setupBackdrop()
        setupEffects()
        setupMapV2()
        guard map?.isEmpty == false else { return nil }        // no map files: RideView shows MapMissingCard
        extras = mapExtras(for: v2.artDir)
        extras?.load(in: self)

        controller.onEvent = { [weak self] e in self?.effect(e) }
        updateSub = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] e in
            let dt = e.deltaTime
            MainActor.assumeIsolated { self?.frame(dt: dt) }
        }
        render(dt: 1.0 / 60)
        let off = LaunchConfig.shared.off
        for (name, e) in [("snowfall", snowfall), ("spray", spray), ("speedlines", speedLines), ("bursts", bursts)] where off.contains(name) || off.contains("particles") {
            e.isEnabled = false
        }
        if off.contains("pip") { pipRig.isEnabled = false }
        atmosphere?.leaveOut(off)
    }

    func stop() { updateSub?.cancel(); updateSub = nil; extras?.unload(); extras = nil }

    // MARK: setup

    func setupMaterials() {
        blobMat = Art3D.unlit(Art3D.shared.texture("effects", "fx_blob_shadow"), transparent: true)
    }

    // MARK: frame

    func frame(dt: Double) {
        guard let c = controller else { return }
        c.tick(dt: dt)
        render(dt: dt)
        if onShown != nil {
            shownFrames += 1; shownTime += dt
            if shownFrames >= 8 && shownTime >= 0.4 && (atmosphere?.lit != false || shownTime > 3) { onShown?(); onShown = nil }
        }
        // Pip's body centre (the flip pivot) on screen, for the landing ring in RideView
        c.pipScreen = view.project(pipRig.convert(position: [0, 0.62 * Self.pipScale, 0], to: nil))
    }

    func pipState(_ c: RideController) -> RideState {
        let a = c.renderAlpha, p = c.prevState, s = c.state
        var r = s
        r.d = p.d + (s.d - p.d) * a
        r.x = p.x + (s.x - p.x) * a
        r.y = p.y + (s.y - p.y) * a
        if p.air > 0 && s.air > 0 { r.flip = p.flip + (s.flip - p.flip) * a }   // never blend across a landing
        return r
    }

    func render(dt: Double) {
        guard let c = controller else { return }
        time += dt
        frameDt = min(0.05, max(0.001, dt))
        let st = pipState(c)
        let pullBack = c.launched ? 0 : min(2.0, Double(c.pull) / 80)
        shake *= pow(0.82, dt * 60)
        renderV2(c, v2, st: st, pipD: max(0, st.d - pullBack), dt: dt)
        updateClip(c, st: st)
        lastPhase = c.phase
    }

}

// MARK: - Map setup and one frame

extension Ride3DRenderer {
    static let v2Ahead = 160.0, v2Behind = 30.0

    /// Metres sideways of the sliding platforms now (levels 6–8).
    var moved: [String: Double] { controller?.simV2?.moved ?? [:] }

    /// The map chunks (100 m of d each) sit at the world origin; only those near Pip are loaded (RideLook.swift).
    func setupMapV2() {
        map = MapStreamer(dir: v2.artDir, prefix: v2.chunkPrefix, courseEnd: v2.data.courseEnd, parent: root)
        map?.update(pipD: controller?.state.d ?? 0)
        mechanics = RideMechanics3D(course: v2, root: root)
    }

    func renderV2(_ c: RideController, _ v2: CourseV2, st: RideState, pipD: Double, dt: Double) {
        shake *= pow(0.82, dt * 60)
        // Pip's world position
        let onBase = st.air <= 0 && !st.onPlatform
        let lift = onBase ? v2.vis(pipD, st.x) : 0
        rampNow = c.launched && st.air <= 0 ? v2.rampLift(pipD, st.x, y: st.y, moved: moved) : (up: 0, slope: 0)
        let pipY = (c.launched ? st.y : v2.baseY(pipD)) + lift + rampNow.up
        updateCameraV2(c, v2, st: st, pipD: pipD, pipY: pipY, dt: dt)
        let off = LaunchConfig.shared.off
        if !off.contains("map") { map?.update(pipD: pipD) }
        atmosphere?.update(d: pipD, heading: v2.heading(pipD), pip: v2.world(pipD, st.x, pipY), camera: camera.position, yaw: camYaw, time: time)
        if !off.contains("objects") {
            updateObjectsV2(c, v2, st: st, pipD: pipD)
            updateSceneryV2(v2, pipD: pipD)
        }
        updateFinishV2(v2, pipD: pipD)
        mechanics?.update(c, st: st, pipD: pipD, dt: dt)
        updatePipV2(c, v2, st: st, pipD: pipD, pipY: pipY)
        if let f = c.lastFrame { extras?.update(f, in: self) }
    }
}
