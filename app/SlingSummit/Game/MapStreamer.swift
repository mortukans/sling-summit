// MapStreamer.swift
// Sling Summit — loads only the map chunks near Pip, with one shared copy of each texture, and the start apron.
// Owner: agent 11 (docs/OWNERS.md)
//
// A map folder is `Art3D/<dir>/`:
//   map/chunks.json   a list of {file, d0, d1}, or {"chunks": […], "landmarks": {file}}; without it <prefix>NN.usdz every 100 m
//   map/*.usdz        chunks at world position; the landmarks file stays loaded for the whole ride
//   textures/         (levels 6 and up) one copy of each chunk texture, named like the material: snow.jpg, and beside it
//                     snow_n.jpg (normal map), lava_e.jpg or props_glow.jpg (glow)
//   looks.json, lamps.json   light, sky, weather, lamps → RideLook.swift, RideWeather.swift

import RealityKit
import UIKit

// MARK: - Shared textures

/// The map files carry 12 px placeholders for the pictures they share (tools/slim_usdz.py: a new map file must go through it,
/// and a change to `slots` or `files` here belongs there too). After loading, materials point at one
/// shared `TextureResource` per file: `Art3D/<dir>/textures` if the map has that folder, else `Art3D/textures`.
/// Anything that does not match keeps its own texture.
@MainActor
final class SharedTextures {
    struct Key: Hashable { let url: URL; let isNormal: Bool }
    private struct Slots { var base: Key?; var emissive: Key?; var normal: Key? }

    private var cache: [Key: TextureResource] = [:]
    private var missing = Set<Key>()
    private var urls: [String: URL?] = [:]

    private func url(_ sub: String, _ file: String) -> URL? {
        let id = sub + "/" + file
        if let known = urls[id] { return known }
        let u = Bundle.main.url(forResource: file, withExtension: "jpg", subdirectory: sub)
        urls.updateValue(u, forKey: id)
        return u
    }

    private static func options(_ k: Key) -> TextureResource.CreateOptions { .init(semantic: k.isNormal ? .normal : .color) }

    private func texture(_ k: Key) -> TextureResource? {
        if let t = cache[k] { return t }
        guard !missing.contains(k), let t = try? TextureResource.load(contentsOf: k.url, withName: nil, options: Self.options(k)) else {
            missing.insert(k); return nil
        }
        cache[k] = t
        return t
    }

    /// Loads what a chunk will need without stopping the ride. `share` then finds everything ready.
    func prepare(_ keys: Set<Key>) async {
        for k in keys where cache[k] == nil && !missing.contains(k) {
            guard let t = try? await TextureResource(contentsOf: k.url, withName: nil, options: Self.options(k)) else { missing.insert(k); continue }
            if cache[k] == nil { cache[k] = t }
        }
    }

    /// Forgets every texture that no loaded chunk uses.
    func keep(only used: Set<Key>) { cache = cache.filter { used.contains($0.key) } }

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

    private func slots(_ dir: String, _ material: String) -> Slots? {
        guard !material.isEmpty else { return nil }
        let own = "Art3D/\(dir)/textures"
        if let base = url(own, material) {
            // Boiling's ground is painted per chunk (ground_NN_near / _far): nothing to share, let it go with its chunk
            if material.hasPrefix("ground_") { return nil }
            let glow = url(own, material + "_e") ?? url(own, material + "_glow") ?? base
            return Slots(base: Key(url: base, isNormal: false), emissive: Key(url: glow, isNormal: false),
                         normal: url(own, material + "_n").map { Key(url: $0, isNormal: true) })
        }
        guard let f = Self.files(dir, material), let base = url("Art3D/textures", f.base) else { return nil }
        return Slots(base: Key(url: base, isNormal: false),
                     emissive: Key(url: f.emissive.flatMap { url("Art3D/textures", $0) } ?? base, isNormal: false), normal: nil)     // the aurora road glows with its own colours
    }

    /// Calls `f` for every material of `root` that has a shared version.
    private func visit(_ root: Entity, dir: String, _ f: (ModelEntity, Int, PhysicallyBasedMaterial, Slots) -> Void) {
        RideModels.forEach(root) { m in
            guard let model = m.model else { return }
            // a material's name, or else the name of the mesh part (USD GeomSubset) or of the mesh drawn with it
            var parts: [Int: String]?
            for i in model.materials.indices {
                guard let p = model.materials[i] as? PhysicallyBasedMaterial else { continue }
                var name = p.name ?? ""
                if name.isEmpty {
                    if parts == nil {
                        var found: [Int: String] = [:]
                        for mm in model.mesh.contents.models { for part in mm.parts { found[part.materialIndex] = part.id } }
                        parts = found
                    }
                    name = parts?[i] ?? ""
                }
                let last = String(name.split(separator: "/").last ?? "")
                if let s = slots(dir, last) ?? slots(dir, m.name) { f(m, i, p, s) }
            }
        }
    }

