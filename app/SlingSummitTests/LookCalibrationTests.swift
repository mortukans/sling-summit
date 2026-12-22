// TEMPORARY: measures RealityKit's light response on the CI simulator (reported through XCTFail lines). Not for merge.

import XCTest
import RealityKit
import UIKit
@testable import SlingSummit

@MainActor
final class LookCalibrationTests: XCTestCase {
    private var view: ARView!
    private var root: AnchorEntity!

    private func fresh(camera at: SIMD3<Float>, height: Float = 9) {
        if let root { view.scene.removeAnchor(root) }
        let r = AnchorEntity(world: .zero)
        view.scene.addAnchor(r)
        root = r
        let cam = PerspectiveCamera()
        cam.camera.fieldOfViewInDegrees = 45
        cam.look(at: at, from: at + [0, height, 0.01], relativeTo: nil)
        r.addChild(cam)
    }

    private func patch(_ c: UIColor, at p: SIMD3<Float>, lit: Bool, toneMap: Bool = true, size: Float = 0.9) {
        let m: Material
        if lit {
            var pbr = PhysicallyBasedMaterial()
            pbr.baseColor = .init(tint: c)
            pbr.roughness = .init(floatLiteral: 0.8)
            pbr.metallic = .init(floatLiteral: 0)
            pbr.specular = .init(floatLiteral: 0.5)
            m = pbr
        } else {
            var u = UnlitMaterial(applyPostProcessToneMap: toneMap)
            u.color = .init(tint: c)
            m = u
        }
        let e = ModelEntity(mesh: .generatePlane(width: size, depth: size), materials: [m])
        e.position = p
        root.addChild(e)
    }

    private func shot() async -> CGImage? {
        try? await Task.sleep(nanoseconds: 700_000_000)
        return await withCheckedContinuation { cont in
            view.snapshot(saveToHDR: false) { img in cont.resume(returning: img?.cgImage) }
        }
    }

    private func sample(_ img: CGImage, _ p: SIMD3<Float>) -> String {
        guard let pt = view.project(p) else { return "noproj" }
        let w = img.width, h = img.height
        let sx = CGFloat(w) / view.bounds.width, sy = CGFloat(h) / view.bounds.height
        let cx = Int(pt.x * sx), cy = Int(pt.y * sy)
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        var s = [0, 0, 0], n = 0
        for y in max(0, cy - 3)...min(h - 1, cy + 3) { for x in max(0, cx - 3)...min(w - 1, cx + 3) {
            let i = (y * w + x) * 4
            s[0] += Int(buf[i]); s[1] += Int(buf[i + 1]); s[2] += Int(buf[i + 2]); n += 1
        } }
        return "\(s[0] / max(1, n)),\(s[1] / max(1, n)),\(s[2] / max(1, n))"
    }

    private static let levels: [Float] = [0.02, 0.05, 0.1, 0.2, 0.3, 0.45, 0.6, 0.8, 1.0]   // linear
    private func grid() -> [SIMD3<Float>] { (0..<9).map { i in [Float(i % 3) - 1, 0, Float(i / 3) - 1] } }
    private func lin(_ v: Float) -> UIColor { let s = CGFloat(RideLook.toSRGB(v)); return UIColor(red: s, green: s, blue: s, alpha: 1) }

    func testCalibrateLight() async throws {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first }).first else {
            XCTFail("CAL no window"); return
        }
        view = ARView(frame: CGRect(x: 0, y: 0, width: 300, height: 300), cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableCameraGrain, .disableGroundingShadows]
        view.environment.background = .color(.black)
        window.addSubview(view)
        var out: [String] = []

        // 1. tone curve: unlit patches, with and without the post-process tone map
        for tm in [true, false] {
            fresh(camera: .zero, height: 4.5)
            for (i, p) in grid().enumerated() { patch(lin(Self.levels[i]), at: p, lit: false, toneMap: tm) }
            if let img = await shot() { out.append("CAL unlit tm=\(tm) " + grid().map { sample(img, $0) }.joined(separator: " ")) }
        }
        // 2. lit patches under the sun alone (straight down) and the white image-based light alone
        let white = await RideAtmosphere.environment([1, 1, 1])
        for (lux, ex) in [(Float(1000), Float(-30)), (2000, -30), (4000, -30), (0, -1), (0, 0), (0, 1), (2000, 0)] {
            fresh(camera: .zero, height: 4.5)
            if let white { view.environment.lighting.resource = white }
            view.environment.lighting.intensityExponent = ex
            let sun = DirectionalLight()
            sun.light.intensity = lux
            sun.look(at: .zero, from: [0, 10, 0.3], relativeTo: nil)
            root.addChild(sun)
            for (i, p) in grid().enumerated() { patch(lin(Self.levels[i]), at: p, lit: true) }
            if let img = await shot() { out.append("CAL lit lux=\(lux) exp=\(ex) " + grid().map { sample(img, $0) }.joined(separator: " ")) }
        }
        // 3. each level's look on its track colour: sunlit patch A and patch B shaded by a wall
        let tracks: [(String, Double, UInt32)] = [("summit", 200, 0xD1E4F6), ("harbor", 200, 0xD8E8F6), ("timber", 300, 0xE4EAF6), ("aurora", 600, 0x88A8E3)]
        for (dir, d, hex) in tracks {
            let look = RideLook(dir: dir)
            let s = look.at(d)
            let sunH = simd_normalize(SIMD3<Float>(s.from.x, 0, s.from.z))
            let b = SIMD3<Float>(1.4, 0, 0), a = b + sunH * 2.6
            let mid = (a + b) / 2
            fresh(camera: mid, height: 8)
            let atmo = RideAtmosphere(view: view, root: root, look: look)
            atmo.update(d: d, heading: 0, pip: b, camera: mid + [0, 8, 0], yaw: 0, time: 0)
            let c = UIColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
            patch(c, at: a, lit: true, size: 1.2)
            patch(c, at: b, lit: true, size: 1.2)
            let wall = ModelEntity(mesh: .generateBox(width: 2.0, height: 3.5, depth: 0.05), materials: [SimpleMaterial(color: .gray, isMetallic: false)])
            wall.position = b + sunH * 0.75 + [0, 1.75, 0]
            wall.orientation = simd_quatf(angle: atan2(sunH.x, sunH.z), axis: [0, 1, 0])
            root.addChild(wall)
            if let img = await shot() { out.append("CAL level \(dir) sunlit=\(sample(img, a)) shade=\(sample(img, b))") }
        }
        for line in out { XCTFail(line) }
    }
}
