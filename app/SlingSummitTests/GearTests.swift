// GearTests.swift
// Sling Summit — the 48 slings and sleds in the bundle: they load, the pouch joint and all moving parts are there.

import XCTest
import RealityKit
@testable import SlingSummit

@MainActor
final class GearTests: XCTestCase {
    func testEverySlingAndSledLoads() {
        let a = Art3D.shared
        for map in GearLook.sets.sorted() {
            for level in [1, 5, 10] {
                for kind in [Gear.sling, .sled] {
                    let file = GearLook.file(kind.rawValue, map: map, level: level)
                    guard let e = a.gear(kind, map: map, level: level) else { XCTFail("\(file) doesn't load"); continue }
                    XCTAssertTrue(a.gearInMemory.contains { $0.hasSuffix("/" + file) }, "\(file): Frostfield's shows instead")
                    XCTAssertEqual(e.components[GearMotion.self]?.parts.count ?? 0, a.gearParts[file]?.count ?? 0, "\(file): moving parts")
                    if kind == .sling { XCTAssertNotNil(Ride3DRenderer.pouch(of: e), "\(file): no pouch joint") }
                }
            }
        }
        XCTAssertLessThanOrEqual(a.gearInMemory.count, 2, "one sling and one sled at most")
    }

    func testUnknownMapUsesFrostfield() {
        XCTAssertNotNil(Art3D.shared.gear(.sling, map: "tomorrow", level: 5))
        XCTAssertTrue(Art3D.shared.gearInMemory.contains("gear/sling/sling_summit_2"))
    }

    func testReduceMotionKeepsPartsAtRest() throws {
        let e = try XCTUnwrap(Art3D.shared.gear(.sling, map: "timber", level: 10))
        let part = try XCTUnwrap(e.components[GearMotion.self]?.parts.first)
        GearMotion.update(e, dt: 1, still: false)
        XCTAssertNotEqual(part.entity.transform.rotation, part.rest.rotation)
        GearMotion.update(e, dt: 1, still: true)
        XCTAssertEqual(part.entity.transform.rotation, part.rest.rotation)
    }

    func testWardrobeSledWins() {
        _ = Art3D.shared.gear(.sled, map: "harbor", level: 1)
        XCTAssertNotNil(Art3D.shared.sled(worn: "mint", map: "timber", level: 1))
        XCTAssertFalse(Art3D.shared.gearInMemory.contains("gear/sled/sled_timber_1"))
        XCTAssertNotNil(Art3D.shared.sled(worn: Art3D.noWardrobeSled, map: "timber", level: 1))
        XCTAssertTrue(Art3D.shared.gearInMemory.contains("gear/sled/sled_timber_1"))
    }
}
