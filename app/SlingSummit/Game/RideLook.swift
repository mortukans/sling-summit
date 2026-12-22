// RideLook.swift
// Sling Summit — light, fog and sky data along a map. Levels 1–5: `Art3D/looks.json` and `<dir>_lamps.json`;
// levels 6 and up bring their own `looks.json` and `lamps.json` in the map folder (drawn by RideWeather.swift).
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

/// One key of a map's own `<dir>/looks.json` (levels 6 and up). `sun` and `ambient`: 1 = Frostfield's daylight;
/// `sunDir` points towards the light in world space.
struct SkyKey: Decodable {
    let d: Double
    let skyImage: String?
    let skyTop: String, skyHorizon: String, fog: String
    let fogStart: Float, fogEnd: Float
    let sun: Float, sunColor: String, sunDir: [Float]
    let ambient: Float, ambientSky: String
    let exposure: Float?
    let extra: [String: Float]?         // cloud, smoke, ash, snowfall, clouds, shafts, rainbow

    var look: LookKey {
        let e = exposure ?? 1
        return LookKey(d: d, backdrops: [], mix: 0, sun: sun * 3.3 * e, sunColor: sunColor, ambient: ambient * 0.6 * e,
                       ambientColor: ambientSky, fog: fog, from: sunDir)
    }
}

/// `<dir>/looks.json` as a whole.
struct MapLooks: Decodable {
    struct RefY: Decodable { let step: Double; let y: [Double] }
    struct Volcano: Decodable { let bearing: Double; let distance: Double; let scale: [Double]; let erupts: Double }
    let keys: [SkyKey]
    let refY: RefY?                     // clockwork: the height its cloud sea is measured from
    let volcano: Volcano?               // boiling: the backdrop volcano
}

/// The sky at one point of a ride on a map with its own `looks.json`. Colours are linear RGB.
struct SkySample {
    var images: (String?, String?)      // textures/<name>; nil = gradient from `top` to `horizon`
    var mix: Float                      // 0 = first image … 1 = second
    var top: SIMD3<Float>, horizon: SIMD3<Float>, fog: SIMD3<Float>
    var fogStart: Float, fogEnd: Float
    var extra: [String: Float]
}

/// One lamp of `<dir>/lamps.json`. Clockwork says `range`, the others `radius`.
struct MapLamp: Decodable {
    let d: Double, pos: [Float], color: String, intensity: Float
    let range: Float?, radius: Float?
    var reach: Float { range ?? radius ?? 10 }

    /// The file is a plain list (boiling) or `{"lamps": […]}` (clockwork, stormridge).
    struct File: Decodable {
        let lamps: [MapLamp]
        private enum Keys: String, CodingKey { case lamps }
        init(from decoder: Decoder) throws {
            if let list = try? decoder.singleValueContainer().decode([MapLamp].self) { lamps = list; return }
            lamps = try decoder.container(keyedBy: Keys.self).decode([MapLamp].self, forKey: .lamps)
        }
    }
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
    var cave: Float = 0            // Aurora's crystal cave, Boiling's Lava Tube: Pip gets a stronger follow light
    var fogStart: Float? = nil     // only maps with their own looks.json: no fog up to here …
    var fogEnd: Float? = nil       // … and nothing but fog from here (metres from the camera)
    var curvedFog = false          // Storm Ridge: thick near the camera, as in the original, not a straight line
    var night: Float { (backdrops.0 == "aurora" ? 1 - mix : 0) + (backdrops.1 == "aurora" ? mix : 0) }
    /// The ambient light as a colour (peak 1, for the light map) and a strength (for its exponent).
    var ambientTint: SIMD3<Float> { ambient / ambientPeak }
    var ambientPeak: Float { max(ambient.x, ambient.y, ambient.z, 0.0001) }

    /// How opaque each fog shell must be (same order as `radii`) so that all of them together give this map's
    /// fogStart … fogEnd. nil = the map has no fog distances of its own.
    func shellOpacity(_ radii: [Float]) -> [Float]? {
        guard let a = fogStart, let b = fogEnd else { return nil }
        func fog(_ r: Float) -> Float { curvedFog ? 1 - exp(-pow(3 * r / b, 1.35)) : min(1, max(0, (r - a) / max(1, b - a))) }
        let order = radii.indices.sorted { radii[$0] < radii[$1] }
        var out = [Float](repeating: 0, count: radii.count), soFar: Float = 0
        for (n, i) in order.enumerated() {
            // each shell stands for everything up to the next one; the last one for the far view
            let next = n + 1 < order.count ? radii[order[n + 1]] : max(radii[i] * 1.2, min(b, 600))
            let want = max(soFar, min(0.985, fog((radii[i] + next) / 2)))
            out[i] = (want - soFar) / (1 - soFar)
            soFar = want
        }
        return out
    }
}

