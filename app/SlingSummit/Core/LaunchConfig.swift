// LaunchConfig.swift
// Sling Summit — launch arguments used by UI tests and screenshot runs.
//   -uitest              in-memory save, no splash delay, no iCloud
//   -screen <code>       open a screen directly: 01…29 (design numbering)
//   -seed <name>         starting save: new | early | mid | rich | late (see SeedSaves)
//   -ride <levelId>      for 08/09/10/12/16: which level, -at <metres> freezes the bot there
//   -theme <theme>       Free Ride world for 15/16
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
    let theme: WorldTheme?
    let forceDaily: Bool
    let force2D: Bool

    init(args: [String] = ProcessInfo.processInfo.arguments) {
        func value(_ k: String) -> String? { args.firstIndex(of: k).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
        uiTest = args.contains("-uitest")
        screen = value("-screen")
        seed = value("-seed")
        rideLevel = value("-ride")
        rideAt = value("-at").flatMap(Double.init)
        theme = value("-theme").flatMap(WorldTheme.init(rawValue:))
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
        switch name {
        case "early":   // matches the Home mockup: World 1 level 4 at 97 %
            finish(["1-01", "1-02", "1-03"], stars: 3)
            var p = SaveData.LevelProgress(); p.bestDistance = 0.97 * (catalog.level("1-04")?.length ?? 487); p.runs = 3; p.failedRunsInARow = 2
            s.levels["1-04"] = p
            s.coins = 230; s.gems = 85
            s.upgrades = ["sling": 4, "sled": 3, "income": 2]
            s.boosters = ["rocket": 2, "magnet": 0]; s.armedRocket = true
            s.sessions = 3; s.tutorialDone = true
        case "mid":
            finish(catalog.levels(inWorld: 1).map(\.id), stars: 2)
            finish(["2-01", "2-02", "2-03"], stars: 3)
            s.coins = 2450; s.gems = 85
            s.upgrades = ["sling": 11, "sled": 11, "income": 5]
            s.boosters = ["rocket": 3, "magnet": 1]
            s.freeRideBest = ["frostfield": 1240, "pinewood": 860]
            s.sessions = 12; s.tutorialDone = true
            s.ownedSkins.insert("sled.oak")
        case "rich":
            finish(catalog.levels(inWorld: 1).map(\.id), stars: 3)
            finish(catalog.levels(inWorld: 2).map(\.id), stars: 2)
            s.coins = 18_400; s.gems = 1_250
            s.upgrades = ["sling": 20, "sled": 19, "income": 12]
            s.boosters = ["rocket": 5, "magnet": 3]
            s.freeRideBest = ["frostfield": 2310, "pinewood": 1980, "aurora": 1460]
            s.sessions = 30; s.tutorialDone = true
            s.ownedSkins.formUnion(["sled.oak", "sled.berry", "sled.crystal", "hat.beanie"])
        case "late":
            finish(catalog.levels.map(\.id), stars: 3)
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
    /// and every classic level finished so all worlds and maps are open. Progress on the
    /// formatVersion 2 maps is kept, so they can still be played for stars.
    static func maxedForTesting(_ base: SaveData, catalog: LevelCatalog) -> SaveData {
        var s = base
        for l in catalog.levels where l.formatVersion == 1 {
            var p = s.levels[l.id] ?? SaveData.LevelProgress()
            p.finished = true; p.starFinish = true; p.starFlakes = true; p.starClean = true
            p.bestDistance = max(p.bestDistance, l.length); p.runs = max(p.runs, 1)
            s.levels[l.id] = p
        }
        s.coins = max(s.coins, 999_999); s.gems = max(s.gems, 99_999)
        s.upgrades = Dictionary(uniqueKeysWithValues: UpgradeKind.allCases.map { ($0.rawValue, UpgradeKind.maxLevel) })
        s.boosters["rocket"] = max(s.boosters["rocket"] ?? 0, 99)
        s.boosters["magnet"] = max(s.boosters["magnet"] ?? 0, 99)
        s.ownedSkins.formUnion(Skin.all.map(\.id))
        s.tutorialDone = true
        return s
    }
}
