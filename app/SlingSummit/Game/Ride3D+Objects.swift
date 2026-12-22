// Ride3D+Objects.swift
// Sling Summit — course objects, scenery and the finish arch.
// Owner: agent 6 on build-a, agent 10 on build-b (docs/OWNERS.md)

import SwiftUI
import RealityKit
import Combine
import UIKit
import Metal

extension CourseV2 {
    /// The height of the surface under a pad. The course file gives neighbouring pads one height for the whole row
    /// (Timber: the pad at 1,004.5 m lies 0.7 m above the slope, right through Pip), so pads are laid on the ground here.
    /// Only the picture: the ride's own rule still uses the file.
    func padHeight(_ d: Double, _ x: Double, file y: Double) -> Double {
        let g = ground(d, x, below: y + 0.6)
        let top = g.y + (g.p == nil ? vis(d, x) : 0)
        return abs(top - y) < 1.2 ? top : y
    }
}

extension Ride3DRenderer {
    func setOpacity(_ e: Entity, _ o: Float) {
        if o >= 0.995 {
            if e.components.has(OpacityComponent.self) { e.components.remove(OpacityComponent.self) }
        } else {
            e.components.set(OpacityComponent(opacity: o))
        }
    }

    // MARK: objects

    func modelV2(_ t: String) -> (dir: String, name: String)? {
        switch t {
        case "ring": ("\(v2.artDir)/objects", "obj_ring")
        case "roller": ("objects", "obj_roller")
        case "coin": ("objects", "obj_coin"); case "gem": ("objects", "obj_gem"); case "goldenFlake": ("objects", "obj_flake")
        case "boostPad": ("objects", "obj_boostPad"); case "crystalPad": ("objects", "obj_crystalPad")
        case "tree": ("objects", "obj_tree"); case "rock": ("objects", "obj_rock"); case "snowman": ("objects", "obj_snowman")
        case "log": ("objects", "obj_log"); case "chimney": ("summit/objects", "obj_chimney")
        case "target": ("summit/objects", "obj_target")
        default: nil
        }
    }

    /// Slope (dy/dd) of the surface an object stands on: a platform's own slope or the base ground.
    func slopeV2(_ v2: CourseV2, _ d: Double, _ x: Double, _ y: Double) -> Double {
        if let p = v2.platformAt(d, x), abs(p.top - y) < 0.3 { return (p.p.y1 - p.p.y0) / (p.p.d1 - p.p.d0) }
        return (v2.baseY(d + 0.5) - v2.baseY(d - 0.5))
    }

    /// Clockwork Castle has a kicker of its own: unit size, origin at the lip (the others: middle of the ramp).
    func ownKicker(_ v2: CourseV2) -> Bool { v2.artDir == "clockwork" }

    func makeObjectV2(_ o: CourseV2Data.Object) -> Entity? {
        let holder = Entity()
        if o.type == "kicker" {
            guard o.style != "skijump" else { return holder }      // the ski-jump deck is part of the map
            guard o.on?.text == nil else { return holder }         // slides with its platform: MovingThings draws it
            if ownKicker(v2) {
                guard let m = Art3D.shared.instance("\(v2.artDir)/objects", "kicker") else { return nil }
                m.scale = [Float(o.width ?? 3), Float(o.lipHeight ?? 1), Float(o.rampLength ?? 4)]
                holder.addChild(m)
                return holder
            }
            let wide = (o.width ?? 3) > 6.5
            guard let m = Art3D.shared.instance("summit/objects", wide ? "obj_kickerWide" : "obj_kicker") else { return nil }
            m.scale = [Float((o.width ?? 3) / (wide ? 12 : 3)), Float(o.lipHeight ?? 1), Float((o.rampLength ?? 4) / 4)]
            SnowLook.applyRamp(to: m)
            holder.addChild(m)
            return holder
        }
        guard let k = modelV2(o.type), let m = Art3D.shared.instance(k.dir, k.name) else { return nil }
        holder.addChild(m)
        if o.type == "log", let x0 = o.x0, let x1 = o.x1 { m.scale = [Float((x1 - x0) * 1.04 / 6.82), 1, 1] }
        if let r = TrackV2.radius[o.type] {
            let w = Float(r * 2.4)
            let b = ModelEntity(mesh: Art3D.shared.groundPlane(w, w * 0.8), materials: [blobMat])
            b.position = [0, 0.03, 0]
            RideModels.noShadow(b)
            holder.addChild(b)
        }
        return holder
    }

