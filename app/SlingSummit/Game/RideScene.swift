// RideScene.swift
// Sling Summit — draws the ride. A chase camera 6 m behind and 3.2 m above Pip looks
// down the track; every track point is projected with a pinhole model so Pip sits at
// 66 % of the screen height on every iPhone (design § 4.3, § 7.3). The camera tilts
// with the local slope, so steady slopes look level and hills read as hills.
//
// Art: the designer's 2D objects as camera-facing sprites (the 3D models are not made
// yet — see the hand-off's assets-needed.md). The track is one sprite warped into the
// perspective trapezoid; ice and deep snow are warped overlays.

import SpriteKit
import UIKit

final class RideScene: SKScene {
    weak var controller: RideController?
    private let course: Course
    private let skyTheme: WorldTheme
    private let pipAsset: String
    private let reduceMotion: Bool

    // camera
    private let camBack = CameraRig.distanceBehind
    private let camHeight = CameraRig.height
    private var horizonFrac: CGFloat = 0.27
    private var f: CGFloat = 600
    private var camD: Double = 0
    private var camX: Double = 0
    private var slope: Double = 0.08
    private var lastTime: TimeInterval = 0
    private var shake: CGFloat = 0
    private let farZ: Double = 140

    // nodes
    private let world = SKNode()
    private var backdrop = SKSpriteNode()
    private var ground = SKSpriteNode()
    private var track = SKSpriteNode()
    private var haze = SKSpriteNode()
    private var pip = SKSpriteNode()
    private var pipShadow = SKShapeNode()
    private var spray: SKEmitterNode?
    private var objectNodes: [String: SKSpriteNode] = [:]
    private var surfaceNodes: [String: SKSpriteNode] = [:]
    private var sceneryPool: [SKSpriteNode] = []
    private var polePool: [SKSpriteNode] = []
    private var streakPool: [SKSpriteNode] = []
    private var flagPool: [SKSpriteNode] = []
    private var finishNode: SKSpriteNode?
    private var textures: [String: SKTexture] = [:]

    init(size: CGSize, course: Course, skyTheme: WorldTheme, pipAsset: String, reduceMotion: Bool) {
        self.course = course
        self.skyTheme = skyTheme
        self.pipAsset = pipAsset
        self.reduceMotion = reduceMotion
        super.init(size: size)
        scaleMode = .resizeFill
        backgroundColor = UIColor(red: 0.85, green: 0.92, blue: 0.99, alpha: 1)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Setup

    override func didMove(to view: SKView) {
        removeAllChildren()
        addChild(world)
        layout()
        buildNodes()
        controller?.onEvent = { [weak self] e in self?.effect(for: e) }
        render()
    }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        guard size.width > 0, !world.children.isEmpty else { return }
        layout()
        layoutBackdrop()
        render()
    }

    private func layout() {
        let H = size.height
        f = (CGFloat(CameraRig.pipScreenY) - horizonFrac) * H * CGFloat(camBack / camHeight)
    }

    private func tex(_ name: String) -> SKTexture {
        if let t = textures[name] { return t }
        let t = SKTexture(imageNamed: name)
        textures[name] = t
        return t
    }

