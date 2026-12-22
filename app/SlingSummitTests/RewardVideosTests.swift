// RewardVideosTests.swift
// Sling Summit — the videos the player chooses: a reward only when the network confirms it, never two at once,
// and videoEnded after every videoStarted. No ad SDK, no network. Owner: agent 9

import XCTest
@testable import SlingSummit

@MainActor
final class RewardVideosTests: XCTestCase {
    /// A video that stays on screen until the test ends it.
    private final class Source: VideoSource {
        var videoReady = true
        var shown: [VideoPlace] = []
        private var waiting: CheckedContinuation<Bool, Never>?
        var isShowing: Bool { waiting != nil }
        func showVideo(_ place: VideoPlace) async -> Bool {
            shown.append(place)
            return await withCheckedContinuation { waiting = $0 }
        }
        func end(rewarded: Bool) { let w = waiting; waiting = nil; w?.resume(returning: rewarded) }
    }
    private final class Log { var events: [String] = [] }

    private func listen() -> Log {
        let log = Log()
        GameEvents.shared.listen { e in
            switch e {
            case .videoStarted: log.events.append("started")
            case .videoEnded: log.events.append("ended")
            default: break
            }
        }
        return log
    }
    private func untilShowing(_ s: Source) async {
        for _ in 0..<1000 where !s.isShowing { await Task.yield() }
        XCTAssertTrue(s.isShowing)
    }

    func testRewardOnlyWhenConfirmed() async {
        let source = Source(), log = listen()
        let videos = GameVideos(source: source, stage: AdStage(), isClub: { false })
        for confirmed in [true, false] {                          // false: closed early, or it failed
            log.events = []
            let play = Task { await videos.play(.doubleIt) }
            await untilShowing(source)
            XCTAssertEqual(log.events, ["started"])
            source.end(rewarded: confirmed)
            let got = await play.value
            XCTAssertEqual(got, confirmed)
            XCTAssertEqual(log.events, ["started", "ended"])
            XCTAssertTrue(videos.isReady(.doubleIt))              // the button stays
        }
        XCTAssertEqual(source.shown, [.doubleIt, .doubleIt])
    }

    func testNothingLoaded() async {
        let source = Source(), log = listen()
        source.videoReady = false
        let videos = GameVideos(source: source, stage: AdStage(), isClub: { false })
        XCTAssertFalse(videos.isReady(.secondBox))
        let got = await videos.play(.secondBox)
        XCTAssertFalse(got)
        XCTAssertEqual(source.shown, []); XCTAssertEqual(log.events, [])
    }

    func testNeverTwoAtOnce() async {
        let source = Source(), log = listen(), stage = AdStage()
        let videos = GameVideos(source: source, stage: stage, isClub: { false })
        let first = Task { await videos.play(.doubleIt) }
        await untilShowing(source)
        XCTAssertFalse(videos.isReady(.secondBox))
        let second = await videos.play(.secondBox)
        XCTAssertFalse(second)
        XCTAssertFalse(stage.enter())                             // a forced ad has to wait too
        source.end(rewarded: true)
        let got = await first.value
        XCTAssertTrue(got)
        XCTAssertEqual(source.shown, [.doubleIt]); XCTAssertEqual(log.events, ["started", "ended"])
    }

    func testSummitClubGetsTheRewardWithoutAVideo() async {
        let source = Source(), log = listen()
        source.videoReady = false                                 // also offline
        let videos = GameVideos(source: source, stage: AdStage(), isClub: { true })
        XCTAssertTrue(videos.isReady(.freeRocket))
        let got = await videos.play(.freeRocket)
        XCTAssertTrue(got)
        XCTAssertEqual(source.shown, []); XCTAssertEqual(log.events, [])
    }

    // MARK: leaving the results

    func testTheActionAfterAForcedAdRunsOnceWhateverIsTapped() async {
        let source = Source(), log = listen(), stage = AdStage()
        var done: [String] = [], asked = 0
        func tap(_ name: String) {
            stage.leaveResults(ad: { asked += 1; return { _ = await source.showVideo(.doubleIt) } }, then: { done.append(name) })
        }
        tap("again"); tap("again")                                // double tap before the ad is up
        await untilShowing(source)
        tap("home"); tap("next")                                  // and while it is up
        XCTAssertEqual(done, [])
        source.end(rewarded: false)
        for _ in 0..<1000 where stage.busy || done.isEmpty { await Task.yield() }
        XCTAssertEqual(done, ["again"])
        XCTAssertEqual(asked, 1); XCTAssertEqual(source.shown.count, 1)
        XCTAssertEqual(log.events, ["started", "ended"])
    }
    func testNothingStartsBehindAChosenVideo() async {
        let source = Source(), stage = AdStage()
        let videos = GameVideos(source: source, stage: stage, isClub: { false })
        var done = 0
        let play = Task { await videos.play(.doubleIt) }
        await untilShowing(source)
        stage.leaveResults(ad: { nil }, then: { done += 1 })
        XCTAssertEqual(done, 0)
        source.end(rewarded: true)
        _ = await play.value
        stage.leaveResults(ad: { nil }, then: { done += 1 })
        XCTAssertEqual(done, 1)                                   // no ad: at once
    }

    // MARK: the numbers

    func testResetStartsANewMeasurement() {
        Tracking.videoPlayed(.doubleIt, rewarded: true); Tracking.forcedAdShown()
        XCTAssertNotEqual(Tracking.numbers, PlayNumbers())
        Tracking.reset()
        XCTAssertEqual(Tracking.numbers, PlayNumbers())
    }

    // MARK: the loaded ad

    private struct NoFill: Error {}

    private func untilLoaded(_ s: AdSlot<Int>) async {
        for _ in 0..<1000 where !s.isFull { await Task.yield() }
    }
    func testOneAdIsLoadedEarlyAndShownOnce() async {
        var loads = 0, ready: [Bool] = []
        let slot = AdSlot<Int>(load: { loads += 1; return loads }, mayLoad: { true }, changed: { ready.append($0) })
        slot.fill(); slot.fill()
        await untilLoaded(slot)
        XCTAssertEqual(loads, 1)
        XCTAssertEqual(slot.take(), 1); XCTAssertNil(slot.take())
        slot.fill()
        await untilLoaded(slot)
        XCTAssertEqual(slot.take(), 2)
        XCTAssertEqual(ready, [true, false, true, false])
    }
    func testNoLoadingWithoutPermissionAndNoErrorWithoutFill() async {
        var allowed = false, loads = 0
        let slot = AdSlot<Int>(load: { loads += 1; throw NoFill() }, mayLoad: { allowed }, changed: { _ in XCTFail("nothing was loaded") })
        slot.fill()
        XCTAssertEqual(loads, 0)
        allowed = true
        slot.fill()
        for _ in 0..<1000 where loads == 0 { await Task.yield() }
        XCTAssertEqual(loads, 1); XCTAssertFalse(slot.isFull)
    }
}
