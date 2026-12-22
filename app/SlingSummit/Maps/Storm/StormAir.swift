// StormAir.swift
// Sling Summit — level 8: the numbers behind the wind, the fog close to Pip and the cloud sea. No drawing, so tests can check it.
// Owner: agent 14 (docs/OWNERS.md)

import Foundation

enum StormAir {
    static func smooth(_ x: Double) -> Double { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }

    /// The wind the player sees around Pip, about −1.1…1.1, + = towards +x. It turns 1.1 s before a gust starts to push;
    /// inside a gust, the next one shows 0.35 s ahead. `breeze` is what blows where there is no gust.
    static func windAhead(_ gusts: [Gust], d: Double, speed: Double, breeze: Double) -> Double {
        let v = max(8, speed)
        let here = gusts.first { $0.d0 <= d && d <= $0.d1 }
        let next = gusts.first { $0.d0 > d && $0.d0 - d < v * (here == nil ? 1.1 : 0.35) }
        if let next { return next.push / 2.2 * 0.9 }
        return here.map { $0.push / 2.2 } ?? breeze
    }

    /// 0 = storm, 1 = the clear sky above it. Follows the sky pictures of looks.json, so it changes with them.
    static func clear(_ s: SkySample) -> Double {
        let a: Double = s.images.0 == "sky_clear.jpg" ? 1 : 0, b: Double = s.images.1 == "sky_clear.jpg" ? 1 : 0
        return smooth((a + (b - a) * Double(s.mix) - 0.3) / 0.4)
    }

    /// Fog per metre, blended between the keys as the browser version does. looks.json was made with fogEnd = 3 / density;
    /// blending fogEnd itself would let the cloud over the big jump disappear within one metre.
    static func density(_ keys: [SkyKey], _ d: Double) -> Double {
        guard let last = keys.last else { return 0 }
        let j = keys.firstIndex { $0.d > d } ?? keys.count
        guard j > 0, j < keys.count else { return 3 / Double(j == 0 ? keys[0].fogEnd : last.fogEnd) }
        let a = keys[j - 1], b = keys[j], t = (d - a.d) / max(0.01, b.d - a.d)
        return 3 / Double(a.fogEnd) * (1 - t) + 3 / Double(b.fogEnd) * t
    }

    /// How much of something `r` metres away has gone in the fog.
    static func fog(_ r: Double, density k: Double) -> Double { 1 - exp(-pow(max(0, r * k), 1.35)) }

    /// RideAtmosphere's fog begins 80 m away. In the whiteout and inside the cloud that is too far: these shells fill the gap.
    /// The first one lies behind Pip, who is up to 13 m from the camera in the air.
    static let shellRadii: [Double] = [17, 25, 36, 49, 64]
    /// Opacity of each shell, so that together they give `fog`. All 0 in normal storm air.
    static func shells(density k: Double) -> [Double] {
        let on = smooth((k - 0.0125) / 0.0075)
        var soFar = 0.0
        return shellRadii.indices.map { i in
            let next = i + 1 < shellRadii.count ? shellRadii[i + 1] : 80
            let want = max(soFar, on * min(0.97, fog((shellRadii[i] + next) / 2, density: k)))
            defer { soFar = want }
            return (want - soFar) / (1 - soFar)
        }
    }

    /// The cloud sea appears while Pip is inside the cloud and goes after the landing deck. 0…1.
    static func cloudSea(_ d: Double, lip: Double, end: Double) -> Double {
        smooth((d - lip - 5) / 8) * (1 - smooth((d - end - 1) / 35))
    }

    /// Lightning strikes this long before Pip's predicted arrival (as the bolt in MovingThings+Kinds.swift).
    static let strikeLead = 0.13

    /// "sunshine": Pip flies past 2,255 m. Not when the rescue rope sets him down behind it.
    static let sunshineAt = 2255.0
    static func reachesSunshine(from d0: Double, to d: Double, inAir: Bool) -> Bool {
        inAir && d0 < sunshineAt && d >= sunshineAt && d < sunshineAt + 30
    }
}
