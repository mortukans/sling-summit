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
        ledger.sync(owned: [Products.noAds, Products.starterPack], clubPeriods: [], to: &save, now: start)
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
        ledger.sync(owned: [Products.clubMonthly], clubPeriods: paid, to: &save, now: start)
        XCTAssertTrue(save.clubActive)
        XCTAssertEqual(save.gems, 50)
        ledger.sync(owned: [], clubPeriods: [], to: &save, now: start + 31 * day)
        XCTAssertFalse(save.clubActive)
        XCTAssertEqual(save.gems, 50)
    }

    func testClubGemsEveryWeek() {
        var ledger = PurchaseLedger(), save = SaveData()
        let paid = [DateInterval(start: start, duration: 365 * day)]
        func visit(_ d: Double) { ledger.sync(owned: [Products.clubYearly], clubPeriods: paid, to: &save, now: start + d * day) }
        visit(0); XCTAssertEqual(save.gems, 50)
        visit(0); visit(6.9); XCTAssertEqual(save.gems, 50)
        visit(7); XCTAssertEqual(save.gems, 100)
        visit(8); XCTAssertEqual(save.gems, 100)
        visit(29); XCTAssertEqual(save.gems, 250)                    // away for three weeks: they are paid too
        XCTAssertEqual(ledger.lastClubGems, start + 28 * day)
    }

    func testClubGemsAfterABreak() {
        let first = DateInterval(start: start, duration: 30 * day)
        let second = DateInterval(start: start + 80 * day, duration: 30 * day)
        // last paid on day 28, back on day 80: only the first gems of the new subscription
        let back = PurchaseLedger.clubWeeks(last: start + 28 * day, periods: [first, second], now: start + 80 * day)
        XCTAssertEqual(back.weeks, 1)
        XCTAssertEqual(back.last, start + 80 * day)
        // cancelled and bought again within the week: no second helping
        XCTAssertEqual(PurchaseLedger.clubWeeks(last: start, periods: [first], now: start + 3 * day).weeks, 0)
        // the clock was set back: nothing now, and the week starts again
        let clock = PurchaseLedger.clubWeeks(last: start + 5 * day, periods: [first], now: start)
        XCTAssertEqual(clock.weeks, 0)
        XCTAssertEqual(clock.last, start)
    }

    func testLedgerCopiesMerge() throws {
        var phone = PurchaseLedger(), cloud = PurchaseLedger(), save = SaveData()
        _ = phone.grant(record(1, Products.gemsS), to: &save)
        _ = cloud.grant(record(2, Products.gemsS), to: &save)
        phone.lastClubGems = start; cloud.lastClubGems = start + day
        var both = phone.merged(with: cloud)
        XCTAssertEqual(both.granted, ["1", "2"])
        XCTAssertEqual(both.lastClubGems, start + day)
        XCTAssertEqual(try JSONDecoder().decode(PurchaseLedger.self, from: JSONEncoder().encode(both)), both)
        XCTAssertEqual(both.grant(record(2, Products.gemsS), to: &save), .alreadyGranted)
    }
}
