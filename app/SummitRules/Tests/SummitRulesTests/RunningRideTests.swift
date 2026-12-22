// RunningRideTests.swift
// Sling Summit — a ride the app was killed in is paid exactly once, whenever the kill comes.

import XCTest
@testable import SummitRules

final class RunningRideTests: XCTestCase {
    private var file: RunningRideFile!

    override func setUp() {
        file = RunningRideFile(url: FileManager.default.temporaryDirectory.appendingPathComponent("ride-\(UUID().uuidString).json"))
    }
    override func tearDown() { file.delete() }

    private func save() -> SaveData {
        var s = SaveData()
        s.ridesEver = 7; s.gems = 20
        s.maps["harbor"] = { var m = MapSave(); m.coins = 100; m.flakes = 0b0011; return m }()
        return s
    }
    private let ride = RunningRide(map: "harbor", level: "1-12", ridesEver: 7, reward: 240, coins: 60, gems: 2, flakes: 0b0100,
                                   hits: 1, progress: 0.31, distance: 355, time: 24)

    /// What the app does at its start. `killedBeforeDelete`: it dies right after the save was written.
    private func start(_ s: inout SaveData, killedBeforeDelete: Bool = false) {
        if let r = file.unpaid(in: s) { s.endRide(r) }
        if !killedBeforeDelete { file.delete() }
    }

    func testKilledRideIsPaidOnceAsAnUnfinishedRide() {
        var s = save()
        file.write(ride)
        start(&s)
        XCTAssertEqual(s.maps["harbor"]?.coins, 340)
        XCTAssertEqual(s.maps["harbor"]?.lastRewards, [240])
        XCTAssertEqual(s.maps["harbor"]?.ridesBeforeFirstFinish, 1)
        XCTAssertEqual(s.maps["harbor"]?.failsAtSpot, [:])
        XCTAssertEqual(s.maps["harbor"]?.finished, false)
        XCTAssertEqual(s.maps["harbor"]?.flakes, 0b0011, "a smaller set doesn't replace the best one")
        XCTAssertEqual(s.gems, 22)
        XCTAssertEqual(s.ridesEver, 8)
        let paid = s
        start(&s)
        XCTAssertEqual(s, paid)
    }

    func testKilledAfterThePaymentButBeforeTheRecordIsDeleted() {
        // at the next start
        var s = save()
        file.write(ride)
        start(&s, killedBeforeDelete: true)
        let paid = s
        start(&s, killedBeforeDelete: true)
        start(&s)
        XCTAssertEqual(s, paid)
        // at the normal end of a ride, which had earned more than the last record says
        s = save()
        file.write(ride)
        var end = ride
        end.reward = 500
        s.endRide(end, finished: true)
        start(&s)
        XCTAssertEqual(s.maps["harbor"]?.coins, 600)
        XCTAssertEqual(s.maps["harbor"]?.finished, true)
        XCTAssertEqual(s.ridesEver, 8)
    }

    func testNoRecordOrABrokenOneChangesNothing() throws {
        var s = save()
        start(&s)
        XCTAssertEqual(s, save())
        try Data("{\"map\":".utf8).write(to: file.url)
        start(&s)
        XCTAssertEqual(s, save())
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.url.path))
    }

    func testTheNextRidesRecordReplacesTheOldOne() {
        var s = save()
        file.write(ride)
        start(&s, killedBeforeDelete: true)
        var next = ride
        next.ridesEver = s.ridesEver; next.reward = 50
        file.write(next)
        start(&s)
        XCTAssertEqual(s.maps["harbor"]?.coins, 390)
        XCTAssertEqual(s.ridesEver, 9)
    }
}