    private func buildNodes() {
        // sky + far mountains: the designer's scene, cropped above the horizon
        backdrop = SKSpriteNode(texture: tex("bg.ride.\(skyTheme.rawValue)"))
        backdrop.anchorPoint = CGPoint(x: 0.5, y: 1)
        backdrop.zPosition = -1000
        world.addChild(backdrop)
        // snowfield below the horizon
        ground = SKSpriteNode(texture: SKTexture(image: Self.groundImage(theme: skyTheme)))
        ground.anchorPoint = .zero
        ground.zPosition = -900
        world.addChild(ground)
        // the track, warped into perspective every frame
        track = SKSpriteNode(texture: SKTexture(image: Self.trackImage(theme: skyTheme)))
        track.anchorPoint = .zero
        track.zPosition = -800
        world.addChild(track)
        layoutBackdrop()
        // haze band hides the far end of the track in the mountains
        haze = SKSpriteNode(texture: SKTexture(image: Self.hazeImage(theme: skyTheme)))
        haze.zPosition = -790
        world.addChild(haze)

        pipShadow = SKShapeNode(ellipseOf: CGSize(width: 120, height: 26))
        pipShadow.fillColor = UIColor(red: 0.30, green: 0.42, blue: 0.62, alpha: 0.28)
        pipShadow.strokeColor = .clear
        pipShadow.zPosition = 9_000
        world.addChild(pipShadow)

        pip = SKSpriteNode(texture: tex(pipAsset))
        pip.anchorPoint = CGPoint(x: 0.5, y: 0.08)
        pip.zPosition = 9_100
        world.addChild(pip)

        if !reduceMotion {
            let e = SKEmitterNode()
            e.particleTexture = Self.dotTex
            e.particleBirthRate = 0
            e.particleLifetime = 0.55
            e.particleLifetimeRange = 0.2
            e.particleSpeed = 90
            e.particleSpeedRange = 40
            e.emissionAngle = -.pi / 2
            e.emissionAngleRange = .pi * 0.7
            e.particleAlpha = 0.9
            e.particleAlphaSpeed = -1.6
            e.particleScale = 0.5
            e.particleScaleRange = 0.35
            e.particleScaleSpeed = -0.4
            e.yAcceleration = -260
            e.particleColor = .white
            e.zPosition = 9_050
            e.targetNode = world
            world.addChild(e)
            spray = e
        }
    }

    private func layoutBackdrop() {
        let W = size.width, H = size.height
        // the crop is 393 x 262 pt of the design; its horizon line sits at y = 230
        let scale = W / 393
        backdrop.size = CGSize(width: W, height: 262 * scale)
        let horizonInImage = 230 * scale
        horizonFrac = max(0.2, min(0.34, horizonInImage / H))
        layout()
        backdrop.position = CGPoint(x: W / 2, y: H)
        let hy = H * (1 - horizonFrac)
        ground.size = CGSize(width: W, height: hy + 2)
        ground.position = .zero
        haze.size = CGSize(width: W * 1.2, height: 46 * scale)
        haze.position = CGPoint(x: W / 2, y: hy + 6 * scale)
    }

    // MARK: - Projection

    /// Screen point (SpriteKit coordinates) and scale (pt per metre) of a track point.
    private func project(d: Double, x: Double, up: Double = 0) -> (p: CGPoint, s: CGFloat, z: Double)? {
        let z = d - camD
        guard z > 0.6 else { return nil }
        let eCam = course.smoothElevation(at: camD)
        let rel = (eCam + camHeight - slope * z) - (course.smoothElevation(at: d) + up)
        let H = size.height, W = size.width
        let yTop = horizonFrac * H + f * CGFloat(rel / z)
        let sx = W / 2 + f * CGFloat((x - camX) / z)
        return (CGPoint(x: sx, y: H - yTop + shake), f / CGFloat(z), z)
    }

    // MARK: - Frame

    override func update(_ currentTime: TimeInterval) {
        let dt = lastTime == 0 ? 1.0 / 60 : currentTime - lastTime
        lastTime = currentTime
        controller?.tick(dt: dt)
        render()
    }

    private func pipState() -> RideState {
        guard let c = controller else { return RideState() }
        let a = c.renderAlpha, p = c.prevState, s = c.state
        var r = s
        r.d = p.d + (s.d - p.d) * a
        r.x = p.x + (s.x - p.x) * a
        return r
    }

    func render() {
        guard let c = controller else { return }
        let st = pipState()
        let pull = Double(c.pull)
        // camera follows Pip; before launch Pip is pulled back into the sling
        let pullBack = c.launched ? 0 : min(2.0, pull / 80)
        let pipD = st.d - pullBack
        camD = pipD - camBack
        camX += (st.x * 0.82 - camX) * 0.18
        let ahead = (course.smoothElevation(at: camD) - course.smoothElevation(at: camD + 24)) / 24
        slope += (ahead - slope) * 0.08
        shake *= 0.82
        drawTrack()
        drawSurfaces()
        drawObjects(t: st.t)
        drawScenery()
        drawFinish()
        drawPip(st, pipD: pipD)
    }

