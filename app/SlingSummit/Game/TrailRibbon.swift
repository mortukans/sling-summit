// TrailRibbon.swift
// Sling Summit — the soft track the tube leaves in the snow.
// Owner: agent 6 (docs/OWNERS.md)

import Metal
import RealityKit
import UIKit

/// A soft ribbon on the snow behind the tube: #A9C3EC at 45 %, edges that fade over 15 cm, whole up to 6 m behind
/// Pip and gone at 14 m. A jump, ice, wood or rails leave a gap (review of build 14, fault 5).
@MainActor
final class TrailRibbon {
    let root = Entity()

    private struct Point { let left: SIMD3<Float>, right: SIMD3<Float>, at: Float, starts: Bool }
    private var points: [Point] = []            // every `spacing` metres, oldest first
    private var travelled: Float = 0            // metres Pip has moved, in the air too
    private var last: SIMD3<Float>?
    private var marking = false
    private var ribbon: ModelEntity?
    private var material: UnlitMaterial?
    private var light = SIMD3<Float>(repeating: 1)

    private static let halfWidth: Float = 0.45, softEdge: Float = 0.15
    private static let whole: Float = 6, gone: Float = 14, spacing: Float = 0.5
    private static let strength: Float = 0.45
    private static let color = UIColor(red: 169 / 255, green: 195 / 255, blue: 236 / 255, alpha: 1)

    init() {
        guard let t = VeilTexture.make(width: 48, height: 128, color: Self.color, alpha: { u, v in
            let fromEdge = min(u, 1 - u) * Self.halfWidth * 2
            let behind = (1 - v) * Self.gone
            return Self.strength * VeilTexture.smooth(fromEdge / Self.softEdge)
                * (1 - VeilTexture.smooth((behind - Self.whole) / (Self.gone - Self.whole)))
        }) else { return }
        var m = UnlitMaterial(applyPostProcessToneMap: false)       // tone mapping turned the old one beige
        m.color = .init(tint: .white, texture: VeilTexture.clamped(t))
        m.blending = .transparent(opacity: .init(scale: 1))
        m.faceCulling = .none
        material = m
    }

    /// Every frame. `right` lies in the snow surface; `leaves` = Pip rides on snow now; `light` (linear) darkens
    /// the trail together with the snow at night and in tunnels.
    func update(pos: SIMD3<Float>, right: SIMD3<Float>, leaves: Bool, light l: SIMD3<Float>) {
        let moved = last.map { simd_distance($0, pos) } ?? 0
        last = pos
        if moved > 6 { points.removeAll(); marking = false }        // restart or jump to a test spot
        else { travelled += moved }
        let side = right * Self.halfWidth
        if leaves {
            if !marking || travelled - (points.last?.at ?? -1) >= Self.spacing {
                points.append(Point(left: pos - side, right: pos + side, at: travelled, starts: !marking))
            }
        }
        marking = leaves
        points.removeAll { travelled - $0.at > Self.gone + Self.spacing }
        relight(l)
        draw(head: leaves ? Point(left: pos - side, right: pos + side, at: travelled, starts: false) : nil)
    }

    private func relight(_ l: SIMD3<Float>) {
        guard simd_reduce_max(simd_abs(l - light)) > 0.01 else { return }
        light = l
        guard var m = material else { return }
        m.color = .init(tint: RideLook.color(l), texture: m.color.texture)
        material = m
        ribbon?.model?.materials = [m]
    }

    /// The ribbon is one mesh that is written over. A new MeshResource per frame left over a gigabyte behind on the graphics
    /// chip in a single ride.
    private struct Vertex { var x, y, z, nx, ny, nz, u, v: Float }
    private static let maxPoints = 48                   // 14.5 m with one point every 0.5 m, and some gaps
    private var mesh: LowLevelMesh?
    private var drawn: (count: Int, travelled: Float, head: SIMD3<Float>?) = (0, -1, nil)

