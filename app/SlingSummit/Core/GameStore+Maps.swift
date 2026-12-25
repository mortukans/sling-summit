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
    /// Only agent 9's clock (Tracking) writes this: it runs while the app is open and stands still in the background.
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
        if !map(current).isMaxed { return current }
        return catalog.levels.last { unlocked($0.id) && !map($0.mapID).isMaxed }?.mapID
    }
    private func giftCoins(_ rides: Double) -> Int { coins(forRides: rides, on: coinMap ?? currentMap) }
    /// The seven daily gifts, with the coin amounts for the current map.
    var dailyLadder: [DailyRewards.Reward] {
        DailyRewards.ladder(ownsBerry: save.ownedSkins.contains(DailyRewards.day7Skin), coins: { giftCoins($0) })
    }
    /// What is in the chest of a level, with the coin amount for the current map.
    func chest(forLevel id: String) -> [DailyRewards.Reward] { ChestRewards.contents(forLevel: id, coins: { giftCoins($0) }) }

    /// Puts the chest of a level into the save, once per level and in one write. false: it was opened before.
    @discardableResult
    func openChest(level id: String) -> Bool {
        guard !save.chestsOpened.contains(id) else { return false }
        let items = chest(forLevel: id), map = coinMap ?? currentMap
        pay { s in
            for r in items { s.grant(r, coinsTo: map) }
            s.chestsOpened.insert(id)
        }
        return true
    }

    // MARK: the "Tester" section in Settings (only in TESTER_MAX builds)

    func testerMaxEverything() { pay { $0.maxEverything(catalog: catalog) } }
    func testerOpenAll() { save.allLevelsOpen = true }
    func testerMaxGear(map: String) { change(map) { $0.maxOut() } }
    /// Everything back to a new player. Purchases and settings stay. Go to the splash or Home afterwards.
    func testerReset() { save = save.resetProgress() }
}

/// economy/<map>.json, one per map, bundled with the app.
enum EconomyFiles {
    private static var cache: [String: MapEconomy] = [:]
    static func economy(_ map: String) -> MapEconomy {
        if let e = cache[map] { return e }
        let found = MapEconomy.find(map, read: file)
        if found?.from != map { NSLog("ERROR: economy/\(map).json is missing or broken, using \(found?.from ?? "nothing")") }
        // No file at all can only be a broken build: Frostfield's coins, nothing to buy.
        let e = file(map).flatMap { EconomyDownloads.newer(map, than: $0) } ?? found?.economy ?? MapEconomy(level: 1, targetMinutes: 15, plannedRides: 13.3, coinUnit: 4.855, prices: [:])
        cache[map] = e
        return e
    }
    private static func file(_ map: String) -> Data? {
        Bundle.main.url(forResource: map, withExtension: "json", subdirectory: "economy").flatMap { try? Data(contentsOf: $0) }
    }
}
