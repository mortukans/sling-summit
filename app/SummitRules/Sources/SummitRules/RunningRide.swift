// RunningRide.swift
// Sling Summit — what a ride puts into the save, and the record of the ride that is still running (ride.json), so that a
// ride isn't lost when the app is killed. Pure rules, tested on Linux (RunningRideTests.swift).
// Owner: agent 2 (docs/OWNERS.md)

import Foundation

/// One ride, as it is paid. Used boosters aren't in it: they left the save when they were used and stay used, the ride
/// they helped is paid.
struct RunningRide: Codable, Equatable {
    var map: String, level: String
    /// This phone's name in the wallet, and how many rides it had paid when this ride started. Paying raises the count in the
    /// same write that adds the coins, so a record with another number has been paid already. `ridesEver` can't tell: iCloud
    /// brings the other device's number.
    var device: String, paidBefore: Int
    var reward = 0, coins = 0, gems = 0
    var flakes = 0                          // 4 bits
    var hits = 0
    var progress = 0.0, distance = 0.0, time = 0.0
}

extension SaveData {
    /// Rides paid on one device. Kept as "rides.<device>" beside the gems in the wallet, so it survives merging and only grows.
    func ridesPaid(on device: String) -> Int { wallet.counts["rides.\(device)"]?.added ?? 0 }

    /// The per-map part of a ride's end. Call it once per ride, in one write together with `record`.
    mutating func endRide(_ r: RunningRide, finished: Bool = false, fellAt: Double? = nil) {
        var m = maps[r.map] ?? MapSave()
        m.endRide(reward: r.reward, didFinish: finished, fellAt: fellAt)
        if r.flakes.nonzeroBitCount > m.flakes.nonzeroBitCount { m.flakes = r.flakes }      // the best set of one ride
        maps[r.map] = m
        gems += r.gems
        ridesEver += 1
        let me = wallet.owner
        wallet.owner = r.device             // the record's, also when this phone got a new name since
        wallet.book("rides", wallet.balance("rides") + 1)
        wallet.owner = me
    }
}

/// Application Support/ride.json. There only while a ride runs, or after the app was killed in one.
struct RunningRideFile {
    let url: URL

    func write(_ r: RunningRide) {
        guard let d = try? JSONEncoder().encode(r) else { return }
        do { try d.write(to: url, options: .atomic) } catch {
            NSLog("Sling Summit: ride.json was not written, error \((error as NSError).code)")
        }
    }
    func delete() { try? FileManager.default.removeItem(at: url) }

    /// The ride that still has to be paid into this save; nil if there is none, or it has been paid.
    func unpaid(in save: SaveData) -> RunningRide? {
        guard let d = try? Data(contentsOf: url), let r = try? JSONDecoder().decode(RunningRide.self, from: d) else { return nil }
        return r.paidBefore == save.ridesPaid(on: r.device) ? r : nil
    }
}
