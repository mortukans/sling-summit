// LaunchConfig.swift
// Sling Summit — launch arguments used by UI tests and screenshot runs.
//   -uitest              in-memory save, no splash delay, no iCloud
//   -screen <code>       open a screen directly: 01…29 (design numbering)
//   -seed <name>         starting save: new | early | mid | rich | late (see SeedSaves)
//   -ride <levelId>      for 08/09/10/12/13/14: which level (1-11, 1-12, 2-11, 3-11, 4-11), -at <metres> freezes the bot there
//   -forceDaily          daily reward is available even in the first session
//   -renderer 2d         use the 2.5D SpriteKit ride instead of the 3D one

import Foundation

final class LaunchConfig {
    static let shared = LaunchConfig()
    let uiTest: Bool
    let screen: String?
    let seed: String?
    let rideLevel: String?
    let rideAt: Double?
    let forceDaily: Bool
    let force2D: Bool

    init(args: [String] = ProcessInfo.processInfo.arguments) {
        func value(_ k: String) -> String? { args.firstIndex(of: k).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
        uiTest = args.contains("-uitest")
        screen = value("-screen")
        seed = value("-seed")
        rideLevel = value("-ride")
        rideAt = value("-at").flatMap(Double.init)
        forceDaily = args.contains("-forceDaily")
        force2D = value("-renderer") == "2d"
    }
}

/// Deterministic saves for screenshots and UI tests.
enum SeedSaves {
    static func make(_ name: String?, catalog: LevelCatalog) -> SaveData {
        var s = SaveData()
        func finish(_ ids: [String], stars: Int) {
            for id in ids {
                var p = SaveData.LevelProgress()
                p.finished = true; p.starFinish = true; p.starFlakes = stars >= 2; p.starClean = stars >= 3
                p.bestDistance = catalog.level(id)?.length ?? 0; p.runs = 2
                s.levels[id] = p
            }
        }
        let ids = catalog.levels.map(\.id)       // Level 1…n in play order
        func partial(_ i: Int, _ frac: Double, fails: Int = 0) {
            guard i < ids.count else { return }
            var p = SaveData.LevelProgress()
            p.bestDistance = frac * (catalog.level(ids[i])?.length ?? 1000); p.runs = 3; p.failedRunsInARow = fails
            s.levels[ids[i]] = p
        }
        switch name {
        case "early":   // Level 1, most of the way down
            partial(0, 0.62, fails: 2)
            s.coins = 230; s.gems = 85
            s.upgrades = ["sling": 4, "sled": 3, "income": 2]
            s.boosters = ["rocket": 2, "magnet": 0]; s.armedRocket = true
            s.sessions = 3; s.tutorialDone = true
        case "mid":
            finish(Array(ids.prefix(1)), stars: 2)
            partial(1, 0.55)
            s.coins = 2450; s.gems = 85
            s.upgrades = ["sling": 11, "sled": 11, "income": 5]
            s.boosters = ["rocket": 3, "magnet": 1]
            s.sessions = 12; s.tutorialDone = true
            s.ownedSkins.insert("sled.oak")
        case "rich":
            finish(Array(ids.prefix(2)), stars: 3)
            partial(2, 0.4)
            s.coins = 18_400; s.gems = 1_250
            s.upgrades = ["sling": 20, "sled": 19, "income": 12]
            s.boosters = ["rocket": 5, "magnet": 3]
            s.sessions = 30; s.tutorialDone = true
            s.ownedSkins.formUnion(["sled.oak", "sled.berry", "sled.crystal", "hat.beanie"])
        case "late":
            finish(ids, stars: 3)
            s.coins = 52_000; s.gems = 3_100
            s.upgrades = ["sling": 30, "sled": 30, "income": 25]
            s.sessions = 60; s.tutorialDone = true
            s.ownedSkins = Set(Skin.all.map(\.id))
        case "max":
            s = maxedForTesting(s, catalog: catalog)
        default:        // "new": first launch
            break
        }
        return s
    }

    /// TestFlight tester account: every upgrade maxed, plenty of coins, gems and boosters, every skin,
    /// and every level open. Progress (stars, bests) is kept, so the levels can still be played for stars.
    static func maxedForTesting(_ base: SaveData, catalog: LevelCatalog) -> SaveData {
        var s = base
        s.allLevelsOpen = true
        s.coins = max(s.coins, 999_999); s.gems = max(s.gems, 99_999)
        s.upgrades = Dictionary(uniqueKeysWithValues: UpgradeKind.allCases.map { ($0.rawValue, UpgradeKind.maxLevel) })
        s.boosters["rocket"] = max(s.boosters["rocket"] ?? 0, 99)
        s.boosters["magnet"] = max(s.boosters["magnet"] ?? 0, 99)
        s.ownedSkins.formUnion(Skin.all.map(\.id))
        s.tutorialDone = true
        return s
    }
}
