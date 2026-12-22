// RideRewardRowsTests.swift
// Sling Summit — the result card's coin rows add up to `rideReward`, and DOUBLE IT pays once, every third ride.
// Owner: agent 3 (docs/OWNERS.md)

import XCTest
@testable import SlingSummit

@MainActor
final class RideRewardRowsTests: XCTestCase {
    func testRowsAddUpToTheReward() {
        for map in ["summit", "harbor", "timber", "aurora", "express"] {
            let eco = EconomyFiles.economy(map)
            for income in 1...10 {
                for i in 0...40 {
                    var s = RunSummary()
                    let progress = Double(i) / 40, coins = i * 3, targets = (i % 5) * 5
                    s.setReward(coins: coins, targetCoins: targets, progress: progress, incomeLevel: income, eco: eco)
                    XCTAssertEqual(s.earned, rideReward(points: Double(coins + targets) + 100 * progress, incomeLevel: income, eco: eco))
                    XCTAssertEqual(s.earned, s.coinValue + s.targetValue + s.progressValue + s.incomeBonus)
                    XCTAssertTrue(min(s.coinValue, s.targetValue, s.progressValue, s.incomeBonus) >= 0)
                }
            }
        }
    }

    func testDoubleItPaysOnceFromTheThirdRide() async throws {
        let store = GameStore(inMemory: true)
        let level = try XCTUnwrap(store.catalog.levels.first)
        let old = AppParts.videos
        AppParts.videos = FakeVideos()
        defer { AppParts.videos = old }

        let c = RideController(mode: .level(level), store: store)
        c.previewRun(sling: 1, sled: 1, stopAt: 0.3)
        let reward = c.summary.earned
        XCTAssertGreaterThan(reward, 0)

        store.change(c.mapID) { $0.ridesSinceVideo = 2 }
        XCTAssertFalse(c.canDouble)
        let tooEarly = await c.doubleIt()
        XCTAssertFalse(tooEarly)

        store.change(c.mapID) { $0.ridesSinceVideo = 3; $0.coins = 100; $0.lastRewards = [reward] }
        XCTAssertTrue(c.canDouble)
        let first = await c.doubleIt()
        let second = await c.doubleIt()
        XCTAssertTrue(first)
        XCTAssertFalse(second)
        XCTAssertEqual(store.map(c.mapID).coins, 100 + reward)
        XCTAssertEqual(store.map(c.mapID).ridesSinceVideo, 0)
        XCTAssertEqual(store.map(c.mapID).lastRewards, [reward])
        XCTAssertEqual(c.summary.total, reward * 2)
    }

    func testAVideoClosedEarlyPaysNothingAndKeepsTheOffer() async throws {
        let store = GameStore(inMemory: true)
        let level = try XCTUnwrap(store.catalog.levels.first)
        let old = AppParts.videos
        AppParts.videos = ClosedEarly()
        defer { AppParts.videos = old }

        let c = RideController(mode: .level(level), store: store)
        c.previewRun(sling: 1, sled: 1, stopAt: 0.3)
        store.change(c.mapID) { $0.ridesSinceVideo = 3; $0.coins = 100 }
        let ok = await c.doubleIt()
        XCTAssertFalse(ok)
        XCTAssertEqual(store.map(c.mapID).coins, 100)
        XCTAssertTrue(c.canDouble)
        XCTAssertEqual(c.summary.total, c.summary.earned)
    }
}

@MainActor
private final class ClosedEarly: RewardVideos {
    func isReady(_ place: VideoPlace) -> Bool { true }
    func play(_ place: VideoPlace) async -> Bool { false }
}
