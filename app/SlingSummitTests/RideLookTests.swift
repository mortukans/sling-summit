// RideLookTests.swift
// Sling Summit — the ride look data (RideLook.swift): looks.json keys, indoor stretches, shared map textures.

import XCTest
import RealityKit
@testable import SlingSummit

@MainActor
final class RideLookTests: XCTestCase {
    /// Fix 2: after loading, map chunk materials point at the shared copies in Art3D/textures.
    func testChunksShareTextures() throws {
        let textures = SharedTextures()
        for (dir, file) in [("summit", "frostfield_summit_chunk_02"), ("harbor", "harbor_chunk_03"), ("timber", "timber_chunk_02"),
                            ("aurora", "aurora_chunk_01"), ("express", "express_chunk_02")] {
            let url = try XCTUnwrap(Bundle.main.url(forResource: file, withExtension: "usdz", subdirectory: "Art3D/\(dir)/map"), dir)
            let shared = textures.share(try Entity.load(contentsOf: url), dir: dir)
            XCTAssertGreaterThanOrEqual(shared, 3, dir)
        }
    }

    /// MAPS step 2: Timber turns from sunset to night, Express goes dark in its first tunnel.
    func testLooksAlongTheRide() {
        let timber = RideLook(dir: "timber")
        XCTAssertGreaterThan(timber.keys.count, 1)
        XCTAssertEqual(timber.at(100).night, 0, accuracy: 0.001)
        XCTAssertEqual(timber.at(1500).night, 1, accuracy: 0.001)
        XCTAssertGreaterThan(timber.at(1000).night, 0.3)
        XCTAssertEqual(RideLook(dir: "express").at(250).indoor, 0.72, accuracy: 0.001)
        XCTAssertEqual(RideLook(dir: "express").at(500).indoor, 0)
        XCTAssertEqual(RideLook(dir: "summit").keys.count, 1)
        XCTAssertEqual(RideLook(world: 2).keys.count, 1)
    }
}
