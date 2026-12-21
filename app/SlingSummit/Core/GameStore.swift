// GameStore.swift
// Sling Summit — the level catalogue and the player's save (local JSON + iCloud
// key-value mirror so progress survives a reinstall). UI tests get an in-memory save
// seeded from launch arguments (see LaunchConfig).

import Foundation
import SwiftUI

final class LevelCatalog {
    static let shared = LevelCatalog()
    let levels: [Level]
    private let byId: [String: Level]

    init(bundle: Bundle = .main) {
        var out: [Level] = []
        for w in 1...3 { for i in 1...10 {
            let id = "\(w)-\(String(format: "%02d", i))"
            if let l = try? Level.load(id: id, bundle: bundle) { out.append(l) }
        } }
        for l in Level.v2Levels {
            if let i = out.lastIndex(where: { $0.world == l.world }) { out.insert(l, at: i + 1) } else { out.append(l) }
        }
        levels = out
        byId = Dictionary(uniqueKeysWithValues: out.map { ($0.id, $0) })
    }
    func level(_ id: String) -> Level? { byId[id] }
    func levels(inWorld w: Int) -> [Level] { levels.filter { $0.world == w } }
    func previous(of id: String) -> Level? {
        guard let i = levels.firstIndex(where: { $0.id == id }), i > 0 else { return nil }
        return levels[i - 1]
    }
    func next(of id: String) -> Level? {
        guard let i = levels.firstIndex(where: { $0.id == id }), i + 1 < levels.count else { return nil }
        return levels[i + 1]
    }
}

@MainActor
final class GameStore: ObservableObject {
    @Published var save: SaveData { didSet { if save != oldValue { persist() } } }
    let catalog = LevelCatalog.shared
    private let inMemory: Bool
    private static let kvKey = "slingsummit.save.v1"

    init(inMemory: Bool = false, seed: SaveData? = nil) {
        self.inMemory = inMemory
        if let seed { save = seed }
        else if !inMemory, let local = Self.readLocal() { save = local }
        else if !inMemory, let cloud = Self.readCloud() { save = cloud }
        else { save = SaveData() }
        #if TESTER_MAX
        // TestFlight tester build: open everything (see SeedSaves.maxedForTesting)
        if seed == nil { save = SeedSaves.maxedForTesting(save, catalog: catalog) }
        #endif
        if !inMemory {
            NSUbiquitousKeyValueStore.default.synchronize()
            NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.mergeCloud() }
            }
        }
    }

    // MARK: persistence

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("save.json")
    }
    private static func readLocal() -> SaveData? {
        guard let d = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(SaveData.self, from: d)
    }
    private static func readCloud() -> SaveData? {
        guard let d = NSUbiquitousKeyValueStore.default.data(forKey: kvKey) else { return nil }
        return try? JSONDecoder().decode(SaveData.self, from: d)
    }
    private func persist() {
        guard !inMemory, let d = try? JSONEncoder().encode(save) else { return }
        try? d.write(to: Self.fileURL, options: .atomic)
        #if !TESTER_MAX
        // tester builds never push the maxed save to iCloud, so it can't follow the account into the App Store build
        NSUbiquitousKeyValueStore.default.set(d, forKey: Self.kvKey)
        #endif
    }
    /// Another device saved: keep whichever save has more progress.
    private func mergeCloud() {
        guard let cloud = Self.readCloud() else { return }
        if cloud.totalStars > save.totalStars || (cloud.totalStars == save.totalStars && cloud.coins + cloud.gems * 20 > save.coins + save.gems * 20) {
            save = cloud
        }
    }

    // MARK: session

    func startSession() {
        save.sessions += 1
        if save.firstSessionStart == nil { save.firstSessionStart = .now }
    }

    // MARK: upgrades

    func level(_ k: UpgradeKind) -> Int { save.level(k) }
    func cost(_ k: UpgradeKind) -> Int { k.cost(from: level(k)) }
    func canBuy(_ k: UpgradeKind) -> Bool { level(k) < UpgradeKind.maxLevel && save.coins >= cost(k) }
    @discardableResult
    func buy(_ k: UpgradeKind) -> Bool {
        guard canBuy(k) else { return false }
        save.coins -= cost(k)
        save.upgrades[k.rawValue] = level(k) + 1
        return true
    }

    // MARK: levels

    /// The level the Play button starts: the first unfinished unlocked level, or the last one played.
    var currentLevel: Level {
        if let id = save.lastLevelPlayed, let l = catalog.level(id), save.levels[id]?.finished != true { return l }
        for l in catalog.levels where save.levelUnlocked(l.id, catalog: catalog) && save.levels[l.id]?.finished != true { return l }
        return catalog.levels.last(where: { save.levelUnlocked($0.id, catalog: catalog) }) ?? catalog.levels[0]
    }
    func progress(_ id: String) -> SaveData.LevelProgress { save.levels[id] ?? .init() }
    func unlocked(_ id: String) -> Bool { save.levelUnlocked(id, catalog: catalog) }

    // MARK: currencies and items

    func grant(_ r: DailyRewards.Reward) {
        switch r {
        case .coins(let n): save.coins += n
        case .gems(let n): save.gems += n
        case .rocket(let n): save.boosters["rocket", default: 0] += n
        case .magnet(let n): save.boosters["magnet", default: 0] += n
        case .skin(let id): save.ownedSkins.insert(id)
        }
    }
    func spendGems(_ n: Int) -> Bool { guard save.gems >= n else { return false }; save.gems -= n; return true }

    var freeRocketsLeft: Int {
        let today = Self.dayKey(.now)
        return save.freeRocketsDay == today ? max(0, AdRules.freeRocketsPerDay - save.freeRocketsUsed) : AdRules.freeRocketsPerDay
    }
    func useFreeRocket() {
        let today = Self.dayKey(.now)
        if save.freeRocketsDay != today { save.freeRocketsDay = today; save.freeRocketsUsed = 0 }
        save.freeRocketsUsed += 1
        save.boosters["rocket", default: 0] += 1
    }

    // MARK: daily rewards (7-day ladder)

    static func dayKey(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }
    /// Index 0…6 of the next reward to claim.
    var dailyIndex: Int { save.daily.day % 7 }
    var dailyAvailable: Bool {
        guard save.sessions >= 2 || LaunchConfig.shared.forceDaily else { return false }
        guard let last = save.daily.lastClaim else { return true }
        return !Calendar.current.isDate(last, inSameDayAs: .now)
    }
    func claimDaily(doubled: Bool) -> DailyRewards.Reward {
        let r = DailyRewards.ladder[dailyIndex]
        grant(r)
        if doubled, case .skin = r {} else if doubled { grant(r) }
        save.daily.day += 1
        save.daily.lastClaim = .now
        return r
    }

    // MARK: skins

    func owns(_ s: Skin) -> Bool { s.source == .default || save.ownedSkins.contains(s.id) }
    func equip(_ s: Skin) { guard owns(s) else { return }; save.equipped[s.slot.rawValue] = s.id }
    func isEquipped(_ s: Skin) -> Bool { save.equipped[s.slot.rawValue] == s.id || (save.equipped[s.slot.rawValue] == nil && s.source == .default) }
    func buySkin(_ s: Skin) -> Bool {
        guard case .gems(let price) = s.source, !owns(s), spendGems(price) else { return false }
        save.ownedSkins.insert(s.id)
        return true
    }
}
