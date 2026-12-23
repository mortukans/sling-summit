// CourseV2.swift
// Sling Summit — the formatVersion 2 course file and its ground queries.
// Owner: agent 2 on build-a, agent 10 on build-b (docs/OWNERS.md)

import Foundation

// MARK: - Course file

struct CourseV2Data: Decodable {
    struct Centreline: Decodable {
        let res: Double
        let count: Int
        let X: [Double], Z: [Double], y: [Double], heading: [Double], bank: [Double]
        let halfWidth: [Double], flatHalfWidth: [Double], wallHeight: [Double]
        let section: [String]
        let line: [Double]
        let lowLine: [Double]?
    }
    struct Platform: Decodable, Hashable {
        let id: String, kind: String
        let d0: Double, d1: Double, x0: Double, x1: Double, y0: Double, y1: Double
        let pushX: Double?
        func top(_ d: Double) -> Double { y0 + (y1 - y0) * (d - d0) / (d1 - d0) }
    }
    struct Surf: Decodable {
        let id: String, type: String
        let from: Double, to: Double, x0: Double, x1: Double
    }
    struct Object: Decodable, Identifiable {
        let id: String, type: String
        let tint: String?
        let d: Double, x: Double, y: Double
        let x0: Double?, x1: Double?
        let exitSpeed: Double?, angle: Double?, lipHeight: Double?, rampLength: Double?, width: Double?
        let style: String?
        // wheel: hub (course distance, height), radius, start angle, spin w0 → w1 over `ramp` s, release angles
        let cd: Double?, cy: Double?, R: Double?, a0: Double?, w0: Double?, w1: Double?, ramp: Double?
        let aMin: Double?, aBot: Double?, aMax: Double?
        /// Kickers: the platform they stand on. (Geysers have a number in `on`; HazardSpot reads that.)
        let on: Name?
        /// A field that holds a text in some kinds of objects and a number in others.
        struct Name: Decodable {
            let text: String?
            init(from decoder: Decoder) throws { text = try? decoder.singleValueContainer().decode(String.self) }
        }
    }
    struct Zone: Decodable { let id: String, name: String, teaches: String?, d0: Double, d1: Double }
    struct LevelStretch: Decodable { let id: String, name: String, finish: Double, targetTier: Int }
    struct Scenery: Decodable { let asset: String, pos: [Double], yaw: Double, scale: Double, d: Double }

    let formatVersion: Int
    let id: String, name: String, theme: String
    let length: Double, courseEnd: Double
    let marks: [String: Double]
    let zones: [Zone]
    let centreline: Centreline
    let platforms: [Platform]
    let surfaces: [Surf]
    let objects: [Object]
    let levels: [LevelStretch]
    /// Loose props. Missing on maps whose props are all baked into the chunks (boiling, stormridge).
    let scenery: [Scenery]?
    /// Levels 6–8: moving hazards, geysers, sliding platforms, wind and traps for HardRide. nil when the course has none.
    let hard: HardCourse?
    /// The same hazards and geysers, with the fields for drawing and warnings.
    let hazards: [HazardSpot]

    private enum Key: String, CodingKey {
        case formatVersion, id, name, theme, length, courseEnd, marks, zones, centreline, platforms, surfaces, objects, levels, scenery
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        formatVersion = try c.decode(Int.self, forKey: .formatVersion)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        theme = try c.decode(String.self, forKey: .theme)
        length = try c.decode(Double.self, forKey: .length)
        courseEnd = try c.decode(Double.self, forKey: .courseEnd)
        marks = try c.decode([String: Double].self, forKey: .marks)
        zones = try c.decode([Zone].self, forKey: .zones)
        centreline = try c.decode(Centreline.self, forKey: .centreline)
        platforms = try c.decode([Platform].self, forKey: .platforms)
        surfaces = try c.decode([Surf].self, forKey: .surfaces)
        objects = try c.decode([Object].self, forKey: .objects)
        levels = try c.decode([LevelStretch].self, forKey: .levels)
        scenery = try c.decodeIfPresent([Scenery].self, forKey: .scenery)
        let h = try HardCourse(from: decoder)
        let empty = h.timed.isEmpty && h.geysers.isEmpty && h.movers.isEmpty && h.gusts.isEmpty && h.traps.isEmpty
        hard = empty ? nil : h
        hazards = empty ? [] : try HazardList(from: decoder).spots
    }
}

