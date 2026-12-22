// Economy.swift
// Sling Summit — upgrades, currencies, skins, products and the save file.
// Prices and reward values are the design document's proposals (§ 8, § 9, § 15).

import Foundation

enum UpgradeKind: String, Codable, CaseIterable, Identifiable {
    case sling, sled, income
    var id: String { rawValue }

    static let maxLevel = 40

    /// Coins to go from `level` to `level + 1`, rounded to 5.
    func cost(from level: Int) -> Int {
        let (base, growth): (Double, Double) = switch self {
        case .sling: (160, 1.12)
        case .sled: (190, 1.12)
        case .income: (220, 1.18)
        }
        return Int((base * pow(growth, Double(level - 1)) / 5).rounded()) * 5
    }

    var title: String { switch self { case .sling: "Sling"; case .sled: "Sled"; case .income: "Income" } }
    var icon: String { switch self { case .sling: "icon.sling"; case .sled: "icon.sled"; case .income: "icon.income" } }

    /// Short text on the upgrade card.
    func statText(level: Int) -> String {
        switch self {
        case .sling: String(format: "Launch %.1f", launchSpeed(level))
        case .sled: "Glide \(Int(((1 + Sled.frictionStepPerLevel * Double(level - 1)) * 100).rounded()))%"
        case .income: String(format: "Coins ×%.1f", 1 + 0.1 * Double(level - 1))
        }
    }

    /// Before → after line on the upgrade sheet (screen 05).
    func detail(level: Int) -> (label: String, before: String, after: String, unit: String) {
        switch self {
        case .sling: ("Launch speed", String(format: "%.1f", launchSpeed(level)), String(format: "%.1f", launchSpeed(level + 1)), "m/s")
        case .sled: ("Glide", "\(Int(((1 + Sled.frictionStepPerLevel * Double(level - 1)) * 100).rounded()))", "\(Int(((1 + Sled.frictionStepPerLevel * Double(level)) * 100).rounded()))", "%")
        case .income: ("Coins per run", String(format: "×%.1f", 1 + 0.1 * Double(level - 1)), String(format: "×%.1f", 1 + 0.1 * Double(level)), "")
        }
    }

    var blurb: String {
        switch self {
        case .sling: "A stronger band launches Pip faster: +10 % launch speed per level."
        case .sled: "A slicker sled keeps its speed longer on flats and uphills."
        case .income: "Every coin, metre and finish bonus pays 10 % more per level."
        }
    }

    private func launchSpeed(_ level: Int) -> Double { Launch.baseSpeed * (1 + Launch.speedPerSlingLevel * Double(level - 1)) }
}

// MARK: - Skins (looks only; never change stats)

enum Rarity: String, Codable { case common, rare, epic, legendary
    var title: String { rawValue.uppercased() }
}

struct Skin: Identifiable, Hashable {
    enum Slot: String, Codable, CaseIterable { case rider, sled, hat, scarf
        var title: String { switch self { case .rider: "Riders"; case .hat: "Hats"; case .scarf: "Scarves"; case .sled: "Sleds" } }
    }
    enum Source: Hashable { case `default`, gems(Int), daily(Int), starterPack }
    let id: String
    let slot: Slot
    let name: String
    let rarity: Rarity
    let source: Source
    let asset: String          // wardrobe card image
    var sledKey: String? = nil // pip.back.<key> / pip.tube.<key>
    var riderKey: String? = nil // Art3D/riders/rider_<key>.usdz

