// ProbeUITests.swift
// Sling Summit — the same 45 s of Frostfield again and again, some without one part of the ride. The steps in which the
// graphics service's memory does not rise show the part that makes it rise. marks.txt as in MemoryUITests.
// Run each test alone and first in a session, so that memory starts low and the readings stay fine.

import XCTest

final class ProbeUITests: XCTestCase {
    /// About 5 minutes.
    func test1_ConfirmParticles() { ride([("everything", ""), ("no particles", "particles"), ("no map", "map"), ("everything 2", ""), ("no particles 2", "particles"), ("no map 2", "map")]) }

    /// About 6 minutes: which of the four emitters of a ride.
    func test2_WhichEmitter() {
        ride([("everything", ""), ("no snowfall", "snowfall"), ("no spray", "spray"), ("no speedlines", "speedlines"),
              ("only snowfall", "spray,speedlines,bursts"), ("no particles", "particles"), ("everything 2", "")])
    }

    /// About 5 minutes: is there anything left when every part is off?
    func test3_Nothing() {
        let all = "trail,particles,objects,fog,sky,shadow,map,pip,hud"
        ride([("nothing", all), ("everything", ""), ("nothing 2", all), ("only particles", "trail,objects,fog,sky,shadow,map,pip,hud")])
    }

    private func ride(_ steps: [(name: String, off: String)]) {
        for (name, off) in steps {
            let app = XCUIApplication()
            app.launchArguments = ["-uitest", "-seed", "max", "-screen", "09", "-ride", "1-11", "-at", "99999"] + (off.isEmpty ? [] : ["-off", off])
            mark(name)
            app.launch()
            Thread.sleep(forTimeInterval: 45)
            XCTAssertEqual(app.state, .runningForeground, name)
        }
        mark("end")
    }

    private func mark(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty else { return }
        let url = URL(fileURLWithPath: dir).appendingPathComponent("marks.txt")
        let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? (old + "\(Int(Date().timeIntervalSince1970)) \(name)\n").write(to: url, atomically: true, encoding: .utf8)
    }
}