    private func draw(head: Point?) {
        let now = (count: points.count, travelled: travelled, head: head?.left)
        if now == drawn { return }                      // standing still: nothing to do
        drawn = now
        var all = points
        if let head, let p = points.last, head.at - p.at > 0.01 { all.append(head) }
        all = all.suffix(Self.maxPoints)
        var vertices: [Vertex] = [], idx: [UInt32] = []
        for (i, p) in all.enumerated() {
            let v = 1 - min(1, (travelled - p.at) / Self.gone)
            vertices.append(Vertex(x: p.left.x, y: p.left.y, z: p.left.z, nx: 0, ny: 1, nz: 0, u: 0, v: v))
            vertices.append(Vertex(x: p.right.x, y: p.right.y, z: p.right.z, nx: 0, ny: 1, nz: 0, u: 1, v: v))
            if i > 0 && !p.starts {
                let a = UInt32((i - 1) * 2), b = a + 1, c = a + 2, d = a + 3
                idx += [a, c, b, b, c, d]
            }
        }
        guard !idx.isEmpty, let mesh = ready() else { ribbon?.isEnabled = false; return }
        mesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            vertices.withUnsafeBytes { raw.copyMemory(from: $0) }
        }
        mesh.withUnsafeMutableIndices { raw in
            idx.withUnsafeBytes { raw.copyMemory(from: $0) }
        }
        var low = all[0].left, high = all[0].left
        for p in all { low = simd_min(low, simd_min(p.left, p.right)); high = simd_max(high, simd_max(p.left, p.right)) }
        mesh.parts.replaceAll([LowLevelMesh.Part(indexOffset: 0, indexCount: idx.count, topology: .triangle, materialIndex: 0,
                                                 bounds: BoundingBox(min: low - 0.1, max: high + 0.1))])
        ribbon?.isEnabled = true
    }

    /// Makes the mesh and its entity on the first trail.
    private func ready() -> LowLevelMesh? {
        if let mesh { return mesh }
        guard let m = material else { return nil }
        let descriptor = LowLevelMesh.Descriptor(
            vertexCapacity: Self.maxPoints * 2,
            vertexAttributes: [.init(semantic: .position, format: .float3, layoutIndex: 0, offset: 0),
                               .init(semantic: .normal, format: .float3, layoutIndex: 0, offset: 12),
                               .init(semantic: .uv0, format: .float2, layoutIndex: 0, offset: 24)],
            vertexLayouts: [.init(bufferIndex: 0, bufferOffset: 0, bufferStride: MemoryLayout<Vertex>.stride)],
            indexCapacity: Self.maxPoints * 6,
            indexType: .uint32)
        guard let made = try? LowLevelMesh(descriptor: descriptor), let resource = try? MeshResource(from: made) else { return nil }
        let r = ModelEntity(mesh: resource, materials: [m])
        RideModels.noShadow(r)
        root.addChild(r)
        ribbon = r
        mesh = made
        return made
    }

    // MARK: where Pip leaves a trail

    /// Platforms with snow on top; the others are bare wood, planks or crystal.
    private static let snowyPlatforms: Set<String> = ["roof", "container", "icePillar", "iceFloe", "millHall", "logShed",
                                                      "dryKiln", "sawShed", "lanternRoof", "canopy"]
    /// Stretches without snow: wooden flume and decks, the hollow log, tunnels, the aurora road.
    private static let bareSections: Set<String> = ["flume", "deck", "hollow", "tunnel", "aurora"]
    /// Rails between the sleepers on Runaway Express, measured from the map models.
    private static let rails: [String: [ClosedRange<Double>]] = ["express": [120...492, 760...860, 955...1258]]

    /// Only snow takes a trail: never ice, wood or rails. `platform` = kind of the platform under Pip, or nil.
    static func isSnow(_ v2: CourseV2, d: Double, x: Double, platform: String?) -> Bool {
        if let platform { return snowyPlatforms.contains(platform) }
        guard v2.surface(d, x) != "ice", !bareSections.contains(v2.section(d)) else { return false }
        return !(rails[v2.artDir] ?? []).contains { $0.contains(d) }
    }

    /// Night and tunnels: the same step below the snow's own brightness as by day (measured on Crystal Observatory).
    static func light(_ s: LookSample) -> SIMD3<Float> {
        let night = SIMD3<Float>(0.26, 0.38, 0.58)
        let day: Float = 1 - s.night, outside: Float = 1 - 0.8 * s.indoor
        let mix: SIMD3<Float> = SIMD3<Float>(repeating: day) + night * s.night
        return mix * outside
    }
}
