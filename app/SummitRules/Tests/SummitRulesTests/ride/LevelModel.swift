// LevelModel.swift
// Sling Summit — Codable model for levels/files/*.json (format version 1, see
// handoff levels/LEVEL-FORMAT.md) and `Course`, the runtime track the simulation
// and the renderer read. A `Course` is built from a `Level` or grown chunk by chunk
// by the Free Ride generator.

import Foundation
@testable import SummitRules

struct Level: Codable, Identifiable, Hashable {
    let formatVersion: Int
    let id: String              // "1-01"
    let world: Int
    let worldName: String
    let index: Int
    let name: String
    let teaches: String
    let length: Double
    let targetTier: Int
    let firstRunFinish: Bool
    let finishBonus: Int
    let trackHalfWidth: Double
    let theme: WorldTheme
    let profile: [ProfileSection]
    let surfaces: [Surface]
    let checkpoints: [Double]
    let objects: [TrackObject]
    let intendedSolution: String
    let hints: [String]
    let parSeconds: Int

    static func == (a: Level, b: Level) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    /// Position 1…30 across all worlds (finish bonus formula, chest after x-05 / x-10).
    var ordinal: Int { (world - 1) * 10 + index }
}

enum WorldTheme: String, Codable, CaseIterable {
    case frostfield, pinewood, aurora
    var world: Int { switch self { case .frostfield: 1; case .pinewood: 2; case .aurora: 3 } }
    var title: String { switch self { case .frostfield: "Frostfield Hills"; case .pinewood: "Pinewood Pass"; case .aurora: "Aurora Ridge" } }
    static func of(world: Int) -> WorldTheme { world == 2 ? .pinewood : world == 3 ? .aurora : .frostfield }
}

struct ProfileSection: Codable, Hashable {
    let length: Double
    let grade: Double           // drop per metre; negative = uphill
}

struct Surface: Codable, Hashable {
    enum Kind: String, Codable { case ice, deep }
    let id: String
    let type: Kind
    let from: Double
    let to: Double
    let x0: Double
    let x1: Double

    func contains(d: Double, x: Double) -> Bool { d >= from && d <= to && x >= x0 && x <= x1 }
}

struct TrackObject: Codable, Identifiable, Hashable {
    enum Kind: String, Codable {
        case coin, gem, goldenFlake, boostPad, crystalPad, ramp, tree, rock, snowman, log, roller
    }
    let id: String
    let type: Kind
    let d: Double
    var x: Double? = nil        // all except log
    var width: Double? = nil    // ramp
    var x0: Double? = nil       // log
    var x1: Double? = nil       // log
    var amplitude: Double? = nil // roller
    var period: Double? = nil   // roller

    var isObstacle: Bool { [.tree, .rock, .snowman, .log, .roller].contains(type) }
    var isPickup: Bool { [.coin, .gem, .goldenFlake].contains(type) }

    /// Centre x at time t (seconds since launch). Rollers move; everything else is still.
    func centreX(at t: Double) -> Double {
        guard type == .roller, let x, let a = amplitude, let p = period else { return x ?? 0 }
        return x + a * sin(2 * .pi * t / p)
    }

    /// True if a sled centred at `sledX` overlaps this obstacle at time t.
    func blocks(sledX: Double, t: Double, margin: Double = 0) -> Bool {
        switch type {
        case .tree, .rock, .snowman, .roller:
            let r = Obstacles.radius[type.rawValue] ?? 0.8
            return abs(sledX - centreX(at: t)) < r + Physics.sledHalfWidth + margin
        case .log:
            guard let x0, let x1 else { return false }
            return sledX > x0 - Physics.sledHalfWidth - margin && sledX < x1 + Physics.sledHalfWidth + margin
        default:
            return false
        }
    }
}

extension Level {
    static func load(id: String, bundle: Bundle = .main) throws -> Level {
        let url = bundle.url(forResource: id, withExtension: "json", subdirectory: "Levels")
            ?? bundle.url(forResource: id, withExtension: "json")
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        return try JSONDecoder().decode(Level.self, from: Data(contentsOf: url))
    }
}