    private func zFor(_ z: Double) -> CGFloat { CGFloat(5_000 - z * 30) }

    private func drawTrack() {
        let rows = 48
        var src: [SIMD2<Float>] = []
        var dst: [SIMD2<Float>] = []
        let W = Float(size.width), H = Float(size.height)
        let zNear = 1.0, zFar = min(farZ, course.endless ? farZ : max(4, course.length + 30 - camD))
        for i in 0...rows {
            // rows spaced so near rows are dense (screen-space even-ish)
            let u = Double(i) / Double(rows)
            let z = zNear * pow(zFar / zNear, 1 - u)
            let d = camD + z
            let lp = project(d: d, x: -Physics.trackHalfWidth - 0.4)?.p ?? CGPoint(x: -2000, y: 0)
            let rp = project(d: d, x: Physics.trackHalfWidth + 0.4)?.p ?? CGPoint(x: 2000, y: 0)
            let v = Float(u)
            // grid row 0 = bottom of the texture = near end of the track
            src.append(SIMD2(0, v)); src.append(SIMD2(1, v))
            dst.append(SIMD2(Float(lp.x) / W, Float(lp.y) / H)); dst.append(SIMD2(Float(rp.x) / W, Float(rp.y) / H))
        }
        track.size = size
        track.position = .zero
        track.warpGeometry = SKWarpGeometryGrid(columns: 1, rows: rows, sourcePositions: src, destinationPositions: dst)
    }

    private func drawSurfaces() {
        var visible = Set<String>()
        for s in course.surfaces where s.to > camD + 0.6 && s.from < camD + farZ {
            visible.insert(s.id)
            let node = surfaceNodes[s.id] ?? {
                let n = SKSpriteNode(texture: s.type == .ice ? Self.iceTex : Self.deepTex)
                n.anchorPoint = .zero
                n.zPosition = -700
                world.addChild(n)
                surfaceNodes[s.id] = n
                return n
            }()
            let rows = 10
            let d0 = max(s.from, camD + 1.0), d1 = min(s.to, camD + farZ)
            guard d1 > d0 else { node.isHidden = true; continue }
            node.isHidden = false
            var src: [SIMD2<Float>] = [], dst: [SIMD2<Float>] = []
            let W = Float(size.width), H = Float(size.height)
            for i in 0...rows {
                let u = Double(i) / Double(rows)
                let d = d0 + (d1 - d0) * u
                guard let l = project(d: d, x: max(-Physics.trackHalfWidth, s.x0)), let r = project(d: d, x: min(Physics.trackHalfWidth, s.x1)) else { continue }
                src.append(SIMD2(0, Float(u))); src.append(SIMD2(1, Float(u)))
                dst.append(SIMD2(Float(l.p.x) / W, Float(l.p.y) / H)); dst.append(SIMD2(Float(r.p.x) / W, Float(r.p.y) / H))
            }
            guard src.count == (rows + 1) * 2 else { node.isHidden = true; continue }
            node.size = size
            node.position = .zero
            node.warpGeometry = SKWarpGeometryGrid(columns: 1, rows: rows, sourcePositions: src, destinationPositions: dst)
        }
        for (id, n) in surfaceNodes where !visible.contains(id) { n.removeFromParent(); surfaceNodes[id] = nil }
    }

    private func sprite(for o: TrackObject) -> (name: String, width: Double, ground: Bool) {
        switch o.type {
        case .coin: ("obj.coin", 1.15, false)
        case .gem: ("obj.gem", 1.0, false)
        case .goldenFlake: ("icon.flake", 1.5, false)
        case .boostPad: ("obj.boostPad", 2.6, true)
        case .crystalPad: ("obj.crystalPad", 2.6, true)
        case .ramp: ("obj.ramp", (o.width ?? 3) * 1.15, true)
        case .tree: ("obj.tree", 2.6, false)
        case .rock: ("obj.rock", 2.0, false)
        case .snowman: ("obj.snowman", 1.7, false)
        case .log: ("obj.log", ((o.x1 ?? 0) - (o.x0 ?? 0)) * 1.04, false)
        case .roller: ("obj.roller", 2.0, false)
        }
    }

