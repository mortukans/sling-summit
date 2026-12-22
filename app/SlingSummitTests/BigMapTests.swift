// BigMapTests.swift
// Sling Summit — the files of levels 6, 7 and 8: course, chunk list, looks, lamps, shared textures (MapStreamer, RideLook).

import XCTest
import RealityKit
@testable import SlingSummit

@MainActor
final class BigMapTests: XCTestCase {
    private let maps = [("clockwork", 23), ("boiling", 26), ("stormridge", 29)]

    private func data(_ name: String, _ dir: String) throws -> Data {
        try Data(contentsOf: XCTUnwrap(Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "Art3D/\(dir)"), "\(dir)/\(name)"))
    }

    func testFilesDecode() throws {
        for (dir, count) in maps {
            let course = try JSONDecoder().decode(CourseV2Data.self, from: data(dir, dir))
            let list = try JSONDecoder().decode(ChunkList.self, from: data("chunks", dir + "/map"))
            XCTAssertEqual(list.chunks.count, count, dir)
            XCTAssertEqual(list.chunks.last?.d1 ?? 0, course.courseEnd, accuracy: 0.01, dir)
            for c in list.chunks {
                XCTAssertNotNil(Bundle.main.url(forResource: ChunkList.resource(c.file), withExtension: "usdz", subdirectory: "Art3D/\(dir)/map"), c.file)
            }
            XCTAssertEqual(list.landmarks != nil, dir == "clockwork")
            let look = RideLook(dir: dir)
            XCTAssertNotNil(look.own, dir)
            XCTAssertGreaterThan(look.keys.count, 10, dir)
            XCTAssertGreaterThan(look.mapLamps.count, 60, dir)
            XCTAssertTrue(look.backdropNames.isEmpty, dir)
        }
    }

    func testLooksAreBlended() throws {
        let storm = RideLook(dir: "stormridge")
        XCTAssertEqual(try XCTUnwrap(storm.skyAt(2250)).extra["rainbow"] ?? 0, 1, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(storm.skyAt(2244)).mix, 0.5, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(storm.at(1600).fogEnd), 127.7, accuracy: 0.1)
        XCTAssertNil(RideLook(dir: "summit").at(100).fogEnd)
        // the shells together give the map's fog, and never get lighter further out
        let a = try XCTUnwrap(storm.at(1600).shellOpacity([290, 170, 80]))
        XCTAssertEqual(1 - a.reduce(1) { $0 * (1 - $1) }, 0.985, accuracy: 0.001)
        XCTAssertTrue(a.allSatisfy { $0 >= 0 && $0 <= 1 })
    }

    func testChunksShareTextures() throws {
        let textures = SharedTextures()
        for (dir, _) in maps {
            let url = try XCTUnwrap(Bundle.main.url(forResource: "\(dir)_chunk_03", withExtension: "usdz", subdirectory: "Art3D/\(dir)/map"), dir)
            XCTAssertGreaterThanOrEqual(textures.share(try Entity.load(contentsOf: url), dir: dir), 2, dir)
        }
    }

    /// Every chunk of the three maps loads, from the sling to the arch, with sky, lamps and weather updating.
    func testWholeMapLoads() throws {
        for (dir, count) in maps {
            let map = MapStreamer(dir: dir, prefix: dir + "_chunk_", courseEnd: 0, parent: Entity())
            XCTAssertFalse(map.isEmpty, dir)
            XCTAssertNotNil(map.weather, dir)
            for i in 0..<count { map.update(pipD: Double(i) * 100 + 50) }
            XCTAssertEqual(map.failed, 0, dir)
            XCTAssertEqual(map.weather?.volcano != nil, dir == "boiling")
        }
    }

    /// A map folder that isn't there: no chunks, no crash.
    func testMissingMapFolder() {
        let map = MapStreamer(dir: "nowhere", prefix: "nowhere_chunk_", courseEnd: 1000, parent: Entity())
        XCTAssertTrue(map.isEmpty)
        map.update(pipD: 0)
        XCTAssertNil(RideLook(dir: "nowhere").own)
    }
}
