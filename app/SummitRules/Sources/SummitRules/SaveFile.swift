// SaveFile.swift
// Sling Summit — save.json on disk, and the clock behind `minutesPlayed`. Pure rules, tested on Linux (SaveTests.swift).
// Owner: agent 1 (docs/OWNERS.md)

import Foundation

/// One file, written completely or not at all. A file that can't be read is copied before anything is written over it.
struct SaveFile {
    let url: URL
    /// An unreadable file could not be copied: don't touch it in this session.
    private(set) var locked = false

    init(url: URL) { self.url = url }

    /// nil: there is no save, or it can't be read (then there is a copy named save-broken-<time>.json beside it).
    mutating func load(now: Date = Date()) -> SaveData? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        if let d = try? Data(contentsOf: url), let s = Self.decode(d) { return s }
        let copy = url.deletingLastPathComponent().appendingPathComponent("save-broken-\(Int(now.timeIntervalSince1970)).json")
        try? FileManager.default.copyItem(at: url, to: copy)
        locked = !FileManager.default.fileExists(atPath: copy.path)
        NSLog("Sling Summit: save.json can't be read, \(locked ? "and could not be copied" : "copied to \(copy.lastPathComponent)")")
        return nil
    }

    @discardableResult
    func write(_ data: Data) -> Bool {
        guard !locked else { return false }
        do { try data.write(to: url, options: .atomic); return true } catch {
            NSLog("Sling Summit: save.json was not written, error \((error as NSError).code)")
            return false
        }
    }

    static func decode(_ d: Data) -> SaveData? { try? JSONDecoder().decode(SaveData.self, from: d) }
    static func encode(_ s: SaveData) -> Data? {
        let e = JSONEncoder()
        // One broken number must not stop the whole save. The decoder reads it back as a missing field.
        e.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return try? e.encode(s)
    }
}

/// Counts playing time: only while the app is open. Times are seconds of a clock that never jumps (system uptime).
struct PlayClock {
    private var since: Double?
    mutating func start(at t: Double) { if since == nil { since = t } }
    /// Minutes since the last call. The clock goes on running.
    mutating func take(at t: Double) -> Double {
        guard let s = since else { return 0 }
        since = t
        return max(0, t - s) / 60
    }
    mutating func stop(at t: Double) -> Double { let m = take(at: t); since = nil; return m }
}
