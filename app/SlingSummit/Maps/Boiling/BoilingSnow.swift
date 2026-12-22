// BoilingSnow.swift
// Sling Summit — Boiling Point: more snow spray, tracks of other sleds on the long empty runs, and the marks that make the
// three routes (1,241 m) readable from far away: a coloured banner on each gate and a trail in the same colour and with
// the same sign leading to it. Left, orange arrows: fast. Middle, turquoise bubbles: geysers. Right, green waves: safe.
// Owner: agent 13 (docs/OWNERS.md)

import RealityKit
import UIKit

@MainActor
final class BoilingSnow {
    private weak var ride: Ride3DRenderer?
    private let course: CourseV2
    private let powder = Entity()
    private var powderLight = -1000.0, airTime = 0.0

    init(ride: Ride3DRenderer, things: MovingThings) {
        self.ride = ride
        course = things.course
        setupPowder(ride)
        setupTracks(ride, things)
        setupRoutes(things)
    }

    func remove() { powder.removeFromParent() }

    // MARK: spray

    private func setupPowder(_ ride: Ride3DRenderer) {
        guard !ride.reduceMotion else { return }
        var p = ParticleEmitterComponent()
        p.emitterShape = .box
        p.emitterShapeSize = [1.2, 0.05, 0.2]
        p.birthLocation = .volume
        p.birthDirection = .local
        p.emissionDirection = [0, 0.8, 1]
        p.speed = 2
        p.speedVariation = 0.8
        p.mainEmitter.birthRate = 0
        p.mainEmitter.lifeSpan = 0.6
        p.mainEmitter.lifeSpanVariation = 0.15
        p.mainEmitter.size = 0.4
        p.mainEmitter.sizeVariation = 0.15
        p.mainEmitter.sizeMultiplierAtEndOfLifespan = 1.9
        p.mainEmitter.spreadingAngle = 0.6
        p.mainEmitter.acceleration = [0, -1.5, 0]
        p.mainEmitter.opacityCurve = .linearFadeOut
        if let t = BoilingExtras.puff { p.mainEmitter.image = t }
        powder.components.set(p)
        powder.position = [0, 0.12, 0.7]
        ride.pipRig.addChild(powder)
    }

    /// Soft clouds of powder behind the tube, more of them in a curve, and one big cloud on landing.
    func draw(_ m: MovingThings.Moment) {
        guard let ride, let c = ride.controller, var p = powder.components[ParticleEmitterComponent.self] else { return }
        let st = c.state, riding = c.launched && c.phase == .riding, onSnow = Self.isSnow(m.d, m.x, course: course) && !st.onPlatform
        if riding, st.air > 0 { airTime += m.dt } else {
            if riding, onSnow, airTime > 0.5 {
                let white = RideLook.color(BoilingExtras.light(ride, m.d))
                ride.burst(color: white, count: 24, image: "fx_hit_puff_2x2", size: 0.55, at: course.world(m.d, m.x, m.y + 0.2))
            }
            airTime = 0
        }
        let stick = min(1, abs(c.sim.stick)), on = riding && onSnow && st.air <= 0 && m.speed > 6
        let rate: Float = on ? Float(((10 + m.speed) * (1 + 1.6 * stick)).rounded()) : 0
        let relight = abs(m.d - powderLight) > 25
        guard relight || abs(p.mainEmitter.birthRate - rate) > 2 || (rate == 0 && p.mainEmitter.birthRate > 0) else { return }
        if relight {
            powderLight = m.d
            p.mainEmitter.color = .constant(.single(RideLook.color(BoilingExtras.light(ride, m.d), alpha: 0.75)))
        }
        p.mainEmitter.birthRate = rate
        p.mainEmitter.size = Float(0.36 + 0.3 * stick)
        p.emissionDirection = [Float(-c.sim.stick) * 1.1, 0.8, 1]
        powder.components.set(p)
    }

    /// Snow under the tube: not on ice or in hot water, and the Lava Tube has a floor of stone.
    static func isSnow(_ d: Double, _ x: Double, course: CourseV2) -> Bool {
        course.surface(d, x) == "snow" && !(1439...1691).contains(d)
    }