    private func drawObjects(t: Double) {
        guard let c = controller else { return }
        let taken = c.sim.taken
        var seen = Set<String>()
        for o in course.objects(from: camD + 0.8, to: camD + farZ) {
            let hit = taken.contains(o.id)
            if hit && (o.isPickup) { continue }
            let x: Double = o.type == .log ? ((o.x0 ?? 0) + (o.x1 ?? 0)) / 2 : o.centreX(at: t)
            let d = o.type == .ramp ? o.d + 2 : o.type == .boostPad || o.type == .crystalPad ? o.d + 1.5 : o.d
            let bob: Double = o.isPickup ? 0.55 + 0.12 * sin(t * 4 + o.d) : 0
            guard let pr = project(d: d, x: x, up: bob) else { continue }
            seen.insert(o.id)
            let info = sprite(for: o)
            let node = objectNodes[o.id] ?? {
                let n = SKSpriteNode(texture: tex(info.name))
                n.anchorPoint = CGPoint(x: 0.5, y: info.ground ? 0.5 : 0.06)
                world.addChild(n)
                objectNodes[o.id] = n
                if o.type == .goldenFlake {
                    let glow = SKSpriteNode(texture: Self.glowTex)
                    glow.size = CGSize(width: 1.9, height: 1.9)
                    glow.zPosition = -1
                    glow.name = "glow"
                    n.addChild(glow)
                }
                return n
            }()
            let tx = node.texture ?? tex(info.name)
            let aspect = tx.size().height / max(1, tx.size().width)
            let w = CGFloat(info.width) * pr.s
            node.size = CGSize(width: w, height: w * aspect)
            if let glow = node.childNode(withName: "glow") as? SKSpriteNode {
                glow.setScale(1); glow.size = CGSize(width: w * 1.8, height: w * 1.8)
                glow.position = CGPoint(x: 0, y: w * aspect * 0.45)
            }
            node.position = pr.p
            node.zPosition = zFor(pr.z) + (info.ground ? -400 : 0)
            // fog: fade in between 140 m and 80 m
            node.alpha = CGFloat(max(0, min(1, (farZ - pr.z) / (farZ - CameraRig.fogStart))))
            if hit && o.isObstacle {
                // knocked over: tip it sideways and fade
                node.alpha = 0.6
                node.zRotation = (o.centreX(at: 0) > (controller?.state.x ?? 0) ? -1 : 1) * 1.1
            } else { node.zRotation = 0 }
            if o.type == .coin && !reduceMotion { node.xScale = CGFloat(abs(cos(t * 3.1 + o.d))) * 0.8 + 0.2 }
        }
        for (id, n) in objectNodes where !seen.contains(id) { n.removeFromParent(); objectNodes[id] = nil }
    }

