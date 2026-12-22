// SaveTests.swift - the save file: moving a build 14 save, broken files, two devices. Runs on Linux with `swift test`.
import XCTest
@testable import SummitRules

final class SaveTests: XCTestCase {
    /// A real save from a build 14 tester.
    static let build14 = #"{"version":1,"coins":1003482,"gems":100012,"upgrades":{"sling":40,"sled":40,"income":40},"boosters":{"rocket":98,"magnet":99},"armedRocket":false,"armedMagnet":true,"levels":{"1-11":{"bestDistance":1223.25,"finished":true,"starFinish":true,"starFlakes":true,"starClean":false,"failedRunsInARow":0,"runs":9},"1-12":{"bestDistance":1145.5,"finished":true,"starFinish":true,"starFlakes":false,"starClean":true,"failedRunsInARow":0,"runs":4},"2-11":{"bestDistance":1794.5,"finished":true,"starFinish":true,"starFlakes":false,"starClean":false,"failedRunsInARow":0,"runs":3},"4-11":{"bestDistance":642.5,"finished":false,"starFinish":false,"starFlakes":false,"starClean":false,"failedRunsInARow":2,"runs":2}},"ownedSkins":["sled.classic","sled.crystal","rider.pip","rider.fox","hat.goggles","scarf.mint"],"equipped":{"sled":"sled.crystal","hat":"hat.goggles","scarf":"scarf.mint","rider":"rider.fox"},"daily":{"day":2,"lastClaim":819651930.25},"tutorialDone":true,"sessions":14,"firstSessionStart":819578467.5,"runsSinceInterstitial":2,"freeRocketsDay":"2026-12-22","freeRocketsUsed":1,"purchasedNoAds":false,"purchasedStarter":false,"clubActive":false,"chestsOpened":["1-11","1-12"],"lastLevelPlayed":"4-11","settings":{"sound":true,"music":true,"haptics":true,"steerAssist":false,"language":"en"},"allLevelsOpen":true,"rebuiltMapsReset":true}"#

    private let eco = MapEconomy(level: 1, targetMinutes: 15, plannedRides: 13, coinUnit: 5,
                                 prices: ["sling": Array(repeating: 100, count: 9), "sled": Array(repeating: 200, count: 9), "income": Array(repeating: 300, count: 9)])
    private let maxed: [Gear: Int] = [.sling: 10, .sled: 10, .income: 10], start: [Gear: Int] = [.sling: 1, .sled: 1, .income: 1]
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private func decode(_ s: String) throws -> SaveData { try XCTUnwrap(SaveFile.decode(Data(s.utf8))) }
    private func again(_ s: SaveData) throws -> SaveData { try XCTUnwrap(SaveFile.decode(try XCTUnwrap(SaveFile.encode(s)))) }

    // MARK: Moving old saves

    func testBuild14SaveMoves() throws {
        let old = try decode(Self.build14)
        XCTAssertEqual(old.version, 1)
        var s = old
        XCTAssertTrue(s.migrate { _ in nil })
        XCTAssertEqual(s.version, 2)
        for id in ["summit", "harbor", "timber"] {
            XCTAssertEqual(s.maps[id]?.gear, maxed, id); XCTAssertEqual(s.maps[id]?.finished, true, id)
        }
        XCTAssertEqual(s.maps["express"]?.gear, start); XCTAssertEqual(s.maps["express"]?.finished, false)
        XCTAssertEqual((s.maps["aurora"] ?? MapSave()).gear, start)
        XCTAssertTrue(s.maps.values.allSatisfy { $0.coins == 0 }, "old coins are dropped")
        XCTAssertEqual(s.maps["summit"]?.flakes, 0b1111)
        XCTAssertEqual(s.maps["harbor"]?.flakes, 0)
        XCTAssertEqual(s.gems, 100_062)
        XCTAssertEqual(s.levels, old.levels); XCTAssertEqual(s.totalStars, 5)
        XCTAssertEqual(s.allLevelsOpen, true)
        XCTAssertEqual(s.ownedSkins, old.ownedSkins); XCTAssertEqual(s.equipped, old.equipped)
        XCTAssertEqual(s.boosters, ["rocket": 98, "magnet": 99]); XCTAssertTrue(s.armedMagnet)
        XCTAssertEqual(s.chestsOpened, ["1-11", "1-12"]); XCTAssertEqual(s.daily, old.daily)
        XCTAssertEqual(s.lastLevelPlayed, "4-11")
        XCTAssertEqual(s.ridesEver, 18)
        XCTAssertEqual(s.freeBox, FreeBoxSave(), "the notification question starts from the beginning")

        // only once, also after writing and reading it
        let moved = s
        XCTAssertFalse(s.migrate { _ in nil })
        s = try again(s)
        XCTAssertFalse(s.migrate { _ in nil })
        XCTAssertEqual(s, moved)
        XCTAssertFalse(String(decoding: try XCTUnwrap(SaveFile.encode(s)), as: UTF8.self).contains("1003482"))
    }

