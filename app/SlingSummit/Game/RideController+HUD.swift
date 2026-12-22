// RideController+HUD.swift
// Sling Summit — what the ride screen shows: HUD values, glide ring, landing ring, banners, the result card's hints
// and DOUBLE IT.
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
        GlideHUD.shared.show(lastFrame?.glide ?? 1)
    }

    /// Appears when a flip starts, follows Pip, fades 0.2 s after touchdown; posts `flipReady` when the dot enters the green.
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
            if !wasSafe && ring.safe { GameEvents.shared.post(.flipReady) }
            ringSinceLanding = nil
        } else if ring.shown {
            // keep the angle he landed at on the dial while it fades
            let t = (ringSinceLanding ?? 0) + dt
            ringSinceLanding = t
            if t >= 0.2 { withAnimation(.easeOut(duration: 0.2)) { ring.shown = false }; ringSinceLanding = nil }
        }
        if ring.shown && ring.centre != pipScreen { ring.centre = pipScreen }
    }

    // MARK: coins

    /// What `points` pay on this map at this ride's Income level. Banners use it, so they show what is really paid.
    func payout(points: Double) -> Int {
        rideReward(points: points, incomeLevel: sim.income, eco: store.economy(mapID))
    }

    /// The ride's reward if it ended here (the same rule as the result card).
    var coinsSoFar: Int {
        guard let s = simV2?.s else { return 0 }
        return payout(points: Double(s.coins + s.targetCoins) + 100 * sim.progress)
    }

    /// 10c: FRONTFLIP / BACKFLIP / DOUBLE … with the speed the landing earned. Flips pay no coins.
    func flipBanner(_ n: Int) -> Banner {
        let turns = abs(n), word = n > 0 ? "FRONTFLIP!" : "BACKFLIP!"
        let title = turns == 1 ? word : turns == 2 ? "DOUBLE\n\(word)" : turns == 3 ? "TRIPLE\n\(word)" : "\(turns)×\n\(word)"
        return Banner(title: title, subtitle: nil, style: .trick, speedKmh: Int((Double(turns) * Ramps.trickBonus * 3.6).rounded()))
    }

    func show(_ b: Banner, for seconds: Double = 1.4) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { banner = b }
        let id = b.id
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            if self?.banner?.id == id { withAnimation(.easeOut(duration: 0.25)) { self?.banner = nil } }
        }
    }

    // MARK: result cards

    /// "LEVEL n OF 8": counted from the map list, never typed.
    var levelNumber: Int { (allMaps.firstIndex { $0.id == mapID } ?? 0) + 1 }
    var levelCount: Int { allMaps.count }

    /// Hint for the results card after 2 failed runs in a row.
    var hint: String? {
        guard case .level(let l) = mode else { return nil }
        let p = store.progress(l.id)
        guard p.failedRunsInARow >= 2, !l.hints.isEmpty else { return nil }
        return l.hints[(p.failedRunsInARow - 2) % l.hints.count]
    }

    /// The upgrade that takes Pip further on this map (results card suggestion): the lower one of Sling and Sled.
    /// Only on the map Home shows, because the button opens Home's upgrade sheet.
    var suggestedUpgrade: Gear? {
        guard !summary.finished, !summary.crashed, store.currentMap == mapID else { return nil }
        let order: [Gear] = store.gear(.sling, on: mapID) <= store.gear(.sled, on: mapID) ? [.sling, .sled] : [.sled, .sling]
        return order.first { store.price($0, on: mapID) != nil }
    }

    // MARK: DOUBLE IT

    /// This ride can still be doubled (from the 3rd ride after the last use). See `offersDouble` for the button.
    var canDouble: Bool {
        paid && summary.earned > 0 && summary.double != .done && DoubleIt.available(store.map(mapID))
    }

    /// Shows the button. Read it in a view's body: it updates by itself when a video arrives or the phone goes offline.
    var offersDouble: Bool { canDouble && AppParts.videos.isReady(.doubleIt) }

    /// Plays the video, then pays the ride's coins once more. The coins go straight into the save, so they also arrive
    /// if the card was closed in the meantime. False: no reward, the offer stays.
    @discardableResult
    func doubleIt() async -> Bool {
        guard canDouble, summary.double == .open else { return false }
        summary.double = .playing
        let store = self.store, map = mapID, reward = summary.earned
        guard await AppParts.videos.play(.doubleIt) else { summary.double = .open; return false }
        var added = false
        store.change(map) { m in
            guard DoubleIt.available(m) else { return }
            DoubleIt.use(&m, reward: reward)
            added = true
        }
        withAnimation(.easeOut(duration: 0.2)) { summary.double = added ? .done : .open }
        if added { GameEvents.shared.post(.doubled(coins: reward)) }
        return added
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

/// The glide ring around the speed dial. One shared object, because GameEvents listeners can't be removed: a listener per
/// ride would pile up.
@MainActor
final class GlideHUD: ObservableObject {
    static let shared = GlideHUD()
    static let lowBelow = 0.2

    /// 1 = full, 0 = empty.
    @Published private(set) var glide = 1.0
    /// Goes up by one with every refill; the ring flashes when it changes.
    @Published private(set) var refills = 0
    var low: Bool { glide < Self.lowBelow }

    private init() {
        GameEvents.shared.listen { [weak self] event in
            if case .glideRefilled = event { self?.refills += 1 }
        }
    }

    func show(_ value: Double) {
        let v = min(1, max(0, value))
        if v != glide { glide = v }
    }
}