    /// Off-track pines, edge poles and snow streaks. All deterministic per metre so they never jump.
    private func drawScenery() {
        var used = 0, poles = 0, streaks = 0
        let start = floor((camD + 1) / 6) * 6
        var d = start
        while d < camD + farZ {
            let h = Self.hash(Int(d / 6))
            for side in [-1.0, 1.0] {
                let hs = Self.hash(Int(d / 6) * 2 + (side < 0 ? 0 : 1))
                if hs % 3 != 0 {
                    let x = side * (8.2 + Double(hs % 97) / 97 * 9)
                    if let pr = project(d: d + Double(hs % 5), x: x) {
                        let n = pooled(&sceneryPool, index: used, texture: tex("obj.tree"))
                        let scaleJitter = 0.85 + Double(hs % 31) / 31 * 0.5
                        let w = CGFloat(3.0 * scaleJitter) * pr.s
                        n.size = CGSize(width: w, height: w * 1.0)
                        n.position = pr.p
                        n.zPosition = zFor(pr.z)
                        n.alpha = CGFloat(max(0, min(1, (farZ - pr.z) / 40)))
                        n.color = Self.treeTint(skyTheme)
                        n.colorBlendFactor = skyTheme == .frostfield ? 0 : 0.35
                        used += 1
                    }
                }
            }
            // poles every 12 m on both edges
            if Int(d / 6) % 2 == 0 {
                for side in [-1.0, 1.0] {
                    if let pr = project(d: d, x: side * (Physics.trackHalfWidth + 0.7)) {
                        let n = pooled(&polePool, index: poles, texture: (Int(d / 12) + (side < 0 ? 0 : 1)) % 2 == 0 ? Self.poleOrange : Self.poleBlue)
                        let hgt = CGFloat(1.5) * pr.s
                        n.size = CGSize(width: hgt * 0.12, height: hgt)
                        n.anchorPoint = CGPoint(x: 0.5, y: 0)
                        n.position = pr.p
                        n.zPosition = zFor(pr.z)
                        n.alpha = CGFloat(max(0, min(1, (farZ - pr.z) / 40)))
                        poles += 1
                    }
                }
            }
            // snow streaks on the track (motion cue)
            if h % 2 == 0, let pr = project(d: d + 2, x: Double(Int(h % 9)) - 4) {
                let n = pooled(&streakPool, index: streaks, texture: Self.streakTex)
                n.anchorPoint = CGPoint(x: 0.5, y: 0.5)
                n.size = CGSize(width: 0.12 * pr.s + 1, height: 2.2 * pr.s * CGFloat(0.4 + abs(slope)))
                n.position = pr.p
                n.zPosition = -750
                n.alpha = 0.55
                streaks += 1
            }
            d += 6
        }
        for i in used..<sceneryPool.count { sceneryPool[i].isHidden = true }
        for i in poles..<polePool.count { polePool[i].isHidden = true }
        for i in streaks..<streakPool.count { streakPool[i].isHidden = true }
        // checkpoint flags
        var flags = 0
        for cp in course.checkpoints where cp > camD + 1 && cp < camD + farZ {
            for side in [-1.0, 1.0] {
                guard let pr = project(d: cp, x: side * (Physics.trackHalfWidth + 0.4)) else { continue }
                let n = pooled(&flagPool, index: flags, texture: tex("icon.flag"))
                n.anchorPoint = CGPoint(x: 0.2, y: 0)
                let hgt = CGFloat(2.4) * pr.s
                n.size = CGSize(width: hgt, height: hgt)
                n.xScale = side < 0 ? abs(n.xScale) : -abs(n.xScale)
                n.position = pr.p
                n.zPosition = zFor(pr.z)
                flags += 1
            }
        }
        for i in flags..<flagPool.count { flagPool[i].isHidden = true }
    }

    private func pooled(_ pool: inout [SKSpriteNode], index: Int, texture: SKTexture) -> SKSpriteNode {
        if index < pool.count { let n = pool[index]; n.isHidden = false; if n.texture !== texture { n.texture = texture }; return n }
        let n = SKSpriteNode(texture: texture)
        n.anchorPoint = CGPoint(x: 0.5, y: 0.04)
        world.addChild(n)
        pool.append(n)
        return n
    }

    private func drawFinish() {
        guard !course.endless else { return }
        let d = course.length
        guard let l = project(d: d, x: -Physics.trackHalfWidth - 0.5), let r = project(d: d, x: Physics.trackHalfWidth + 0.5) else {
            finishNode?.isHidden = true; return
        }
        let n = finishNode ?? {
            let n = SKSpriteNode(texture: SKTexture(image: Self.finishImage()))
            n.anchorPoint = CGPoint(x: 0.5, y: 0)
            world.addChild(n)
            finishNode = n
            return n
        }()
        n.isHidden = false
        let w = r.p.x - l.p.x
        n.size = CGSize(width: w, height: w * 4.2 / 13)
        n.position = CGPoint(x: (l.p.x + r.p.x) / 2, y: l.p.y)
        n.zPosition = zFor(l.z)
    }

