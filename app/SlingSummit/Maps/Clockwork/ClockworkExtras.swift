// ClockworkExtras.swift
// Sling Summit — what only Clockwork Castle (level 6) has on top of moving.json: every gear and hand ticks on one beat, the
// mint lamp over an open door shines, the clock face is a big moment, the camera looks round the spiral, the bells strike.
// The iris, the hazards, the platforms and their kickers move in MovingThings+Kinds.swift; towers and clouds are MapStreamer's.
// Owner: agent 12 (docs/OWNERS.md)

import RealityKit
import UIKit

@MainActor
final class ClockworkExtras: MapExtras {
    /// Beats of the running music (whole number = on the beat), nil without music. Set once by the sound (agent 8).
    /// Without it the castle still ticks together at 120 per minute, only not on the beat of the music.
    static var musicBeat: (@MainActor () -> Double?)?

    private var lip = Double.infinity, lipHeight = 0.0   // the kicker in front of the clock face
    private var lastD: Double?
    private var posted = false

    func load(in ride: Ride3DRenderer) {
        let course = ride.v2
        lip = course.data.marks["clockLip"] ?? .infinity
        if let k = course.objects.first(where: { $0.type == "kicker" && abs($0.d - lip) < 1 }) { lipHeight = k.y + (k.lipHeight ?? 0) }
        guard let things = ride.mechanics?.things else { return }
        seeFromAfar(things)
        tick(things)
        lamps(things)
        finish(things)
    }

    func update(_ frame: RideFrame, in ride: Ride3DRenderer) {
        if let last = lastD, frame.d < last - 50 { posted = false; slowLeft = 0 }       // a new start
        if !posted, let last = lastD, last < lip, frame.d >= lip, frame.inAir, frame.y > lipHeight - 0.5 {
            posted = true
            slowLeft = 1
            GameEvents.shared.post(.bigMoment("clockFace"))
        }
        lastD = frame.d
        slowDown(ride)
        lookRound(frame, ride)
    }

    func unload() { lastD = nil }

    // MARK: seen from far away

    /// The clock tower is seen from the start on (its file stays loaded), so its hands and bells must be there too.
    /// The clock face appears together with its map chunk, 300 m ahead: without the iris it would be an empty hole.
    private func seeFromAfar(_ things: MovingThings) {
        for (kind, new, ahead) in [("hand", "towerHand", 900.0), ("bell", "towerBell", 420.0)] {
            let all = things.items.filter { $0.kind == kind }
            things.remove(kind: kind)
            for var i in all {
                if Self.onTower(i) { i.kind = new }
                things.add(i)
            }
            things.range[new] = (behind: 100, ahead: ahead)
        }
        for kind in ["clockRing", "iris"] { things.range[kind] = (behind: 60, ahead: 300) }
    }

    static func onTower(_ i: MovingThings.Item) -> Bool { i.d == nil && i.position.z > -960 && i.position.z < -900 }

    // MARK: one beat for everything

    private var shift = 0.0, beatTime = -1.0

    /// Beats since the start, two a second. Drifts gently onto the beat of the music.
    private func beats(_ m: MovingThings.Moment) -> Double {
        if m.time != beatTime {                              // once per frame, for all things together
            beatTime = m.time
            if !m.reduceMotion, let music = Self.musicBeat?() {
                shift += HazardPoses.wrap(music - (m.time * 2 + shift)) * min(1, m.dt * 4)
            }
        }
        return m.time * 2 + shift
    }

    /// Whole beats, with a quick move at the start of each one. `share` = the part of a beat that the move takes.
    static func step(_ beats: Double, share: Double) -> Double {
        let whole = beats.rounded(.down)
        return whole + HazardPoses.ease((beats - whole) / share)
    }

    private static func turn(_ e: Entity, _ angle: Double, _ axis: String = "z") {
        let a: SIMD3<Float> = axis == "x" ? [1, 0, 0] : axis == "y" ? [0, 1, 0] : [0, 0, 1]
        e.orientation *= simd_quatf(angle: Float(angle.truncatingRemainder(dividingBy: 2 * .pi)), axis: a)
    }

    /// Hands jump; gears take a little longer for the same step. Same turns per minute as in moving.json.
    private func tick(_ things: MovingThings) {
        for (kind, share) in [("hand", 0.17), ("towerHand", 0.17), ("tick", 0.17), ("spin", 0.4)] {
            things.motion(kind) { [weak self] e, item, _, m in
                let turns = Self.step(self?.beats(m) ?? 0, share: share) * item["rpm"] / 120
                Self.turn(e, (item["phase"] + turns) * 2 * .pi, item.axis)
            }
        }
        // the two hand rings of the clock face: they also race round while it opens
        let lip = self.lip
        things.motion("clockRing") { [weak self] e, item, _, m in
            let turns = Self.step(self?.beats(m) ?? 0, share: 0.17) * item["rpm"] / 120
            let open = m.secondsSince(lip).map { HazardPoses.ease($0 / 0.9) } ?? 0
            Self.turn(e, (item["phase"] + turns) * 2 * .pi + open * item["rpm"] * 3)
        }
    }

    // MARK: the lamp over an open door

    private static let mint = UIColor(red: 0.62, green: 1, blue: 0.82, alpha: 1)