    /// The shared textures `root` uses: only slots that carry a texture count.
    func keys(in root: Entity, dir: String) -> Set<Key> {
        var out = Set<Key>()
        visit(root, dir: dir) { _, _, p, s in
            if p.baseColor.texture != nil, let k = s.base { out.insert(k) }
            if p.emissiveColor.texture != nil, let k = s.emissive { out.insert(k) }
            if p.normal.texture != nil, let k = s.normal { out.insert(k) }
        }
        return out
    }

    /// Returns how many materials now use a shared texture.
    @discardableResult
    func share(_ root: Entity, dir: String) -> Int {
        var shared = 0
        visit(root, dir: dir) { m, i, material, s in
            var p = material
            var changed = false
            if var t = p.baseColor.texture, let k = s.base, let r = texture(k) { t.resource = r; p.baseColor.texture = t; changed = true; shared += 1 }
            if var t = p.emissiveColor.texture, let k = s.emissive, let r = texture(k) { t.resource = r; p.emissiveColor.texture = t; changed = true }
            if var t = p.normal.texture, let k = s.normal, let r = texture(k) { t.resource = r; p.normal.texture = t; changed = true }
            if changed { m.model?.materials[i] = p }
        }
        return shared
    }
}

// MARK: - Chunk list

/// `map/chunks.json` in either shape: a plain list (timber, aurora, express) or an object with `chunks` (levels 6 and up).
struct ChunkList: Decodable {
    struct Chunk: Decodable { let file: String; let d0: Double; let d1: Double }
    struct Landmarks: Decodable { let file: String }
    let chunks: [Chunk]
    let landmarks: Landmarks?
    private enum Keys: String, CodingKey { case chunks, landmarks }

    init(from decoder: Decoder) throws {
        if let list = try? decoder.singleValueContainer().decode([Chunk].self) { chunks = list; landmarks = nil; return }
        let c = try decoder.container(keyedBy: Keys.self)
        chunks = try c.decode([Chunk].self, forKey: .chunks)
        landmarks = try c.decodeIfPresent(Landmarks.self, forKey: .landmarks)
    }

    /// "map/clockwork_chunk_00.usdz" or "timber_chunk_00.usdz" → the resource name in `map/`.
    static func resource(_ file: String) -> String { ((file as NSString).lastPathComponent as NSString).deletingPathExtension }
}

// MARK: - Streaming

/// Loads only the chunks from 100 m behind Pip to 300 m ahead (MAPS Performance). Chunks Pip is about to reach
/// load at once; the rest load in the background, one at a time, nearest first.
@MainActor
final class MapStreamer {
    private struct Chunk { let url: URL; let d0: Double; let d1: Double }
    private struct Live { let entity: Entity; let textures: Set<SharedTextures.Key> }
    private let dir: String
    private let parent: Entity
    private let chunks: [Chunk]
    private let textures = SharedTextures()
    private var live: [Int: Live] = [:]
    private var loading: Int?               // the one chunk on its way in the background
    private var broken = Set<Int>()         // files that would not load: don't try again every frame
    private var landmarks: Live?            // towers and peaks seen from everywhere (clockwork)
    private var apron: Entity?
    /// Sky, lamps and weather of a map with its own looks.json (levels 6 and up); nil on the others.
    private(set) var weather: RideWeather?
    private var lastD = 0.0
    private static let behind = 100.0, ahead = 300.0

