// SaveData.swift
// Sling Summit — the save file.
// Owner: agent 1 (docs/OWNERS.md)

import Foundation

// MARK: - Save file

struct SaveData: Codable, Equatable {
    var version = 1
    var coins = 0
    var gems = 0
    var upgrades: [String: Int] = ["sling": 1, "sled": 1, "income": 1]
    var boosters: [String: Int] = ["rocket": 0, "magnet": 0]
    var armedRocket = false
    var armedMagnet = false
    var levels: [String: LevelProgress] = [:]          // key: level id
    var ownedSkins: Set<String> = ["sled.classic", "hat.goggles", "scarf.mint"]
    var equipped: [String: String] = ["sled": "sled.classic", "hat": "hat.goggles", "scarf": "scarf.mint"]
    var daily = DailyState()
    var tutorialDone = false
    var sessions = 0
    var firstSessionStart: Date? = nil
    var runsSinceInterstitial = 0
    var freeRocketsDay: String = ""
    var freeRocketsUsed = 0
    var purchasedNoAds = false
    var purchasedStarter = false
    var clubActive = false
    var chestsOpened: Set<String> = []
    var lastLevelPlayed: String? = nil
    var settings = Settings()
    /// TestFlight tester account: every level open (optional so older saves still decode).
    var allLevelsOpen: Bool? = nil
    /// Build 12 rebuilt Timber Mill Run and Crystal Observatory: their best distances were reset once.
    var rebuiltMapsReset: Bool? = nil
    /// Per map (key: map id, "summit" …): its own coins, gear 1–10, flakes. Use GameStore.map(_:) / change(_:_:).
    var maps: [String: MapSave] = [:]
    var freeBox = FreeBoxSave()
    var ridesEver = 0
    var minutesPlayed = 0.0

    init() {}
    /// Tolerant: a missing or broken field costs only that field, never the whole save.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ k: CodingKeys, _ old: T) -> T { ((try? c.decodeIfPresent(T.self, forKey: k)) ?? nil) ?? old }
        version = read(.version, version); coins = read(.coins, coins); gems = read(.gems, gems)
        upgrades = read(.upgrades, upgrades); boosters = read(.boosters, boosters)
        armedRocket = read(.armedRocket, armedRocket); armedMagnet = read(.armedMagnet, armedMagnet)
        levels = read(.levels, levels); ownedSkins = read(.ownedSkins, ownedSkins); equipped = read(.equipped, equipped)
        daily = read(.daily, daily); tutorialDone = read(.tutorialDone, tutorialDone); sessions = read(.sessions, sessions)
        firstSessionStart = read(.firstSessionStart, firstSessionStart); runsSinceInterstitial = read(.runsSinceInterstitial, runsSinceInterstitial)
        freeRocketsDay = read(.freeRocketsDay, freeRocketsDay); freeRocketsUsed = read(.freeRocketsUsed, freeRocketsUsed)
        purchasedNoAds = read(.purchasedNoAds, purchasedNoAds); purchasedStarter = read(.purchasedStarter, purchasedStarter); clubActive = read(.clubActive, clubActive)
        chestsOpened = read(.chestsOpened, chestsOpened); lastLevelPlayed = read(.lastLevelPlayed, lastLevelPlayed); settings = read(.settings, settings)
        allLevelsOpen = read(.allLevelsOpen, allLevelsOpen); rebuiltMapsReset = read(.rebuiltMapsReset, rebuiltMapsReset)
        maps = read(.maps, maps); freeBox = read(.freeBox, freeBox); ridesEver = read(.ridesEver, ridesEver); minutesPlayed = read(.minutesPlayed, minutesPlayed)
    }

    /// Level ids whose course changed length in build 12.
    static let rebuiltMaps = ["2-11", "3-11"]

    /// One-time save upgrades. Stars and unlocks stay; a rebuilt map's best distance starts over
    /// (a finished one shows the new course as done). Returns true if anything changed.
    @discardableResult
    mutating func migrate(catalog: LevelCatalog) -> Bool {
        guard rebuiltMapsReset != true else { return false }
        for id in Self.rebuiltMaps {
            guard var p = levels[id] else { continue }
            p.bestDistance = p.finished ? (catalog.level(id)?.length ?? 0) : 0
            levels[id] = p
        }
        rebuiltMapsReset = true
        return true
    }

    struct LevelProgress: Codable, Equatable {
        var bestDistance: Double = 0
        var finished = false
        var starFinish = false
        var starFlakes = false        // all 3 flakes in one finishing run
        var starClean = false         // finishing run with 0 hits
        var failedRunsInARow = 0      // hints show after 2
        var runs = 0
        var stars: Int { [starFinish, starFlakes, starClean].filter { $0 }.count }
    }
    struct DailyState: Codable, Equatable { var day = 0; var lastClaim: Date? = nil }
    struct Settings: Codable, Equatable {
        var sound = true; var music = true; var haptics = true; var steerAssist = false; var language = "en"
    }

    func level(_ k: UpgradeKind) -> Int { upgrades[k.rawValue] ?? 1 }
    var totalStars: Int { levels.values.reduce(0) { $0 + $1.stars } }
    /// Levels open one after another: finish a level to open the next. Level 1 is always open.
    func levelUnlocked(_ id: String, catalog: LevelCatalog) -> Bool {
        guard catalog.level(id) != nil else { return false }
        if allLevelsOpen == true { return true }
        guard let prev = catalog.previous(of: id) else { return true }
        return levels[prev.id]?.finished == true
    }

    /// Apply a finished or failed level run. Returns true if this is a new best distance.
    @discardableResult
    mutating func record(levelId: String, distance: Double, finished: Bool, flakes: Int, hits: Int) -> Bool {
        var p = levels[levelId] ?? LevelProgress()
        let newBest = distance > p.bestDistance + 0.05
        p.bestDistance = max(p.bestDistance, distance)
        p.runs += 1
        if finished {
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

    /// nil = Pip
    var riderKey: String? { Skin.byId(equipped["rider"] ?? "")?.riderKey }
    func equippedSled() -> Skin { Skin.byId(equipped["sled"] ?? "") ?? Skin.all[0] }
    var pipBackAsset: String { equippedSled().sledKey.map { "pip.back.\($0)" } ?? "pip.back" }
    var pipTubeAsset: String { equippedSled().sledKey.map { "pip.tube.\($0)" } ?? "pip.tube" }
    var pipFrontAsset: String { equipped["hat"] == "hat.beanie" ? "pip.beanie" : "pip.front" }
}
