// SeedSaves.swift
// Sling Summit — deterministic saves for screenshots and UI tests (-seed <name>).
// Owner: agent 1 (docs/OWNERS.md)

import Foundation

extension SaveData {
    /// Testers: every level open, full gear and plenty of coins on every map, gems, boosters, every skin. What has been
    /// played (stars, best distances, finished levels) stays as it is.
    mutating func maxEverything(catalog: LevelCatalog) {
        for l in catalog.levels {
            var m = maps[l.mapID] ?? MapSave()
            m.maxOut(); m.coins = max(m.coins, 99_999)
            maps[l.mapID] = m
        }
        allLevelsOpen = true
        gems = max(gems, 99_999)
        boosters = ["rocket": 99, "magnet": 99]
        tutorialDone = true
        ownedSkins.formUnion(Skin.all.map(\.id))
    }
}

enum SeedSaves {
    static let names = ["new", "early", "mid", "rich", "late", "max"]

    static func make(_ name: String?, catalog: LevelCatalog) -> SaveData {
        var s = SaveData()
        s.migrate(catalog: catalog)
        let levels = catalog.levels       // Level 1…n in play order

        /// A finished level with its stars and its map.
        func finish(_ i: Int, stars: Int, sling: Int, sled: Int, income: Int, coins: Int, rewards: [Int]) {
            guard i < levels.count else { return }
            var p = SaveData.LevelProgress()
            p.finished = true; p.starFinish = true; p.starFlakes = stars >= 2; p.starClean = stars >= 3
            p.bestDistance = levels[i].length; p.runs = 14
            s.levels[levels[i].id] = p
            s.chestsOpened.insert(levels[i].id)
            var m = map(sling, sled, income, coins, rewards)
            m.finished = true; m.ridesBeforeFirstFinish = 13; m.flakes = stars >= 2 ? 0b1111 : 0b0101
            s.maps[levels[i].mapID] = m
        }
        /// A level the player is still working on.
        func partial(_ i: Int, _ share: Double, rides: Int, fails: Int = 0, sling: Int, sled: Int, income: Int, coins: Int, rewards: [Int]) {
            guard i < levels.count else { return }
            var p = SaveData.LevelProgress()
            p.bestDistance = share * levels[i].length; p.runs = rides; p.failedRunsInARow = fails
            s.levels[levels[i].id] = p
            var m = map(sling, sled, income, coins, rewards)
            m.ridesBeforeFirstFinish = rides; m.flakes = 0b0001
            s.maps[levels[i].mapID] = m
        }
        func map(_ sling: Int, _ sled: Int, _ income: Int, _ coins: Int, _ rewards: [Int]) -> MapSave {
            var m = MapSave()
            m.gear = [.sling: sling, .sled: sled, .income: income]; m.coins = coins; m.lastRewards = rewards; m.ridesSinceVideo = 2
            return m
        }

        switch name {
        case "early":   // Level 1, half-way down. Income can be bought, Sling and Sled not yet.
            partial(0, 0.52, rides: 8, fails: 2, sling: 4, sled: 3, income: 2, coins: 640, rewards: [380, 415, 440])
            s.gems = 85
            s.boosters = ["rocket": 2, "magnet": 0]; s.armedRocket = true
            s.sessions = 3; s.tutorialDone = true; s.minutesPlayed = 8
        case "mid":     // Level 1 done, on Level 2. The next Sled can be bought.
            finish(0, stars: 2, sling: 8, sled: 9, income: 7, coins: 340, rewards: [790, 815, 860])
            partial(1, 0.55, rides: 9, sling: 3, sled: 4, income: 3, coins: 1_240, rewards: [420, 455, 480])
            s.gems = 85
            s.boosters = ["rocket": 3, "magnet": 1]
            s.sessions = 12; s.tutorialDone = true; s.minutesPlayed = 26
            s.ownedSkins.insert("sled.oak")
        case "rich":    // two levels done with every star, on Level 3
            finish(0, stars: 3, sling: 10, sled: 10, income: 10, coins: 2_150, rewards: [980, 1_010, 1_045])
            finish(1, stars: 3, sling: 9, sled: 10, income: 8, coins: 1_120, rewards: [870, 890, 905])
            partial(2, 0.4, rides: 5, sling: 3, sled: 2, income: 2, coins: 1_860, rewards: [350, 390, 430])
            s.gems = 1_250
            s.boosters = ["rocket": 5, "magnet": 3]
            s.sessions = 30; s.tutorialDone = true; s.minutesPlayed = 55
            s.ownedSkins.formUnion(["sled.oak", "sled.berry", "sled.crystal", "hat.beanie"])
        case "late":    // everything done
            for i in levels.indices { finish(i, stars: 3, sling: 10, sled: 10, income: 10, coins: 3_400, rewards: [980, 1_010, 1_045]) }
            s.gems = 3_100
            s.sessions = 60; s.tutorialDone = true; s.minutesPlayed = 180
            s.ownedSkins = Set(Skin.all.map(\.id))
        case "max":     // every level open, full gear, plenty of everything, nothing finished
            s.maxEverything(catalog: catalog)
            s.sessions = 5; s.minutesPlayed = 60
        default:        // "new": first launch
            break
        }
        s.ridesEver = s.levels.values.reduce(0) { $0 + $1.runs }
        return s
    }
}
