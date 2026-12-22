// GameStore+Maps.swift
// Sling Summit — the per-map economy: every map has its own coins and its own Sling, Sled and Income (1–10).
// GameStore is the real `Saves`: views observe it, everything else goes through `AppParts.saves`.
// Owner: agent 1 (docs/OWNERS.md)

import Foundation

extension GameStore: Saves {
    func map(_ id: String) -> MapSave { save.maps[id] ?? MapSave() }
    /// On disk before it returns (`save` writes itself on every change).
    func change(_ id: String, _ edit: (inout MapSave) -> Void) { var m = map(id); edit(&m); save.maps[id] = m }
    var freeBox: FreeBoxSave { get { save.freeBox } set { save.freeBox = newValue } }
    var ridesEver: Int { get { save.ridesEver } set { save.ridesEver = newValue } }
    /// Counted by GameStore itself while the app is open, never while it is in the background.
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

    // MARK: rewards from other places (daily gift, chests, packs)

    /// Counted in rides on this map, never in coins: rides × the average of the last 3 rides.
    func coins(forRides rides: Double, on map: String) -> Int { self.map(map).coins(forRides: rides) }
    /// The map that gets coins from the free box, gifts and chests: the current one, or the newest open one that still needs
    /// coins. nil: every open map is fully upgraded.
    var coinMap: String? {
        let current = currentMap
        if !map(current).fullyUpgraded { return current }
        return catalog.levels.last { unlocked($0.id) && !map($0.mapID).fullyUpgraded }?.mapID
    }
    private func giftCoins(_ rides: Double) -> Int { coins(forRides: rides, on: coinMap ?? currentMap) }
    /// The seven daily gifts, with the coin amounts for the current map.
    var dailyLadder: [DailyRewards.Reward] { DailyRewards.ladder(coins: { giftCoins($0) }) }
    /// What is in the chest of a level, with the coin amount for the current map.
    func chest(forLevel id: String) -> [DailyRewards.Reward] { ChestRewards.contents(forLevel: id, coins: { giftCoins($0) }) }
    /// The coins for 100 gems in the shop.
    var gemBundleCoins: Int { giftCoins(GemPrices.coinBundleRides) }
    /// Pays 100 gems for them. false: not enough gems.
    @discardableResult
    func buyGemBundle() -> Bool {
        let coins = gemBundleCoins
        guard spendGems(GemPrices.coinBundle) else { return false }
        grant(.coins(coins))
        return true
    }

    // MARK: the "Tester" section in Settings (only in TESTER_MAX builds)

    func testerOpenAllLevels() { save.allLevelsOpen = true }
    func testerMaxGear(on map: String) { change(map) { $0.maxOut() } }
    /// Everything back to a new player. Purchases and settings stay. Go to the splash or Home afterwards.
    func testerResetProgress() { save = save.resetProgress() }
}

/// economy/<map>.json, one per map, bundled with the app.
enum EconomyFiles {
    private static var cache: [String: MapEconomy] = [:]
    static func economy(_ map: String) -> MapEconomy {
        if let e = cache[map] { return e }
        let found = MapEconomy.find(map) { id in
            Bundle.main.url(forResource: id, withExtension: "json", subdirectory: "economy").flatMap { try? Data(contentsOf: $0) }
        }
        if found?.from != map { NSLog("ERROR: economy/\(map).json is missing or broken, using \(found?.from ?? "nothing")") }
        // No file at all can only be a broken build: Frostfield's coins, nothing to buy.
        let e = found?.economy ?? MapEconomy(level: 1, targetMinutes: 15, plannedRides: 13.3, coinUnit: 4.855, prices: [:])
        cache[map] = e
        return e
    }
}
