// Art3D.swift
// Sling Summit — the 3D asset cache: models, textures, clips (one copy per app session).
// Owner: agent 5 (docs/OWNERS.md)

import SwiftUI
import RealityKit
import Combine
import UIKit
import Metal

// MARK: - Asset cache (lives for the whole app session)

@MainActor
final class Art3D {
    static let shared = Art3D()
    private init() {}
    private var protos: [String: Entity] = [:]
    private var textures: [String: TextureResource] = [:]
    private var clips: [String: Clip] = [:]
    private var missing = Set<String>()

    struct Clip { let path: [String]; let anim: AnimationResource; let loops: Bool }

    static var available: Bool {
        Bundle.main.url(forResource: "pip", withExtension: "usdz", subdirectory: "Art3D/pip") != nil
    }

    private func url(_ dir: String, _ name: String, _ ext: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Art3D/\(dir)")
    }

    func instance(_ dir: String, _ name: String) -> Entity? {
        model(dir + "/" + name) { url(dir, name, "usdz") }
    }

    private func model(_ key: String, at url: () -> URL?) -> Entity? {
        if let p = protos[key] { return p.clone(recursive: true) }
        guard !missing.contains(key), let u = url(), let e = try? Entity.load(contentsOf: u) else {
            missing.insert(key); return nil
        }
        if let name = key.split(separator: "/").last, Self.gold.contains(String(name)) { RideModels.matteMetal(e) }
        shareObjectTextures(e, key: key)
        // the golden flake's glow, steam, smoke and geyser jets: soft pictures that must not cut a square out of the fog
        if key.hasSuffix("/obj_flake") || key.hasPrefix("boiling/objects/") { RideModels.seeThrough(e, order: key.hasSuffix("obj_geyserPlume") ? 44 : 45) }
        protos[key] = e
        return e.clone(recursive: true)
    }

    /// The files in `<map>/objects` use the map's pictures (19 files the same one on Runaway Express). They share one copy;
    /// inside the files there are only 12 px placeholders (tools/slim_usdz.py). Only the objects of the map ridden last stay
    /// in memory.
    private func shareObjectTextures(_ e: Entity, key: String) {
        let parts = key.split(separator: "/").map(String.init)
        guard parts.count == 3, parts[1] == "objects", ["timber", "express", "clockwork", "boiling", "stormridge"].contains(parts[0]) else { return }
        if objectMap != parts[0] {
            if let old = objectMap { for k in protos.keys.filter({ $0.hasPrefix(old + "/objects/") }) { protos[k] = nil } }
            objectMap = parts[0]
            objectTextures = SharedTextures()
        }
        objectTextures.share(e, dir: parts[0])
    }
    private var objectMap: String?
    private var objectTextures = SharedTextures()

    /// Gold models that read brown as metal with nothing to reflect (fix 6).
    private static let gold: Set<String> = ["sled_golden", "obj_coin_small"]

    /// The rider model: Pip (nil) or one of the Wardrobe riders, all on Pip's skeleton so every clip plays on them.
    func rider(_ key: String?) -> Entity? {
        if let key, let r = instance("riders", "rider_\(key)") { return r }
        return instance("pip", "pip")
    }

    // MARK: slings and sleds (Resources/gear: a set for every map, three looks each)

    /// The map's own sling or sled at an upgrade level (1–10), with its moving parts ready for GearMotion.update.
    /// Only the last sling and the last sled stay in the cache, so never more than the current map's models.
    func gear(_ kind: Gear, map: String, level: Int) -> Entity? {
        guard kind != .income else { return nil }
        let dir = kind.rawValue
        let own = GearLook.file(dir, map: map, level: level), frostfield = GearLook.file(dir, map: "summit", level: level)
        for file in own == frostfield ? [own] : [own, frostfield] {
            let key = "gear/\(dir)/\(file)"
            for old in protos.keys.filter({ $0.hasPrefix("gear/\(dir)/") && $0 != key }) { protos[old] = nil }
            if let e = model(key, at: { Bundle.main.url(forResource: file, withExtension: "usdz", subdirectory: "gear/\(dir)") }) {
                GearMotion.attach(to: e, parts: gearParts[file] ?? [:])
                GearEffects.attach(to: e, file: file)
                return e
            }
            NSLog("%@ is missing", key)
        }
        return nil
    }

