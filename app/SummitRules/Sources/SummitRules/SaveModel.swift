// SaveModel.swift
// Sling Summit — everything a player has: the contents of save.json. Pure rules, tested on Linux (SaveTests.swift).
// The parts that need the level catalogue are in app/SlingSummit/Core/SaveData.swift.
// Owner: agent 1 (docs/OWNERS.md)

import Foundation

struct SaveData: Codable, Equatable {
    /// 1 = up to build 14 (shared coins, upgrades to 40). 2 = every map has its own coins and gear.
    static let currentVersion = 2

    var version = SaveData.currentVersion
    /// Change `gems` and `boosters` as you like: `wallet` keeps the counters for merging two devices.
    var gems = 0 { didSet { wallet.book("gems", gems) } }
    var boosters: [String: Int] = ["rocket": 0, "magnet": 0] {
        didSet { for k in Set(oldValue.keys).union(boosters.keys) { wallet.book(k, boosters[k] ?? 0) } }
    }
    var wallet = Wallet()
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
    /// The current level: the last one played or picked, also when it is finished. Its first finish moves it to the next level.
    var lastLevelPlayed: String? = nil
    var settings = Settings()
    /// Testers: every level open.
    var allLevelsOpen: Bool? = nil
    /// Build 12 rebuilt Timber Mill Run and Crystal Observatory: their best distances were reset once.
    var rebuiltMapsReset: Bool? = nil
    /// Per map (key: map id, "summit" …): its own coins, gear 1–10, flakes. Use GameStore.map(_:) / change(_:_:).
    var maps: [String: MapSave] = [:]
    var freeBox = FreeBoxSave()
    var ridesEver = 0
    var minutesPlayed = 0.0
    /// +1 for "Reset progress": an older copy in iCloud must not bring the old progress back.
    var resets = 0

