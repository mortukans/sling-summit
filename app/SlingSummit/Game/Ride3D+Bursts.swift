// Ride3D+Bursts.swift
// Sling Summit — one-shot reactions to ride events: rider springs, camera shake, particle bursts.
// Owner: agent 5 (docs/OWNERS.md)

import SwiftUI
import RealityKit
import Combine
import UIKit
import Metal

extension Ride3DRenderer {
    // MARK: effects

    func effect(_ e: RideEvent) {
        switch e {
        case .hit:
            lastHit = time
            squash.v += 4; wobbleYaw.v += Double.random(in: 0...1) > 0.5 ? 7 : -7
            shake = 8
            burst(color: .white, count: 26, image: "fx_hit_puff_2x2", size: 0.35)
        case .coin:
            pop = max(pop, 1)
            burst(color: UIColor(red: 1, green: 0.82, blue: 0.3, alpha: 1), count: 8, image: "fx_coin_sparkle", size: 0.18)
        case .flake, .gem:
            burst(color: UIColor(red: 1, green: 0.86, blue: 0.35, alpha: 1), count: 30, image: "fx_flake_burst", size: 0.25)
        case .pad:
            boostUntil = time + 0.8
            burst(color: UIColor(red: 0.3, green: 0.68, blue: 1, alpha: 1), count: 24, image: "fx_trick_sparkle", size: 0.2)
        case .crystal:
            boostUntil = time + 1.0
            burst(color: UIColor(red: 0.7, green: 0.45, blue: 1, alpha: 1), count: 30, image: "fx_trick_sparkle", size: 0.22)
        case .trickLanded:
            overrideClip = ("land_clean", time + 0.35)
            shake = 4
            burst(color: UIColor(red: 1, green: 0.9, blue: 0.5, alpha: 1), count: 20, image: "fx_trick_sparkle", size: 0.22)
        case .jump, .kicker:
            squash.v -= 3.2          // stretch on takeoff
            shake = 2
        case .landed(let kind, let air):
            squash.v += min(7, 1.6 + air * 3.2) * (kind == .hard ? 1.4 : 1)
            if kind == .hard { wobbleYaw.v += Double.random(in: 0...1) > 0.5 ? 5 : -5 }
        case .flipLanded(let n):
            squash.v += 5
            overrideClip = ("land_clean", time + 0.35)
            shake = 5
            burst(color: UIColor(red: 1, green: 0.85, blue: 0.35, alpha: 1), count: 30 + 10 * abs(n), image: "fx_trick_sparkle", size: 0.26)
        case .crash:
            shake = 14
            squash.v += 6
            burst(color: .white, count: 50, image: "fx_hit_puff_2x2", size: 0.55)
        case .finish:
            burst(color: UIColor(red: 0.2, green: 0.9, blue: 0.66, alpha: 1), count: 40, image: "fx_trick_sparkle", size: 0.25)
        default: break
        }
    }

    func burst(color: UIColor, count: Int, image: String, size: Float, at: SIMD3<Float>? = nil) {
        guard !reduceMotion else { return }
        let b = Entity()
        var p = ParticleEmitterComponent()
        p.emitterShape = .sphere
        p.emitterShapeSize = [0.3, 0.3, 0.3]
        p.birthDirection = .normal
        p.speed = 3.2
        p.speedVariation = 1.2
        p.burstCount = count
        p.mainEmitter.birthRate = 0
        p.mainEmitter.lifeSpan = 0.55
        p.mainEmitter.size = size
        p.mainEmitter.sizeVariation = size * 0.4
        p.mainEmitter.sizeMultiplierAtEndOfLifespan = 0.3
        p.mainEmitter.acceleration = [0, -3, 0]
        p.mainEmitter.color = .constant(.single(color))
        p.mainEmitter.opacityCurve = .linearFadeOut
        if let t = Art3D.shared.texture("effects", image) { p.mainEmitter.image = t }
        p.burst()
        b.components.set(p)
        b.position = at ?? pipRig.position + [0, 0.8, 0]
        bursts.addChild(b)
        // tidy up once the particles are gone
        Task { @MainActor [weak b] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            b?.removeFromParent()
        }
    }
}
