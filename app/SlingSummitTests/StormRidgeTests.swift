// StormRidgeTests.swift
// Sling Summit — level 8: the player sees every gust before it pushes, the storm is gone when "sunshine" is posted.
// Owner: agent 14

import XCTest
@testable import SlingSummit

final class StormRidgeTests: XCTestCase {
    private func file<T: Decodable>(_ name: String, _ type: T.Type) throws -> T {
        let url = try XCTUnwrap(Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "Art3D/stormridge"), name)
        return try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }

    func testWindShowsEveryGustBeforeItPushes() throws {
        let gusts = try XCTUnwrap(file("stormridge", CourseV2Data.self).hard).gusts
        XCTAssertEqual(gusts.count, 22)
        for (i, g) in gusts.enumerated() {
            let speed = 25.0, room = i == 0 ? 100 : g.d0 - gusts[i - 1].d1
            // a full second ahead where the gust before it leaves the room, otherwise a third of a second
            let seen = room > speed ? speed : 0.3 * speed
            let wind = StormAir.windAhead(gusts, d: g.d0 - seen, speed: speed, breeze: 0)
            XCTAssertEqual(wind.sign, g.push.sign, "gust at \(g.d0)")
            XCTAssertGreaterThan(abs(wind), 0.5, "gust at \(g.d0)")
        }
        XCTAssertEqual(StormAir.windAhead(gusts, d: 1100, speed: 25, breeze: 0.1), 0.1, "behind the Lee Hut's rock")
    }

    func testStormIsGoneAtTheSunshineMark() throws {
        let look = RideLook(dir: "stormridge"), keys = try XCTUnwrap(look.own?.keys)
        func clear(_ d: Double) throws -> Double { StormAir.clear(try XCTUnwrap(look.skyAt(d))) }
        XCTAssertEqual(try clear(2230), 0)
        XCTAssertEqual(try clear(StormAir.sunshineAt), 1)
        XCTAssertEqual(try clear(2325), 0)
        XCTAssertEqual(StormAir.shells(density: StormAir.density(keys, StormAir.sunshineAt)).max(), 0)
        // inside the cloud and in the whiteout there is fog right behind Pip, on Knife Edge there is not
        XCTAssertGreaterThan(StormAir.shells(density: StormAir.density(keys, 2240))[0], 0.4)
        XCTAssertGreaterThan(StormAir.shells(density: StormAir.density(keys, 1600))[0], 0.2)
        XCTAssertEqual(StormAir.shells(density: StormAir.density(keys, 900)).max(), 0)
        XCTAssertEqual(StormAir.cloudSea(2231, lip: 2231, end: 2378.75), 0)
        XCTAssertEqual(StormAir.cloudSea(StormAir.sunshineAt, lip: 2231, end: 2378.75), 1)
    }

    func testSunshineOnlyInFlight() {
        XCTAssertTrue(StormAir.reachesSunshine(from: 2254.8, to: 2255.2, inAir: true))
        XCTAssertFalse(StormAir.reachesSunshine(from: 2255.2, to: 2255.6, inAir: true))
        XCTAssertFalse(StormAir.reachesSunshine(from: 2240, to: 2378.9, inAir: true), "the rescue rope carries him past it")
        XCTAssertFalse(StormAir.reachesSunshine(from: 2254.8, to: 2255.2, inAir: false))
    }
}