struct RideLook {
    let dir: String
    let keys: [LookKey]
    let lamps: [Lamp]
    /// Levels 6 and up: the map's own looks.json and lamps.json. nil / empty on the other maps.
    let own: MapLooks?
    let mapLamps: [MapLamp]
    private let course: CourseV2?       // turns the world-fixed sun of `own` into the track frame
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
        // Frostfield's brightness, the designer's hue. Not measured yet: compare with the previews
        "clockwork": [1.17, 1.17, 1.17], "boiling": [1.17, 1.17, 1.17], "stormridge": [1.17, 1.17, 1.17],
    ]
    private static let ambientTrim: [String: SIMD3<Float>] = [
        "summit": [0.79, 0.77, 0.87], "harbor": [0.68, 0.71, 0.69], "timber": [0.77, 0.74, 0.92], "aurora": [1.50, 1.17, 0.78],
        "clockwork": [0.78, 0.78, 0.78], "boiling": [0.78, 0.78, 0.78], "stormridge": [0.78, 0.78, 0.78],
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
    private static let caves: [String: ClosedRange<Double>] = ["aurora": 96...238, "boiling": 1439...1691]

    /// `still`: hold the map's first look the whole ride (Free Ride borrows a map's sky, not its course).
    init(dir: String, still: Bool = false) {
        self.dir = dir
        let own = Self.json(MapLooks.self, "looks", in: "Art3D/\(dir)").flatMap { $0.keys.isEmpty ? nil : $0 }
        self.own = own
        mapLamps = own == nil || still ? [] : Self.json(MapLamp.File.self, "lamps", in: "Art3D/\(dir)")?.lamps.filter { $0.pos.count == 3 } ?? []
        course = own == nil || still ? nil : CourseV2.maps.first { $0.dir == dir }.flatMap { CourseV2.forLevel($0.levelId) }
        let k: [LookKey]
        if let own {
            k = own.keys.map(\.look)
        } else {
            let all = Self.json([String: [LookKey]].self, "looks", in: "Art3D")
            k = all?[dir] ?? [Self.fixed[dir] ?? Self.fixed["summit"]!]
        }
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
        if own != nil {
            let sky = skyAt(d)
            s.fogStart = sky?.fogStart
            s.fogEnd = sky?.fogEnd
            s.curvedFog = dir == "stormridge"
            // `from` is in the track frame, these maps' sun stands still in the world
            if let h = course?.heading(max(0, d)) { s.from = simd_quatf(angle: Float(h), axis: [0, 1, 0]).act(s.from) }
        }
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

    /// Sky, fog distances and weather at `d`, blended between the neighbouring keys. nil on maps without their own looks.
    func skyAt(_ d: Double) -> SkySample? {
        guard let k = own?.keys, !k.isEmpty else { return nil }
        let i = max(0, (k.firstIndex { $0.d > d } ?? k.count) - 1), j = min(k.count - 1, i + 1)
        let a = k[i], b = k[j]
        let t = Float(min(1, max(0, (d - a.d) / max(1, b.d - a.d))))
        func lerp(_ x: Float, _ y: Float) -> Float { x + (y - x) * t }
        func blend(_ x: String, _ y: String) -> SIMD3<Float> { let p = Self.linear(x); return p + (Self.linear(y) - p) * t }
        var extra: [String: Float] = [:]
        for name in Set((a.extra ?? [:]).keys).union((b.extra ?? [:]).keys) {
            extra[name] = lerp(a.extra?[name] ?? 0, b.extra?[name] ?? 0)
        }
        return SkySample(images: (a.skyImage, b.skyImage), mix: a.skyImage == b.skyImage ? 0 : t,
                         top: blend(a.skyTop, b.skyTop), horizon: blend(a.skyHorizon, b.skyHorizon), fog: blend(a.fog, b.fog),
                         fogStart: lerp(a.fogStart, b.fogStart), fogEnd: dir == "stormridge" ? 1 / lerp(1 / a.fogEnd, 1 / b.fogEnd) : lerp(a.fogEnd, b.fogEnd), extra: extra)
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