    static let all: [Skin] = [
        .init(id: "sled.classic", slot: .sled, name: "Classic Tube", rarity: .common, source: .default, asset: "sled.classic", sledKey: nil),
        .init(id: "sled.berry", slot: .sled, name: "Berry Tube", rarity: .rare, source: .daily(7), asset: "sled.berry", sledKey: "berry"),
        .init(id: "sled.mint", slot: .sled, name: "Mint Racer", rarity: .rare, source: .starterPack, asset: "sled.mint", sledKey: "mint"),
        .init(id: "sled.crystal", slot: .sled, name: "Crystal Disc", rarity: .epic, source: .gems(400), asset: "sled.crystal", sledKey: "crystal"),
        .init(id: "sled.golden", slot: .sled, name: "Golden Saucer", rarity: .legendary, source: .gems(900), asset: "sled.golden", sledKey: "golden"),
        .init(id: "sled.oak", slot: .sled, name: "Oak Toboggan", rarity: .common, source: .gems(50), asset: "sled.oak", sledKey: "oak"),
        .init(id: "rider.pip", slot: .rider, name: "Pip", rarity: .common, source: .default, asset: "pip.front"),
        .init(id: "rider.husky", slot: .rider, name: "Husky", rarity: .rare, source: .gems(150), asset: "rider.husky", riderKey: "husky"),
        .init(id: "rider.fox", slot: .rider, name: "Fox", rarity: .rare, source: .gems(200), asset: "rider.fox", riderKey: "fox"),
        .init(id: "rider.owl", slot: .rider, name: "Snowy Owl", rarity: .epic, source: .gems(350), asset: "rider.owl", riderKey: "owl"),
        .init(id: "rider.reindeer", slot: .rider, name: "Reindeer", rarity: .epic, source: .gems(450), asset: "rider.reindeer", riderKey: "reindeer"),
        .init(id: "rider.seal", slot: .rider, name: "Seal Pup", rarity: .epic, source: .gems(500), asset: "rider.seal", riderKey: "seal"),
        .init(id: "rider.goat", slot: .rider, name: "Mountain Goat", rarity: .legendary, source: .gems(800), asset: "rider.goat", riderKey: "goat"),
        .init(id: "hat.goggles", slot: .hat, name: "Ski Goggles", rarity: .common, source: .default, asset: "pip.front"),
        .init(id: "hat.beanie", slot: .hat, name: "Bobble Beanie", rarity: .rare, source: .gems(150), asset: "pip.beanie"),
        .init(id: "scarf.mint", slot: .scarf, name: "Mint Knit", rarity: .common, source: .default, asset: "icon.scarf"),
    ]
    static func byId(_ id: String) -> Skin? { all.first { $0.id == id } }
    static let riderKeys: [String] = all.compactMap(\.riderKey)
}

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

enum DailyRewards {
    // Day 1…7 (design § 5.3). Proposal; product owner to confirm.
    enum Reward: Equatable { case coins(Int), gems(Int), rocket(Int), magnet(Int), skin(String)
        var title: String {
            switch self {
            case .coins(let n): "\(n) coins"
            case .gems(let n): "\(n) gems"
            case .rocket(let n): "Rocket ×\(n)"
            case .magnet(let n): "Magnet ×\(n)"
            case .skin: "Berry Tube"
            }
        }
        var icon: String {
            switch self {
            case .coins: "icon.coin"; case .gems: "icon.gem"; case .rocket: "icon.rocket"
            case .magnet: "icon.magnet"; case .skin: "sled.berry"
            }
        }
    }
    static let ladder: [Reward] = [.coins(100), .gems(5), .rocket(2), .coins(300), .gems(10), .magnet(2), .skin("sled.berry")]
}

/// Chest after finishing x-05 and x-10 for the first time (design § 7.2). Values are proposals.
enum ChestRewards {
    /// A chest the first time each level is finished; later levels pay more.
    static func contents(forLevel id: String) -> [DailyRewards.Reward] {
        let n = LevelCatalog.shared.level(id)?.index ?? 1
        return [.coins(500 * n), .gems(10 * n), .rocket(1)]
    }
}

enum Products {
    static let noAds = "lv.slingsummit.noads"                 // non-consumable €4.99
    static let starterPack = "lv.slingsummit.starter"         // non-consumable €2.99, shown once after 1-05
    static let gemsS = "lv.slingsummit.gems80"                // €0.99, 70 gems (id keeps its original amount)
    static let gemsM = "lv.slingsummit.gems450"               // €4.99
    static let gemsL = "lv.slingsummit.gems1000"              // €9.99, 1,200 gems
    static let gemsXL = "lv.slingsummit.gems2200"             // €19.99, 2,900 gems
    static let clubMonthly = "lv.slingsummit.club.monthly"    // €3.99 / month, no trial
    static let clubYearly = "lv.slingsummit.club.yearly"      // €24.99 / year, 3-day free trial
    static let gemPacks: [(id: String, gems: Int, tag: String?)] = [(gemsS, 70, nil), (gemsM, 450, "POPULAR"), (gemsL, 1200, nil), (gemsXL, 2900, "BEST VALUE")]
    static let all = [noAds, starterPack, gemsS, gemsM, gemsL, gemsXL, clubMonthly, clubYearly]
}

enum GemPrices {
    static let rocket = 5, magnet = 5
    static let coinBundle = 100      // gems → 1,500 coins × world number
}

enum AdRules {
    /// One full-screen ad (video or playable) when leaving the results of every 3rd run.
    static let interstitialEveryRuns = 3
    static let freeRocketsPerDay = 3
}