final class CourseV2 {
    let data: CourseV2Data
    let res: Double
    let length: Double
    let objects: [CourseV2Data.Object]      // stable-sorted by d (as Python's sorted)
    private let od: [Double]
    var platforms: [CourseV2Data.Platform] { data.platforms }
    private var c: CourseV2Data.Centreline { data.centreline }
    /// Great Wheels (Timber) and the oncoming trains' meeting points (Express, marks meetA / meetB).
    let wheels: [GreatWheel]
    let trainMeets: (a: Double, b: Double)?
    /// The golden flakes in course order: index 0–3 = bit 0–3 of MapSave.flakes and the index of GameEvent.flake.
    let flakeIds: [String]

    init(data: CourseV2Data) {
        self.data = data
        res = data.centreline.res
        length = data.length
        objects = data.objects.enumerated().sorted { a, b in a.element.d != b.element.d ? a.element.d < b.element.d : a.offset < b.offset }.map(\.element)
        od = objects.map(\.d)
        wheels = objects.compactMap(GreatWheel.init)
        flakeIds = objects.filter { $0.type == "goldenFlake" }.map(\.id)
        if let a = data.marks["meetA"], let b = data.marks["meetB"] { trainMeets = (a, b) } else { trainMeets = nil }
    }

    /// Where this course's art lives under Art3D (`<dir>/map/<chunkPrefix>NN.usdz`, `<dir>/assets`, `<dir>/objects`).
    var artDir = "summit"
    var chunkPrefix = "frostfield_summit_chunk_"
    /// Sky texture of its own (`<dir>/tex_<dir>_sky.png`), if the map ships one.
    var customSky: String? = nil
    // ground ------------------------------------------------------------------------------
    func interp(_ arr: [Double], _ d: Double) -> Double {
        let f = max(0.0, min(d / res, Double(arr.count) - 1.000001))
        let i = Int(f)
        return arr[i] + (arr[i + 1] - arr[i]) * (f - Double(i))
    }
    func baseY(_ d: Double) -> Double { interp(c.y, d) }
    func halfWidth(_ d: Double) -> Double { interp(c.halfWidth, d) }
    func flatHalfWidth(_ d: Double) -> Double { interp(c.flatHalfWidth, d) }
    func heading(_ d: Double) -> Double { interp(c.heading, d) }
    func bank(_ d: Double) -> Double { interp(c.bank, d) }
    func centre(_ d: Double) -> (x: Double, z: Double) { (interp(c.X, d), interp(c.Z, d)) }
    func racingLine(_ d: Double) -> Double {
        let i = min(c.line.count - 1, max(0, Int((d / res).rounded(.toNearestOrEven))))
        return c.line[i]
    }
    func section(_ d: Double) -> String { c.section[min(c.section.count - 1, max(0, Int(d / res)))] }

    /// Highest platform covering (d, x) whose top is not above `below` (nil = any).
    /// `moved`: how far the sliding platforms are sideways now (HardRide.offsets). It belongs to the ride, never to the
    /// course: this object is shared by all rides. The platform that comes back has its x0 and x1 from the course file.
    func platformAt(_ d: Double, _ x: Double, below: Double? = nil, moved: [String: Double] = [:]) -> (top: Double, p: CourseV2Data.Platform)? {
        var best: (Double, CourseV2Data.Platform)? = nil
        for p in data.platforms where p.d0 <= d && d <= p.d1 {
            let o = moved.isEmpty ? 0 : moved[p.id] ?? 0
            guard p.x0 + o <= x && x <= p.x1 + o else { continue }
            let top = p.top(d)
            if let below, top > below { continue }
            if best == nil || top > best!.0 { best = (top, p) }
        }
        return best.map { (top: $0.0, p: $0.1) }
    }