    // MARK: tracks

    /// A long empty run and the sleds that came down it before. `follows`: they steer like the racing line (around the
    /// mud pools); otherwise each keeps its side and swings a little.
    struct Run {
        let d0: Double, d1: Double, lanes: [Double], swing: Double, follows: Bool
    }
    static let runs: [Run] = [
        Run(d0: 10, d1: 184, lanes: [-3.4, -1.2, 1.9, 3.7], swing: 0.9, follows: false),          // Steam Drop
        Run(d0: 1024, d1: 1160, lanes: [-0.7, 0.1, 0.8], swing: 0.15, follows: true),              // Mud Pots
        Run(d0: 1152, d1: 1234, lanes: [-4.0, -2.4, 2.6, 4.2], swing: 0.5, follows: false),        // up to the three gates
        Run(d0: 1828, d1: 1902, lanes: [-3.2, -1.0, 1.4, 3.6], swing: 0.7, follows: false),        // second camp
        Run(d0: 2132, d1: 2250, lanes: [-3.6, -1.3, 1.2, 3.5], swing: 1.0, follows: false),        // Eruption Run
        Run(d0: 2440, d1: 2506, lanes: [-3.4, -1.1, 1.3, 3.2], swing: 0.7, follows: false),        // home
    ]
    static let trackWidth = 0.95

    static func trackX(_ run: Run, lane: Int, at d: Double, course: CourseV2) -> Double {
        let side = run.lanes[lane], n = Double(lane)
        let x = side + run.swing * sin(d / (11 + 2.5 * n) + 1.9 * n)
        guard run.follows else { return x }
        var line = 0.0
        for k in -4...4 { line += course.racingLine(d + Double(k)) / 9 }
        return line + x
    }

    private func setupTracks(_ ride: Ride3DRenderer, _ things: MovingThings) {
        // two pressed edges with softer snow between them; both ends fade out
        let picture = BoilingExtras.alphaTexture(64, 128) { x, y in
            let a = (x - 0.2) / 0.075, b = (x - 0.8) / 0.075
            let edges = exp(-a * a) + exp(-b * b)
            let middle = 0.4 * BoilingExtras.smooth((x - 0.12) / 0.15) * BoilingExtras.smooth((0.88 - x) / 0.15)
            return min(1, edges * 0.9 + middle) * BoilingExtras.smooth(y / 0.08) * BoilingExtras.smooth((1 - y) / 0.08)
        }
        guard let picture else { return }
        things.range["sledTracks"] = (behind: 210, ahead: 200)          // `d` is the upper end
        for (n, run) in Self.runs.enumerated() {
            let middle = (run.d0 + run.d1) / 2
            things.add(.init(key: "tracks\(n)", kind: "sledTracks", model: nil, d: run.d0, position: .zero))
            tints["tracks\(n)"] = SIMD3<Float>(0.12, 0.19, 0.33) * BoilingExtras.light(ride, middle)
        }
        things.model("sledTracks") { [weak self] item in
            guard let self, let n = Int(item.key.dropFirst("tracks".count)) else { return nil }
            let run = Self.runs[n], e = Entity()
            var m = UnlitMaterial(applyPostProcessToneMap: false)
            m.color = .init(tint: RideLook.color(self.tints[item.key] ?? [0.12, 0.19, 0.33]), texture: .init(picture))
            m.blending = .transparent(opacity: .init(scale: 0.42))
            m.faceCulling = .none
            for lane in run.lanes.indices {
                let ribbon = self.ribbon(run.d0, run.d1, width: Self.trackWidth, lift: 0.035, tile: nil) {
                    Self.trackX(run, lane: lane, at: $0, course: self.course)
                }
                if let ribbon { e.addChild(Self.flat(ribbon, m)) }
            }
            return e
        }
    }
    private var tints: [String: SIMD3<Float>] = [:]

    private static func flat(_ mesh: MeshResource, _ m: UnlitMaterial) -> ModelEntity {
        let e = ModelEntity(mesh: mesh, materials: [m])
        RideModels.noShadow(e)
        return e
    }

