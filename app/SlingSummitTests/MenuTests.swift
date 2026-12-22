// MenuTests.swift
// Sling Summit — what the menus show (built from the map list) and what purchases give. No StoreKit calls.
// Owner: agent 7 (docs/OWNERS.md)

import XCTest
@testable import SlingSummit

final class MapMenuTests: XCTestCase {
    /// A ninth line in `allMaps` changes the count, the stars and the chapters by itself.
    func testNinthMapChangesEveryNumber() {
        let nine = allMaps + [MapEntry(id: "ninth", name: "Ninth Mountain", teaser: "New", hasTraps: false)]
        let before = MapMenu(maps: allMaps, inThisBuild: { _ in true })
        let after = MapMenu(maps: nine, inThisBuild: { _ in true })
        XCTAssertEqual(after.total, before.total + 1)
        XCTAssertEqual(after.maxStars, before.maxStars + 3)
        XCTAssertEqual(after.title(of: "ninth"), "LEVEL \(nine.count) OF \(nine.count)")
        XCTAssertEqual(after.title(of: "summit"), "LEVEL 1 OF \(nine.count)")
        XCTAssertEqual(after.chapters.last?.rows.last?.id, "ninth")
    }

    func testChaptersOfFive() {
        let maps = (1...11).map { MapEntry(id: "m\($0)", name: "M\($0)", teaser: "", hasTraps: false) }
        let chapters = MapMenu(maps: maps, inThisBuild: { _ in true }).chapters
        XCTAssertEqual(chapters.map(\.rows.count), [5, 5, 1])
        XCTAssertEqual(chapters.map(\.number), [1, 2, 3])
        XCTAssertEqual(chapters[1].rows.map(\.number), [6, 7, 8, 9, 10])
    }

    /// Only maps that are in the build get a card, and they are never numbered by their old ids (1-11 …).
    func testThisBuildShowsItsOwnMaps() {
        let menu = MapMenu()
        XCTAssertEqual(menu.rows.map(\.id), CourseV2.maps.map(\.dir))
        XCTAssertEqual(menu.rows.map(\.number), Array(1...CourseV2.maps.count))
        for row in menu.rows { XCTAssertEqual(Level.of(map: row.id)?.index, row.number, row.id) }
    }

    @MainActor func testSingleFlakes() throws {
        let store = GameStore(inMemory: true)
        let level = try XCTUnwrap(store.catalog.levels.first)
        XCTAssertEqual(store.flakes(on: level), [false, false, false, false])
        store.change(level.mapID) { $0.flakes = 0b0101 }
        XCTAssertEqual(store.flakes(on: level), [true, false, true, false])
        store.save.levels[level.id, default: .init()].starFlakes = true
        XCTAssertEqual(store.flakes(on: level), [true, true, true, true])
    }
}

@MainActor
final class MenuPaymentTests: XCTestCase {
    func testGemsAndGoodsTogether() {
        let store = GameStore(inMemory: true)
        store.save.gems = 105
        XCTAssertTrue(store.payGems(100) { $0.grant(.coins(1200), coinsTo: "harbor") })
        XCTAssertEqual(store.map("harbor").coins, 1200)
        XCTAssertEqual(store.save.gems, 5)
        let before = store.save
        XCTAssertFalse(store.payGems(100) { $0.grant(.coins(1200), coinsTo: "harbor") })
        XCTAssertEqual(store.save, before)
    }

    /// Picking a finished level on the Levels screen makes its map the current one, so its coins can be spent on Home.
    func testPickedFinishedLevelIsTheCurrentMap() throws {
        let store = GameStore(inMemory: true)
        let levels = store.catalog.levels
        let first = try XCTUnwrap(levels.first), last = try XCTUnwrap(levels.last)
        for l in levels { store.save.levels[l.id, default: .init()].finished = true }
        store.select(level: last.id)
        XCTAssertEqual(store.currentMap, last.mapID)
        store.select(level: first.id)
        XCTAssertEqual(store.currentMap, first.mapID)
    }
}

final class PurchaseTests: XCTestCase {
    private let day: TimeInterval = 24 * 3600
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func record(_ id: UInt64, _ product: String, original: UInt64? = nil, revoked: Bool = false) -> PurchaseRecord {
        PurchaseRecord(id: id, originalID: original ?? id, productID: product, revoked: revoked)
    }

