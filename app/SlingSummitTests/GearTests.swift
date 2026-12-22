// GearTests.swift
// Sling Summit — the 48 slings and sleds in the bundle: they load, the pouch joint and all moving parts are there.

import XCTest
import UIKit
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

    func testEveryLookHasAnIcon() {
        for map in GearLook.sets {
            for kind in ["sling", "sled"] {
                for look in 1...3 {
                    let name = "icon.\(kind).\(map).\(look)"
                    let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "gear/icons")
                    XCTAssertNotNil(url.flatMap { UIImage(contentsOfFile: $0.path) }, name)
                }
            }
        }
    }

    /// Levels 6–8, look 3: every place has its effect, nothing before the first frame, and Reduce Motion stops the steam.
    func testEffectsOfLevels6To8() throws {
        for (file, spots) in GearEffects.spots {
            let part = file.split(separator: "_").map(String.init)
            let kind = try XCTUnwrap(Gear(rawValue: part[0]))
            XCTAssertNil(Art3D.shared.gear(kind, map: part[1], level: 5)?.components[GearEffects.self], "\(file): only look 3")
            let e = try XCTUnwrap(Art3D.shared.gear(kind, map: part[1], level: 10), file)
            let before = e.children.count
            XCTAssertEqual(e.components[GearEffects.self]?.made.count, 0, file)
            for _ in 0..<3 { GearMotion.update(e, dt: 0.1, still: false) }
            XCTAssertEqual(e.children.count, before + spots.count, file)
            let made = try XCTUnwrap(e.components[GearEffects.self]?.made)
            for (spot, thing) in zip(spots, made) {
                XCTAssertEqual(thing.position, spot.place, file)
                if spot.kind == .steam {
                    XCTAssertEqual(thing.components[ParticleEmitterComponent.self]?.mainEmitter.birthRate, 4, "thin steam while waiting")
                    GearMotion.update(e, dt: 0.1, still: true)
                    XCTAssertEqual(thing.components[ParticleEmitterComponent.self]?.mainEmitter.birthRate, 0, "Reduce Motion")
                    GearMotion.update(e, dt: 0.1, still: false)
                }
            }
        }
    }

    /// The shared pictures of the map objects (levels 6–8) come and go without touching the gear.
    func testMapObjectsLeaveTheGearAlone() {
        let a = Art3D.shared
        _ = a.gear(.sling, map: "boiling", level: 10)
        _ = a.gear(.sled, map: "boiling", level: 10)
        let gear = Set(a.gearInMemory)
        XCTAssertEqual(gear, ["gear/sling/sling_boiling_3", "gear/sled/sled_boiling_3"])
        XCTAssertNotNil(a.instance("boiling/objects", "obj_steamPuff"))
        _ = a.instance("clockwork/objects", "nothing")
        XCTAssertEqual(Set(a.gearInMemory), gear)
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
