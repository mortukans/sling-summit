// SnowLook.swift
// Sling Summit — picture rules shared by the ride: snow colours that never burn out to pure white, and
// textures for see-through layers (fog, trail) that cannot bleed at their edges.
// Owner: agent 6 (docs/OWNERS.md)

import RealityKit
import UIKit
import Metal

/// Snow on roofs, pillars, floes and banks (review of build 14, fault 4).
@MainActor
enum SnowLook {
    /// #D3E2F7: the average colour of the open-snow texture, so a roof is as bright as the snow around it.
    static let cap = UIColor(red: 211 / 255, green: 226 / 255, blue: 247 / 255, alpha: 1)
    /// Brings the snowbank texture (224, 234, 246 on average) down to the same colour.
    static let bank = UIColor(red: 0.94, green: 0.962, blue: 1, alpha: 1)
    /// The ramps' white boards. Lighter than snow, so they still read as painted; the blue deck hardly changes.
    static let ramp = UIColor(red: 0.906, green: 0.945, blue: 0.99, alpha: 1)

    /// The tint for a chunk material, or nil to leave it alone. Aurora has its own dark night textures.
    static func tint(material: String, dir: String) -> UIColor? {
        if material.hasPrefix("snow_cap") || material.hasPrefix("hp_snow") { return cap }
        if material.hasPrefix("snowbank") && dir != "aurora" { return bank }
        return nil
    }

    /// Call once for every loaded map part, after its textures are shared.
    static func apply(to root: Entity, dir: String) {
        RideModels.forEach(root) { m in
            guard let model = m.model else { return }
            // a material's name, or else the name of the mesh part (USD GeomSubset) drawn with it
            var parts: [Int: String] = [:]
            for mm in model.mesh.contents.models { for part in mm.parts { parts[part.materialIndex] = part.id } }
            retint(m) { i, own in
                let name = String((own.isEmpty ? parts[i] ?? "" : own).split(separator: "/").last ?? "")
                return tint(material: name, dir: dir)
            }
        }
    }

    static func applyRamp(to root: Entity) {
        RideModels.forEach(root) { m in retint(m) { _, _ in ramp } }
    }

    private static func retint(_ m: ModelEntity, _ colour: (Int, String) -> UIColor?) {
        guard var model = m.model else { return }
        var changed = false
        for i in model.materials.indices {
            guard var p = model.materials[i] as? PhysicallyBasedMaterial, let c = colour(i, p.name ?? "") else { continue }
            p.baseColor = .init(tint: c, texture: p.baseColor.texture)
            model.materials[i] = p
            changed = true
        }
        if changed { m.model = model }
    }
}

/// Textures for see-through layers. Two rules keep out edges like the "grey wall" of build 14:
/// every texel has the full colour, also where it is invisible (nothing black can blend in), and the sampler
/// clamps, so the opaque edge never mixes with the invisible edge on the other side.
@MainActor
enum VeilTexture {
    /// `alpha(u, v)` with u from the left and v from the bottom, both 0…1 (as RealityKit's texture coordinates).
    static func make(width: Int, height: Int, color: UIColor = .white, alpha: (Float, Float) -> Float) -> TextureResource? {
        var r: CGFloat = 1, g: CGFloat = 1, b: CGFloat = 1, a: CGFloat = 1
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        let rgb = [r, g, b].map { UInt8(max(0, min(255, ($0 * 255).rounded()))) }
        var bytes = [UInt8]()
        bytes.reserveCapacity(width * height * 4)
        for y in 0..<height {
            let v = 1 - (Float(y) + 0.5) / Float(height)
            for x in 0..<width {
                let u = (Float(x) + 0.5) / Float(width)
                bytes.append(contentsOf: rgb)
                bytes.append(UInt8(max(0, min(255, (alpha(u, v) * 255).rounded()))))
            }
        }
        guard let data = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let img = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        return try? TextureResource.generate(from: img, options: .init(semantic: .color, mipmapsMode: .none))
    }

    /// Never repeats from top to bottom; `aroundU` lets a sky dome close its circle.
    static func clamped(_ t: TextureResource, aroundU: Bool = false) -> MaterialParameters.Texture {
        let d = MTLSamplerDescriptor()
        d.sAddressMode = aroundU ? .repeat : .clampToEdge
        d.tAddressMode = .clampToEdge
        d.minFilter = .linear
        d.magFilter = .linear
        d.mipFilter = .notMipmapped
        return MaterialParameters.Texture(t, sampler: .init(d))
    }

    static func smooth(_ x: Float) -> Float { let k = max(0, min(1, x)); return k * k * (3 - 2 * k) }
}
