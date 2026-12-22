// HomeDiorama+Gear.swift
// Sling Summit — the sling, sled and rider on Home, and the moment a new look arrives.
// Owner: agent 5 (docs/OWNERS.md). Agent 4 calls showGear and playNewLook.

import SwiftUI
import RealityKit

extension HomeDiorama {
    /// The current map's own sling and sled at their upgrade levels (gear/, GearLook). A Wardrobe sled wins over the map's.
    func showGear(map: String, slingLevel: Int, sledLevel: Int) {
        setSlingLevel(slingLevel)           // agent 5: replace the old t1–t5 slings
    }
    /// An upgrade reached level 5 or 10: shrink, snow burst, the new model pops in, cheer (3-SLINGS-AND-SLEDS.md).
    func playNewLook(_ gear: Gear) { celebrate() }

    /// The equipped sled changed in the Wardrobe.
    func setSled(_ key: String) {
        guard key != sledKey, let p = pip else { return }
        sledKey = key
        p.children.filter { $0.name == "homeSled" }.forEach { $0.removeFromParent() }
        attachSled(to: p)
    }

    /// The equipped rider changed in the Wardrobe (nil = Pip).
    func setRider(_ key: String?) {
        guard ready, key != riderKey else { return }
        riderKey = key
        placeRider()
        play("idle_home", loops: true)
        placeFriends()
    }

    /// The sling tier follows the Sling upgrade level (t1 1–7, t2 8–15, t3 16–23, t4 24–31, t5 32+).
    func setSlingLevel(_ level: Int) {
        let t = Art3D.slingTier(level)
        guard t != slingTier else { return }
        slingTier = t
        slingHolder.children.removeAll()
        guard let s = Art3D.shared.instance("sling", "obj_sling_t\(t)") ?? Art3D.shared.instance("objects", "obj_sling") else { return }
        if !baseCamp { s.scale = SIMD3(repeating: Self.pipScale) }
        slingHolder.addChild(s)
    }

    func placeRider() {
        rig.children.removeAll()
        guard let p = Art3D.shared.rider(riderKey) else { pip = nil; return }
        p.scale = SIMD3(repeating: Self.pipScale)
        rig.addChild(p)
        pip = p
        attachSled(to: p)
        clip = ""
    }

    func attachSled(to p: Entity) {
        guard let s = Art3D.shared.instance("pip", "sled_\(sledKey)") ?? Art3D.shared.instance("pip", "sled_classic") else { return }
        s.name = "homeSled"
        p.addChild(s)
    }
}
