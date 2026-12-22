// GameStore+Maps.swift
// Sling Summit — the per-map economy: every map has its own coins and its own Sling, Sled and Income (1–10).
// GameStore is the real `Saves`: views observe it, everything else goes through `AppParts.saves`.
// Owner: agent 1 (docs/OWNERS.md)

import Foundation

extension GameStore: Saves {
    func map(_ id: String) -> MapSave { save.maps[id] ?? MapSave() }
    func change(_ id: String, _ edit: (inout MapSave) -> Void) { var m = map(id); edit(&m); save.maps[id] = m }
    var freeBox: FreeBoxSave { get { save.freeBox } set { save.freeBox = newValue } }
    var ridesEver: Int { get { save.ridesEver } set { save.ridesEver = newValue } }
    var minutesPlayed: Double { get { save.minutesPlayed } set { save.minutesPlayed = newValue } }

    /// The map the player is on: Home, upgrades, free box, daily gift and chests all belong to it.
    var currentMap: String { currentLevel.mapID }

    func economy(_ map: String) -> MapEconomy { EconomyFiles.economy(map) }
    func gear(_ g: Gear, on map: String) -> Int { self.map(map).gear[g] ?? 1 }
    /// nil at level 10.
    func price(_ g: Gear, on map: String) -> Int? { economy(map).price(g, from: gear(g, on: map)) }
    func canBuy(_ g: Gear, on map: String) -> Bool { price(g, on: map).map { self.map(map).coins >= $0 } ?? false }
    @discardableResult
    func buy(_ g: Gear, on map: String) -> Bool {
        guard let p = price(g, on: map), canBuy(g, on: map) else { return false }
        change(map) { $0.coins -= p; $0.gear[g, default: 1] += 1 }
        return true
    }
    /// Rewards from other places (daily gift, chests, packs) are counted in rides on this map, never in coins.
    func coins(forRides rides: Double, on map: String) -> Int {
        let r = self.map(map).lastRewards.suffix(3)
        let average = r.isEmpty ? 300 : Double(r.reduce(0, +)) / Double(r.count)
        return Int((rides * average / 10).rounded()) * 10
    }
}

/// economy/<map>.json, one per map, bundled with the app.
enum EconomyFiles {
    private static var cache: [String: MapEconomy] = [:]
    static func economy(_ map: String) -> MapEconomy {
        if let e = cache[map] { return e }
        let e = load(map) ?? load("summit") ?? MapEconomy(level: 1, targetMinutes: 15, plannedRides: 13.3, coinUnit: 4.855, prices: [:])
        cache[map] = e
        return e
    }
    private static func load(_ map: String) -> MapEconomy? {
        guard let u = Bundle.main.url(forResource: map, withExtension: "json", subdirectory: "economy"),
              let d = try? Data(contentsOf: u) else { NSLog("economy/%@.json is missing", map); return nil }
        return try? JSONDecoder().decode(MapEconomy.self, from: d)
    }
}
