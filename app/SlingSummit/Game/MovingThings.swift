// MovingThings.swift
// Sling Summit — THE INTERFACE for everything that turns, swings or slides on levels 6–8 (agents 12, 13 and 14 use it).
// Owner: agent 10 (docs/OWNERS.md). The standard movements are in MovingThings+Kinds.swift, the files in MovingThings+Files.swift.
//
// WHAT IT DOES FOR YOU, without a line of code:
// It reads the map's own list (clockwork/moving.json, boiling/effects.json, stormridge/objects/objects.json) and the hazards of
// the course file, makes one `Item` per line, puts the model `Art3D/<map>/objects/<model>.usdz` there while Pip is near (30 m
// behind him to 250 m ahead), and moves it every frame with the `Motion` of its `kind`. Hazards and platforms stand exactly
// where the rules have them when Pip arrives; before their trigger they swing freely and then blend in over 0.9 s.
//
// HOW TO CHANGE SOMETHING, in `load(in ride:)` of your MapExtras class (nothing has been drawn yet at that moment):
//
//     guard let things = ride.mechanics?.things else { return }
//     things.motion("iris") { e, item, now, m in            // your own movement for a kind
//         let open = m.secondsSince(1768.75).map { min(1, $0 / 0.9) } ?? 0
//         e.orientation *= simd_quatf(angle: Float(open * item["open"] * .pi / 180), axis: [0, 0, 1])
//     }
//     things.model("steam") { item in MySteam(size: item["size"]) }   // your own entity for a kind (nil = draw nothing)
//     things.range["hand"] = (behind: 100, ahead: 600)                // see it from further away
//     things.add(.init(key: "volcano", kind: "volcano", model: "obj_volcano", position: [0, -300, -3000]))
//
// In a Motion, `e` is already at its resting place (position, yaw, pitch, scale of the item): turn or move it from there.
// The place is set again before every call, so nothing adds up. Don't keep `e`: it goes away when Pip is far.
// `now` is only there for items with a `hazard` (id of a timed object, a geyser or a sliding platform). For anything else that
// depends on a hazard: `m.hazard("timed006")`.
// Kinds in use: clockwork  pendulum clockHand door rollingCog platform kicker · spin tick hand pump bell flame flag doorLamp clockRing iris finishFlag
//               boiling    vent plume rock rockShadow · steam smoke geyser mudBubble fire campFlag monkey
//               stormridge bridge turbine ring bolt · flag spin tree fire smoke cloudsea rainbow static

import RealityKit
import UIKit

@MainActor
final class MovingThings {
    /// One moving thing: a line of the map's file, a hazard of the course, or your own.
    struct Item {
        var key: String                          // unique; `entity(key)` finds it
        var kind: String                         // decides model maker, motion and range
        var model: String?                       // Art3D/<map>/objects/<model>.usdz; nil = only a place (smoke): use model(_:)
        var hazard: String?                      // id in the course file, if the rules move it
        var d: Double?                           // course distance; nil: seen by its distance from Pip
        var position: SIMD3<Float>               // world
        var yaw = 0.0, pitch = 0.0, scale = 1.0  // radians; matrix = T · Ry(yaw) · Rx(pitch) · S
        var axis = "z"                           // of `spin`
        var numbers: [String: Double] = [:]      // every other number of the line: rpm, phase, size, rate, period, open …

        init(key: String, kind: String, model: String?, hazard: String? = nil, d: Double? = nil, position: SIMD3<Float>) {
            self.key = key; self.kind = kind; self.model = model; self.hazard = hazard; self.d = d; self.position = position
        }
        /// A number of the line, 0 if it has none.
        subscript(_ name: String) -> Double { numbers[name] ?? 0 }
        /// 0…1, always the same for the same item: use it so that neighbours don't move in step.
        var dice: Double { abs(HazardPoses.wrap(Double(position.x) * 0.37 + Double(position.z) * 0.61)) * 2 }
    }

