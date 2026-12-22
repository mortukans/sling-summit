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
    private init() { RideAtmosphere.prewarm() }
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
        let key = dir + "/" + name
        if let p = protos[key] { return p.clone(recursive: true) }
        guard !missing.contains(key), let u = url(dir, name, "usdz"), let e = try? Entity.load(contentsOf: u) else {
            missing.insert(key); return nil
        }
        if Self.gold.contains(name) { RideModels.matteMetal(e) }
        protos[key] = e
        return e.clone(recursive: true)
    }

    /// Gold models that read brown as metal with nothing to reflect (fix 6).
    private static let gold: Set<String> = ["obj_sling_t5", "sled_golden", "obj_coin_small"]

    /// The rider model: Pip (nil) or one of the Wardrobe riders, all on Pip's skeleton so every clip plays on them.
    func rider(_ key: String?) -> Entity? {
        if let key, let r = instance("riders", "rider_\(key)") { return r }
        return instance("pip", "pip")
    }

    /// Sling art tier for an upgrade level: t1 1–7, t2 8–15, t3 16–23, t4 24–31, t5 32+.
    static func slingTier(_ level: Int) -> Int {
        switch level { case ..<8: 1; case ..<16: 2; case ..<24: 3; case ..<32: 4; default: 5 }
    }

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