    private func drawPip(_ st: RideState, pipD: Double) {
        guard let c = controller else { return }
        var up = 0.0
        if st.air > 0 && st.airTotal > 0 {
            let p = 1 - st.air / st.airTotal
            let hmax = min(3.0, Physics.gravity * st.airTotal * st.airTotal / 8)
            up = 4 * hmax * p * (1 - p)
        }
        guard let ground = project(d: pipD, x: st.x), let lifted = project(d: pipD, x: st.x, up: up) else { return }
        let w = 1.75 * ground.s
        let tx = pip.texture ?? tex(pipAsset)
        let aspect = tx.size().height / max(1, tx.size().width)
        pip.size = CGSize(width: w, height: w * aspect)
        pip.position = lifted.p
        // lean with steering, spin on a trick, shake on a hit
        var rot = -CGFloat(c.sim.stick) * 0.16
        if st.air > 0 && st.trickDone && !reduceMotion {
            let p = 1 - st.air / max(0.01, st.airTotal)
            rot = CGFloat(p) * 2 * .pi
        }
        if st.wobble > 0 && !reduceMotion { rot += CGFloat(sin(st.t * 40) * 0.12) }
        pip.zRotation = rot
        if !c.launched {
            // squash while the band stretches
            let k = min(1, c.pull / 160)
            pip.yScale = 1 - k * 0.08
        } else { pip.yScale = 1 }
        pipShadow.position = CGPoint(x: ground.p.x, y: ground.p.y + 4)
        pipShadow.setScale(ground.s / 100 * CGFloat(1 - min(0.6, up / 4)))
        // snow spray
        if let e = spray {
            let speed = max(0, st.v)
            e.position = CGPoint(x: ground.p.x, y: ground.p.y + 6)
            e.particleBirthRate = (c.launched && st.air <= 0 && c.phase == .riding) ? CGFloat(min(160, speed * 9)) : 0
            e.xAcceleration = CGFloat(c.sim.stick) * -300
        }
    }

    // MARK: - Effects

    private func effect(for e: RideEvent) {
        switch e {
        case .hit:
            if !reduceMotion { shake = 8 }
            burst(color: .white, count: 18)
        case .coin: burst(color: UIColor(red: 1, green: 0.8, blue: 0.24, alpha: 1), count: 6)
        case .flake, .gem: burst(color: UIColor(red: 1, green: 0.85, blue: 0.3, alpha: 1), count: 24)
        case .pad: burst(color: UIColor(red: 0.18, green: 0.6, blue: 1, alpha: 1), count: 20)
        case .crystal: burst(color: UIColor(red: 0.66, green: 0.4, blue: 1, alpha: 1), count: 26)
        case .trickLanded, .jump: if !reduceMotion { shake = 4 }
        default: break
        }
    }

    private func burst(color: UIColor, count: Int) {
        guard !reduceMotion else { return }
        let p = pip.position
        for i in 0..<count {
            let dot = SKSpriteNode(texture: Self.dotTex)
            dot.color = color; dot.colorBlendFactor = 1
            dot.size = CGSize(width: 9, height: 9)
            dot.position = CGPoint(x: p.x, y: p.y + pip.size.height * 0.4)
            dot.zPosition = 9_500
            world.addChild(dot)
            let a = Double(i) / Double(count) * 2 * .pi
            let r = CGFloat.random(in: 50...110)
            dot.run(.sequence([.group([.moveBy(x: cos(a) * r, y: sin(a) * r, duration: 0.45), .fadeOut(withDuration: 0.45), .scale(to: 0.3, duration: 0.45)]), .removeFromParent()]))
        }
    }

    // MARK: - Procedural textures (drawn once)

    static let poleOrange = SKTexture(image: poleImage(orange: true))
    static let poleBlue = SKTexture(image: poleImage(orange: false))
    static let streakTex = SKTexture(image: streakImage())
    static let dotTex = SKTexture(image: dotImage())
    static let glowTex = SKTexture(image: glowImage())
    static let iceTex = SKTexture(image: surfaceImage(.ice))
    static let deepTex = SKTexture(image: surfaceImage(.deep))

    private static func hash(_ i: Int) -> Int {
        var x = UInt64(bitPattern: Int64(i)) &* 0x9E3779B97F4A7C15
        x ^= x >> 29; x &*= 0xBF58476D1CE4E5B9; x ^= x >> 32
        return Int(x % 100_000)
    }

