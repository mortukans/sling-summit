import XCTest
@testable import SlingSummit

/// The free box in the real save. Owner: agent 4 (docs/OWNERS.md)
@MainActor
final class FreeBoxStoreTests: XCTestCase {
    private func store(_ seed: SaveData) -> GameStore { GameStore(inMemory: true, seed: seed) }
    private func ready(_ name: String) -> SaveData {
        var s = SeedSaves.make(name, catalog: .shared)
        s.freeBox = FreeBoxSave()
        return s
    }
    /// What the next start of the app reads.
    private func restarted(_ s: GameStore) throws -> GameStore {
        store(try XCTUnwrap(SaveFile.decode(try XCTUnwrap(SaveFile.encode(s.save)))))
    }

    func testExtraBoxIsOfferedAgainAfterAKillAndGivenOnce() throws {
        let first = store(ready("mid")), map = first.currentMap, before = first.map(map).coins
        let gift = try XCTUnwrap(first.takeFreeBox())
        XCTAssertEqual(first.map(map).coins, before + gift.coins)

        let second = try restarted(first)
        let left = try XCTUnwrap(second.offerExtraAgain())
        XCTAssertTrue(left.again); XCTAssertEqual(left.coins, gift.coins); XCTAssertEqual(left.map, map); XCTAssertEqual(left.number, 1)
        XCTAssertNil(try restarted(second).offerExtraAgain(), "offered again only once")
        XCTAssertTrue(second.takeExtraBox())
        XCTAssertFalse(second.takeExtraBox())
        XCTAssertEqual(second.map(map).coins, before + 2 * gift.coins)
        XCTAssertNil(try restarted(second).offerExtraAgain())
    }

    func testDoneTurnsTheExtraBoxDown() throws {
        let s = store(ready("mid"))
        XCTAssertNotNil(s.takeFreeBox())
        s.closeFreeBox()
        XCTAssertNil(try restarted(s).offerExtraAgain())
        XCTAssertFalse(s.takeExtraBox())
    }

    func testClockSetForwardOpensNothing() {
        let s = store(ready("mid"))
        XCTAssertNotNil(s.takeFreeBox())
        for hour in 1...5 { XCTAssertNil(s.takeFreeBox(now: .now.addingTimeInterval(Double(hour) * 3600))) }
        XCTAssertEqual(s.freeBox.taken, 1)
    }

    /// A finished map that still needs coins keeps its box; a full one passes it on.
    func testFinishedMapKeepsItsBoxUntilItIsFull() throws {
        var seed = ready("mid")
        let level = try XCTUnwrap(LevelCatalog.shared.levels.first)
        for l in LevelCatalog.shared.levels { seed.levels[l.id] = nil }
        var p = SaveData.LevelProgress(); p.finished = true; p.bestDistance = level.length
        seed.levels[level.id] = p
        seed.lastLevelPlayed = level.id
        let s = store(seed)
        let current = s.currentMap
        XCTAssertEqual(try XCTUnwrap(s.takeFreeBox()).map, current)
        s.testerMaxGear(map: current)
        XCTAssertNotEqual(s.freeBoxPrize, .coins(map: current))
    }
}
