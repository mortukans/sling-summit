// Ride3D+Sling.swift
// Sling Summit — the map's own sling at the start; its pouch follows the pull.
// Owner: agent 5 (docs/OWNERS.md)

import SwiftUI
import RealityKit
import Combine
import UIKit
import Metal

extension Ride3DRenderer {
    /// The sling (gear/sling, joints anchor_L, anchor_R, pouch) stands at the start; its pouch follows the pull.
    func updateSling(_ c: RideController, forward: SIMD3<Float>) {
        if slingRoot == nil {
            let map = c.mapID
            guard let e = Art3D.shared.gear(.sling, map: map, level: c.store.gear(.sling, on: map)) else { return }
            let holder = Entity()
            e.scale = SIMD3(repeating: Self.pipScale)
            holder.addChild(e)
            root.addChild(holder)
            slingRoot = holder
            if let p = Self.pouch(of: e) { sling3D = p.model; pouchIndex = p.index; pouchRest = p.rest }
            holder.orientation = simd_quatf(angle: Float(-v2.heading(0)), axis: [0, 1, 0])
            holder.position = v2.world(0, 0, v2.baseY(0))
        }
        guard let holder = slingRoot else { return }
        // gone once Pip is well down the slope
        holder.isEnabled = (c.state.d < 60) || !c.launched
        guard holder.isEnabled else { return }
        let pulled = c.launched ? 0 : min(2.0, Double(c.pull) / 80)     // metres
        if let m = sling3D, let i = pouchIndex, let rest = pouchRest {
            Self.pull(m, pouch: i, rest: rest, back: Float(pulled) / Self.pipScale)
        }
        GearMotion.update(holder.children.first, dt: frameDt, pulled: pulled, launched: c.launched, still: reduceMotion)
    }

    /// The skinned part of a sling with its pouch joint.
    static func pouch(of sling: Entity) -> (model: ModelEntity, index: Int, rest: Transform)? {
        guard let m = findSkinned(sling), let i = m.jointNames.firstIndex(where: { $0 == "pouch" || $0.hasSuffix("/pouch") }),
              i < m.jointTransforms.count else { return nil }
        return (m, i, m.jointTransforms[i])
    }

    /// Pulls the pouch back by so many metres in the sling's own space. The bands stretch with it, the posts stand still.
    static func pull(_ m: ModelEntity, pouch i: Int, rest: Transform, back: Float) {
        var ts = m.jointTransforms
        guard i < ts.count else { return }
        ts[i] = rest
        ts[i].translation.z += back
        m.jointTransforms = ts
    }
}