    init() {}
    /// Tolerant: a missing or broken field costs only that field, never the whole save.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // A version 2 file always has "maps". Without this, a lost "version" would move the save a second time and reset all gear.
        version = c.read(.version, c.contains(.maps) ? Self.currentVersion : 1)
        gems = max(0, c.read(.gems, gems)); wallet = c.read(.wallet, wallet)
        boosters = c.readEach(.boosters, boosters); armedRocket = c.read(.armedRocket, armedRocket); armedMagnet = c.read(.armedMagnet, armedMagnet)
        levels = c.readEach(.levels, levels)
        ownedSkins = c.read(.ownedSkins, ownedSkins); equipped = c.readEach(.equipped, equipped)
        daily = c.read(.daily, daily); tutorialDone = c.read(.tutorialDone, tutorialDone)
        sessions = c.read(.sessions, sessions); firstSessionStart = c.read(.firstSessionStart, firstSessionStart)
        runsSinceInterstitial = c.read(.runsSinceInterstitial, runsSinceInterstitial)
        freeRocketsDay = c.read(.freeRocketsDay, freeRocketsDay); freeRocketsUsed = c.read(.freeRocketsUsed, freeRocketsUsed)
        purchasedNoAds = c.read(.purchasedNoAds, purchasedNoAds); purchasedStarter = c.read(.purchasedStarter, purchasedStarter)
        clubActive = c.read(.clubActive, clubActive)
        chestsOpened = c.read(.chestsOpened, chestsOpened); lastLevelPlayed = c.read(.lastLevelPlayed, lastLevelPlayed)
        settings = c.read(.settings, settings)
        allLevelsOpen = c.read(.allLevelsOpen, allLevelsOpen); rebuiltMapsReset = c.read(.rebuiltMapsReset, rebuiltMapsReset)
        maps = c.readEach(.maps, maps); freeBox = c.read(.freeBox, freeBox)
        ridesEver = c.read(.ridesEver, ridesEver); minutesPlayed = c.read(.minutesPlayed, minutesPlayed)
        resets = c.read(.resets, resets)
        // The wallet knows the numbers. A save without one (up to build 14) starts it.
        if wallet.knows("gems") { gems = max(0, wallet.balance("gems")) } else { wallet.book("gems", gems) }
        for k in Set(boosters.keys).union(["rocket", "magnet"]) {
            if wallet.knows(k) { boosters[k] = max(0, wallet.balance(k)) } else { wallet.book(k, boosters[k] ?? 0) }
        }
    }

    // MARK: gems and boosters

    /// false: not enough gems, nothing changed.
    mutating func spendGems(_ n: Int) -> Bool {
        guard gems >= n else { return false }
        gems -= n
        return true
    }
    /// Something paid for with real money: `item` is "gems", "rocket" or "magnet", `receipt` the transaction. The same receipt
    /// adds nothing a second time: not after a failed write, not after a crash, not on another device. false: it was there already.
    @discardableResult
    mutating func credit(_ item: String, _ n: Int, receipt: String) -> Bool {
        guard wallet.credit(item, n, receipt: receipt) else { return false }
        if item == "gems" { gems = wallet.balance("gems") } else { boosters[item] = wallet.balance(item) }
        return true
    }

    struct LevelProgress: Codable, Equatable {
        var bestDistance: Double = 0
        var finished = false
        var starFinish = false
        var starFlakes = false        // all flakes in one finishing run
        var starClean = false         // finishing run with 0 hits
        var failedRunsInARow = 0      // hints show after 2
        var runs = 0
        var stars: Int { [starFinish, starFlakes, starClean].filter { $0 }.count }

        init() {}
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            bestDistance = c.read(.bestDistance, 0); finished = c.read(.finished, false)
            starFinish = c.read(.starFinish, false); starFlakes = c.read(.starFlakes, false); starClean = c.read(.starClean, false)
            failedRunsInARow = c.read(.failedRunsInARow, 0); runs = c.read(.runs, 0)
        }
    }
    struct DailyState: Codable, Equatable {
        var day = 0
        var lastClaim: Date? = nil

        init() {}
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            day = max(0, c.read(.day, 0)); lastClaim = c.read(.lastClaim, lastClaim)
        }
    }
    struct Settings: Codable, Equatable {
        var sound = true; var music = true; var haptics = true; var steerAssist = false; var language = "en"

        init() {}
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            sound = c.read(.sound, true); music = c.read(.music, true); haptics = c.read(.haptics, true)
            steerAssist = c.read(.steerAssist, false); language = c.read(.language, "en")
        }
    }

    var totalStars: Int { levels.values.reduce(0) { $0 + $1.stars } }
}

// MARK: - Moving old saves

extension SaveData {
    /// Level ids whose course changed length in build 12.
    static let rebuiltMaps = ["2-11", "3-11"]
    /// The levels an old save can hold, and their map ids.
    static let oldLevels = ["1-11": "summit", "1-12": "harbor", "2-11": "timber", "3-11": "aurora", "4-11": "express"]
    static let thankYouGems = 50

    /// One-time save upgrades. `length` = metres of a level. Returns true if anything changed.
    @discardableResult
    mutating func migrate(length: (String) -> Double?) -> Bool {
        let rebuilt = resetRebuiltMaps(length: length), moved = moveToMaps()
        return rebuilt || moved
    }

    /// Stars and unlocks stay; a rebuilt map's best distance starts over (a finished one shows the new course as done).
    private mutating func resetRebuiltMaps(length: (String) -> Double?) -> Bool {
        guard rebuiltMapsReset != true else { return false }
        for id in Self.rebuiltMaps {
            guard var p = levels[id] else { continue }
            p.bestDistance = p.finished ? (length(id) ?? 0) : 0
            levels[id] = p
        }
        rebuiltMapsReset = true
        return true
    }