    /// The key of the Wardrobe's Classic Tube, which everyone wears from the start: no sled of its own, so the map's sled shows.
    static let noWardrobeSled = "classic"
    /// The sled to show: the one worn from the Wardrobe wins over the map's own.
    func sled(worn key: String, map: String, level: Int) -> Entity? {
        if key != Self.noWardrobeSled, let s = instance("pip", "sled_\(key)") { return s }
        return gear(.sled, map: map, level: level) ?? instance("pip", "sled_classic")
    }

    /// gear/parts.json: the moving parts of every look 3.
    private(set) lazy var gearParts: GearParts = {
        guard let u = Bundle.main.url(forResource: "parts", withExtension: "json", subdirectory: "gear"),
              let d = try? Data(contentsOf: u), let p = try? JSONDecoder().decode(GearParts.self, from: d) else {
            NSLog("gear/parts.json is missing or broken"); return [:]
        }
        return p
    }()

    /// The slings and sleds in memory right now (tests).
    var gearInMemory: [String] { protos.keys.filter { $0.hasPrefix("gear/") } }

    func texture(_ dir: String, _ name: String) -> TextureResource? {
        let key = dir + "/" + name
        if let t = textures[key] { return t }
        guard !missing.contains(key), let u = url(dir, name, "png"),
              let t = try? TextureResource.load(contentsOf: u, withName: nil, options: .init(semantic: .color)) else {
            missing.insert(key); return nil
        }
        textures[key] = t
        return t
    }

    /// One clip per file (pip_<name>.usdz). One-shot clips hold their last frame.
    func clip(_ name: String, loops: Bool) -> Clip? {
        if let c = clips[name] { return c }
        guard !missing.contains("clip/" + name), let u = url("pip", "pip_\(name)", "usdz"),
              let root = try? Entity.load(contentsOf: u), let found = Self.firstAnimated(root, path: []) else {
            missing.insert("clip/" + name); return nil
        }
        var anim = found.1
        if loops {
            anim = anim.repeat()
        } else {
            var def = anim.definition
            def.fillMode = .forwards
            if let a = try? AnimationResource.generate(with: def) { anim = a }
        }
        let c = Clip(path: found.0, anim: anim, loops: loops)
        clips[name] = c
        return c
    }

    private static func firstAnimated(_ e: Entity, path: [String]) -> ([String], AnimationResource)? {
        if let a = e.availableAnimations.first { return (path, a) }
        for c in e.children {
            if let r = firstAnimated(c, path: path + [c.name]) { return r }
        }
        return nil
    }

    // shared meshes / materials
    private var planeMeshes: [String: MeshResource] = [:]
    func groundPlane(_ w: Float, _ d: Float) -> MeshResource {
        let k = "g\(w)x\(d)"
        if let m = planeMeshes[k] { return m }
        let m = MeshResource.generatePlane(width: w, depth: d)
        planeMeshes[k] = m
        return m
    }
    func uprightPlane(_ w: Float, _ h: Float) -> MeshResource {
        let k = "u\(w)x\(h)"
        if let m = planeMeshes[k] { return m }
        let m = MeshResource.generatePlane(width: w, height: h)
        planeMeshes[k] = m
        return m
    }

    static func unlit(_ t: TextureResource?, tint: UIColor = .white, tiled: Bool = false, transparent: Bool = false, twoSided: Bool = false) -> UnlitMaterial {
        var m = UnlitMaterial()
        if let t {
            if tiled {
                let d = MTLSamplerDescriptor()
                d.sAddressMode = .repeat; d.tAddressMode = .repeat
                d.minFilter = .linear; d.magFilter = .linear; d.mipFilter = .linear
                d.maxAnisotropy = 8
                m.color = .init(tint: tint, texture: .init(t, sampler: .init(d)))
            } else {
                m.color = .init(tint: tint, texture: .init(t))
            }
        } else {
            m.color = .init(tint: tint)
        }
        if transparent { m.blending = .transparent(opacity: 1.0) }
        if twoSided { m.faceCulling = .none }
        return m
    }
}