    func testGemPacksGrantOncePerTransaction() {
        var ledger = PurchaseLedger(), save = SaveData()
        XCTAssertEqual(Products.gemPacks.map(\.gems), [70, 450, 1200, 2900])
        for (i, pack) in Products.gemPacks.enumerated() {
            let before = save.gems
            XCTAssertEqual(ledger.grant(record(UInt64(i + 1), pack.id), to: &save), .granted)
            XCTAssertEqual(save.gems - before, pack.gems)
            // the same transaction again, as `Transaction.updates` and an interrupted purchase deliver it
            XCTAssertEqual(ledger.grant(record(UInt64(i + 1), pack.id), to: &save), .alreadyGranted)
            XCTAssertEqual(save.gems - before, pack.gems)
        }
        // buying the same pack a second time is a new transaction
        let before = save.gems
        XCTAssertEqual(ledger.grant(record(99, Products.gemsS), to: &save), .granted)
        XCTAssertEqual(save.gems - before, 70)
    }

    /// The save was written (or reached iCloud), then the app closed before the ledger was: the App Store sends it again.
    func testCrashBeforeTheLedgerWasWritten() {
        var save = SaveData()
        let paid = [DateInterval(start: start, duration: 30 * day)]
        for _ in 1...3 {
            var forgotten = PurchaseLedger()
            _ = forgotten.grant(record(1, Products.gemsM), to: &save)
            _ = forgotten.grant(record(2, Products.starterPack), to: &save)
            forgotten.sync(owned: [Products.clubMonthly], clubPeriods: paid, trustedNow: start + 8 * day, to: &save)
        }
        XCTAssertEqual(save.gems, 450 + 300 + 2 * 50)
        XCTAssertEqual(save.boosters["rocket"], 3)
    }

    func testStarterPack() {
        var ledger = PurchaseLedger(), save = SaveData()
        XCTAssertEqual(ledger.grant(record(1, Products.starterPack), to: &save), .granted)
        XCTAssertEqual(save.gems, 300)
        XCTAssertEqual(save.boosters["rocket"], 3)
        XCTAssertTrue(save.purchasedStarter && save.ownedSkins.contains("sled.mint"))
        // restored under a new transaction id
        XCTAssertEqual(ledger.grant(record(2, Products.starterPack, original: 1), to: &save), .alreadyGranted)
        XCTAssertEqual(save.gems, 300)
    }

    func testRestoreAfterReinstallBringsBackWhatIsOwned() {
        var ledger = PurchaseLedger(), save = SaveData()
        ledger.sync(owned: [Products.noAds, Products.starterPack], clubPeriods: [], trustedNow: nil, to: &save)
        XCTAssertTrue(save.purchasedNoAds && save.purchasedStarter && save.ownedSkins.contains("sled.mint"))
        XCTAssertEqual(save.gems, 0)
        XCTAssertEqual(save.boosters["rocket"], 0)
    }

    func testRefundedAndUnknown() {
        var ledger = PurchaseLedger(), save = SaveData()
        XCTAssertEqual(ledger.grant(record(1, Products.gemsM, revoked: true), to: &save), .nothingToGrant)
        XCTAssertEqual(save.gems, 0)
        _ = ledger.grant(record(2, Products.noAds), to: &save)
        XCTAssertTrue(save.purchasedNoAds)
        _ = ledger.grant(record(2, Products.noAds, revoked: true), to: &save)
        XCTAssertFalse(save.purchasedNoAds)
        XCTAssertEqual(ledger.grant(record(3, "lv.slingsummit.future"), to: &save), .unknownProduct)
    }

    func testClubEndsWithTheSubscription() {
        var ledger = PurchaseLedger(), save = SaveData()
        let paid = [DateInterval(start: start, duration: 30 * day)]
        XCTAssertEqual(ledger.grant(record(1, Products.clubMonthly), to: &save), .nothingToGrant)
        ledger.sync(owned: [Products.clubMonthly], clubPeriods: paid, trustedNow: start, to: &save)
        XCTAssertTrue(save.clubActive)
        XCTAssertEqual(save.gems, 50)
        // never opened again until long after the end: the five weeks that were paid for, and no more
        ledger.sync(owned: [], clubPeriods: paid, trustedNow: start + 300 * day, to: &save)
        XCTAssertFalse(save.clubActive)
        XCTAssertEqual(save.gems, 250)
    }

    func testClubGemsEveryWeek() {
        var ledger = PurchaseLedger(), save = SaveData()
        let paid = [DateInterval(start: start, duration: 365 * day)]
        func visit(_ d: Double) { ledger.sync(owned: [Products.clubYearly], clubPeriods: paid, trustedNow: start + d * day, to: &save) }
        visit(0); XCTAssertEqual(save.gems, 50)
        visit(0); visit(6.9); XCTAssertEqual(save.gems, 50)
        visit(7); XCTAssertEqual(save.gems, 100)
        visit(8); XCTAssertEqual(save.gems, 100)
        visit(29); XCTAssertEqual(save.gems, 250)                    // away for three weeks: they are paid too
        XCTAssertEqual(ledger.clubPaidWeek, start + 28 * day)
    }