    static func treeTint(_ t: WorldTheme) -> UIColor {
        switch t { case .frostfield: .white; case .pinewood: UIColor(red: 1, green: 0.78, blue: 0.62, alpha: 1); case .aurora: UIColor(red: 0.45, green: 0.55, blue: 0.95, alpha: 1) }
    }

    static func groundImage(theme: WorldTheme) -> UIImage {
        let (top, bottom): (UIColor, UIColor) = switch theme {
        case .frostfield: (UIColor(red: 0.87, green: 0.93, blue: 0.99, alpha: 1), UIColor(red: 0.93, green: 0.96, blue: 1, alpha: 1))
        case .pinewood: (UIColor(red: 0.93, green: 0.86, blue: 0.92, alpha: 1), UIColor(red: 0.97, green: 0.92, blue: 0.94, alpha: 1))
        case .aurora: (UIColor(red: 0.42, green: 0.52, blue: 0.78, alpha: 1), UIColor(red: 0.62, green: 0.70, blue: 0.90, alpha: 1))
        }
        return gradient(size: CGSize(width: 8, height: 256), top: top, bottom: bottom)
    }

    static func trackImage(theme: WorldTheme) -> UIImage {
        let size = CGSize(width: 256, height: 512)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let c = ctx.cgContext
            let (far, near): (UIColor, UIColor) = switch theme {
            case .frostfield: (UIColor(red: 0.84, green: 0.90, blue: 0.98, alpha: 1), UIColor(red: 0.95, green: 0.97, blue: 1, alpha: 1))
            case .pinewood: (UIColor(red: 0.90, green: 0.84, blue: 0.93, alpha: 1), UIColor(red: 0.99, green: 0.95, blue: 0.97, alpha: 1))
            case .aurora: (UIColor(red: 0.52, green: 0.62, blue: 0.88, alpha: 1), UIColor(red: 0.74, green: 0.82, blue: 0.98, alpha: 1))
            }
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [far.cgColor, near.cgColor] as CFArray, locations: [0, 1])!
            c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            // snowbanks along both edges
            let bank = UIColor(red: 0.70, green: 0.80, blue: 0.94, alpha: theme == .aurora ? 0.9 : 0.55)
            c.setFillColor(bank.cgColor)
            c.fill(CGRect(x: 0, y: 0, width: 9, height: size.height))
            c.fill(CGRect(x: size.width - 9, y: 0, width: 9, height: size.height))
            c.setFillColor(UIColor.white.withAlphaComponent(0.9).cgColor)
            c.fill(CGRect(x: 9, y: 0, width: 3, height: size.height))
            c.fill(CGRect(x: size.width - 12, y: 0, width: 3, height: size.height))
            // faint lane grooves
            c.setFillColor(UIColor(red: 0.55, green: 0.68, blue: 0.88, alpha: 0.18).cgColor)
            for lx in [0.25, 0.5, 0.75] { c.fill(CGRect(x: size.width * lx - 1, y: 0, width: 2, height: size.height)) }
        }
    }

    static func surfaceImage(_ k: Surface.Kind) -> UIImage {
        let size = CGSize(width: 128, height: 256)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let c = ctx.cgContext
            if k == .ice {
                let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [UIColor(red: 0.56, green: 0.89, blue: 1, alpha: 0.85).cgColor, UIColor(red: 0.74, green: 0.95, blue: 1, alpha: 0.85).cgColor] as CFArray, locations: [0, 1])!
                c.drawLinearGradient(g, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
                c.setStrokeColor(UIColor.white.withAlphaComponent(0.8).cgColor)
                c.setLineWidth(2)
                for i in 0..<9 {
                    let y = CGFloat(i) * 30 + 8
                    c.move(to: CGPoint(x: 10 + CGFloat(i % 3) * 30, y: y)); c.addLine(to: CGPoint(x: 50 + CGFloat(i % 3) * 30, y: y + 14))
                }
                c.strokePath()
            } else {
                c.setFillColor(UIColor(red: 0.84, green: 0.80, blue: 0.97, alpha: 0.92).cgColor)
                c.fill(CGRect(origin: .zero, size: size))
                c.setFillColor(UIColor.white.withAlphaComponent(0.75).cgColor)
                for i in 0..<26 {
                    let x = CGFloat((i * 37) % 128), y = CGFloat((i * 53) % 256)
                    c.fillEllipse(in: CGRect(x: x, y: y, width: 18, height: 10))
                }
            }
        }
    }

    static func hazeImage(theme: WorldTheme) -> UIImage {
        let c = theme == .aurora ? UIColor(red: 0.36, green: 0.48, blue: 0.80, alpha: 1) : theme == .pinewood ? UIColor(red: 1, green: 0.92, blue: 0.94, alpha: 1) : UIColor(red: 0.92, green: 0.96, blue: 1, alpha: 1)
        return UIGraphicsImageRenderer(size: CGSize(width: 8, height: 64)).image { ctx in
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [c.withAlphaComponent(0).cgColor, c.withAlphaComponent(0.9).cgColor, c.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 0.5, 1])!
            ctx.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 64), options: [])
        }
    }

    static func gradient(size: CGSize, top: UIColor, bottom: UIColor) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { ctx in
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [top.cgColor, bottom.cgColor] as CFArray, locations: [0, 1])!
            ctx.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }
    }

    static func dotImage() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16)).image { ctx in
            UIColor.white.setFill(); ctx.cgContext.fillEllipse(in: CGRect(x: 1, y: 1, width: 14, height: 14))
        }
    }

    static func glowImage() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64)).image { ctx in
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [UIColor(red: 1, green: 0.8, blue: 0.25, alpha: 0.55).cgColor, UIColor(red: 1, green: 0.8, blue: 0.25, alpha: 0).cgColor] as CFArray, locations: [0, 1])!
            ctx.cgContext.drawRadialGradient(g, startCenter: CGPoint(x: 32, y: 32), startRadius: 0, endCenter: CGPoint(x: 32, y: 32), endRadius: 32, options: [])
        }
    }

    static func streakImage() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 4, height: 32)).image { ctx in
            UIColor(red: 0.6, green: 0.72, blue: 0.9, alpha: 0.5).setFill()
            ctx.cgContext.fill(CGRect(x: 1, y: 0, width: 2, height: 32))
        }
    }

    static func poleImage(orange: Bool) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 12, height: 100)).image { ctx in
            let c = ctx.cgContext
            UIColor.white.setFill(); c.fill(CGRect(x: 3, y: 6, width: 6, height: 94))
            (orange ? UIColor(red: 1, green: 0.48, blue: 0.18, alpha: 1) : UIColor(red: 0.18, green: 0.6, blue: 1, alpha: 1)).setFill()
            for i in 0..<4 { c.fill(CGRect(x: 3, y: 18 + CGFloat(i) * 22, width: 6, height: 10)) }
            c.fillEllipse(in: CGRect(x: 0, y: 0, width: 12, height: 12))
        }
    }

    static func finishImage() -> UIImage {
        let size = CGSize(width: 520, height: 168)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let c = ctx.cgContext
            UIColor(red: 0.55, green: 0.34, blue: 0.18, alpha: 1).setFill()
            c.fill(CGRect(x: 0, y: 0, width: 22, height: size.height))
            c.fill(CGRect(x: size.width - 22, y: 0, width: 22, height: size.height))
            let cell: CGFloat = 20
            for row in 0..<3 { for col in 0..<Int((size.width - 44) / cell) {
                ((row + col) % 2 == 0 ? UIColor(red: 0.04, green: 0.11, blue: 0.23, alpha: 1) : UIColor.white).setFill()
                c.fill(CGRect(x: 22 + CGFloat(col) * cell, y: 6 + CGFloat(row) * cell, width: cell, height: cell))
            } }
            UIColor(red: 0.18, green: 0.9, blue: 0.66, alpha: 1).setFill()
            c.fill(CGRect(x: 22, y: 66, width: size.width - 44, height: 8))
        }
    }
}
