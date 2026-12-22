// StormWind.swift
// Sling Summit — level 8: wind you can see before it pushes. Long snow streaks around Pip and snow torn off the ground and
// the ridge edges, always in the direction of the wind. They turn about a second before a gust starts (StormAir.windAhead).
// The flags beside the track (MovingThings+Kinds.swift) show the wind of their own place, further ahead.
// Owner: agent 14 (docs/OWNERS.md)

import RealityKit
import UIKit

@MainActor
final class StormWind {
    private struct Blow { let e: Entity; var rate: Float = 0; var wind: Double = 9; var width: Float = 0 }

    private let course: CourseV2
    private let gusts: [Gust]
    private var streaks: Blow?
    private var drifts: [Blow] = []
    private var wind = 0.0
    /// Where the three pieces of drifting snow lie, metres ahead of Pip; each is 17 m long.
    private static let driftAhead = [9.0, 26, 43]

    init(course: CourseV2, root: Entity, calm: Bool) {
        self.course = course
        gusts = course.data.hard?.gusts ?? []
        guard !calm else { return }                     // Reduce Motion: the flags alone show the wind

        var s = Self.emitter(size: [30, 13, 26], life: 0.9, texture: Self.softTexture(flat: 0.05))
        s.mainEmitter.size = 1.15
        s.mainEmitter.sizeVariation = 0.4
        s.mainEmitter.opacityCurve = .gradualFadeInOut
        streaks = Self.add(s, to: root)
        let puff = Self.softTexture(flat: 1)
        for _ in Self.driftAhead {
            var p = Self.emitter(size: [3, 0.4, 17], life: 1, texture: puff)
            p.mainEmitter.size = 0.5
            p.mainEmitter.sizeVariation = 0.2
            p.mainEmitter.sizeMultiplierAtEndOfLifespan = 3
            p.mainEmitter.opacityCurve = .linearFadeOut
            drifts.append(Self.add(p, to: root))
        }
    }

    /// `storm`: 1 = in the storm, 0 = in the sun, where nothing blows.
    func update(_ m: MovingThings.Moment, storm: Double) {
        let target = StormAir.windAhead(gusts, d: m.d, speed: m.speed, breeze: m.wind(m.d))
        wind += (target - wind) * min(1, m.dt * 4.5)
        guard var s = streaks else { return }
        let force = min(1.1, abs(wind)), side: Double = wind < 0 ? -1 : 1
        let h = course.heading(m.d)
        let right = SIMD3<Float>(Float(cos(h)), 0, Float(sin(h))), ahead = SIMD3<Float>(Float(sin(h)), 0, Float(-cos(h)))

        // streaks: a box in front of the camera, moved against the wind so that they cross the picture
        s.e.position = m.camera + ahead * 17 - right * Float(wind * 5) - [0, 1.5, 0]
        s.e.orientation = simd_quatf(angle: Float(-h), axis: [0, 1, 0])
        blow(&s, rate: (30 + 150 * force) * storm, velocity: right * Float(wind * 15) - [0, 2.2, 0]) { p in
            p.mainEmitter.angle = Float(atan(-2.2 / (15 * side * max(0.1, force))))
            p.mainEmitter.color = .constant(.single(UIColor(white: 1, alpha: CGFloat(0.3 + 0.4 * force))))
        }
        streaks = s

        for i in drifts.indices {
            let d = m.d + Self.driftAhead[i], inTrap = course.data.hard?.traps.contains { $0.d0 <= d && d <= $0.d1 } ?? false
            let deck = course.platforms.first { $0.d0 <= d && d <= $0.d1 && $0.kind != "ramp" }
            var u = -side * course.halfWidth(d) * 0.5, width = course.halfWidth(d) * 1.4
            var y = course.baseY(d), slope = course.baseY(d + 0.5) - course.baseY(d - 0.5)
            if inTrap, let deck {                       // on a ridge or a bridge it comes over the edge
                u = (side > 0 ? deck.x0 : deck.x1) + 0.2 * side
                width = 0.8
                y = deck.top(d)
                slope = (deck.y1 - deck.y0) / (deck.d1 - deck.d0)
            }
            let e = drifts[i].e
            e.position = course.world(d, u, y + 0.4)
            e.orientation = simd_quatf(angle: Float(-course.heading(d)), axis: [0, 1, 0]) * simd_quatf(angle: Float(atan(slope)), axis: [1, 0, 0])
            let hd = course.heading(d), v = side * 7.5 * (0.5 + force)
            let velocity = SIMD3<Float>(Float(cos(hd) * v), 0.5, Float(sin(hd) * v))
            let rate = inTrap && deck == nil ? 0 : (6 + 42 * force) / 3 * storm
            blow(&drifts[i], rate: rate, velocity: velocity, width: Float(width)) { p in
                p.mainEmitter.color = .constant(.single(UIColor(white: 1, alpha: CGFloat(0.12 + 0.2 * force))))
            }
        }
    }

    /// Writes the emitter only when something has changed enough to be seen.
    private func blow(_ b: inout Blow, rate: Double, velocity: SIMD3<Float>, width: Float = 0, _ more: (inout ParticleEmitterComponent) -> Void) {
        b.e.isEnabled = rate > 0.5                      // hides the last streaks at once: none may follow Pip into the sun
        guard b.e.isEnabled else { return }
        let r = Float(rate)
        guard abs(b.rate - r) > 3 || abs(b.wind - wind) > 0.04 || abs(b.width - width) > 0.3,
              var p = b.e.components[ParticleEmitterComponent.self] else { return }
        b.rate = r; b.wind = wind; b.width = width
        p.mainEmitter.birthRate = r
        p.speed = simd_length(velocity)
        p.speedVariation = p.speed * 0.15
        p.emissionDirection = simd_normalize(velocity)
        if width > 0 { p.emitterShapeSize.x = width }
        more(&p)
        b.e.components.set(p)
    }

    // MARK: building blocks

    private static func add(_ p: ParticleEmitterComponent, to root: Entity) -> Blow {
        let e = Entity()
        e.components.set(p)
        root.addChild(e)
        return Blow(e: e)
    }

    private static func emitter(size: SIMD3<Float>, life: Double, texture: TextureResource?) -> ParticleEmitterComponent {
        var p = ParticleEmitterComponent()
        p.emitterShape = .box
        p.emitterShapeSize = size
        p.birthLocation = .volume
        p.birthDirection = .world
        p.mainEmitter.birthRate = 0
        p.mainEmitter.lifeSpan = life
        p.mainEmitter.lifeSpanVariation = life * 0.2
        if let texture { p.mainEmitter.image = texture }
        return p
    }

    /// A soft white dot; `flat` < 1 presses it into a horizontal streak.
    static func softTexture(flat: CGFloat) -> TextureResource? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let img = UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128), format: format).image { ctx in
            let colors = [UIColor(white: 1, alpha: 1).cgColor, UIColor(white: 1, alpha: 0.45).cgColor, UIColor(white: 1, alpha: 0).cgColor] as CFArray
            guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.5, 1]) else { return }
            ctx.cgContext.translateBy(x: 64, y: 64)
            ctx.cgContext.scaleBy(x: 1, y: flat)
            ctx.cgContext.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 63, options: [])
        }
        return img.cgImage.flatMap { try? TextureResource.generate(from: $0, options: .init(semantic: .color)) }
    }
}
