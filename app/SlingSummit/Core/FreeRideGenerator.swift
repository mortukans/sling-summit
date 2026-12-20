// FreeRideGenerator.swift
// Sling Summit — endless Free Ride course, built in chunks ahead of the player.
// Port of `free_ride_course()` and the `B.s_*` section builders in the hand-off's
// levels/tools/build_levels.py.
//
// The random generator is SplitMix64, so a seed always gives the same mountain on
// every device (the weekly leaderboard uses one fixed seed per week). Python uses a
// different generator, so the course for a seed differs from the Python sample; the
// rules and chunk shapes are the same.

import Foundation

struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func uniform(_ a: Double, _ b: Double) -> Double { a + (b - a) * Double(next() >> 11) / 9007199254740992.0 }
    mutating func pick<T>(_ xs: [T]) -> T { xs[Int(next() % UInt64(xs.count))] }
}

final class FreeRideGenerator {
    enum Chunk: String, CaseIterable { case pads, trees, ice, gate, hump, deep, ramp, logs, slalom, crystal, rollers, icelake }
    static let pools: [Int: [Chunk]] = [1: [.pads, .trees, .ice, .gate, .hump], 2: [.deep, .ramp, .logs, .slalom], 3: [.crystal, .rollers, .icelake]]
    static let keepAhead: Double = 300      // metres of course always generated ahead of Pip

    let course: Course
    private var rng: SplitMix64
    private let pool: [Chunk]
    private var n = 0
    // chunk being built
    private var profile: [ProfileSection] = []
    private var surfaces: [Surface] = []
    private var objects: [TrackObject] = []
    private var length: Double = 0

    init(seed: UInt64, worldsUnlocked: Int, theme: WorldTheme = .frostfield) {
        course = Course(endlessTheme: theme)
        rng = SplitMix64(seed: seed)
        pool = (1...max(1, min(3, worldsUnlocked))).flatMap { Self.pools[$0]! }
        slope(120, 0.10)
        flush()
    }

    var objectsSoFar: [TrackObject] { course.objects }

    /// Call every frame with Pip's distance; generates more chunks when needed.
    func ensure(upTo d: Double) {
        while length < d + Self.keepAhead {
            let level = Int(length / 200)
            let g = max(0, 0.07 - 0.01 * Double(level))
            switch rng.pick(pool) {
            case .pads: pads(120, g, count: 2)
            case .trees: trees(140, g, count: 4 + min(3, level / 2))
            case .ice: ice(140, g, side: rng.pick([-1, 0, 1]))
            case .gate: gate(140, g, count: 2)
            case .hump: hump(30, 0.05 + 0.004 * Double(level))
            case .deep: deep(120, g, lane: rng.pick([-2.0, 0, 2.0]))
            case .ramp: ramp(80, g)
            case .logs: logs(140, g, count: 3)
            case .slalom: slalom(140, g, count: 5)
            case .crystal: crystal(120, g)
            case .rollers: rollers(140, g, count: 2)
            case .icelake: icelake(160, g)
            }
            flat(20 + 18 * Double(level))
            flush()
        }
    }

    private func flush() {
        course.append(profile: profile, surfaces: surfaces, objects: objects)
        profile.removeAll(); surfaces.removeAll(); objects.removeAll()
    }

    // MARK: section builders (same shapes as build_levels.py)

