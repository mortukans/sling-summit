// BoilingExtras.swift
// Sling Summit — Boiling Point (level 7): what only this map has. The eruption (BoilingEruption.swift), steam and bubbles
// (BoilingSteam.swift), snow spray, tracks and the marks of the three routes (BoilingSnow.swift).
// Vents, plumes, falling rocks, small geysers and mud bubbles are MovingThings' own; volcano, smoke column and ash are
// RideWeather's; the light that follows Pip in the Lava Tube is RideAtmosphere's.
// Owner: agent 13 (docs/OWNERS.md)

import RealityKit
import UIKit

@MainActor
final class BoilingExtras: MapExtras {
    private var eruption: BoilingEruption?
    private var steam: BoilingSteam?
    private var snow: BoilingSnow?
    private var erupted = false, posted = false

    func load(in ride: Ride3DRenderer) {
        guard let things = ride.mechanics?.things else { return }
        let steam = BoilingSteam(ride: ride, things: things)
        let snow = BoilingSnow(ride: ride, things: things)
        let eruption = BoilingEruption(ride: ride)
        self.steam = steam
        self.snow = snow
        self.eruption = eruption

        // An invisible thing that is always near: its motion runs in every drawn frame, also in frozen test rides, where
        // `update(_:in:)` is never called. Added last, so that everything else already stands in its place.
        things.range["boilingFrame"] = (behind: 1e9, ahead: 1e9)
        things.model("boilingFrame") { _ in Entity() }
        things.motion("boilingFrame") { [weak self, weak ride] _, _, _, m in
            guard let self, let ride else { return }
            self.draw(m, in: ride)
        }
        things.add(.init(key: "boilingFrame", kind: "boilingFrame", model: nil, position: .zero))
    }

    private func draw(_ m: MovingThings.Moment, in ride: Ride3DRenderer) {
        if !erupted, Self.erupts(at: m.d, y: m.y, course: ride.v2) { erupted = true }
        steam?.draw(m)
        snow?.draw(m)
        eruption?.draw(m, erupted: erupted)
    }

    /// Only a real ride gets here. A test ride that starts further down doesn't play the sound of the big moment.
    func update(_ frame: RideFrame, in ride: Ride3DRenderer) {
        guard erupted, !posted else { return }
        posted = true
        if frame.d < Self.eruptsAt + 60 { GameEvents.shared.post(.bigMoment("eruption")) }
    }

    func unload() {
        eruption?.remove()
        snow?.remove()
        eruption = nil
        snow = nil
        steam = nil
    }

    // MARK: the moment

    /// `volcano.erupts` in looks.json: Pip is in the middle of his flight over the crater (2,065–2,127 m).
    static let eruptsAt = 2099.0

    /// The volcano waits while Pip falls into the crater. If the rope pulls him out, it erupts on the way up.
    static func erupts(at d: Double, y: Double, course: CourseV2) -> Bool { d > eruptsAt && !isFalling(d, y: y, course: course) }

    /// More than 5 m below the straight line from edge to edge of a snow trap.
    static func isFalling(_ d: Double, y: Double, course: CourseV2) -> Bool {
        guard let t = course.data.hard?.traps.first(where: { $0.d0 < d && d < $0.d1 }) else { return false }
        let a = course.baseY(t.d0), b = course.baseY(t.d1)
        return y < a + (b - a) * (d - t.d0) / (t.d1 - t.d0) - 5
    }

    // MARK: helpers of the four files

    static let objects = "boiling/objects"

    static func smooth(_ x: Double) -> Double { HazardPoses.ease(x) }
    /// 0…1, the part of `x` behind the point.
    static func part(_ x: Double) -> Double { x - x.rounded(.down) }

    /// How bright white things are at `d`: daylight = white, dim and red below the erupting volcano. Linear RGB.
    static func light(_ ride: Ride3DRenderer, _ d: Double) -> SIMD3<Float> {
        guard let s = ride.atmosphere?.look.at(d) else { return [1, 1, 1] }
        let sum: SIMD3<Float> = s.ambient * 0.79 + s.sun * 0.36
        return simd_min(sum, SIMD3<Float>(repeating: 1))
    }

    /// The map's soft cloud picture.
    static var puff: TextureResource? { Art3D.shared.texture("boiling/textures", "puff") }

    /// White with `alpha(across, along)` as opacity, both 0…1.
    static func alphaTexture(_ w: Int, _ h: Int, _ alpha: (Double, Double) -> Double) -> TextureResource? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { return nil }
        let px = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let a = alpha((Double(x) + 0.5) / Double(w), (Double(h - 1 - y) + 0.5) / Double(h))     // first row = top = 1
                let v = UInt8(min(255, max(0, a * 255)))
                for k in 0..<4 { px[(y * w + x) * 4 + k] = v }
            }
        }
        return ctx.makeImage().flatMap { try? TextureResource.generate(from: $0, options: .init(semantic: .color)) }
    }
}
