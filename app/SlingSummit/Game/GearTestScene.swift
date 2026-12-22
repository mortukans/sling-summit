// GearTestScene.swift
// Sling Summit — two hidden pages for checking the gear by eye (UI tests: GearUITests; nothing in the game opens them).
//   -screen 90   all 24 slings and 24 sleds, one row per map, look 1 2 3. -at 0…2: metres pulled back (default 2).
//                -ride <map or level id>: only that map, larger, the sleds also from behind.
//                At 0 the launch and boost effects of levels 6–8 play again and again.
//   -screen 91   the fox in every animation. -at 0…1: frozen at that part of each clip (without it they play).
//                -ride <map or level id>: which map's sled (look 2).
// Owner: agent 5 (docs/OWNERS.md)

import SwiftUI
import RealityKit
import Combine

@MainActor
final class GearTestScene: ObservableObject {
    let view: ARView
    let fox: Bool
    /// 90: metres pulled back. 91: how far the foxes are turned, in radians (0 = from behind, as in the ride).
    @Published var slider: Double

    private let root = AnchorEntity(world: .zero)
    private let camera = PerspectiveCamera()
    private var slings: [(sling: Entity, model: ModelEntity, index: Int, rest: Transform)] = []
    private var sleds: [Entity] = []
    private struct Fox { let clip: String; let holder: Entity; let rider: Entity; let skinned: ModelEntity; let sled: Entity }
    private var foxes: [Fox] = []
    private var sledRestInv: float4x4?
    private var time: Double = 0
    private var updateSub: Cancellable?