    func updateObjectsV2(_ c: RideController, _ v2: CourseV2, st: RideState, pipD: Double) {
        let taken = c.sim.taken
        let t = st.t
        var seen = Set<String>()
        for o in v2.objects(between: pipD - 8, pipD + Self.farObjects) {
            let hit = taken.contains(o.id)
            let pickup = o.type == "coin" || o.type == "gem" || o.type == "goldenFlake"
            if hit && pickup { continue }
            seen.insert(o.id)
            let e: Entity
            if let existing = objectEntities[o.id] { e = existing } else {
                guard let n = makeObjectV2(o) else { continue }
                objectEntities[o.id] = n
                root.addChild(n)
                e = n
            }
            var d = o.d, y = o.y
            var rot = yawQ(v2.heading(o.d))
            switch o.type {
            case "coin", "gem":
                y += -0.3 + (reduceMotion ? 0 : 0.12 * sin(t * 4 + o.d))
                if !reduceMotion { rot = rot * simd_quatf(angle: Float(t * 3.1 + o.d), axis: [0, 1, 0]) }
            case "goldenFlake":
                y += -0.25 + (reduceMotion ? 0 : 0.12 * sin(t * 3 + o.d))
                if !reduceMotion { rot = rot * simd_quatf(angle: Float(sin(t * 1.4 + o.d) * 0.5), axis: [0, 1, 0]) }
            case "boostPad", "crystalPad":
                d = o.d + 1.5
                y = v2.padHeight(d, o.x, file: o.y)
                rot = rot * simd_quatf(angle: Float(atan(slopeV2(v2, d, o.x, y))), axis: [1, 0, 0])
                if v2.platformAt(d, o.x, below: y + 0.1) == nil {      // tilted with the snow in banked turns
                    rot = rot * simd_quatf(angle: Float(v2.wallAngle(d, o.x) - v2.bank(d)), axis: [0, 0, 1])
                }
            case "kicker":
                if ownKicker(v2) {
                    rot = rot * simd_quatf(angle: Float(atan(slopeV2(v2, d, o.x, y))), axis: [1, 0, 0])
                    break
                }
                let rl = o.rampLength ?? 4
                d = o.d - rl / 2
                y = v2.ground(d, o.x, below: o.y + 0.3).y
                rot = rot * simd_quatf(angle: Float(atan(slopeV2(v2, d, o.x, y))), axis: [1, 0, 0])
            case "target":
                rot = rot * simd_quatf(angle: Float(atan(slopeV2(v2, o.d, o.x, o.y))), axis: [1, 0, 0])
                y += 0.02
            case "ring":
                break   // upright, yaw only (map review note 1); origin = ring centre
            default: break
            }
            if hit && TrackV2.radius[o.type] != nil {
                let side: Float = o.x > st.x ? -1 : 1
                rot = rot * simd_quatf(angle: side * 1.1, axis: [0, 0, 1])
            }
            let ox = o.type == "log" ? ((o.x0 ?? 0) + (o.x1 ?? 0)) / 2 : o.x
            e.position = v2.world(d, ox, y)
            e.orientation = rot
            let z = o.d - pipD
            var op = Float(max(0, min(1, (Self.farObjects - z) / (Self.farObjects - CameraRig.fogStart))))
            if hit && TrackV2.radius[o.type] != nil { op = min(op, 0.6) }
            setOpacity(e, op)
        }
        for (id, e) in objectEntities where !seen.contains(id) { e.removeFromParent(); objectEntities[id] = nil }
    }

    func updateSceneryV2(_ v2: CourseV2, pipD: Double) {
        var seen = Set<String>()
        for (i, s) in (v2.data.scenery ?? []).enumerated() where s.d > pipD - Self.v2Behind && s.d < pipD + Self.v2Ahead {
            let key = "v2s\(i)"
            seen.insert(key)
            if scenery[key] == nil {
                let prefix = String(s.asset.split(separator: "_", maxSplits: 1).first ?? "world1")
                let dir = prefix.hasPrefix("world") ? "worlds/\(prefix)" : "\(v2.artDir)/assets"
                guard let model = Art3D.shared.instance(dir, s.asset), s.pos.count == 3 else { continue }
                let n: Entity
                if s.asset == "timber_waterwheel" {
                    // turns about its hub (0, 6.9, 0), axle across the track (map review note)
                    n = Entity()
                    let hub = Entity()
                    hub.position = [0, 6.9, 0]
                    model.position = [0, -6.9, 0]
                    hub.addChild(model)
                    n.addChild(hub)
                    spinners.append(hub)
                } else { n = model }
                n.position = [Float(s.pos[0]), Float(s.pos[1]), Float(s.pos[2])]
                n.orientation = simd_quatf(angle: Float(s.yaw), axis: [0, 1, 0])
                n.scale = SIMD3(repeating: Float(s.scale))
                scenery[key] = n
                root.addChild(n)
            }
            if let e = scenery[key] { setOpacity(e, Float(max(0, min(1, (Self.v2Ahead - (s.d - pipD)) / 40)))) }
        }
        for (k, e) in scenery where !seen.contains(k) { e.removeFromParent(); scenery[k] = nil }
        spinners.removeAll { $0.parent?.parent == nil }
        if !reduceMotion {
            for h in spinners { h.orientation = simd_quatf(angle: Float(-time * 0.25 * 2 * .pi), axis: [1, 0, 0]) }
        }
    }

    func updateFinishV2(_ v2: CourseV2, pipD: Double) {
        let fd = controller?.course.length ?? v2.length
        if fd > pipD - 10 && fd < pipD + Self.v2Ahead {
            if finishV2 == nil, let e = Art3D.shared.instance("objects", "obj_finishArch") {
                e.position = v2.world(fd, 0, v2.baseY(fd))
                e.orientation = yawQ(v2.heading(fd))
                finishV2 = e
                root.addChild(e)
            }
        } else if let f = finishV2 { f.removeFromParent(); finishV2 = nil }
    }
}