    /// This frame.
    struct Moment {
        let time: Double                         // seconds, for decoration: runs in Pause too, stands still with Reduce Motion
        let rideTime: Double                     // seconds since the launch, stands still in Pause: for anything Pip meets
        let dt: Double
        let d: Double, x: Double, y: Double      // Pip, as drawn
        let speed: Double
        let sinceFinish: Double?                 // seconds since Pip crossed the finish
        let camera: SIMD3<Float>
        let reduceMotion: Bool
        fileprivate unowned let things: MovingThings

        /// A timed object, geyser or sliding platform of the course file.
        @MainActor func hazard(_ id: String) -> HazardNow? { things.hazard(id) }
        /// Ride seconds since Pip passed `d` metres; nil before that.
        @MainActor func secondsSince(_ d: Double) -> Double? { things.secondsSince(d) }
        /// Side wind at `d`, about −1…1, + = towards +x. Just before a gust it already blows its way.
        @MainActor func wind(_ d: Double) -> Double { things.wind(d) }
    }

    typealias Motion = @MainActor (_ e: Entity, _ item: Item, _ now: HazardNow?, _ m: Moment) -> Void
    typealias Maker = @MainActor (_ item: Item) -> Entity?

    let course: CourseV2
    private(set) var items: [Item] = []
    /// Metres behind and ahead of Pip, per kind. Everything else: 30 and 250.
    var range: [String: (behind: Double, ahead: Double)] = [:]
    static let standardRange = (behind: 30.0, ahead: 250.0)

    private let root: Entity
    private var motions: [String: Motion] = [:]
    private var makers: [String: Maker] = [:]
    private var live: [String: Entity] = [:]
    private var empty = Set<String>()            // models and items that gave nothing: don't try again every frame
    private var poses = HazardPoses()
    private var spots: [String: HazardSpot] = [:]
    private var platforms: [String: HardCourse.Platform] = [:]
    private var frame: [String: HazardNow] = [:]
    private weak var sim: RideSimV2?
    private var time = 0.0, rideTime = 0.0, pipD = 0.0, finishedAt: Double?
    private var rescues = 0
    private var crossed: [Double: Double] = [:], waiting = Set<Double>()
    private var first = true
    /// New entities per frame, so that a crowded place never costs a frame. The very first frame makes everything.
    private static let newPerFrame = 6

    /// nil when the map has nothing that moves.
    init?(course: CourseV2, root: Entity) {
        self.course = course
        self.root = root
        for h in course.data.hazards { spots[h.id] = h }
        for p in course.data.hard?.movers ?? [] { platforms[p.id] = p }
        items = Self.load(course)
        guard !items.isEmpty else { return nil }
        standardMotions()
        // each model file is read once now, on the loading card; later there are only copies
        for m in Set(items.compactMap(\.model)) { _ = Art3D.shared.instance(Self.folder(course), m) }
    }

    static func folder(_ course: CourseV2) -> String { "\(course.artDir)/objects" }

    // MARK: for agents 12, 13 and 14

    /// Sets or replaces the movement of a kind.
    func motion(_ kind: String, _ f: @escaping Motion) { motions[kind] = f }
    /// Sets or replaces how the entity of a kind is made. Without one: the item's model.
    func model(_ kind: String, _ f: @escaping Maker) {
        makers[kind] = f
        for i in items where i.kind == kind { drop(i.key) }
        empty = []
    }
    func add(_ item: Item) { items.append(item) }
    func remove(kind: String) {
        for i in items where i.kind == kind { drop(i.key) }
        items.removeAll { $0.kind == kind }
    }
    /// The entity of an item while Pip is near it.
    func entity(_ key: String) -> Entity? { live[key] }

    /// Metres a sliding platform is drawn away from its place in the course file (kickers on it use this too).
    func sideways(_ platform: String) -> Double { hazard(platform)?.sideways ?? 0 }

    func hazard(_ id: String) -> HazardNow? {
        if let n = frame[id] { return n }
        guard let ride = sim?.hardRide else { return nil }
        let n: HazardNow
        if let h = spots[id] { n = poses.now(h, ride: ride, d: pipD, time: rideTime, free: time) }
        else if let p = platforms[id] { n = poses.now(p, ride: ride, d: pipD, time: rideTime, free: time) }
        else { return nil }
        frame[id] = n
        return n
    }

