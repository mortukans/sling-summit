// SaveWallet.swift
// Sling Summit — who added and who used how many gems, Rockets and Magnets. Needed to merge two devices: `gems` alone can't say
// whether 100 is "the old number" or "what is left after shopping". Pure rules, tested on Linux (WalletTests.swift).
// Owner: agent 1 (docs/OWNERS.md)

import Foundation

/// Counters that only grow, one pair per item and owner. The balance is everything added minus everything used.
/// SaveData books every change of `gems` and `boosters` here by itself; nobody else writes it, except
/// `SaveData.credit` and `SaveData.endRide` (the number of paid rides per device, RunningRide.swift).
struct Wallet: Codable, Equatable {
    struct Count: Codable, Equatable {
        var added = 0, used = 0
        init() {}
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            added = c.read(.added, 0); used = c.read(.used, 0)
        }
    }
    /// "gems.<owner>", "rocket.<owner>" … An empty owner is what a save held before this list existed: the same on every device.
    private(set) var counts: [String: Count] = [:]
    /// This device. Not saved: GameStore sets it after loading.
    var owner = ""
    private enum CodingKeys: String, CodingKey { case counts }

    init() {}
    init(from decoder: Decoder) throws { counts = try decoder.container(keyedBy: CodingKeys.self).readEach(.counts, [:]) }
    static func == (a: Wallet, b: Wallet) -> Bool { a.counts == b.counts }

    func knows(_ item: String) -> Bool { counts.keys.contains { $0.hasPrefix(item + ".") } }
    func balance(_ item: String) -> Int {
        counts.reduce(0) { $1.key.hasPrefix(item + ".") ? $0 + $1.value.added - $1.value.used : $0 }
    }
    /// The player now has `value` of this item: this device added or used the difference.
    mutating func book(_ item: String, _ value: Int) {
        let d = value - balance(item)
        guard d != 0 else { return }
        if d > 0 { counts["\(item).\(owner)", default: Count()].added += d } else { counts["\(item).\(owner)", default: Count()].used -= d }
    }
    /// One entry per receipt: a second time, also on another device, adds nothing.
    mutating func credit(_ item: String, _ n: Int, receipt: String) -> Bool {
        let key = "\(item).receipt-\(receipt)"
        guard n > 0, counts[key] == nil else { return false }
        var c = Count(); c.added = n
        counts[key] = c
        return true
    }
    /// Both devices' counters. Each one only grows, so the larger number is the newer one.
    func merged(with other: Wallet) -> Wallet {
        var w = self
        w.counts.merge(other.counts) { x, y in
            var c = Count()
            c.added = max(x.added, y.added); c.used = max(x.used, y.used)
            return c
        }
        // The same gems spent on both devices before they met: forgiven, once for both.
        for item in Set(w.counts.keys.compactMap { $0.split(separator: ".").first.map(String.init) }) {
            let b = w.balance(item)
            if b < 0 { w.counts["\(item).forgiven", default: Count()].added -= b }
        }
        return w
    }
}
