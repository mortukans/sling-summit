// SaveData.swift
// Sling Summit — the save together with the level catalogue. The save itself, moving old saves and merging two devices are in
// app/SummitRules/Sources/SummitRules/SaveModel.swift (tested on Linux).
// Owner: agent 1 (docs/OWNERS.md)

import Foundation

extension SaveData {
    /// One-time save upgrades. Returns true if anything changed.
    @discardableResult
    mutating func migrate(catalog: LevelCatalog) -> Bool { migrate { catalog.level($0)?.length } }

    /// Levels open one after another: finish a level to open the next. Level 1 is always open.
    func levelUnlocked(_ id: String, catalog: LevelCatalog) -> Bool {
        guard catalog.level(id) != nil else { return false }
        if allLevelsOpen == true { return true }
        guard let prev = catalog.previous(of: id) else { return true }
        return levels[prev.id]?.finished == true
    }

    /// The level the player is on: the last one played or picked on the Levels screen, also when it is finished.
    /// A save without one: the first unfinished open level.
    func currentLevel(catalog: LevelCatalog) -> Level {
        if let id = lastLevelPlayed, let l = catalog.level(id) { return l }
        for l in catalog.levels where levelUnlocked(l.id, catalog: catalog) && levels[l.id]?.finished != true { return l }
        return catalog.levels.last(where: { levelUnlocked($0.id, catalog: catalog) }) ?? catalog.levels[0]
    }

    /// Apply a finished or failed level run. Only the first finish of a level moves the player on to the next one.
    /// Returns true if this is a new best distance.
    @discardableResult
    mutating func record(levelId: String, distance: Double, finished: Bool, flakes: Int, hits: Int) -> Bool {
        var p = levels[levelId] ?? LevelProgress()
        let newBest = distance > p.bestDistance + 0.05
        p.bestDistance = max(p.bestDistance, distance)
        p.runs += 1
        if finished {
            if !p.finished { lastLevelPlayed = LevelCatalog.shared.next(of: levelId)?.id ?? levelId }
            p.finished = true
            p.starFinish = true
            if flakes >= Level.flakesPerLevel { p.starFlakes = true }
            if hits == 0 { p.starClean = true }
            p.failedRunsInARow = 0
        } else {
            p.failedRunsInARow += 1
        }
        levels[levelId] = p
        return newBest
    }

    /// Coins go to `map`.
    mutating func grant(_ r: DailyRewards.Reward, coinsTo map: String) {
        switch r {
        case .coins(let n): maps[map, default: MapSave()].coins += n
        case .gems(let n): gems += n
        case .rocket(let n): boosters["rocket", default: 0] += n
        case .magnet(let n): boosters["magnet", default: 0] += n
        case .skin(let id): ownedSkins.insert(id)
        }
    }

    // MARK: looks

    /// nil = Pip
    var riderKey: String? { Skin.byId(equipped["rider"] ?? "")?.riderKey }
    func equippedSled() -> Skin { Skin.byId(equipped["sled"] ?? "") ?? Skin.all[0] }
    var pipBackAsset: String { equippedSled().sledKey.map { "pip.back.\($0)" } ?? "pip.back" }
    var pipTubeAsset: String { equippedSled().sledKey.map { "pip.tube.\($0)" } ?? "pip.tube" }
    var pipFrontAsset: String { equipped["hat"] == "hat.beanie" ? "pip.beanie" : "pip.front" }
}
