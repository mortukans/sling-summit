// HomeDiorama+Gear.swift
// Sling Summit — the sling, sled and rider on Home, and the moment a new look arrives.
// Owner: agent 5 (docs/OWNERS.md). Agent 4 calls showGear, playNewLook and, once per frame, updateGear.

import SwiftUI
import RealityKit

/// What stands on Home right now. Kept on the sling holder, so HomeDiorama itself needs no extra properties.
@MainActor
final class HomeGear {
    var map = "summit", slingLevel = 1, sledLevel = 1
    var slingFile = "", sledFile = ""
    var sling: Entity?, sled: Entity?
    /// The models that showGear just took away: playNewLook lets them shrink first.
    var replaced: [Gear: Entity] = [:]
    /// playNewLook came before showGear.
    var announced: Gear?
    // the sled follows the rider's `sled` joint
    var skinned: ModelEntity?
    var sledRestInv: float4x4?
    var sinceRider: Double = 0
}
struct HomeGearComponent: Component { let gear: HomeGear }

extension HomeDiorama {
    var homeGear: HomeGear {
        if let c = slingHolder.components[HomeGearComponent.self] { return c.gear }
        let g = HomeGear()
        slingHolder.components.set(HomeGearComponent(gear: g))
        return g
    }

    /// The current map's own sling and sled at their upgrade levels (gear/, GearLook). A Wardrobe sled wins over the map's.
    /// Cheap when nothing changed: call it when Home appears, after an upgrade and when the map changes.
    func showGear(map: String, slingLevel: Int, sledLevel: Int) {
        guard ready else { return }
        let g = homeGear
        let upgrade = g.map == map          // another map's gear just stands there; only an upgrade can be a new look
        g.map = map; g.slingLevel = slingLevel; g.sledLevel = sledLevel
        let file = GearLook.file("sling", map: map, level: slingLevel)
        if file != g.slingFile || g.sling == nil {
            let old = g.sling
            slingHolder.children.removeAll()
            g.slingFile = file
            g.sling = Art3D.shared.gear(.sling, map: map, level: slingLevel)
            if let s = g.sling {
                if !baseCamp { s.scale = SIMD3(repeating: Self.pipScale) }
                slingHolder.addChild(s)
            }
            remember(old, .sling, if: upgrade)
        }
        if let p = pip, sledName != g.sledFile {
            let old = g.sled
            attachSled(to: p)
            remember(old, .sled, if: upgrade)
        }
        if let k = g.announced, g.replaced[k] != nil { g.announced = nil; playNewLook(k) }
    }

