// PlaceholderTests.swift
// Sling Summit — the map files carry 12 px placeholders for the pictures they share. After loading, none may be left on a
// material: it would show as a blurred surface in the ride.

import RealityKit
import XCTest
@testable import SlingSummit

@MainActor
final class PlaceholderTests: XCTestCase {
    private func check(_ dir: String, file: StaticString = #filePath, line: UInt = #line) throws {
        var files = 0
        for sub in ["map", "objects", ""] {
            let urls = Bundle.main.urls(forResourcesWithExtension: "usdz", subdirectory: sub.isEmpty ? "Art3D/\(dir)" : "Art3D/\(dir)/\(sub)") ?? []
            for u in urls where !u.lastPathComponent.hasPrefix("backdrop_") {
                let e = try Entity.load(contentsOf: u), textures = SharedTextures()
                textures.share(e, dir: dir)
                files += 1
                RideModels.forEach(e) { m in
                    for case let p as PhysicallyBasedMaterial in m.model?.materials ?? [] {
                        for t in [p.baseColor.texture, p.emissiveColor.texture, p.normal.texture] {
                            guard let r = t?.resource else { continue }
                            XCTAssertTrue(r.width > 12, "\(dir)/\(u.lastPathComponent): \(m.name) \(p.name ?? "")", file: file, line: line)
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(files, 0, dir, file: file, line: line)
    }

    func testFrostfield() throws { try check("summit") }
    func testHarbor() throws { try check("harbor") }
    func testTimber() throws { try check("timber") }
    func testAurora() throws { try check("aurora") }
    func testExpress() throws { try check("express") }
    func testClockwork() throws { try check("clockwork") }
    func testBoiling() throws { try check("boiling") }
    func testStorm() throws { try check("stormridge") }
}
