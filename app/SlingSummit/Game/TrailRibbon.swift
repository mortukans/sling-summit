// TrailRibbon.swift
// Sling Summit — the soft track the tube leaves in the snow.
// Owner: agent 6 (docs/OWNERS.md)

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

    private func draw(head: Point?) {
        var all = points
        if let head, let p = points.last, head.at - p.at > 0.01 { all.append(head) }
        var pos: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = [], idx: [UInt32] = []
        for (i, p) in all.enumerated() {
            pos.append(p.left); pos.append(p.right)
            let v = 1 - min(1, (travelled - p.at) / Self.gone)
            uv.append([0, v]); uv.append([1, v])
            if i > 0 && !p.starts {
                let a = UInt32((i - 1) * 2), b = a + 1, c = a + 2, d = a + 3
                idx += [a, c, b, b, c, d]
            }
        }
        guard !idx.isEmpty, let m = material else { ribbon?.isEnabled = false; return }
        var desc = MeshDescriptor(name: "trail")
        desc.positions = MeshBuffers.Positions(pos)
        desc.normals = MeshBuffers.Normals([SIMD3<Float>](repeating: [0, 1, 0], count: pos.count))
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uv)
        desc.primitives = .triangles(idx)
        guard let mesh = try? MeshResource.generate(from: [desc]) else { return }
        if let r = ribbon {
            r.model?.mesh = mesh
            r.isEnabled = true
        } else {
            let r = ModelEntity(mesh: mesh, materials: [m])
            RideModels.noShadow(r)
            root.addChild(r)
            ribbon = r
        }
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
