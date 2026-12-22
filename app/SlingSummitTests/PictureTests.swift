// PictureTests.swift
// Sling Summit — the picture faults of build 14 stay fixed: pads on the ground, snow colours, where the trail shows.
// Owner: agent 6 (docs/OWNERS.md)

import XCTest
@testable import SlingSummit

@MainActor
final class PictureTests: XCTestCase {
    /// Fault 3: every pad lies on the surface Pip rides on (Timber's floated 0.7 m above it at 1,005 m).
    func testPadsLieOnTheGround() throws {
        for m in CourseV2.maps {
            let c = try XCTUnwrap(CourseV2.forLevel(m.levelId), m.dir)
            for o in c.objects where o.type == "boostPad" || o.type == "crystalPad" {
                let d = o.d + 1.5
                let g = c.ground(d, o.x)
                let top = g.y + (g.p == nil ? c.vis(d, o.x) : 0)
                XCTAssertEqual(c.padHeight(d, o.x, file: o.y), top, accuracy: 0.01, "\(m.dir) \(o.id)")
            }
        }
    }

    /// Fault 4: only snow is tinted.
    func testSnowTint() {
        XCTAssertEqual(SnowLook.tint(material: "snow_cap", dir: "summit"), SnowLook.cap)
        XCTAssertEqual(SnowLook.tint(material: "hp_snow", dir: "harbor"), SnowLook.cap)
        XCTAssertEqual(SnowLook.tint(material: "snowbank", dir: "summit"), SnowLook.bank)
        XCTAssertNil(SnowLook.tint(material: "snowbank", dir: "aurora"))
        XCTAssertNil(SnowLook.tint(material: "track_packed", dir: "summit"))
    }

    /// Fault 5: a trail on snow, none on ice, wood or rails.
    func testTrailOnlyOnSnow() throws {
        let summit = try XCTUnwrap(CourseV2.forLevel("1-11")), express = try XCTUnwrap(CourseV2.forLevel("4-11"))
        let timber = try XCTUnwrap(CourseV2.forLevel("2-11"))
        XCTAssertTrue(TrailRibbon.isSnow(summit, d: 100, x: 0, platform: nil))
        XCTAssertFalse(TrailRibbon.isSnow(summit, d: 350, x: 0, platform: nil))          // halfpipe ice
        XCTAssertTrue(TrailRibbon.isSnow(summit, d: 670, x: 0, platform: "roof"))
        XCTAssertFalse(TrailRibbon.isSnow(timber, d: 940, x: 0, platform: "logPile"))
        XCTAssertFalse(TrailRibbon.isSnow(timber, d: 350, x: 3, platform: nil))          // the wooden flume beside the ice
        XCTAssertFalse(TrailRibbon.isSnow(express, d: 1100, x: 0, platform: nil))        // rails
    }
}
