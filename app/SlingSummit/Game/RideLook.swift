// RideLook.swift
// Sling Summit — light, fog and sky data along a map (`Art3D/looks.json`, lamps, indoor zones).
// Owner: agent 11 (docs/OWNERS.md)

import RealityKit
import UIKit

// MARK: - Look data

/// One key of `looks.json`. `sun` and `ambient` are relative: 3.3 / 0.6 is Frostfield Summit's calibrated light.
struct LookKey: Decodable {
    let d: Double
    let backdrops: [String]
    let mix: Float
    let sun: Float
    let sunColor: String
    let ambient: Float
    let ambientColor: String
    let fog: String
    let from: [Float]
}

/// The look at one point of a ride. Colours are linear RGB.
struct LookSample {
    var backdrops: (String, String)
    var mix: Float
    var sun: SIMD3<Float>          // sun colour × relative strength
    var ambient: SIMD3<Float>      // ambient colour × relative strength
    var fog: SIMD3<Float>
    var from: SIMD3<Float>         // where the sun sits, track frame: +X right, +Y up, +Z behind
    var indoor: Float = 0          // 0 outside … 1 deep in a tunnel / hollow (MAPS step 2)
    var cave: Float = 0            // Aurora's crystal cave: Pip gets a stronger follow light
    var night: Float { (backdrops.0 == "aurora" ? 1 - mix : 0) + (backdrops.1 == "aurora" ? mix : 0) }
    /// The ambient light as a colour (peak 1, for the light map) and a strength (for its exponent).
    var ambientTint: SIMD3<Float> { ambient / ambientPeak }
    var ambientPeak: Float { max(ambient.x, ambient.y, ambient.z, 0.0001) }
}

struct RideLook {
    let dir: String
    let keys: [LookKey]
    let lamps: [Lamp]
    private let indoor: [(d0: Double, d1: Double, drop: Float)]
    private let cave: ClosedRange<Double>?

    struct Lamp: Decodable {
        let d: Double, p: [Float]
        let r: Float?, color: [Float]?
    }

    /// Calibration: the relative look → RealityKit units. A relative sun of 3.3 is 2600 lux; a relative ambient
    /// of 0.6 is the image-based light at exponent 0. Measured on the CI simulator: lit snow renders as
    /// tonemap(albedo × (ambient + lux × N·L / 2000)), with RealityKit's filmic tone map.
    static let luxPerSun: Float = 2600 / 3.3
    static let ambientExponent: Float = 0

    /// Per-sky trims (linear RGB) on top of the relative keys, solved so each level's sunlit and shaded track
    /// land on the target pixels of TASKS fix 1 through that tone map. A key's trim blends with its backdrop mix.
    private static let sunTrim: [String: SIMD3<Float>] = [
        "summit": [1.00, 1.17, 1.70], "harbor": [1.05, 1.25, 1.43], "timber": [1.74, 1.32, 0.55], "aurora": [2.29, 1.78, 0.85],
    ]
    private static let ambientTrim: [String: SIMD3<Float>] = [
        "summit": [0.79, 0.77, 0.87], "harbor": [0.68, 0.71, 0.69], "timber": [0.77, 0.74, 0.92], "aurora": [1.50, 1.17, 0.78],
    ]

    /// One fixed look for maps that do not change along the ride.
    private static let fixed: [String: LookKey] = [
        "summit": .init(d: 0, backdrops: ["summit", "summit"], mix: 0, sun: 3.3, sunColor: "#FFF0DC", ambient: 0.6,
                        ambientColor: "#BFD8FF", fog: "#CFE3F6", from: [-5, 8, 6]),
        "harbor": .init(d: 0, backdrops: ["harbor", "harbor"], mix: 0, sun: 3.3, sunColor: "#FFE8C8", ambient: 0.6,
                        ambientColor: "#E2F2FF", fog: "#D6E8EE", from: [6, 7, 6]),
    ]

    /// Indoor stretches (MAPS step 2): ambient and sun drop by `drop`, the nearest lamps come on.
    private static let indoorZones: [String: [(Double, Double, Float)]] = [
        "express": [(170, 320, 0.72), (790, 854, 0.40), (1543, 1631, 0.72)],
        "timber": [(169, 265, 0.35)],
    ]
    private static let caves: [String: ClosedRange<Double>] = ["aurora": 96...238]

