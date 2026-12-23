// FreeBoxStage.swift
// Sling Summit — the free box in 3D: the model with its moving lid (Home uses it too) and the big box of screen 30.
// Model: Art3D/objects/obj_freeBox.usdz with box_base, box_lid (hinge at its own origin) and box_coins. Front = −Z.
// Owner: agent 4 (docs/OWNERS.md)

import QuartzCore
import SwiftUI
import RealityKit
import Combine

/// One copy of the box. The lid turns around its own X axis, 0° = closed, 108° = open.
@MainActor
struct FreeBoxModel {
    static let openDegrees = 108.0
    /// Height of the closed box with its bow, in metres.
    static let height: Float = 0.7

    let entity: Entity
    private let lid: Entity
    private let coins: Entity
    private let closed: simd_quatf
    private let coinsFull: SIMD3<Float>

    init?() {
        guard let e = Art3D.shared.instance("objects", "obj_freeBox"),
              let lid = e.findEntity(named: "box_lid"), let coins = e.findEntity(named: "box_coins") else { return nil }
        entity = e
        self.lid = lid
        self.coins = coins
        closed = lid.orientation
        coinsFull = coins.scale
        pose(degrees: 0, coins: 0.6)
    }

    func pose(degrees: Double, coins size: Double) {
        lid.orientation = closed * simd_quatf(angle: Float(degrees * .pi / 180), axis: [1, 0, 0])
        coins.scale = coinsFull * Float(size)
    }
}

/// The big box on screen 30, on a clear background. `play` runs the opening once.
@MainActor
final class FreeBoxStage: ObservableObject {
    static let squashTime = 0.15, lidTime = 0.45, dropTime = 0.4

    let view: ARView
    let ready: Bool
    private let root = AnchorEntity(world: .zero)
    private let camera = PerspectiveCamera()
    private let holder = Entity()
    private let lamp = PointLight()
    private let model: FreeBoxModel?
    private var updateSub: Cancellable?
    private var time = 0.0
    private var frames = 0, began = 0.0                        // the opening follows real time, also when frames are slow
    private var dropsIn = false
    private var running = false

    init() {
        let m = FreeBoxModel()
        model = m
        ready = m != nil
        view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableCameraGrain, .disableGroundingShadows]
        view.environment.background = .color(.clear)
        view.backgroundColor = .clear
        view.environment.lighting.intensityExponent = 0.3
        view.scene.addAnchor(root)
        camera.camera.fieldOfViewInDegrees = 30
        root.addChild(camera)
        // a little from above and from the side, as on screen 30; the open lid reaches about 1.1 m
        camera.look(at: [0, 0.5, 0], from: [0.67, 1.8, -2.56], relativeTo: nil)
        let sun = DirectionalLight()
        sun.light.color = UIColor(red: 1, green: 0.97, blue: 0.92, alpha: 1)
        sun.light.intensity = 2600
        sun.look(at: .zero, from: [3, 6, -5], relativeTo: nil)
        root.addChild(sun)
        // the gold light out of the box
        lamp.light.color = UIColor(red: 1, green: 0.78, blue: 0.35, alpha: 1)
        lamp.light.intensity = 0
        lamp.light.attenuationRadius = 1.6
        lamp.position = [0, 0.62, -0.05]
        holder.addChild(lamp)
        if let model { holder.addChild(model.entity) }
        root.addChild(holder)
    }

    /// Closed, squash, lid open, coins up. `drop`: a new box falls in first. Reduce Motion: open at once.
    func play(drop: Bool) {
        guard ready else { return }
        dropsIn = drop
        time = 0
        frames = 0
        running = true
        if UIAccessibility.isReduceMotionEnabled { time = 60 }
        apply()
        guard updateSub == nil else { return }
        updateSub = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
            MainActor.assumeIsolated { self?.frame() }
        }
    }

    func stop() { updateSub?.cancel(); updateSub = nil }

    private func frame() {
        guard running else { return }
        frames += 1
        if frames <= 2 { began = CACurrentMediaTime() }         // the first frames after loading may be long
        if time < 60 { time = CACurrentMediaTime() - began }    // 60: Reduce Motion, open at once
        apply()
    }

    private func apply() {
        var t = time
        if dropsIn {
            let k = min(1, t / Self.dropTime)
            holder.position.y = Float(2.4 * (1 - k * k))
            t -= Self.dropTime
        } else {
            holder.position.y = 0
        }
        // squash for 0.15 s, then spring back while the lid opens
        var tall = 1.0
        if t > 0 {
            let after = max(0, t - Self.squashTime)
            let press: Double = 0.16 * min(1, t / Self.squashTime)
            let fade: Double = exp(-9 * after), swing: Double = cos(after * 16)
            tall = 1 - press * fade * swing
        }
        let wide = 1 / tall.squareRoot()
        holder.scale = [Float(wide), Float(tall), Float(wide)]
        // the lid goes a little too far and comes back: a small bounce
        let k = min(1, max(0, (t - Self.squashTime) / Self.lidTime)), q = k - 1
        let q2: Double = q * q
        let bounce: Double = 1 + 2.1 * q2 * q + 1.1 * q2
        let soft = 1 + q * q * q
        model?.pose(degrees: k == 0 ? 0 : FreeBoxModel.openDegrees * bounce, coins: 0.6 + 0.4 * soft)
        lamp.light.intensity = Float(5000 * soft)
        if t > Self.squashTime + Self.lidTime + 0.6 { running = false }
    }
}

struct FreeBoxStageView: UIViewRepresentable {
    let stage: FreeBoxStage
    func makeUIView(context: Context) -> ARView { stage.view }
    func updateUIView(_ uiView: ARView, context: Context) {}
}
