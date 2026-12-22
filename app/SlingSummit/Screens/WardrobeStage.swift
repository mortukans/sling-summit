// WardrobeStage.swift
// Sling Summit — the live 3D rider and sled in the Wardrobe preview.
// Owner: agent 5 (docs/OWNERS.md)

import SwiftUI
import RealityKit
import Combine

/// The live 3D rider in the Wardrobe preview: the previewed rider on the previewed sled, idling and
/// turning a little. Drawn over the SwiftUI sky (clear background).
@MainActor
final class WardrobeStage: ObservableObject {
    let view: ARView
    let ready: Bool
    private let root = AnchorEntity(world: .zero)
    private let camera = PerspectiveCamera()
    private let turntable = Entity()
    private var look = ""
    private var sledModel: Entity?
    private var time: Double = 0
    private var updateSub: Cancellable?

    init() {
        ready = Art3D.available
        view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableCameraGrain, .disableGroundingShadows]
        view.environment.background = .color(.clear)
        view.backgroundColor = .clear
        view.environment.lighting.intensityExponent = 0.4
        view.scene.addAnchor(root)
        camera.camera.fieldOfViewInDegrees = 30
        root.addChild(camera)
        let sun = DirectionalLight()
        sun.light.color = UIColor(red: 1, green: 0.97, blue: 0.92, alpha: 1)
        sun.light.intensity = 2600
        sun.look(at: .zero, from: [-3, 6, -6], relativeTo: nil)
        root.addChild(sun)
        root.addChild(turntable)
    }

    /// Rider nil = Pip. Sled "classic" = the current map's own sled. Riders face −Z, so the camera sits on the −Z side.
    func show(rider: String?, sled: String) {
        let store = AppParts.saves as? GameStore
        let map = store?.currentMap ?? "summit", level = store?.gear(.sled, on: map) ?? 1
        let key = "\(rider ?? "pip")/\(sled)/\(GearLook.file("sled", map: map, level: level))"
        guard ready, key != look else { return }
        look = key
        turntable.children.removeAll()
        guard let r = Art3D.shared.rider(rider) else { return }
        sledModel = Art3D.shared.sled(worn: sled, map: map, level: level)
        if let s = sledModel { r.addChild(s) }
        turntable.addChild(r)
        // frame the bind pose: base on the floor, centred, filling ~85 % of the height
        let b = r.visualBounds(relativeTo: turntable)
        guard b.extents.y > 0 else { return }
        r.position = [-b.center.x, -b.min.y, -b.center.z]
        let h = b.extents.y, fov = camera.camera.fieldOfViewInDegrees * .pi / 180
        let dist = h * 0.6 / tan(fov / 2)
        camera.look(at: [0, h * 0.48, 0], from: [0, h * 0.75, -dist], relativeTo: nil)
        if let c = Art3D.shared.clip("idle_home", loops: true) {
            (Self.find(r, path: c.path) ?? r).playAnimation(c.anim, transitionDuration: 0, startsPaused: false)
        }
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

    private func frame(_ dt: Double) {
        time += dt
        GearMotion.update(sledModel, dt: dt, still: UIAccessibility.isReduceMotionEnabled)
        let sway = UIAccessibility.isReduceMotionEnabled ? 0 : Float(sin(time * 0.6)) * 0.3
        turntable.orientation = simd_quatf(angle: 0.25 + sway, axis: [0, 1, 0])
    }

    private static func find(_ e: Entity, path: [String]) -> Entity? {
        var cur = e
        for name in path {
            guard let next = cur.children.first(where: { $0.name == name }) else { return nil }
            cur = next
        }
        return cur
    }
}

struct WardrobeStageView: UIViewRepresentable {
    let stage: WardrobeStage
    func makeUIView(context: Context) -> ARView { stage.view }
    func updateUIView(_ uiView: ARView, context: Context) {}
}