    /// A strip on the snow along `x(d)`, in world metres. `tile`: metres per picture; nil = one picture for all of it.
    private func ribbon(_ d0: Double, _ d1: Double, width: Double, lift: Double, tile: Double?, x: (Double) -> Double) -> MeshResource? {
        let steps = max(1, Int(((d1 - d0) / 1.5).rounded(.up)))
        var pos: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = [], idx: [UInt32] = []
        for i in 0...steps {
            let d = d0 + (d1 - d0) * Double(i) / Double(steps), at = x(d), y = course.baseY(d) + lift
            pos.append(course.world(d, at - width / 2, y + course.vis(d, at - width / 2)))
            pos.append(course.world(d, at + width / 2, y + course.vis(d, at + width / 2)))
            let v = tile.map { (d - d0) / $0 } ?? 0.004 + 0.992 * Double(i) / Double(steps)
            uv.append([0.01, Float(v)])
            uv.append([0.99, Float(v)])
            if i > 0 {
                let a = UInt32((i - 1) * 2)
                idx += [a, a + 1, a + 2, a + 1, a + 3, a + 2]
            }
        }
        var desc = MeshDescriptor(name: "ribbon")
        desc.positions = MeshBuffers.Positions(pos)
        desc.normals = MeshBuffers.Normals(pos.map { _ in SIMD3<Float>(0, 1, 0) })
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uv)
        desc.primitives = .triangles(idx)
        return try? MeshResource.generate(from: [desc])
    }

    // MARK: the three routes

    enum Sign { case arrows, bubbles, waves }
    /// The wooden gates of chunk 12: posts from x − 2.05 to x + 2.05, crossbar up to 7.63 m, at 1,240.8 m.
    static let gates: [(x: Double, sign: Sign, color: UIColor)] = [
        (-5.7, .arrows, UIColor(red: 0.95, green: 0.45, blue: 0.11, alpha: 1)),
        (0, .bubbles, UIColor(red: 0.08, green: 0.68, blue: 0.69, alpha: 1)),
        (5.7, .waves, UIColor(red: 0.13, green: 0.48, blue: 0.28, alpha: 1)),
    ]
    static let gateD = 1240.8, gateTop = 7.6
    static let trailStart = 1200.0, trailEnd = 1250.0

    /// The coloured trails start together in the middle and reach their gates 6 m before them.
    static func trailX(_ gate: Int, at d: Double) -> Double {
        let side = gates[gate].x, start = Double(gate - 1) * 1.1
        return start + (side - start) * BoilingExtras.smooth((d - trailStart) / (gateD - 6 - trailStart))
    }

    private func setupRoutes(_ things: MovingThings) {
        things.range["routeBanners"] = (behind: 10, ahead: 300)
        things.range["routeTrails"] = (behind: 80, ahead: 180)
        var i = MovingThings.Item(key: "routeBanners", kind: "routeBanners", model: nil, d: Self.gateD,
                                  position: course.world(Self.gateD, 0, course.baseY(Self.gateD) + Self.gateTop))
        i.yaw = -course.heading(Self.gateD)
        things.add(i)
        things.model("routeBanners") { _ in
            let all = Entity()
            for g in Self.gates { all.addChild(Self.banner(g.sign, g.color, x: Float(g.x))) }
            return all
        }
        things.motion("routeBanners") { e, _, _, m in
            guard let all = e.children.first else { return }
            for (n, b) in all.children.enumerated() {
                b.findEntity(named: "cloth")?.orientation = simd_quatf(angle: Float(0.07 * sin(m.time * 1.7 + Double(n) * 2)), axis: [1, 0, 0])
            }
        }
        things.add(.init(key: "routeTrails", kind: "routeTrails", model: nil, d: Self.trailStart, position: .zero))
        things.model("routeTrails") { [weak self] _ in
            guard let self else { return nil }
            let all = Entity()
            for (n, g) in Self.gates.enumerated() {
                guard let t = Self.picture(g.sign, size: CGSize(width: 128, height: 256), cloth: nil),
                      let mesh = self.ribbon(Self.trailStart, Self.trailEnd, width: 1.5, lift: 0.05, tile: 3, x: { Self.trailX(n, at: $0) }) else { continue }
                var m = Art3D.unlit(t, tint: g.color, tiled: true, transparent: true, twoSided: true)
                m.blending = .transparent(opacity: .init(scale: 0.8))
                all.addChild(Self.flat(mesh, m))
            }
            return all
        }
    }

    /// 3.4 × 1.8 m of cloth between two poles that stand on the crossbar.
    private static func banner(_ sign: Sign, _ color: UIColor, x: Float) -> Entity {
        let e = Entity()
        e.position = [x, 0, 0]
        let wood = SimpleMaterial(color: UIColor(red: 0.36, green: 0.25, blue: 0.17, alpha: 1), roughness: 1, isMetallic: false)
        for side: Float in [-1.75, 1.75] {
            let pole = ModelEntity(mesh: .generateCylinder(height: 2.4, radius: 0.07), materials: [wood])
            pole.position = [side, 1.15, 0]
            e.addChild(pole)
        }
        var m = UnlitMaterial(applyPostProcessToneMap: false)
        m.color = .init(tint: .white, texture: picture(sign, size: CGSize(width: 256, height: 136), cloth: color).map { MaterialParameters.Texture($0) })
        m.faceCulling = .none
        let cloth = ModelEntity(mesh: .generatePlane(width: 3.4, height: 1.8), materials: [m])
        cloth.position = [0, -0.9, 0.08]
        RideModels.noShadow(cloth)
        let top = Entity()                       // hangs from its upper edge
        top.name = "cloth"
        top.position = [0, 2.25, 0]
        top.addChild(cloth)
        e.addChild(top)
        return e
    }

    /// The signs of the wooden boards again, in white: on a coloured cloth, or alone (the material gives the colour).
    private static func picture(_ sign: Sign, size: CGSize, cloth: UIColor?) -> TextureResource? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = cloth != nil
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            if let cloth {
                cloth.setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
            }
            UIColor.white.setStroke()
            UIColor.white.setFill()
            let w = size.width, h = size.height, u = min(w, h)
            switch sign {
            case .arrows:                        // three arrows forward; up in the picture = downhill on the snow
                for n in 0..<3 {
                    let y = h * (0.3 + 0.24 * CGFloat(n))
                    line([CGPoint(x: w / 2 - u * 0.32, y: y + u * 0.1), CGPoint(x: w / 2, y: y - u * 0.14), CGPoint(x: w / 2 + u * 0.32, y: y + u * 0.1)], u * 0.1)
                }
            case .bubbles:
                let dots: [(x: CGFloat, y: CGFloat, r: CGFloat)] = [(-0.24, 0.24, 0.1), (0.05, 0.16, 0.13), (0.3, 0.3, 0.09), (-0.08, 0.46, 0.12),
                                                                    (0.2, 0.58, 0.1), (-0.22, 0.7, 0.11), (0.06, 0.82, 0.12)]
                for d in dots {
                    let r = u * d.r
                    ctx.cgContext.fillEllipse(in: CGRect(x: w / 2 + u * d.x - r, y: h * d.y - r, width: 2 * r, height: 2 * r))
                }
            case .waves:
                for n in 0..<3 {
                    let y = h * (0.24 + 0.26 * CGFloat(n))
                    let points = (0...24).map { k -> CGPoint in
                        let s = CGFloat(k) / 24
                        return CGPoint(x: w / 2 + u * 0.84 * (s - 0.5), y: y + u * 0.08 * sin(s * 4 * .pi))
                    }
                    line(points, u * 0.09)
                }
            }
        }
        return image.cgImage.flatMap { try? TextureResource.generate(from: $0, options: .init(semantic: .color)) }
    }

    private static func line(_ points: [CGPoint], _ width: CGFloat) {
        let path = UIBezierPath()
        path.lineWidth = width
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        for (i, p) in points.enumerated() { if i == 0 { path.move(to: p) } else { path.addLine(to: p) } }
        path.stroke()
    }
}
