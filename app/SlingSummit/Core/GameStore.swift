// GameStore.swift
// Sling Summit — the level catalogue and the player's save: save.json on this device, with a copy in iCloud so progress
// survives a reinstall. UI tests get an in-memory save seeded from launch arguments (see LaunchConfig).
// The per-map economy is in GameStore+Maps.swift.
// Owner: agent 1 (docs/OWNERS.md)

import Foundation
import SwiftUI
import UIKit

@MainActor
final class GameStore: ObservableObject {
    @Published var save: SaveData { didSet { if save != oldValue { persist() } } }
    let catalog = LevelCatalog.shared
    private let inMemory: Bool
    private let file: SaveFile
    private var clock = PlayClock()
    private static let kvKey = "slingsummit.save.v1"

    init(inMemory: Bool = false, seed: SaveData? = nil) {
        self.inMemory = inMemory
        var f = SaveFile(url: Self.fileURL)
        guard seed == nil, !inMemory else {
            file = f
            var s = seed ?? SaveData()
            if seed == nil { s.migrate(catalog: LevelCatalog.shared) }
            save = s
            return
        }
        // An unreadable file has been copied by now, and the iCloud copy takes over.
        let onDisk = f.load()
        file = f
        var loaded = onDisk
        loaded?.migrate(catalog: LevelCatalog.shared)
        let cloud = Self.readCloud()
        #if TESTER_MAX
        // Tester builds never write to iCloud, so that copy is only a replacement, not newer progress.
        let s = loaded ?? cloud
        #else
        let s = cloud.flatMap { c in loaded?.merged(with: c, economy: EconomyFiles.economy) ?? c } ?? loaded
        #endif
        var fresh = SaveData()
        fresh.migrate(catalog: LevelCatalog.shared)
        save = s ?? fresh
        if save != onDisk { persist() }

        NSUbiquitousKeyValueStore.default.synchronize()
        NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.mergeCloud() }
        }
        startClock()
    }

    // MARK: persistence

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("save.json")
    }
    private static func readCloud() -> SaveData? {
        guard let d = NSUbiquitousKeyValueStore.default.data(forKey: kvKey), var s = SaveFile.decode(d) else { return nil }
        s.migrate(catalog: LevelCatalog.shared)
        return s
    }
    private func persist() {
        guard !inMemory, let d = SaveFile.encode(save) else { return }
        file.write(d)
        #if !TESTER_MAX
        // tester builds never push their save to iCloud, so opened levels and full gear can't follow the account into the App Store build
        NSUbiquitousKeyValueStore.default.set(d, forKey: Self.kvKey)
        #endif
    }
    /// Another device saved: both saves together, nothing is lost (SaveModel.swift, `merged`).
    private func mergeCloud() {
        guard let cloud = Self.readCloud() else { return }
        save = save.merged(with: cloud, economy: EconomyFiles.economy)
    }

    // MARK: minutes played (only while the app is open)

    private func startClock() {
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.appOpened() }
        }
        center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.appClosed() }
        }
        // Once a minute, so a crash loses at most a minute and the ad rules see a fresh number.
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.countMinute() }
        }
        if UIApplication.shared.applicationState == .active { appOpened() }
    }
    private func appOpened() { clock.start(at: ProcessInfo.processInfo.systemUptime) }
    private func countMinute() { addMinutes(clock.take(at: ProcessInfo.processInfo.systemUptime)) }
    private func appClosed() { addMinutes(clock.stop(at: ProcessInfo.processInfo.systemUptime)) }
    private func addMinutes(_ m: Double) { if m > 0 { save.minutesPlayed += m } }

    // MARK: session

    func startSession() {
        save.sessions += 1
        if save.firstSessionStart == nil { save.firstSessionStart = .now }
    }

    // MARK: old, remove after merge: the calls with `on: map` in GameStore+Maps.swift

    func level(_ k: Gear) -> Int { gear(k, on: currentMap) }
    func cost(_ k: Gear) -> Int { price(k, on: currentMap) ?? 0 }
    func canBuy(_ k: Gear) -> Bool { canBuy(k, on: currentMap) }
    @discardableResult
    func buy(_ k: Gear) -> Bool { buy(k, on: currentMap) }

    // MARK: levels

    /// The level the Play button starts: the last one played, or the first unfinished open one.
    var currentLevel: Level { save.currentLevel(catalog: catalog) }
    func progress(_ id: String) -> SaveData.LevelProgress { save.levels[id] ?? .init() }
    func unlocked(_ id: String) -> Bool { save.levelUnlocked(id, catalog: catalog) }

    // MARK: currencies and items

    func grant(_ r: DailyRewards.Reward) {
        switch r {
        case .coins(let n): change(coinMap ?? currentMap) { $0.coins += n }
        case .gems(let n): save.gems += n
        case .rocket(let n): save.boosters["rocket", default: 0] += n
        case .magnet(let n): save.boosters["magnet", default: 0] += n
        case .skin(let id): save.ownedSkins.insert(id)
        }
    }
    /// The only way to take gems away: `gemsSpent` lets two devices agree.
    func spendGems(_ n: Int) -> Bool {
        guard save.gems >= n else { return false }
        var s = save
        s.gems -= n; s.gemsSpent += n
        save = s
        return true
    }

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
        let r = dailyLadder[dailyIndex]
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