    func secondsSince(_ d: Double) -> Double? {
        if let t = crossed[d] { return rideTime - t }
        if pipD < d { waiting.insert(d); return nil }
        // asked for the first time after Pip was already past it: long ago
        crossed[d] = waiting.remove(d) != nil ? rideTime : rideTime - 100
        return rideTime - (crossed[d] ?? rideTime)
    }

    func wind(_ d: Double) -> Double {
        let gusts = course.data.hard?.gusts ?? []
        if let g = gusts.first(where: { $0.d0 <= d && d <= $0.d1 }) ?? gusts.first(where: { $0.d0 <= d + 5 && d + 5 <= $0.d1 }) {
            return max(-1.1, min(1.1, g.push / 2.2))
        }
        guard let next = gusts.first(where: { $0.d0 > d }) else { return 0.26 }
        return next.push < 0 ? -0.26 : 0.26
    }

    // MARK: every frame (called by RideMechanics3D)

    func update(_ c: RideController, sim: RideSimV2, st: RideState, pipD d: Double, dt: Double, camera: SIMD3<Float>) {
        self.sim = sim
        frame = [:]
        time += dt
        pipD = d
        rideTime = max(0, sim.s.t - Physics.fixedStep * (1 - c.renderAlpha))      // Pip is drawn between two steps
        if sim.s.finished, finishedAt == nil { finishedAt = time }
        if sim.rescue.count != rescues { rescues = sim.rescue.count; poses.relock() }     // the hazards ahead started their clocks again
        for w in waiting where d >= w { waiting.remove(w); crossed[w] = rideTime }
        let calm = UIAccessibility.isReduceMotionEnabled
        let m = Moment(time: calm ? 0 : time, rideTime: rideTime, dt: dt, d: d, x: st.x, y: st.y, speed: st.v,
                       sinceFinish: finishedAt.map { time - $0 }, camera: camera, reduceMotion: calm, things: self)
        let pip = course.world(d, st.x, st.y)
        var made = 0
        for item in items {
            guard near(item, d: d, pip: pip) else {
                if live[item.key] != nil { drop(item.key) }
                continue
            }
            let e: Entity
            if let l = live[item.key] { e = l } else {
                guard first || made < Self.newPerFrame, let n = make(item) else { continue }
                made += 1
                live[item.key] = n
                root.addChild(n)
                e = n
            }
            e.transform = Transform(scale: SIMD3(repeating: Float(item.scale)),
                                    rotation: simd_quatf(angle: Float(item.yaw), axis: [0, 1, 0]) * simd_quatf(angle: Float(item.pitch), axis: [1, 0, 0]),
                                    translation: item.position)
            motions[item.kind]?(e, item, item.hazard.flatMap { hazard($0) }, m)
        }
        first = false
    }

    private func near(_ i: Item, d: Double, pip: SIMD3<Float>) -> Bool {
        let r = range[i.kind] ?? Self.standardRange
        if let at = i.d { return at > d - r.behind && at < d + r.ahead }
        let gap = SIMD2(i.position.x - pip.x, i.position.z - pip.z)
        return Double(simd_length(gap)) < r.ahead
    }

    /// The holder that the motions move, with the model inside.
    private func make(_ item: Item) -> Entity? {
        let maker = makers[item.kind], source = maker != nil ? "item " + item.key : item.model ?? ""
        guard !source.isEmpty, !empty.contains(source) else { return nil }
        let made: Entity?
        if let maker { made = maker(item) } else { made = Art3D.shared.instance(Self.folder(course), source) }
        guard let inside = made else { empty.insert(source); return nil }
        if Self.shadowless.contains(item.kind) { RideModels.forEach(inside) { RideModels.noShadow($0) } }
        let holder = Entity()
        holder.addChild(inside)
        return holder
    }

    private func drop(_ key: String) {
        live[key]?.removeFromParent()
        live[key] = nil
    }

    private static let shadowless: Set<String> = ["steam", "smoke", "geyser", "plume", "rockShadow", "ring", "bolt", "cloudsea", "rainbow",
                                                  "static", "fire", "flame"]
}