    func ground(_ d: Double, _ x: Double, below: Double? = nil, moved: [String: Double] = [:]) -> (y: Double, p: CourseV2Data.Platform?) {
        let b = baseY(d)
        if let p = platformAt(d, x, below: below, moved: moved), p.top >= b { return (p.top, p.p) }
        return (b, nil)
    }

    func wallPlatform(_ d: Double, _ x: Double, _ h: Double, moved: [String: Double] = [:]) -> CourseV2Data.Platform? {
        if let p = platformAt(d, x, moved: moved), p.top > h + TrackV2.stepUp { return p.p }
        return nil
    }

    func wallLift(_ d: Double, _ x: Double) -> Double {
        let f = interp(c.flatHalfWidth, d), h = interp(c.halfWidth, d), w = interp(c.wallHeight, d)
        if w <= 0 || abs(x) <= f || h <= f { return 0 }
        let u = min(1.0, (abs(x) - f) / (h - f))
        return w * u * u
    }
    /// Wall slope dy/d|x| at x (for rolling Pip on the halfpipe walls).
    func wallAngle(_ d: Double, _ x: Double) -> Double {
        let f = interp(c.flatHalfWidth, d), h = interp(c.halfWidth, d), w = interp(c.wallHeight, d)
        if w <= 0 || abs(x) <= f || h <= f { return 0 }
        let u = min(1.0, (abs(x) - f) / (h - f))
        return atan(2 * w * u / (h - f)) * (x < 0 ? -1 : 1)
    }

    func vis(_ d: Double, _ x: Double) -> Double { wallLift(d, x) - x * tan(bank(d)) }

    func surface(_ d: Double, _ x: Double) -> String {
        for s in data.surfaces where s.from <= d && d <= s.to && s.x0 <= x && x <= s.x1 { return s.type }
        return "snow"
    }

    func objects(between d0: Double, _ d1: Double) -> ArraySlice<CourseV2Data.Object> {
        var lo = 0, hi = od.count
        while lo < hi { let m = (lo + hi) / 2; if od[m] < d0 { lo = m + 1 } else { hi = m } }   // bisect_left
        var a = lo, b = od.count
        while a < b { let m = (a + b) / 2; if od[m] <= d1 { a = m + 1 } else { b = m } }        // bisect_right
        return objects[lo..<max(lo, a)]
    }

    /// How far the ramp of a kicker lifts whoever slides over it at (d, x), and how steep it is there. Only for the picture:
    /// the ride itself takes off at the lip. `moved`: metres sideways of the sliding platforms.
    func rampLift(_ d: Double, _ x: Double, y: Double, moved: [String: Double] = [:]) -> (up: Double, slope: Double) {
        for o in objects(between: d, d + 6) where o.type == "kicker" && o.style != "skijump" {
            let long = o.rampLength ?? 4, high = o.lipHeight ?? 1, half = (o.width ?? 3) / 2
            let k = 1 - (o.d - d) / long, side = moved[o.on?.text ?? ""] ?? 0
            guard k > 0, k <= 1, abs(x - o.x - side) < half + 0.2, abs(y - o.y) < 1.8 else { continue }
            return (high * pow(k, 1.5), 1.5 * high / long * k.squareRoot())        // the curve of the ramp models
        }
        return (0, 0)
    }

    /// World position of (d, x) at height y. Downhill at heading 0 is −Z.
    func world(_ d: Double, _ x: Double, _ y: Double) -> SIMD3<Float> {
        let (cx, cz) = centre(d), h = heading(d)
        return SIMD3(Float(cx + x * cos(h)), Float(y), Float(cz + x * sin(h)))
    }
}