    /// The phone's clock is not an input any more: on day one Apple's date says day one, however often the clock moves.
    func testMovingTheClockGivesNothing() {
        var ledger = PurchaseLedger(), save = SaveData()
        let paid = [DateInterval(start: start, duration: 365 * day)]
        for _ in 1...6 { ledger.sync(owned: [Products.clubYearly], clubPeriods: paid, trustedNow: start + 60, to: &save) }
        XCTAssertEqual(save.gems, 50)
        // even an older signed date after a newer one pays no week twice
        for d in [50.0, 0, 50, 0, 50] { ledger.sync(owned: [Products.clubYearly], clubPeriods: paid, trustedNow: start + d * day, to: &save) }
        XCTAssertEqual(save.gems, 8 * 50)                            // days 0, 7 … 49
        // nothing signed, nothing paid
        ledger.sync(owned: [Products.clubYearly], clubPeriods: paid, trustedNow: nil, to: &save)
        XCTAssertEqual(save.gems, 8 * 50)
    }

    /// Both devices were offline when weeks fell due, and one of them hadn't been opened for longer.
    func testTwoOfflineDevicesPayAWeekOnce() {
        let eco = MapEconomy(level: 1, targetMinutes: 15, plannedRides: 13, coinUnit: 5, prices: [:])
        let paid = [DateInterval(start: start + 30 * day, duration: 30 * day), DateInterval(start: start, duration: 30 * day)]
        var phone = SaveData(), pad = SaveData(), phoneLedger = PurchaseLedger(), padLedger = PurchaseLedger()
        phone.wallet.owner = "phone"; pad.wallet.owner = "pad"
        for d in [0.0, 8, 15, 36] { phoneLedger.sync(owned: [Products.clubMonthly], clubPeriods: paid, trustedNow: start + d * day, to: &phone) }
        padLedger.sync(owned: [Products.clubMonthly], clubPeriods: paid, trustedNow: start + 36 * day, to: &pad)
        XCTAssertEqual(phone.gems, 6 * 50)                           // days 0, 7 … 35
        XCTAssertEqual(pad.gems, 6 * 50)
        let both = phone.merged(with: pad) { _ in eco }
        XCTAssertEqual(both.gems, 6 * 50)
        XCTAssertEqual(pad.merged(with: phone) { _ in eco }.gems, 6 * 50)
    }

    func testClubWeeksOverRenewalsAndBreaks() {
        func weeks(_ periods: [DateInterval], _ d: Double, after paid: Date? = nil) -> [Double] {
            PurchaseLedger.clubWeeks(after: paid, periods: periods, trustedNow: start + d * day).map { $0.timeIntervalSince(start) / day }
        }
        let first = DateInterval(start: start, duration: 30 * day)
        // a renewal goes on in the same rhythm, in any order of the list
        let renewal = DateInterval(start: start + 30 * day, duration: 30 * day)
        XCTAssertEqual(weeks([renewal, first], 45), [0, 7, 14, 21, 28, 35, 42])
        // a change of plan overlaps: every week once
        XCTAssertEqual(weeks([first, DateInterval(start: start + 10 * day, duration: 365 * day)], 22), [0, 7, 14, 21])
        // back after a break: the new subscription starts with its gems, the break pays nothing
        XCTAssertEqual(weeks([first, DateInterval(start: start + 80 * day, duration: 30 * day)], 88), [0, 7, 14, 21, 28, 80, 87])
        // cancelled and bought again two days after the last gems: no second helping within the week
        XCTAssertEqual(weeks([DateInterval(start: start + 30 * day, duration: 30 * day)], 36, after: start + 28 * day), [35])
        XCTAssertEqual(weeks([first], -1), [])
    }

    func testLedgerCopiesMerge() throws {
        var phone = PurchaseLedger(), cloud = PurchaseLedger(), save = SaveData()
        _ = phone.grant(record(1, Products.gemsS), to: &save)
        _ = cloud.grant(record(2, Products.gemsS), to: &save)
        phone.clubPaidWeek = start; cloud.clubPaidWeek = start + day
        var both = phone.merged(with: cloud)
        XCTAssertEqual(both.granted, ["1", "2"])
        XCTAssertEqual(both.clubPaidWeek, start + day)
        XCTAssertEqual(try JSONDecoder().decode(PurchaseLedger.self, from: JSONEncoder().encode(both)), both)
        XCTAssertEqual(both.grant(record(2, Products.gemsS), to: &save), .alreadyGranted)
    }
}