/// The track a ride runs on. Same lookup rules as `levelkit.py` (`grade` uses the raw
/// sections, `surface` returns the first matching area).
final class Course {
    private(set) var length: Double
    private(set) var profile: [ProfileSection]
    private(set) var surfaces: [Surface]
    private(set) var objects: [TrackObject]     // sorted by d
    let checkpoints: [Double]
    let finishBonus: Int
    let endless: Bool
    let theme: WorldTheme
    private var profEnds: [Double] = []
    private var elevAtEnd: [Double] = []        // elevation at the end of each section (m, 0 at launch, goes down)

    init(level: Level) {
        length = level.length
        profile = level.profile
        surfaces = level.surfaces
        objects = level.objects.sorted { $0.d < $1.d }
        checkpoints = level.checkpoints
        finishBonus = level.finishBonus
        endless = false
        theme = level.theme
        rebuildProfileIndex()
    }

    /// Empty endless course; the Free Ride generator appends to it.
    init(endlessTheme: WorldTheme) {
        length = 0; profile = []; surfaces = []; objects = []
        checkpoints = []; finishBonus = 0; endless = true; theme = endlessTheme
    }

    func append(profile p: [ProfileSection], surfaces s: [Surface], objects o: [TrackObject]) {
        profile += p
        length = profile.reduce(0) { $0 + $1.length }
        surfaces += s
        if !o.isEmpty { objects += o; objects.sort { $0.d < $1.d } }
        rebuildProfileIndex()
    }

    private func rebuildProfileIndex() {
        profEnds.removeAll(keepingCapacity: true); elevAtEnd.removeAll(keepingCapacity: true)
        var acc = 0.0, e = 0.0
        for s in profile { acc += s.length; e -= s.grade * s.length; profEnds.append(acc); elevAtEnd.append(e) }
    }

    /// Index of the section containing d (bisect_right on section ends, clamped).
    private func sectionIndex(_ d: Double) -> Int {
        var lo = 0, hi = profEnds.count
        while lo < hi { let mid = (lo + hi) / 2; if profEnds[mid] <= d { lo = mid + 1 } else { hi = mid } }
        return min(lo, max(0, profEnds.count - 1))
    }

    func grade(at d: Double) -> Double {
        guard !profile.isEmpty else { return 0 }
        return profile[sectionIndex(d)].grade
    }

    func surface(at d: Double, x: Double) -> Surface.Kind? {
        for s in surfaces where s.contains(d: d, x: x) { return s.type }
        return nil
    }

    /// Raw elevation (m) at distance d. Launch point is 0; downhill is negative.
    func elevation(at d: Double) -> Double {
        guard let first = profile.first, let last = profile.last else { return 0 }
        if d <= 0 { return -first.grade * d }
        if d >= length { return (elevAtEnd.last ?? 0) - last.grade * (d - length) }
        let i = sectionIndex(d)
        let start = i == 0 ? 0 : profEnds[i - 1]
        let e0 = i == 0 ? 0 : elevAtEnd[i - 1]
        return e0 - profile[i].grade * (d - start)
    }

    /// Elevation smoothed over 6 m (the mesh smooths section joins; the sim never does).
    func smoothElevation(at d: Double) -> Double {
        (elevation(at: d - 3) + elevation(at: d) * 2 + elevation(at: d + 3)) / 4
    }

    /// Objects with d in [d0, d1] (binary search on the sorted list).
    func objects(from d0: Double, to d1: Double) -> ArraySlice<TrackObject> {
        var lo = 0, hi = objects.count
        while lo < hi { let mid = (lo + hi) / 2; if objects[mid].d < d0 { lo = mid + 1 } else { hi = mid } }
        var j = lo
        while j < objects.count && objects[j].d <= d1 { j += 1 }
        return objects[lo..<j]
    }
}