    init(code: String) {
        let cfg = LaunchConfig.shared
        let foxPage = code == "91"
        fox = foxPage
        slider = foxPage ? 0.6 : min(2, max(0, cfg.rideAt ?? 2))
        view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableCameraGrain, .disableGroundingShadows]
        view.environment.background = .color(UIColor(red: 0.62, green: 0.74, blue: 0.88, alpha: 1))
        view.scene.addAnchor(root)
        let sun = DirectionalLight()
        sun.light.color = UIColor(red: 1, green: 0.97, blue: 0.92, alpha: 1)
        sun.light.intensity = 3000
        sun.look(at: .zero, from: [4, 8, 7], relativeTo: nil)
        root.addChild(sun)
        camera.camera.near = 1
        camera.camera.far = 1000
        camera.camera.fieldOfViewInDegrees = 20
        root.addChild(camera)
        let only = cfg.rideLevel.flatMap { Self.map($0) }
        if foxPage { buildFoxes(map: only ?? "summit", at: cfg.rideAt) } else { buildGear(only: only) }
        updateSub = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] e in
            let dt = e.deltaTime
            MainActor.assumeIsolated { self?.frame(dt) }
        }
    }

    func stop() { updateSub?.cancel(); updateSub = nil }

    /// "harbor" or "1-12".
    private static func map(_ id: String) -> String? {
        GearLook.sets.contains(id) ? id : CourseV2.maps.first { $0.levelId == id }?.dir
    }

    /// The camera looks at the middle of a page of this size (metres) from a little above. The phone is held upright.
    private func frame(width: Float, height: Float, centre: SIMD3<Float>) {
        let half = tan(camera.camera.fieldOfViewInDegrees / 2 * .pi / 180)
        let bounds = UIScreen.main.bounds, aspect = Float(bounds.width / max(1, bounds.height))
        let distance = max(height / 2 / half, width / 2 / (half * aspect)) * 1.06
        camera.look(at: centre, from: centre + [0, distance * 0.27, distance * 0.96], relativeTo: nil)
    }

    private func label(_ text: String, at p: SIMD3<Float>, size: CGFloat) {
        let mesh = MeshResource.generateText(text, extrusionDepth: 0.01, font: .systemFont(ofSize: size, weight: .bold))
        let e = ModelEntity(mesh: mesh, materials: [UnlitMaterial(color: UIColor(red: 0.05, green: 0.1, blue: 0.22, alpha: 1))])
        e.position = p
        root.addChild(e)
    }

    // MARK: 90

    private func buildGear(only: String?) {
        let maps = only.map { [$0] } ?? allMaps.map(\.id)
        // models face −Z: turned round to the camera and a little aside, so that the pull shows
        let turn = simd_quatf(angle: .pi + 0.6, axis: [0, 1, 0])
        for (row, map) in maps.enumerated() {
            let y = -Float(row) * 5.4
            for (i, level) in [1, 5, 10].enumerated() {
                if let e = Art3D.shared.gear(.sling, map: map, level: level) {
                    e.orientation = turn * e.orientation
                    if only == nil { e.position = SIMD3<Float>(-12.2 + 6 * Float(i), y, 0) }
                    else { e.position = SIMD3<Float>(6 * Float(i - 1), 0, 0) }
                    root.addChild(e)
                    if let p = Ride3DRenderer.pouch(of: e) { slings.append((e, p.model, p.index, p.rest)) }
                }
                if let e = Art3D.shared.gear(.sled, map: map, level: level) {
                    e.orientation = turn * e.orientation
                    if only == nil { e.scale *= 2; e.position = SIMD3<Float>(5 + 3.9 * Float(i), y + 0.6, 0) }
                    else { e.scale *= 2.8; e.position = SIMD3<Float>(6 * Float(i - 1), -4.6, 0) }
                    root.addChild(e)
                    sleds.append(e)
                    if only != nil, let back = Art3D.shared.gear(.sled, map: map, level: level) {
                        back.orientation = simd_quatf(angle: 0.35, axis: [0, 1, 0]) * back.orientation
                        back.scale *= 2.8
                        back.position = SIMD3<Float>(6 * Float(i - 1), -8.4, 0)
                        root.addChild(back)
                        sleds.append(back)
                    }
                }
            }
            if only == nil { label(map, at: [-15, y - 1.3, 0.5], size: 0.8) }
        }
        if only == nil {
            let rows = Float(maps.count)
            frame(width: 31, height: 5.4 * rows, centre: SIMD3<Float>(-0.4, 1.8 - 2.7 * (rows - 1), 0))
        } else {
            frame(width: 19, height: 15, centre: [0, -2, 0])
        }
    }

    // MARK: 91

    private static let clips = Ride3DRenderer.clipTable.map { $0.0 }
        + ["idle_home", "idle_home_2", "idle_home_3", "idle_home_4", "upgrade_cheer", "wardrobe_pose"]

    private func buildFoxes(map: String, at: Double?) {
        let columns = 4
        for (i, name) in Self.clips.enumerated() {
            guard let r = Art3D.shared.rider("fox"), let m = Ride3DRenderer.findSkinned(r),
                  let s = Art3D.shared.gear(.sled, map: map, level: 5) else { continue }
            let holder = Entity()
            let x = (Float(i % columns) - 1.5) * 3, y = -Float(i / columns) * 3
            holder.position = SIMD3<Float>(x, y, 0)
            holder.addChild(r)
            r.addChild(s)
            root.addChild(holder)
            label(name, at: SIMD3<Float>(x - 1.1, y - 0.65, 0.8), size: 0.26)
            foxes.append(Fox(clip: name, holder: holder, rider: r, skinned: m, sled: s))
            guard let c = Art3D.shared.clip(name, loops: at == nil) else { continue }
            let target = Ride3DRenderer.find(r, path: c.path) ?? r
            // the riding pose always plays: it gives the sled's rest pose
            let control = target.playAnimation(c.anim, transitionDuration: 0, startsPaused: false)
            if let at, name != "ride_center" {
                control.time = control.duration.isFinite ? min(1, max(0, at)) * control.duration : at
                control.pause()
            }
        }
        let rows = (Self.clips.count + columns - 1) / columns
        frame(width: 13, height: 3 * Float(rows) + 1, centre: SIMD3<Float>(0, 0.5 - 1.5 * Float(rows - 1), 0))
    }

    // MARK: every frame

    private func frame(_ dt: Double) {
        time += dt
        let still = UIAccessibility.isReduceMotionEnabled
        let again = slider < 0.05 && time.truncatingRemainder(dividingBy: 2) > 0.6
        for s in slings {
            Ride3DRenderer.pull(s.model, pouch: s.index, rest: s.rest, back: Float(slider))
            GearMotion.update(s.sling, dt: dt, pulled: slider, launched: again, still: still)
        }
        for s in sleds { GearMotion.update(s, dt: dt, ridden: time * 2, riding: true, boost: again, still: still) }
        if sledRestInv == nil, time > 0.5, let f = foxes.first(where: { $0.clip == "ride_center" }) {
            sledRestInv = Ride3DRenderer.jointMatrix(f.skinned, "sled")?.inverse
        }
        for f in foxes {
            f.holder.orientation = simd_quatf(angle: Float(slider), axis: [0, 1, 0])
            if let rest = sledRestInv, let t = Ride3DRenderer.sledTransform(f.skinned, in: f.rider, restInv: rest) { f.sled.transform = t }
        }
    }

    // MARK: opening

    /// Called by ScreenJump for the codes 90 and 91: shows the page over the whole app.
    static func open(_ code: String) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            guard let top = scenes.flatMap(\.windows).first(where: { $0.rootViewController != nil })?.rootViewController else { return }
            let page = UIHostingController(rootView: GearTestPage(code: code))
            page.modalPresentationStyle = .fullScreen
            top.present(page, animated: false)
        }
    }
}

struct GearTestPage: View {
    @StateObject private var scene: GearTestScene
    init(code: String) { _scene = StateObject(wrappedValue: GearTestScene(code: code)) }

    var body: some View {
        ZStack(alignment: .bottom) {
            GearTestSceneView(scene: scene).ignoresSafeArea()
            Slider(value: $scene.slider, in: 0...(scene.fox ? 2 * Double.pi : 2))
                .padding(.horizontal, 24).padding(.bottom, 4)
                .accessibilityIdentifier("gear.slider")
        }
        .onDisappear { scene.stop() }
    }
}

private struct GearTestSceneView: UIViewRepresentable {
    let scene: GearTestScene
    func makeUIView(context: Context) -> ARView { scene.view }
    func updateUIView(_ uiView: ARView, context: Context) {}
}
