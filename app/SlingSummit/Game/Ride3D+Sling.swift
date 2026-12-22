// Ride3D+Sling.swift
// Sling Summit — the sling at the start; its pouch follows the pull.
// Owner: agent 5 (docs/OWNERS.md)

import SwiftUI
import RealityKit
import Combine
import UIKit
import Metal

extension Ride3DRenderer {
    /// The sling (obj_sling: joints anchor_L, anchor_R, pouch) stands at the start; its pouch follows the pull.
    func updateSling(_ c: RideController, forward: SIMD3<Float>) {
        if slingRoot == nil {
            let tier = Art3D.slingTier(c.slingLevel)
            guard let e = Art3D.shared.instance("sling", "obj_sling_t\(tier)") ?? Art3D.shared.instance("objects", "obj_sling") else { return }
            let holder = Entity()
            e.scale = SIMD3(repeating: Self.pipScale)
            holder.addChild(e)
            root.addChild(holder)
            slingRoot = holder
            sling3D = Self.findSkinned(e)
            if let m = sling3D, let i = m.jointNames.firstIndex(where: { $0 == "pouch" || $0.hasSuffix("/pouch") }) {
                pouchIndex = i
                pouchRest = m.jointTransforms[i]
            }
            holder.orientation = simd_quatf(angle: Float(-v2.heading(0)), axis: [0, 1, 0])
            holder.position = v2.world(0, 0, v2.baseY(0))
        }
        guard let holder = slingRoot else { return }
        // gone once Pip is well down the slope
        holder.isEnabled = (c.state.d < 60) || !c.launched
        if let m = sling3D, let i = pouchIndex, let rest = pouchRest {
            var t = rest
            let back = c.launched ? 0 : Float(min(2.0, Double(c.pull) / 80)) / Self.pipScale
            t.translation.z += back
            var ts = m.jointTransforms
            if i < ts.count { ts[i] = t; m.jointTransforms = ts }
        }
    }
}
