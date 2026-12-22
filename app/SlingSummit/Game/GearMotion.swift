// GearMotion.swift
// Sling Summit — moves the loose parts of the look 3 slings and sleds (gear/parts.json; the maths is in GearLooks.swift).
// The parts live on the model itself, so Home, the ride and the Wardrobe only call update once per frame.
// Owner: agent 5 (docs/OWNERS.md)

import Foundation
import RealityKit

struct GearMotion: Component {
    struct Part {
        let entity: Entity
        let rest: Transform
        var clock: PartClock
    }
    var parts: [Part]

    /// Finds the parts by name. A model without moving parts gets nothing, and update then does nothing.
    @MainActor static func attach(to model: Entity, parts: [String: PartMotion]) {
        let found = parts.compactMap { name, motion -> Part? in
            guard let e = first(named: name, in: model) else { NSLog("Gear part %@ is missing", name); return nil }
            return Part(entity: e, rest: e.transform, clock: PartClock(motion))
        }
        if !found.isEmpty { model.components.set(GearMotion(parts: found)) }
    }

    /// Once per frame. pulled: how far the sling is pulled back, in metres. ridden: distance ridden, in metres.
    /// still: Reduce Motion, all parts stay in their rest pose.
    @MainActor static func update(_ model: Entity?, dt: Double, pulled: Double = 0, ridden: Double = 0, riding: Bool = false, still: Bool) {
        guard let model, var motion = model.components[GearMotion.self] else { return }
        for i in motion.parts.indices {
            let rest = motion.parts[i].rest
            guard !still else { motion.parts[i].entity.transform = rest; continue }
            motion.parts[i].clock.step(dt: dt, pulled: pulled > 0.05, riding: riding)
            let m = motion.parts[i].clock.motion
            let pose = motion.parts[i].clock.pose(metres: m.when == .pull ? pulled : ridden)
            let axis: SIMD3<Float> = m.axis == "x" ? [1, 0, 0] : m.axis == "y" ? [0, 1, 0] : [0, 0, 1]
            // the part's own axes are those of the finished model: turn and shift inside its rest pose
            var t = rest
            t.rotation = rest.rotation * simd_quatf(angle: Float(remainder(pose.angle, 2 * .pi)), axis: axis)
            t.translation = rest.translation + rest.rotation.act(SIMD3<Float>(pose.shift))
            motion.parts[i].entity.transform = t
        }
        model.components.set(motion)
    }

    /// The outermost entity with this name: it carries the turning point, its mesh child often has the same name.
    @MainActor private static func first(named name: String, in e: Entity) -> Entity? {
        if e.name == name { return e }
        for c in e.children { if let f = first(named: name, in: c) { return f } }
        return nil
    }
}