    private func remember(_ old: Entity?, _ kind: Gear, if upgrade: Bool) {
        guard upgrade, let old else { return }
        old.removeFromParent()
        let g = homeGear
        g.replaced[kind] = old
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000)
            if g.replaced[kind] === old { g.replaced[kind] = nil }      // nobody asked for the moment
        }
    }

    /// An upgrade reached level 5 or 10: the old model shrinks and shakes, snow burst, the new one pops in, cheer
    /// (3-SLINGS-AND-SLEDS.md). Call it right after showGear. Sound, haptic and ribbon come from the `newLook` event and Home.
    func playNewLook(_ gear: Gear) {
        guard ready, gear != .income else { return }
        let g = homeGear
        guard let old = g.replaced.removeValue(forKey: gear), let new = gear == .sling ? g.sling : g.sled, let place = new.parent else {
            // showGear comes in a moment, or a Wardrobe sled hides the new look: then just cheer
            g.announced = gear
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 300_000_000)
                if g.announced == gear { g.announced = nil; self?.cheerForGear() }
            }
            return
        }
        guard !UIAccessibility.isReduceMotionEnabled else { cheerForGear(); return }
        let settled = new.transform, base = old.transform
        new.isEnabled = false
        place.addChild(old)
        Task { @MainActor [weak self] in
            for i in 1...4 {
                var t = base
                t.scale = base.scale * (1 - 0.03 * Float(i))
                t.translation.x += i % 2 == 0 ? 0.05 : -0.05
                old.move(to: t, relativeTo: old.parent, duration: 0.05, timingFunction: .linear)
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            old.removeFromParent()
            new.isEnabled = true
            var big = settled
            big.scale = settled.scale * 1.1
            new.transform = big
            new.move(to: settled, relativeTo: new.parent, duration: 0.35, timingFunction: .easeOut)
            guard let self else { return }
            let up: SIMD3<Float> = [0, gear == .sling ? 1.9 : 0.4, 0]
            self.snowBurst(at: place.position(relativeTo: nil) + up, wide: gear == .sling)
            self.cheerForGear()
        }
    }

    private func cheerForGear() {
        if Art3D.shared.clip("upgrade_cheer", loops: false) != nil { play("upgrade_cheer", loops: false); busyUntil = time + 1.6 }
        else { poke() }
    }

    /// fx_snow_burst_4x2: puffs of snow that open and fade (a flip book of 8 pictures).
    private func snowBurst(at p: SIMD3<Float>, wide: Bool) {
        guard let t = Art3D.shared.texture("effects", "fx_snow_burst_4x2") else { return }
        var e = ParticleEmitterComponent()
        e.emitterShape = .box
        e.emitterShapeSize = wide ? [4, 2.4, 0.6] : [1.2, 0.4, 1.2]
        e.birthLocation = .volume
        e.birthDirection = .normal
        e.speed = 0.8
        e.speedVariation = 0.4
        e.burstCount = wide ? 22 : 10
        e.mainEmitter.birthRate = 0
        e.mainEmitter.lifeSpan = 0.7
        e.mainEmitter.size = wide ? 0.9 : 0.6
        e.mainEmitter.sizeVariation = 0.25
        e.mainEmitter.color = .constant(.single(UIColor.white))
        e.mainEmitter.image = t
        var book = ParticleEmitterComponent.ParticleEmitter.ImageSequence()
        book.rowCount = 2
        book.columnCount = 4
        book.frameRate = 8 / 0.7
        book.animationMode = .playOnce
        e.mainEmitter.imageSequence = book
        e.burst()
        let puff = Entity()
        puff.components.set(e)
        puff.position = p
        bursts.addChild(puff)
        Task { @MainActor [weak puff] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            puff?.removeFromParent()
        }
    }

    /// Once per frame: moving parts of look 3, and the sled follows the rider's `sled` joint (he hops with it when he cheers).
    func updateGear(_ dt: Double) {
        let g = homeGear, still = UIAccessibility.isReduceMotionEnabled
        GearMotion.update(g.sling, dt: dt, still: still)
        GearMotion.update(g.sled, dt: dt, still: still)
        guard let p = pip, let m = g.skinned, let holder = p.children.first(where: { $0.name == Self.sledHolder }) else { return }
        g.sinceRider += dt
        // the sled keeps still in the Home idle, so any moment of it is the rest pose
        if g.sledRestInv == nil, clip == "idle_home", g.sinceRider > 0.4 { g.sledRestInv = Ride3DRenderer.jointMatrix(m, "sled")?.inverse }
        if let rest = g.sledRestInv, let t = Ride3DRenderer.sledTransform(m, in: p, restInv: rest) { holder.transform = t }
    }

    // MARK: rider and Wardrobe

    /// The equipped sled changed in the Wardrobe.
    func setSled(_ key: String) {
        guard key != sledKey, let p = pip else { return }
        sledKey = key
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

    /// Only until Home (agent 4) calls showGear itself; delete it with that change.
    func setSlingLevel(_ level: Int) {
        let g = homeGear
        showGear(map: g.map, slingLevel: level, sledLevel: g.sledLevel)
    }

    func placeRider() {
        rig.children.removeAll()
        guard let p = Art3D.shared.rider(riderKey) else { pip = nil; return }
        p.scale = SIMD3(repeating: Self.pipScale)
        rig.addChild(p)
        pip = p
        let g = homeGear
        g.skinned = Ride3DRenderer.findSkinned(p)
        g.sledRestInv = nil
        g.sinceRider = 0
        attachSled(to: p)
        clip = ""
    }

    private static let sledHolder = "homeSled"
    /// Names the sled that belongs on Home now: the worn one, or the map's file.
    private var sledName: String {
        let g = homeGear
        return sledKey == Art3D.noWardrobeSled ? GearLook.file("sled", map: g.map, level: g.sledLevel) : sledKey
    }

    func attachSled(to p: Entity) {
        p.children.filter { $0.name == Self.sledHolder }.forEach { $0.removeFromParent() }
        let g = homeGear
        g.sledFile = sledName
        g.sled = Art3D.shared.sled(worn: sledKey, map: g.map, level: g.sledLevel)
        guard let s = g.sled else { return }
        let holder = Entity()       // the holder follows the joint, the sled inside it pops in
        holder.name = Self.sledHolder
        holder.addChild(s)
        p.addChild(holder)
    }
}
