// ProbeUITests.swift
// Sling Summit — the same 45 s of Frostfield again and again, each time without one part of the ride. The step in which the
// graphics service's memory does not rise shows the part that makes it rise. marks.txt as in MemoryUITests.

import XCTest

final class ProbeUITests: XCTestCase {
    func testOnePartAtATime() {
        let parts = ["trail", "particles", "objects", "fog", "sky", "shadow", "map", "pip", "hud"]
        let steps = [("everything", ""), ("nothing", parts.joined(separator: ","))] + parts.map { ("no " + $0, $0) } + [("everything again", "")]
        for (name, off) in steps {
            let app = XCUIApplication()
            app.launchArguments = ["-uitest", "-seed", "max", "-screen", "09", "-ride", "1-11", "-at", "99999"] + (off.isEmpty ? [] : ["-off", off])
            mark(name)
            app.launch()
            Thread.sleep(forTimeInterval: 45)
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
