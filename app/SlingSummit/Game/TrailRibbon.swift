// TrailRibbon.swift
// Sling Summit — the groove ribbon behind the tube.
// Owner: agent 6 (docs/OWNERS.md)

import SwiftUI
import RealityKit
import Combine
import UIKit
import Metal

/// A soft groove ribbon behind the tube: points every 0.5 m on the ground; a jump starts a new
/// segment, and old segments fade out.
@MainActor
final class TrailRibbon {
    let root = Entity()
    private var edges: [(SIMD3<Float>, SIMD3<Float>)] = []
    private var current: ModelEntity?
    private var old: [(e: ModelEntity, born: Double)] = []
    private var last: SIMD3<Float>?
    private var material: UnlitMaterial

    init() {
        let r = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 4))
        let img = r.image { ctx in
            let c1 = UIColor(red: 0.55, green: 0.66, blue: 0.82, alpha: 0)
            let c2 = UIColor(red: 0.55, green: 0.66, blue: 0.82, alpha: 0.5)
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [c1.cgColor, c2.cgColor, c2.cgColor, c1.cgColor] as CFArray, locations: [0, 0.35, 0.65, 1])!
            ctx.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 32, y: 0), options: [])
        }
        var m = UnlitMaterial()
        if let cg = img.cgImage, let t = try? TextureResource.generate(from: cg, options: .init(semantic: .color)) {
            m.color = .init(tint: .white, texture: .init(t))
        } else {
            m.color = .init(tint: UIColor(red: 0.55, green: 0.66, blue: 0.82, alpha: 0.35))
        }
        m.blending = .transparent(opacity: 1.0)
        m.faceCulling = .none
        material = m
    }

    /// The designer's groove texture (tileable along V, alpha edges) replaces the plain gradient.
    func useMaterial(_ m: UnlitMaterial) {
        material = m
        vScale = 0.5
    }
    private var vScale: Float = 1

    func update(pos: SIMD3<Float>, right: SIMD3<Float>, onGround: Bool, time: Double) {
        // fade and drop old segments
        old.removeAll { item in
            let age = time - item.born
            if age > 3 { item.e.removeFromParent(); return true }
            item.e.components.set(OpacityComponent(opacity: Float(max(0, 1 - age / 3))))
            return false
        }
        guard onGround else {
            if let cur = current { old.append((cur, time)); current = nil }
            edges.removeAll(); last = nil
            return
        }
        if let l = last, simd_distance(l, pos) < 0.5 { return }
        if let l = last, simd_distance(l, pos) > 6 { // teleport (restart, second push): start fresh
            if let cur = current { old.append((cur, time)); current = nil }
            edges.removeAll()
        }
        last = pos
        let half = right * 0.45
        edges.append((pos - half, pos + half))
        if edges.count > 90 { edges.removeFirst(edges.count - 90) }
        guard edges.count >= 2 else { return }
        var p: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = [], n: [SIMD3<Float>] = [], idx: [UInt32] = []
        for (i, e) in edges.enumerated() {
            p.append(e.0); p.append(e.1)
            let v = Float(i) * 0.5 * vScale
            uv.append([0, v]); uv.append([1, v])
            n.append([0, 1, 0]); n.append([0, 1, 0])
            if i > 0 {
                let a = UInt32((i - 1) * 2), b = a + 1, c = a + 2, d = a + 3
                idx += [a, c, b, b, c, d]
            }
        }
        var desc = MeshDescriptor(name: "trail")
        desc.positions = MeshBuffers.Positions(p)
        desc.normals = MeshBuffers.Normals(n)
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uv)
        desc.primitives = .triangles(idx)
        guard let mesh = try? MeshResource.generate(from: [desc]) else { return }
        if let cur = current { cur.model?.mesh = mesh } else {
            let e = ModelEntity(mesh: mesh, materials: [material])
            root.addChild(e)
            current = e
        }
    }
}