    /// The mint lamp is the only early clue (doors slam 0.45 s before Pip): full brightness, a halo, and light on the arch.
    private func lamps(_ things: MovingThings) {
        let folder = MovingThings.folder(things.course)
        let glow = Self.halo()
        things.model("doorLamp") { item in
            guard let model = item.model, let e = Art3D.shared.instance(folder, model) else { return nil }
            guard model == "doorLampOpen" else { return e }
            var bright = UnlitMaterial(applyPostProcessToneMap: false)
            bright.color = .init(tint: Self.mint)
            RideModels.forEach(e) { m in
                guard let n = m.model?.materials.count else { return }
                m.model?.materials = Array(repeating: bright, count: n)
            }
            if let glow {
                var soft = UnlitMaterial(applyPostProcessToneMap: false)
                soft.color = .init(tint: Self.mint, texture: .init(glow))
                soft.blending = .transparent(opacity: .init(scale: 1))
                soft.writesDepth = false
                let halo = ModelEntity(mesh: .generatePlane(width: 3, height: 3), materials: [soft])
                halo.position = [0, 0, 0.56]                 // just in front of the lamp, facing Pip
                halo.components.set(ModelSortGroupComponent(group: RideWeather.sortGroup, order: 24))     // after the fog
                RideModels.noShadow(halo)
                e.addChild(halo)
            }
            let light = PointLight()
            light.name = "mintLight"
            light.light.color = Self.mint
            light.light.intensity = 14_000
            light.light.attenuationRadius = 10
            light.position = [0, -0.6, 2]
            light.isEnabled = false
            e.addChild(light)
            return e
        }
        // the rows are 50 m apart: never more than one of these lights is on
        things.motion("doorLamp") { e, item, _, m in
            guard item.model == "doorLampOpen" else { return }
            let ahead = item["row"] - m.d
            e.findEntity(named: "mintLight")?.isEnabled = ahead > -4 && ahead < 45
        }
    }

    /// White, soft at the edge.
    private static func halo() -> TextureResource? {
        let n = 128
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let colors = [0.9, 0.42, 0.12, 0].map { UIColor(red: 1, green: 1, blue: 1, alpha: $0).cgColor }
        let stops: [CGFloat] = [0, 0.3, 0.62, 1]
        guard let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: stops) else { return nil }
        let middle = CGPoint(x: n / 2, y: n / 2)
        ctx.drawRadialGradient(g, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: CGFloat(n / 2 - 1), options: [])
        return ctx.makeImage().flatMap { try? TextureResource.generate(from: $0, options: .init(semantic: .color)) }
    }

    // MARK: the courtyard

    /// The clock strikes when Pip is through the arch: the bells swing wide. The flags that rise there also wave.
    private func finish(_ things: MovingThings) {
        for kind in ["bell", "towerBell"] {
            things.motion(kind) { e, item, _, m in
                let strike = min(1, max(0, m.sinceFinish ?? 0))
                Self.turn(e, (0.12 + 0.4 * strike) * sin(2.6 * m.time + item["phase"] * 6))
            }
        }
        things.motion("finishFlag") { e, item, _, m in
            e.position.y -= Float(item["low"] * (1 - HazardPoses.ease((m.sinceFinish ?? 0) / 1.2)))
            Self.turn(e, 0.3 * sin(1.7 * m.time + Double(item.position.x)), "y")
        }
    }

    // MARK: the big moment

    private var slowLeft = 0.0, pace = 1.0

    /// Off the clock's kicker the ride runs at 62 % for one second, as in the browser version. Only the ride's clock is held
    /// back: its steps stay the same, so every ride still ends the same way. Not on frozen test rides.
    private func slowDown(_ ride: Ride3DRenderer) {
        guard let c = ride.controller, c.phase == .riding, c.freezeAt == nil else { return }
        let dt = ride.frameDt
        slowLeft = max(0, slowLeft - dt)
        pace += ((slowLeft > 0 ? 0.62 : 1) - pace) * min(1, dt * 8)
        if pace < 0.995 { c.acc -= dt * (1 - pace) } else { pace = 1 }
    }

    // MARK: the spiral

    private var bend = 0.0

    /// How sharply the track turns in the next 25 m: −1…1, + = right. 1 all the way round the clock tower.
    static func bend(_ course: CourseV2, at d: Double) -> Double {
        let to = min(course.data.courseEnd - 1, d + 25)
        return max(-1, min(1, (course.heading(to) - course.heading(min(to, d))) / 0.59))
    }

    /// The camera (Ride3D+Camera) aims at Pip. In a bend it goes 1.5 m outwards and turns up to 13° further in, so that the
    /// clock hands come into view earlier. Both together leave Pip about where he was on the screen.
    private func lookRound(_ frame: RideFrame, _ ride: Ride3DRenderer) {
        bend += (Self.bend(ride.v2, at: frame.d) - bend) * min(1, ride.frameDt * 3)
        guard abs(bend) > 0.001 else { return }
        let h = ride.v2.heading(max(0, frame.d - ride.camBack)), out = -1.5 * bend
        ride.camera.position += SIMD3<Float>(Float(out * cos(h)), 0, Float(out * sin(h)))
        ride.camera.orientation = simd_quatf(angle: Float(-0.235 * bend), axis: [0, 1, 0]) * ride.camera.orientation
    }
}
