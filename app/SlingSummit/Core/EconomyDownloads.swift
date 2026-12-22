// EconomyDownloads.swift
// Sling Summit — new prices without an app update. SWITCHED OFF: there is no server, so nothing is ever requested.
// To switch it on: put the folder that holds <map>.json into `server`, add "version": 1 (then 2, 3 …) to a changed file,
// and call `EconomyDownloads.refresh()` at launch. The prices are used from the next launch on, never in the middle of a game.
// Owner: agent 9 (docs/OWNERS.md)

import Foundation

enum EconomyDownloads {
    static let server: URL? = nil

    /// The downloaded file, if there is one that is newer than the app's and complete. EconomyFiles asks this first.
    static func newer(_ map: String, than appFile: Data) -> MapEconomy? {
        guard server != nil, let d = try? Data(contentsOf: file(map)) else { return nil }
        return EconomyUpdate.newer(d, than: appFile)
    }

    /// Any failure leaves the last good file in place.
    static func refresh() async {
        guard let server else { return }
        for m in allMaps {
            guard let bundled = Bundle.main.url(forResource: m.id, withExtension: "json", subdirectory: "economy"),
                  let app = try? Data(contentsOf: bundled),
                  let (d, answer) = try? await URLSession.shared.data(from: server.appendingPathComponent("\(m.id).json")),
                  (answer as? HTTPURLResponse)?.statusCode == 200, EconomyUpdate.newer(d, than: app) != nil else { continue }
            let target = file(m.id)
            try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? d.write(to: target, options: .atomic)
        }
    }

    private static func file(_ map: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("economy/\(map).json")
    }
}
