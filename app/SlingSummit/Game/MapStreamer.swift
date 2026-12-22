// MapStreamer.swift
// Sling Summit — loads only the map chunks near Pip, with one shared copy of each texture, and the start apron.
// Owner: agent 11 (docs/OWNERS.md)

import RealityKit
import UIKit

// MARK: - Map chunks: streaming and shared textures

/// Every chunk USDZ carries its own copy of the same textures (fix 2). After loading, materials point at one
/// shared `TextureResource` per file in `Art3D/textures`. Anything that does not match keeps its own texture.
@MainActor
final class SharedTextures {
    private var cache: [String: TextureResource] = [:]
    private var missing = Set<String>()

    private func texture(_ file: String) -> TextureResource? {
        if let t = cache[file] { return t }
        guard !missing.contains(file),
              let u = Bundle.main.url(forResource: file, withExtension: "jpg", subdirectory: "Art3D/textures"),
              let t = try? TextureResource.load(contentsOf: u, withName: nil, options: .init(semantic: .color)) else {
            missing.insert(file); return nil
        }
        cache[file] = t
        return t
    }

    /// Chunk material name → shared base colour (and emissive) file, read from the USDZ materials with usd-core.
    private static func files(_ dir: String, _ material: String) -> (base: String, emissive: String?)? {
        let generic = ["track_packed": "packed_v2", "terrain_snow": "snow_v2", "snowbank": "snowbank_v2", "ice": "ice_v2",
                       "cliff_ice_rock": "cliff_v2", "deep_snow": "deep_v2", "halfpipe_wall": "wall_v2", "lake_ice": "lake_v2"]
        if let s = generic[material] { return ("tex_\(dir)_\(s)", nil) }
        switch (dir, material) {
        case ("timber", "strips"): return ("tex_timber_paint", nil)
        case ("timber", "glow"): return ("tex_timber_paint", "tex_timber_paint")
        case ("timber", _) where material.hasPrefix("sign") || material.hasPrefix("world2_"): return ("tex_timber_\(material)", nil)
        case ("express", "strips"): return ("tex_express_trees", nil)
        case ("express", "props"): return ("tex_express_atlas", "tex_express_emissive")
        case ("aurora", "aurora_road_top"), ("aurora", "star_stream"): return ("tex_aurora_road", nil)
        default: return nil
        }
    }

    /// Returns how many materials now use a shared texture.
    @discardableResult
    func share(_ root: Entity, dir: String) -> Int {
        var shared = 0
        RideModels.forEach(root) { m in
            guard var model = m.model else { return }
            // a material's name, or else the name of the mesh part (USD GeomSubset) drawn with it
            var parts: [Int: String] = [:]
            for mm in model.mesh.contents.models { for part in mm.parts { parts[part.materialIndex] = part.id } }
            var changed = false
            for i in model.materials.indices {
                guard var p = model.materials[i] as? PhysicallyBasedMaterial else { continue }
                let own = p.name ?? ""
                let name = String((own.isEmpty ? parts[i] ?? "" : own).split(separator: "/").last ?? "")
                guard let f = Self.files(dir, name) else { continue }
                if var t = p.baseColor.texture, let s = texture(f.base) { t.resource = s; p.baseColor.texture = t; changed = true; shared += 1 }
                if let e = f.emissive, var t = p.emissiveColor.texture, let s = texture(e) { t.resource = s; p.emissiveColor.texture = t; changed = true }
                model.materials[i] = p
            }
            if changed { m.model = model }
        }
        return shared
    }
}

/// Loads only the chunks from 100 m behind Pip to 300 m ahead (MAPS Performance). Chunks Pip is about to reach
/// load at once; the rest load in the background. Works for any map folder: `<dir>/map/chunks.json`, or
/// `<prefix>NN.usdz` every 100 m.
@MainActor
final class MapStreamer {
    private struct Chunk { let url: URL; let d0: Double; let d1: Double }
    private struct Spec: Decodable { let file: String; let d0: Double; let d1: Double }
    private let dir: String
    private let parent: Entity
    private let chunks: [Chunk]
    private let textures = SharedTextures()
    private var live: [Int: Entity] = [:]
    private var loading = Set<Int>()
    private var apron: Entity?
    private var lastD = 0.0
    private static let behind = 100.0, ahead = 300.0

    init(dir: String, prefix: String, courseEnd: Double, parent: Entity) {
        self.dir = dir
        self.parent = parent
        let sub = "Art3D/\(dir)/map"
        if let u = Bundle.main.url(forResource: "chunks", withExtension: "json", subdirectory: sub),
           let data = try? Data(contentsOf: u), let specs = try? JSONDecoder().decode([Spec].self, from: data) {
            chunks = specs.compactMap { s in
                let name = (s.file as NSString).deletingPathExtension
                return Bundle.main.url(forResource: name, withExtension: "usdz", subdirectory: sub).map { Chunk(url: $0, d0: s.d0, d1: s.d1) }
            }
        } else {
            var out: [Chunk] = []
            while let u = Bundle.main.url(forResource: prefix + String(format: "%02d", out.count), withExtension: "usdz", subdirectory: sub) {
                let d0 = Double(out.count) * 100
                out.append(Chunk(url: u, d0: d0, d1: min(courseEnd, d0 + 100)))
            }
            chunks = out
        }
        // fix 7: the slope behind the sling, at the origin with the map
        if let u = Bundle.main.url(forResource: "\(dir)_start_apron", withExtension: "usdz", subdirectory: "Art3D/\(dir)"),
           let e = try? Entity.load(contentsOf: u) {
            textures.share(e, dir: dir)
            SnowLook.apply(to: e, dir: dir)
            parent.addChild(e)
            apron = e
        }
    }

    var isEmpty: Bool { chunks.isEmpty }

    func update(pipD: Double) {
        lastD = pipD
        for (i, c) in chunks.enumerated() where live[i] == nil && wanted(c, pipD) {
            if c.d1 > pipD - 20 && c.d0 < pipD + 120 {
                if let e = try? Entity.load(contentsOf: c.url) { add(i, e) }       // needed now (start, restart, jump)
            } else if !loading.contains(i) {
                loading.insert(i)
                let url = c.url
                Task { [weak self] in
                    let e = try? await Entity(contentsOf: url)
                    self?.loaded(i, e)
                }
            }
        }
        for (i, e) in live where !wanted(chunks[i], pipD, slack: 20) { e.removeFromParent(); live[i] = nil }
        apron?.isEnabled = pipD < 150
    }

    private func wanted(_ c: Chunk, _ d: Double, slack: Double = 0) -> Bool {
        c.d1 > d - Self.behind - slack && c.d0 < d + Self.ahead + slack
    }

    private func loaded(_ i: Int, _ e: Entity?) {
        loading.remove(i)
        guard let e, live[i] == nil, wanted(chunks[i], lastD, slack: 20) else { return }
        add(i, e)
    }

    private func add(_ i: Int, _ e: Entity) {
        textures.share(e, dir: dir)
        SnowLook.apply(to: e, dir: dir)
        // tunnels and buildings are authored double-sided: never see the sky through a wall from inside
        RideModels.forEach(e) { m in
            guard m.name.hasPrefix("structures"), var model = m.model else { return }
            for k in model.materials.indices {
                guard var p = model.materials[k] as? PhysicallyBasedMaterial else { continue }
                p.faceCulling = .none
                model.materials[k] = p
            }
            m.model = model
        }
        parent.addChild(e)
        live[i] = e
    }
}
