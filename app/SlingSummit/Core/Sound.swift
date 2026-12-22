// Sound.swift
// Sling Summit — the old placeholder sounds, silent now: GameSound plays the real ones from the GameEvents.
// Only the names are left, for files that still call them. Goes away when all agents' branches are merged.
// Owner: agent 8 (docs/OWNERS.md)

import Foundation

@MainActor
final class Sound {
    static let shared = Sound()
    enum Fx: CaseIterable { case stretch, snap, coin, gem, pad, crystal, jump, land, hardLand, hit, target, bull, ring, finish, upgrade, tap, horn }
    var enabled = true
    private init() {}
    func start() {}
    func play(_ fx: Fx) {}
    func setWind(speed: Double, airborne: Bool, active: Bool) {}
}