    /// `still`: hold the map's first look the whole ride (Free Ride borrows a map's sky, not its course).
    init(dir: String, still: Bool = false) {
        self.dir = dir
        let all = Self.json([String: [LookKey]].self, "looks", in: "Art3D")
        let k = all?[dir] ?? [Self.fixed[dir] ?? Self.fixed["summit"]!]
        keys = still ? Array(k.prefix(1)) : k
        lamps = still ? [] : Self.json([Lamp].self, "\(dir)_lamps", in: "Art3D/\(dir)") ?? []
        indoor = still ? [] : (Self.indoorZones[dir] ?? []).map { (d0: $0.0, d1: $0.1, drop: $0.2) }
        cave = still ? nil : Self.caves[dir]
    }

    /// Free Ride and the older courses: the look of the map that shares their world.
    init(world: Int) { self.init(dir: world == 2 ? "timber" : world == 3 ? "aurora" : "summit", still: true) }

    /// All backdrops this ride can show.
    var backdropNames: [String] { Array(Set(keys.flatMap(\.backdrops))).sorted() }

    /// The two neighbouring keys blended at `d` (designer's `lookBlend`). When the backdrop pair changes
    /// between two keys, the first key's pair and mix hold until the next key.
    func at(_ d: Double) -> LookSample {
        let i = max(0, (keys.firstIndex { $0.d > d } ?? keys.count) - 1), j = min(keys.count - 1, i + 1)
        let a = keys[i], b = keys[j]
        let t = Float(min(1, max(0, (d - a.d) / max(1, b.d - a.d))))
        func lerp(_ x: SIMD3<Float>, _ y: SIMD3<Float>) -> SIMD3<Float> { x + (y - x) * t }
        let pair = (a.backdrops.first ?? dir, a.backdrops.last ?? dir)
        let mix = a.backdrops == b.backdrops ? a.mix + (b.mix - a.mix) * t : a.mix
        var s = LookSample(
            backdrops: pair, mix: mix,
            sun: lerp(Self.linear(a.sunColor) * a.sun, Self.linear(b.sunColor) * b.sun) / 3.3,
            ambient: lerp(Self.linear(a.ambientColor) * a.ambient, Self.linear(b.ambientColor) * b.ambient) / 0.6,
            fog: lerp(Self.linear(a.fog), Self.linear(b.fog)),
            from: lerp(Self.vec(a.from), Self.vec(b.from)))
        let one = SIMD3<Float>(repeating: 1)
        s.sun *= (Self.sunTrim[pair.0] ?? one) * (1 - mix) + (Self.sunTrim[pair.1] ?? one) * mix
        s.ambient *= (Self.ambientTrim[pair.0] ?? one) * (1 - mix) + (Self.ambientTrim[pair.1] ?? one) * mix
        // soft 8 m edges so tunnel mouths fade instead of switching
        for z in indoor where d > z.d0 - 8 && d < z.d1 + 8 {
            s.indoor = max(s.indoor, Float(min(1, (d - z.d0 + 8) / 16, (z.d1 + 8 - d) / 16)) * z.drop)
        }
        if let c = cave, d > c.lowerBound - 8, d < c.upperBound + 8 {
            s.cave = Float(min(1, (d - c.lowerBound + 8) / 16, (c.upperBound + 8 - d) / 16))
        }
        return s
    }

    // MARK: helpers

    private static func json<T: Decodable>(_ type: T.Type, _ name: String, in dir: String) -> T? {
        guard let u = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: dir),
              let d = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(type, from: d)
    }

    private static func vec(_ a: [Float]) -> SIMD3<Float> { a.count == 3 ? [a[0], a[1], a[2]] : [-5, 8, 6] }

    /// "#RRGGBB" → linear RGB.
    static func linear(_ hex: String) -> SIMD3<Float> {
        let v = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0xFFFFFF
        return [toLinear(Float(v >> 16 & 255) / 255), toLinear(Float(v >> 8 & 255) / 255), toLinear(Float(v & 255) / 255)]
    }
    static func toLinear(_ c: Float) -> Float { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    static func toSRGB(_ c: Float) -> Float { let x = max(0, min(1, c)); return x <= 0.0031308 ? x * 12.92 : 1.055 * pow(x, 1 / 2.4) - 0.055 }
    static func color(_ lin: SIMD3<Float>, alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat(toSRGB(lin.x)), green: CGFloat(toSRGB(lin.y)), blue: CGFloat(toSRGB(lin.z)), alpha: alpha)
    }
}