    func testNormalOldSave() throws {
        var finished = try decode(#"{"version":1,"levels":{"1-11":{"finished":true}},"lastLevelPlayed":"1-11"}"#)
        finished.migrate { _ in nil }
        XCTAssertNil(finished.lastLevelPlayed, "goes on with the first unfinished level")

        var s = try decode(#"{"version":1,"coins":820,"gems":15,"upgrades":{"sling":6,"sled":5,"income":2},"levels":{"1-11":{"bestDistance":900,"finished":false,"starFinish":false,"starFlakes":false,"starClean":false,"failedRunsInARow":1,"runs":6},"1-05":{"bestDistance":400,"finished":true,"starFinish":true,"starFlakes":true,"starClean":true,"failedRunsInARow":0,"runs":2}}}"#)
        XCTAssertTrue(s.migrate { _ in nil })
        XCTAssertEqual(s.maps["summit"], MapSave())
        XCTAssertEqual(s.gems, 65)
        XCTAssertEqual(s.levels["1-11"]?.bestDistance, 900)
        XCTAssertNil(s.levels["1-05"], "the classic levels are gone")
    }

    // MARK: Fields

    func testLosingOneFieldLosesOnlyThatField() throws {
        var s = try decode(Self.build14)
        s.migrate { _ in nil }
        s.maps["summit"]?.coins = 77; s.minutesPlayed = 12.5; s.wallet.owner = "phone"; s.gems -= 3; s.boosters["rocket"] = 5; s.resets = 1
        s.freeBox.taken = 2; s.freeBox.lastTaken = Date(timeIntervalSinceReferenceDate: 5)
        s.maps["express"]?.failsAtSpot = [3: 2]; s.maps["express"]?.minutes = 4.5; s.maps["express"]?.lastRewards = [300, 310]
        XCTAssertEqual(try again(s), s)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(SaveFile.encode(s))) as? [String: Any])
        for key in json.keys {
            for broken in [nil, ["?"]] as [Any?] {
                var j = json; j[key] = broken
                var t = try XCTUnwrap(SaveFile.decode(try JSONSerialization.data(withJSONObject: j)), key)
                XCTAssertEqual(t.version, 2, key)
                let after = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(SaveFile.encode(t))) as? [String: Any])
                for other in json.keys where other != key {
                    XCTAssertEqual(try text(json[other]), try text(after[other]), "\(other) changed when \(key) was lost")
                }
                if key != "rebuiltMapsReset" { XCTAssertFalse(t.migrate { _ in nil }, key) }
            }
        }
    }

    func testBrokenEntriesInside() throws {
        let s = try decode(#"{"version":2,"maps":{"summit":{"coins":50,"gear":{"sling":4,"sled":"x","rope":3,"income":99}},"harbor":7,"timber":{"coins":"many","flakes":5}},"levels":{"1-11":{"finished":true},"1-12":[]}}"#)
        XCTAssertEqual(s.maps["summit"]?.coins, 50)
        XCTAssertEqual(s.maps["summit"]?.gear, [.sling: 4, .sled: 1, .income: 10])
        XCTAssertNil(s.maps["harbor"])
        XCTAssertEqual(s.maps["timber"]?.coins, 0); XCTAssertEqual(s.maps["timber"]?.flakes, 5)
        XCTAssertEqual(s.levels["1-11"]?.finished, true); XCTAssertNil(s.levels["1-12"])
    }

    func testBrokenNumberDoesNotStopTheSave() throws {
        var s = SaveData(); s.gems = 9; s.minutesPlayed = .nan
        let t = try again(s)
        XCTAssertEqual(t.gems, 9); XCTAssertEqual(t.minutesPlayed, 0)
    }

    // MARK: The file

    func testFileIsWrittenAndRead() throws {
        var f = SaveFile(url: folder.appendingPathComponent("save.json"))
        XCTAssertNil(f.load(), "no file yet")
        var s = SaveData(); s.gems = 5; s.maps["harbor"] = MapSave()
        XCTAssertTrue(f.write(try XCTUnwrap(SaveFile.encode(s))))
        XCTAssertEqual(f.load(), s)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["save.json"], "no backup of a good file")
    }

    func testUnreadableFilesAreCopiedFirst() throws {
        let half = String(Self.build14.prefix(700))
        for (i, text) in ["", "not a save", "[1,2]", half].enumerated() {
            let url = folder.appendingPathComponent("save.json"), copy = folder.appendingPathComponent("save-broken-\(1000 + i).json")
            try Data(text.utf8).write(to: url)
            var f = SaveFile(url: url)
            XCTAssertNil(f.load(now: Date(timeIntervalSince1970: Double(1000 + i))), text)
            XCTAssertFalse(f.locked)
            XCTAssertTrue(f.write(try XCTUnwrap(SaveFile.encode(SaveData()))))
            XCTAssertEqual(try Data(contentsOf: copy), Data(text.utf8), "the copy holds the old bytes")
            XCTAssertEqual(f.load(), SaveData())
        }
    }

    // MARK: Two devices

    func testMergeKeepsEveryMap() throws {
        var a = SaveData(), b = SaveData()
        a.ridesEver = 5; b.ridesEver = 9
        a.record("1-11", finished: true, best: 1223); b.record("1-11", finished: false, best: 700); b.record("1-12", finished: false, best: 300)
        a.maps["summit"] = map([.sling: 3, .sled: 4, .income: 1], coins: 10, flakes: 0b0011)     // worth 810
        b.maps["summit"] = map([.sling: 1, .sled: 1, .income: 1], coins: 500, flakes: 0b0111)    // the older copy, before shopping
        b.maps["harbor"] = map([.sling: 2, .sled: 1, .income: 1], coins: 40, flakes: 0)
        for m in [a.merged(with: b) { _ in eco }, b.merged(with: a) { _ in eco }] {
            XCTAssertEqual(m.maps["summit"]?.gear, [.sling: 3, .sled: 4, .income: 1])
            XCTAssertEqual(m.maps["summit"]?.coins, 10, "coins already spent don't come back")
            XCTAssertEqual(m.maps["summit"]?.flakes, 0b0111)
            XCTAssertEqual(m.maps["harbor"], b.maps["harbor"])
            XCTAssertEqual(m.levels["1-11"]?.finished, true); XCTAssertEqual(m.levels["1-11"]?.bestDistance, 1223)
            XCTAssertEqual(m.levels["1-12"]?.bestDistance, 300)
            XCTAssertEqual(m.ridesEver, 9)
            XCTAssertEqual(m.merged(with: m) { _ in eco }, m)
            XCTAssertEqual(m.merged(with: a) { _ in eco }, m, "an old copy changes nothing")
        }
    }

    func testMergeDoesNotRefundOrLoseGems() {
        var a = SaveData(); a.ridesEver = 1; a.gems = 400
        var b = a
        a.wallet.owner = "phone"; b.wallet.owner = "pad"
        a.gems -= 100; a.ownedSkins.insert("rider.husky")       // bought here
        XCTAssertEqual(a.merged(with: b) { _ in eco }.gems, 300)
        b.gems += 20                                                                // earned there meanwhile
        let m = b.merged(with: a) { _ in eco }
        XCTAssertEqual(m.gems, 320); XCTAssertTrue(m.ownedSkins.contains("rider.husky"))
    }

    func testNewPhoneTakesTheCloud() throws {
        var cloud = try decode(Self.build14); cloud.migrate { _ in nil }
        var fresh = SaveData(); fresh.sessions = 1; fresh.rebuiltMapsReset = true
        let m = fresh.merged(with: cloud) { _ in eco }
        XCTAssertEqual(m.maps, cloud.maps); XCTAssertEqual(m.equipped, cloud.equipped); XCTAssertEqual(m.gems, cloud.gems)
    }

    func testResetIsNotUndoneByTheCloud() throws {
        var old = try decode(Self.build14); old.migrate { _ in nil }
        old.purchasedNoAds = true; old.settings.music = false
        let s = old.resetProgress()
        XCTAssertTrue(s.maps.isEmpty); XCTAssertTrue(s.levels.isEmpty); XCTAssertEqual(s.gems, 0); XCTAssertNil(s.allLevelsOpen)
        XCTAssertTrue(s.purchasedNoAds); XCTAssertFalse(s.settings.music)
        XCTAssertEqual(s.merged(with: old) { _ in eco }, s)
        XCTAssertEqual(old.merged(with: s) { _ in eco }, s)
    }

    // MARK: Economy

    func testMapWithoutAFileUsesTheNewest() throws {
        let file = Data(#"{"level":2,"targetMinutes":20,"plannedRides":18,"coinUnit":2,"prices":{"sled":[535]},"priceBase":1}"#.utf8)
        let files = ["summit": Data("{}".utf8), "harbor": file, "timber": file]
        XCTAssertEqual(MapEconomy.find("harbor") { files[$0] }?.from, "harbor")
        XCTAssertEqual(MapEconomy.find("cloudcity") { files[$0] }?.from, "timber")
        XCTAssertEqual(MapEconomy.find("summit") { files[$0] }?.from, "timber", "a broken file counts as missing")
        XCTAssertNil(MapEconomy.find("summit") { _ in nil })
        let e = try XCTUnwrap(MapEconomy.find("harbor") { files[$0] }).economy
        XCTAssertEqual(e.price(.sled, from: 1), 535)
        XCTAssertNil(e.price(.sled, from: 2)); XCTAssertNil(e.price(.sled, from: 0)); XCTAssertNil(eco.price(.sled, from: 10))
    }

    func testCoinsForRides() {
        var m = MapSave()
        XCTAssertEqual(m.coins(forRides: 2), 600)
        m.lastRewards = [100, 400, 500, 612]                       // only the last 3 count: 504 on average
        XCTAssertEqual(m.coins(forRides: 1), 500)
        XCTAssertEqual(m.coins(forRides: 3), FreeBox.value(m))
    }

    /// One JSON value as text. Sets are written in any order, so lists of names are sorted.
    private func text(_ v: Any?) throws -> String {
        var value = try XCTUnwrap(v)
        if let names = value as? [String] { value = names.sorted() }
        return String(decoding: try JSONSerialization.data(withJSONObject: ["v": value], options: .sortedKeys), as: UTF8.self)
    }
    private func map(_ gear: [Gear: Int], coins: Int, flakes: Int) -> MapSave {
        var m = MapSave(); m.gear = gear; m.coins = coins; m.flakes = flakes; return m
    }
}

private extension SaveData {
    mutating func record(_ level: String, finished: Bool, best: Double) {
        var p = LevelProgress(); p.finished = finished; p.bestDistance = best; p.runs = 1
        levels[level] = p
    }
}