    private func nid(_ p: String) -> String { n += 1; return "\(p)\(n)" }
    private func r2(_ v: Double) -> Double { (v * 100).rounded() / 100 }
    private func seg(_ len: Double, _ grade: Double) -> Double {
        profile.append(.init(length: len, grade: grade)); let d0 = length; length += len; return d0
    }
    private func add(_ type: TrackObject.Kind, _ d: Double, x: Double? = nil, width: Double? = nil, x0: Double? = nil, x1: Double? = nil, amplitude: Double? = nil, period: Double? = nil) {
        objects.append(TrackObject(id: nid(String(type.rawValue.prefix(2))), type: type, d: (d * 10).rounded() / 10,
                                   x: x.map(r2), width: width, x0: x0, x1: x1, amplitude: amplitude, period: period))
    }
    private func coins(_ d0: Double, _ d1: Double, _ xa: Double, _ xb: Double, step: Double = 4) {
        let count = Int((d1 - d0) / step)
        for i in 0...max(0, count) {
            let f = Double(i) / Double(max(1, count))
            add(.coin, d0 + Double(i) * step, x: xa + (xb - xa) * (0.5 - 0.5 * cos(.pi * f)))
        }
    }
    private func slope(_ L: Double, _ g: Double) {
        let d0 = seg(L, g)
        if L >= 40 { let a = rng.pick([-3.5, -2.0, 2.0, 3.5]); coins(d0 + 10, d0 + L - 10, a, -a) }
    }
    private func flat(_ L: Double) { let d0 = seg(L, 0); if L >= 30 { coins(d0 + 8, d0 + min(L - 8, 40), 0, 0, step: 5) } }
    private func hump(_ L: Double, _ g: Double) { let d0 = seg(L, -abs(g)); coins(d0 + 4, d0 + L - 4, 0, 0) }
    private func spread(_ d0: Double, _ L: Double, _ i: Int, _ count: Int) -> Double {
        count > 1 ? d0 + 15 + Double(i) * (L - 30) / Double(count - 1) : d0 + L / 2
    }
    private func pads(_ L: Double, _ g: Double, count: Int) {
        let d0 = seg(L, g)
        for i in 0..<count {
            let x = rng.pick([-3.0, -1.5, 0, 1.5, 3.0])
            let dd = spread(d0, L, i, count)
            add(.boostPad, dd, x: x); coins(dd - 16, dd - 4, x, x)
        }
    }
    private func trees(_ L: Double, _ g: Double, count: Int) {
        let d0 = seg(L, g)
        for i in 0..<count {
            let dd = d0 + 12 + Double(i) * (L - 24) / Double(max(1, count - 1))
            let x = rng.pick([-4.0, -2.5, -1.0, 1.0, 2.5, 4.0])
            add(rng.pick([TrackObject.Kind.tree, .tree, .rock, .snowman]), dd, x: x)
        }
    }
    private func gate(_ L: Double, _ g: Double, count: Int, gap: Double = 3.4) {
        let d0 = seg(L, g)
        for i in 0..<count {
            let dd = spread(d0, L, i, count)
            let c = rng.pick([-3.0, -1.5, 0, 1.5, 3.0])
            var x = -5.2
            while x <= 5.2 + 1e-9 { if abs(x - c) > gap / 2 + 0.8 { add(.tree, dd, x: x) }; x += 1.7 }
            coins(dd - 10, dd + 6, c, c)
        }
    }
    private func ice(_ L: Double, _ g: Double, side: Int) {
        let d0 = seg(L, g)
        let (a, b): (Double, Double) = side == 0 ? (-6, 6) : side < 0 ? (-6, 1) : (-1, 6)
        surfaces.append(.init(id: nid("ice"), type: .ice, from: d0 + 5, to: d0 + L - 5, x0: a, x1: b))
    }
    private func deep(_ L: Double, _ g: Double, lane: Double) {
        let d0 = seg(L, g)
        surfaces.append(.init(id: nid("deep"), type: .deep, from: d0 + 5, to: d0 + L - 5, x0: -6, x1: lane - 1.6))
        surfaces.append(.init(id: nid("deep"), type: .deep, from: d0 + 5, to: d0 + L - 5, x0: lane + 1.6, x1: 6))
        coins(d0 + 8, d0 + L - 8, lane, lane, step: 5)
    }
    private func ramp(_ L: Double, _ g: Double) {
        let d0 = seg(L, g); let x = rng.pick([-2.0, 0, 2.0])
        add(.ramp, d0 + 20, x: x, width: 3); coins(d0 + 8, d0 + 18, x, x, step: 3)
    }
    private func logs(_ L: Double, _ g: Double, count: Int) {
        let d0 = seg(L, g)
        for i in 0..<count {
            let dd = spread(d0, L, i, count)
            if rng.pick([-1, 1]) < 0 { add(.log, dd, x0: -6, x1: 0.8) } else { add(.log, dd, x0: -0.8, x1: 6) }
        }
    }
    private func slalom(_ L: Double, _ g: Double, count: Int) {
        let d0 = seg(L, g)
        for i in 0..<count {
            let dd = d0 + 10 + Double(i) * (L - 20) / Double(max(1, count - 1))
            let x = i % 2 == 0 ? 2.5 : -2.5
            add(.tree, dd, x: x); add(.tree, dd, x: x + (x > 0 ? 1.7 : -1.7)); add(.coin, dd, x: -x * 0.6)
        }
    }
    private func crystal(_ L: Double, _ g: Double) {
        let d0 = seg(L, g); let x = rng.pick([-4.0, 4.0])
        add(.crystalPad, d0 + L / 2, x: x); add(.rock, d0 + L / 2 - 8, x: x * 0.4)
    }
    private func rollers(_ L: Double, _ g: Double, count: Int) {
        let d0 = seg(L, g)
        for i in 0..<count {
            add(.roller, spread(d0, L, i, count), x: rng.pick([-2.0, 2.0]), amplitude: 1.8, period: 2.4)
        }
    }
    private func icelake(_ L: Double, _ g: Double) {
        let d0 = seg(L, g)
        surfaces.append(.init(id: nid("ice"), type: .ice, from: d0 + 3, to: d0 + L - 3, x0: -6, x1: 6))
        for i in 0..<2 { add(.rock, d0 + L * (0.35 + 0.35 * Double(i)), x: rng.pick([-3.0, 0, 3.0])) }
    }
}

extension FreeRideGenerator {
    /// The same mountain for everyone in a given ISO week (weekly leaderboard).
    static func weeklySeed(for date: Date = .now, theme: WorldTheme) -> UInt64 {
        var cal = Calendar(identifier: .iso8601); cal.timeZone = TimeZone(identifier: "UTC")!
        let c = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return UInt64((c.yearForWeekOfYear ?? 2026) * 100 + (c.weekOfYear ?? 1)) &* 1000 &+ UInt64(theme.world)
    }
}