    /// Version 1 → 2 (1-DEVELOPER.md, "Moving existing testers over"): finished maps get gear 10, the others start at 1.
    /// The old shared coins and upgrades are not read any more, so they are gone. 50 gems once as a thank-you.
    private mutating func moveToMaps() -> Bool {
        guard version < 2 else { return false }
        version = 2
        levels = levels.filter { Self.oldLevels[$0.key] != nil }      // the classic levels no longer exist
        for (id, p) in levels {
            guard let map = Self.oldLevels[id], maps[map] == nil else { continue }
            var m = MapSave()
            if p.finished { m.finished = true; m.maxOut() }
            m.flakes = p.starFlakes ? 0b1111 : 0
            maps[map] = m
        }
        if let id = lastLevelPlayed, levels[id]?.finished == true { lastLevelPlayed = nil }       // go on with the first unfinished one
        ridesEver = max(ridesEver, levels.values.reduce(0) { $0 + $1.runs })
        gems += Self.thankYouGems
        return true
    }
}

// MARK: - Two devices, testers

extension SaveData {
    /// This device's save and the iCloud copy. Every map, star and gem survives, whichever device it comes from.
    func merged(with other: SaveData, economy: (String) -> MapEconomy) -> SaveData {
        var other = other
        other.wallet.owner = wallet.owner
        guard other.resets == resets else { return other.resets > resets ? other : self }
        // `a` decides about looks and settings: this device, unless nobody has played here yet (a new phone).
        let (a, b) = ridesEver == 0 ? (other, self) : (self, other)
        var s = a
        s.version = max(a.version, b.version)
        let wallet = a.wallet.merged(with: b.wallet)
        s.wallet = wallet
        s.gems = wallet.balance("gems")
        s.boosters = Dictionary(uniqueKeysWithValues: Set(a.boosters.keys).union(b.boosters.keys).map { ($0, wallet.balance($0)) })
        s.levels.merge(b.levels) { x, y in
            var p = y.runs > x.runs ? y : x
            p.bestDistance = max(x.bestDistance, y.bestDistance)
            p.finished = x.finished || y.finished
            p.starFinish = x.starFinish || y.starFinish
            p.starFlakes = x.starFlakes || y.starFlakes
            p.starClean = x.starClean || y.starClean
            return p
        }
        for (id, m) in b.maps { s.maps[id] = s.maps[id].map { $0.merged(with: m, eco: economy(id)) } ?? m }
        s.ownedSkins.formUnion(b.ownedSkins)
        s.chestsOpened.formUnion(b.chestsOpened)
        if (b.daily.lastClaim ?? .distantPast) > (a.daily.lastClaim ?? .distantPast) { s.daily = b.daily }
        if (b.freeBox.lastTaken ?? .distantPast) > (a.freeBox.lastTaken ?? .distantPast) {
            s.freeBox = b.freeBox
            s.freeBox.messagesOn = a.freeBox.messagesOn
        }
        s.freeBox.taken = max(a.freeBox.taken, b.freeBox.taken)
        s.tutorialDone = a.tutorialDone || b.tutorialDone
        s.sessions = max(a.sessions, b.sessions)
        s.firstSessionStart = [a.firstSessionStart, b.firstSessionStart].compactMap { $0 }.min()
        s.purchasedNoAds = a.purchasedNoAds || b.purchasedNoAds
        s.purchasedStarter = a.purchasedStarter || b.purchasedStarter
        s.lastLevelPlayed = a.lastLevelPlayed ?? b.lastLevelPlayed
        s.allLevelsOpen = a.allLevelsOpen ?? b.allLevelsOpen
        s.ridesEver = max(a.ridesEver, b.ridesEver)
        s.minutesPlayed = max(a.minutesPlayed, b.minutesPlayed)
        return s
    }

    /// "Reset progress" for testers: a new player, but purchases and settings stay.
    func resetProgress() -> SaveData {
        var s = SaveData()
        s.resets = resets + 1
        s.wallet.owner = wallet.owner
        s.rebuiltMapsReset = true
        s.sessions = 1
        s.settings = settings
        s.purchasedNoAds = purchasedNoAds
        s.purchasedStarter = purchasedStarter
        s.clubActive = clubActive
        if purchasedStarter { s.ownedSkins.insert("sled.mint") }
        return s
    }
}
