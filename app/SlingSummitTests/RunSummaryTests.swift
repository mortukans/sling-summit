// RunSummaryTests.swift
// Sling Summit — the end-of-run card maths: NEW BEST against the best saved before the run
// (fix 17) and coin rows that add up to the total (fix 18).

import XCTest
@testable import SlingSummit

@MainActor
final class RunSummaryTests: XCTestCase {
    func testNewBestComparesWithThePreviousBest() {
        var s = RunSummary()
        s.setBest(distance: 758, previous: 587)
        XCTAssertTrue(s.newBest)
        XCTAssertEqual(s.oldBest, 587)

        s.setBest(distance: 500, previous: 758)
        XCTAssertFalse(s.newBest)
        XCTAssertEqual(s.oldBest, 758)

        s.setBest(distance: 758.4, previous: 758.26)      // same whole metres on the card
        XCTAssertFalse(s.newBest)

        s.setBest(distance: 300, previous: 0)              // first run
        XCTAssertFalse(s.newBest)
    }

    func testCoinRowsAddUpToTheTotal() {
        var s = RunSummary()
        // Rounding the whole sum gave 3,781 here; the rows say 600 + 1,200 + 1,980.
        s.setCoins(collected: 300, distance: 1000.4, finishBonus: 600, incomeLevel: 12)
        XCTAssertEqual(s.coinValue, 600)
        XCTAssertEqual(s.distanceBonus, 600)
        XCTAssertEqual(s.incomeBonus, 1980)
        XCTAssertEqual(s.earned, 3780)

        for income in 1...30 {
            for d in stride(from: 0.0, through: 1500, by: 37.3) {
                s.setCoins(collected: Int(d) % 97, distance: d, finishBonus: d > 1200 ? 600 : 0, incomeLevel: income)
                XCTAssertEqual(s.earned, s.coinValue + s.distanceBonus + s.finishBonus + s.incomeBonus)
            }
        }
    }

    /// The card's old best is the save before this run, and the save gets the new best.
    func testFinishedRunReadsTheBestBeforeSaving() throws {
        let store = GameStore(inMemory: true)
        let level = try XCTUnwrap(store.catalog.levels.first)
        var p = SaveData.LevelProgress()
        p.bestDistance = 20
        store.save.levels[level.id] = p
        let c = RideController(mode: .level(level), store: store)
        c.previewRun(sling: 1, sled: 1, stopAt: 0.3)
        let s = c.summary
        XCTAssertGreaterThan(s.distance, 21)
        XCTAssertEqual(s.oldBest, 20)
        XCTAssertTrue(s.newBest)
        XCTAssertEqual(store.progress(level.id).bestDistance, s.distance, accuracy: 1e-9)
        XCTAssertEqual(s.earned, s.coinValue + s.distanceBonus + s.finishBonus + s.incomeBonus)
    }
}
