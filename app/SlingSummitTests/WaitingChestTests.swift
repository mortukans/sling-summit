// WaitingChestTests.swift
// Sling Summit — the first-finish chest waits in the save until it is opened.
// Owner: agent 3 (docs/OWNERS.md)

import XCTest
@testable import SlingSummit

@MainActor
final class WaitingChestTests: XCTestCase {
    private func finished(_ store: GameStore, _ level: Level) {
        store.save.record(levelId: level.id, distance: level.length, finished: true, flakes: 0, hits: 1)
    }

    func testOnlyAFinishedLevelHasAChest() throws {
        let store = GameStore(inMemory: true)
        let first = try XCTUnwrap(store.catalog.levels.first)
        XCTAssertNil(store.waitingChest)
        store.save.record(levelId: first.id, distance: 400, finished: false, flakes: 0, hits: 0)
        XCTAssertNil(store.waitingChest)
        finished(store, first)
        XCTAssertEqual(store.waitingChest, first.id)
    }

    /// The app was closed on the Level complete card: only the save is left.
    func testTheChestSurvivesAClosedApp() throws {
        let store = GameStore(inMemory: true)
        let first = try XCTUnwrap(store.catalog.levels.first)
        finished(store, first)
        let saved = try JSONEncoder().encode(store.save)
        let again = GameStore(inMemory: true, seed: try JSONDecoder().decode(SaveData.self, from: saved))
        XCTAssertEqual(again.waitingChest, first.id)
    }

    func testAnOpenedChestNeverComesBack() throws {
        let store = GameStore(inMemory: true)
        let first = try XCTUnwrap(store.catalog.levels.first)
        finished(store, first)
        store.save.chestsOpened.insert(first.id)
        XCTAssertNil(store.waitingChest)
        finished(store, first)
        XCTAssertNil(store.waitingChest)
    }

    func testSeveralChestsComeInLevelOrder() {
        let store = GameStore(inMemory: true)
        let two = Array(store.catalog.levels.prefix(2))
        for l in two.reversed() { finished(store, l) }
        XCTAssertEqual(store.waitingChest, two[0].id)
        store.save.chestsOpened.insert(two[0].id)
        XCTAssertEqual(store.waitingChest, two[1].id)
    }

    func testGoingHomeOpensIt() throws {
        let store = GameStore(inMemory: true), router = Router()
        router.goHome(store)
        XCTAssertEqual(router.route, .home)
        XCTAssertNil(router.overlay)
        let first = try XCTUnwrap(store.catalog.levels.first)
        finished(store, first)
        router.goHome(store)
        XCTAssertEqual(router.route, .home)
        XCTAssertEqual(router.overlay, .chest(first.id))
    }
}