    init(dir: String, prefix: String, courseEnd: Double, parent: Entity) {
        self.dir = dir
        self.parent = parent
        let sub = "Art3D/\(dir)/map"
        var landmarksFile: String?
        if let u = Bundle.main.url(forResource: "chunks", withExtension: "json", subdirectory: sub),
           let data = try? Data(contentsOf: u), let list = try? JSONDecoder().decode(ChunkList.self, from: data) {
            chunks = list.chunks.compactMap { s in
                Bundle.main.url(forResource: ChunkList.resource(s.file), withExtension: "usdz", subdirectory: sub).map { Chunk(url: $0, d0: s.d0, d1: s.d1) }
            }
            landmarksFile = list.landmarks.map { ChunkList.resource($0.file) }
        } else {
            var out: [Chunk] = []
            while let u = Bundle.main.url(forResource: prefix + String(format: "%02d", out.count), withExtension: "usdz", subdirectory: sub) {
                let d0 = Double(out.count) * 100
                out.append(Chunk(url: u, d0: d0, d1: min(courseEnd, d0 + 100)))
            }
            chunks = out
        }
        // fix 7: the slope behind the sling, at the origin with the map (levels 1–5; later maps have it in chunk 0)
        if let u = Bundle.main.url(forResource: "\(dir)_start_apron", withExtension: "usdz", subdirectory: "Art3D/\(dir)"),
           let e = try? Entity.load(contentsOf: u) {
            textures.share(e, dir: dir)
            SnowLook.apply(to: e, dir: dir)
            parent.addChild(e)
            apron = e
        }
        if let f = landmarksFile, let u = Bundle.main.url(forResource: f, withExtension: "usdz", subdirectory: sub),
           let e = try? Entity.load(contentsOf: u) {
            landmarks = prepared(e)
            RideModels.forEach(e) { RideModels.noShadow($0) }       // one 99,000-triangle model: keep it out of the shadow pass
            parent.addChild(e)
        }
        let look = RideLook(dir: dir)
        if let own = look.own, !chunks.isEmpty {
            weather = RideWeather(dir: dir, look: look, own: own, parent: parent, textures: textures)
        }
    }

    /// true = the map folder is missing or has no chunks: don't start a ride on it.
    var isEmpty: Bool { chunks.isEmpty }
    /// Chunk files that would not load (0 in a healthy build).
    var failed: Int { broken.count }

    func update(pipD: Double) {
        let jumped = live.isEmpty || abs(pipD - lastD) > 50                  // start, restart, test jump
        lastD = pipD
        stream(pipD, now: jumped ? 120 : 60)
        apron?.isEnabled = pipD < 150
        weather?.update(pipD: pipD)
    }

    /// Chunks that begin within `now` metres can't wait for the background.
    private func stream(_ pipD: Double, now: Double) {
        var gone = false
        for (i, l) in live where !wanted(chunks[i], pipD, slack: 20) { l.entity.removeFromParent(); live[i] = nil; gone = true }
        if gone { forgetTextures() }
        for (i, c) in chunks.enumerated() where live[i] == nil && !broken.contains(i) && wanted(c, pipD) {
            if c.d1 > pipD - 20 && c.d0 < pipD + now {
                if let e = try? Entity.load(contentsOf: c.url) { add(i, e) } else { broken.insert(i) }
            } else if loading == nil {
                loading = i
                fetch(i, c.url)
            }
        }
    }

    private func fetch(_ i: Int, _ url: URL) {
        Task { [weak self] in
            let e = try? await Entity(contentsOf: url)
            guard let self else { return }
            if let e { await self.textures.prepare(self.textures.keys(in: e, dir: self.dir)) }
            self.loaded(i, e)
        }
    }

    private func wanted(_ c: Chunk, _ d: Double, slack: Double = 0) -> Bool {
        c.d1 > d - Self.behind - slack && c.d0 < d + Self.ahead + slack
    }

    private func loaded(_ i: Int, _ e: Entity?) {
        loading = nil
        guard let e else { broken.insert(i); return }
        if live[i] == nil, wanted(chunks[i], lastD, slack: 20) { add(i, e) }
        forgetTextures()
    }

    private func add(_ i: Int, _ e: Entity) {
        live[i] = prepared(e)
        parent.addChild(e)
    }

    /// Everything a freshly loaded map file goes through before it is shown.
    private func prepared(_ e: Entity) -> Live {
        let used = textures.keys(in: e, dir: dir)
        textures.share(e, dir: dir)
        SnowLook.apply(to: e, dir: dir)
        // tunnels and buildings are authored double-sided: never see the sky through a wall from inside
        RideModels.forEach(e) { m in
            guard m.name.hasPrefix("structures") || (dir == "stormridge" && m.name == "props"), var model = m.model else { return }
            for k in model.materials.indices {
                guard var p = model.materials[k] as? PhysicallyBasedMaterial else { continue }
                p.faceCulling = .none
                model.materials[k] = p
            }
            m.model = model
        }
        return Live(entity: e, textures: used)
    }

    /// Memory at the end of a ride must not be higher than at 500 m: textures go when their last chunk goes.
    private func forgetTextures() {
        guard loading == nil else { return }        // the chunk on its way may already have its textures ready
        textures.keep(only: live.values.reduce(into: landmarks?.textures ?? []) { $0.formUnion($1.textures) })
    }
}
