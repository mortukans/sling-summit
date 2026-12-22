// RideController+HUD.swift
// Sling Summit — what the ride screen shows: HUD values, landing ring, banners, hints for the result card.
// Owner: agent 3 (docs/OWNERS.md)

import Foundation
import SwiftUI

extension RideController {
    func publishHUD() {
        let s = sim.state
        hudDistance = sim.distance
        hudSpeedKmh = max(0, s.v) * 3.6
        hudCoins = coinsSoFar
        hudFlakes = s.flakes
        hudProgress = sim.progress
    }

    /// Appears when a flip starts, follows Pip, fades 0.2 s after touchdown; a light tick when the dot enters the green.
    func updateRing(_ dt: Double) {
        if let a = ringPinned {
            ring.shown = true
            ring.degrees = remainder(a, 2 * .pi) * 180 / .pi
            if ring.centre != pipScreen { ring.centre = pipScreen }
            return
        }
        let p = prevState, s = sim.state
        if s.air > 0 && s.flipArmed {
            let flip = p.air > 0 ? p.flip + (s.flip - p.flip) * renderAlpha : s.flip     // the angle Pip is drawn at
            guard ring.shown || abs(flip) > 0.09 else { return }
            let wasSafe = !ring.shown || ring.safe
            if !ring.shown { withAnimation(.easeOut(duration: 0.15)) { ring.shown = true } }
            ring.degrees = remainder(flip, 2 * .pi) * 180 / .pi
            if !wasSafe && ring.safe { Haptic.tap() }
            ringSinceLanding = nil
        } else if ring.shown {
            // keep the angle he landed at on the dial while it fades
            let t = (ringSinceLanding ?? 0) + dt
            ringSinceLanding = t
            if t >= 0.2 { withAnimation(.easeOut(duration: 0.2)) { ring.shown = false }; ringSinceLanding = nil }
        }
        if ring.shown && ring.centre != pipScreen { ring.centre = pipScreen }
    }

    var incomeMult: Double { 1 + 0.10 * Double(sim.income - 1) }

    var coinsSoFar: Int {
        var c = (Double(sim.state.coins * Rewards.coinValue) + sim.distance * Rewards.coinsPerMetre) * incomeMult
        return Int(c.rounded())
    }

    /// 10c: FRONTFLIP / BACKFLIP / DOUBLE … with the coins (income bonus included) and speed the landing earned.
    func flipBanner(_ n: Int) -> Banner {
        let turns = abs(n), word = n > 0 ? "FRONTFLIP!" : "BACKFLIP!"
        let title = turns == 1 ? word : turns == 2 ? "DOUBLE\n\(word)" : turns == 3 ? "TRIPLE\n\(word)" : "\(turns)×\n\(word)"
        let coins = Int((Double(turns * TrackV2.flipCoins * Rewards.coinValue) * incomeMult).rounded())
        return Banner(title: title, subtitle: nil, style: .trick, coins: coins, speedKmh: Int((Double(turns) * Ramps.trickBonus * 3.6).rounded()))
    }

    func show(_ b: Banner, for seconds: Double = 1.4) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { banner = b }
        let id = b.id
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            if self?.banner?.id == id { withAnimation(.easeOut(duration: 0.25)) { self?.banner = nil } }
        }
    }

    /// Hint for the results card after 2 failed runs in a row.
    var hint: String? {
        guard case .level(let l) = mode else { return nil }
        let p = store.progress(l.id)
        guard p.failedRunsInARow >= 2, !l.hints.isEmpty else { return nil }
        return l.hints[(p.failedRunsInARow - 2) % l.hints.count]
    }

    /// Cheapest upgrade that should help (results card suggestion).
    var suggestedUpgrade: UpgradeKind? {
        guard !summary.finished, !summary.crashed else { return nil }
        let sling = store.level(.sling), sled = store.level(.sled)
        if sling >= UpgradeKind.maxLevel && sled >= UpgradeKind.maxLevel { return nil }
        return sling <= sled ? .sling : .sled
    }
}

/// The landing ring's state. Its own object: it changes every frame while Pip flips, and only the ring should redraw.
@MainActor
final class FlipRing: ObservableObject {
    @Published var shown = false
    /// Pip's flip, −180…180°: 0 = upright, + = front flip = clockwise on the dial (rider seen from his right, riding left to right).
    @Published var degrees = 0.0
    /// Pip's body centre in screen points; nil = not known (2D fallback).
    @Published var centre: CGPoint? = nil
    var safe: Bool { abs(degrees) <= TrackV2.flipLandDeg }
}
