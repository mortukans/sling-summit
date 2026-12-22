// PurchaseLedger.swift
// Sling Summit — what a purchase gives, and which App Store transactions already gave it. No StoreKit here, so it can be tested.
// Owner: agent 7 (docs/OWNERS.md)

import Foundation

/// The parts of a StoreKit transaction the rules need.
struct PurchaseRecord: Equatable {
    var id: UInt64
    var originalID: UInt64
    var productID: String
    var quantity = 1
    var revoked = false
}

/// Kept in UserDefaults with a copy in iCloud (`PurchaseLedgerFile`), next to the save, not inside it.
struct PurchaseLedger: Codable, Equatable {
    enum Outcome: Equatable {
        case granted, alreadyGranted
        case nothingToGrant      // refunded, or a subscription: `sync` looks after the Club
        case unknownProduct      // a newer version of the game sells it: leave the transaction open
    }

    static let clubGems = 50
    static let week: TimeInterval = 7 * 24 * 3600
    static let starterGems = 300, starterRockets = 3, starterSled = "sled.mint"

    /// Transactions that already gave their items.
    var granted: Set<String> = []
    var lastClubGems: Date? = nil

    // MARK: one-time purchases

    /// Puts what was bought into the save, once per transaction. Finish the transaction only after the save is written.
    mutating func grant(_ r: PurchaseRecord, to save: inout SaveData) -> Outcome {
        guard Products.all.contains(r.productID) else { return .unknownProduct }
        if r.revoked {
            if r.productID == Products.noAds { save.purchasedNoAds = false }
            return .nothingToGrant
        }
        guard !Products.club.contains(r.productID) else { return .nothingToGrant }
        // the Starter Pack is bought once: its original id is the same on every device and after a restore
        let key = String(r.productID == Products.starterPack ? r.originalID : r.id)
        guard !granted.contains(key) else { return .alreadyGranted }
        granted.insert(key)

        if let pack = Products.gemPacks.first(where: { $0.id == r.productID }) { save.gems += pack.gems * max(1, r.quantity) }
        if r.productID == Products.noAds { save.purchasedNoAds = true }
        if r.productID == Products.starterPack {
            save.purchasedStarter = true
            save.gems += Self.starterGems
            save.ownedSkins.insert(Self.starterSled)
            save.boosters["rocket", default: 0] += Self.starterRockets
        }
        return .granted
    }

    // MARK: what the player owns right now

    /// Brings the save in line with the App Store: No Ads and the Starter Pack's sled come back after a reinstall (its gems
    /// and Rockets don't), the Club ends when the subscription does, and its weekly gems arrive.
    mutating func sync(owned: Set<String>, clubPeriods: [DateInterval], to save: inout SaveData, now: Date = .now) {
        if owned.contains(Products.noAds) { save.purchasedNoAds = true }
        if owned.contains(Products.starterPack) { save.purchasedStarter = true; save.ownedSkins.insert(Self.starterSled) }
        save.clubActive = !owned.isDisjoint(with: Products.club)
        guard save.clubActive else { return }
        let due = Self.clubWeeks(last: lastClubGems, periods: clubPeriods, now: now)
        save.gems += due.weeks * Self.clubGems
        lastClubGems = due.last
    }

    /// Weeks to pay now, for a player whose Club is active: the first at once, then one every 7 days, also for weeks in which
    /// the game wasn't opened. Weeks without a subscription pay nothing. `last` is the date to remember.
    static func clubWeeks(last: Date?, periods: [DateInterval], now: Date) -> (weeks: Int, last: Date) {
        guard let last else { return (1, now) }
        guard last <= now else { return (0, now) }                   // the clock was set back
        let passed = Int(now.timeIntervalSince(last) / week)
        guard passed > 0 else { return (0, last) }
        let paid = (1...passed).filter { n in
            let due = last.addingTimeInterval(Double(n) * week)
            return periods.contains { $0.contains(due) }
        }.count
        // back after a break: the new subscription starts with its gems
        return paid > 0 ? (paid, last.addingTimeInterval(Double(passed) * week)) : (1, now)
    }

    // MARK: two copies

    func merged(with other: PurchaseLedger) -> PurchaseLedger {
        var m = self
        m.granted.formUnion(other.granted)
        m.lastClubGems = [lastClubGems, other.lastClubGems].compactMap { $0 }.max()
        return m
    }
}

/// UserDefaults remembers it on this phone, iCloud keeps it over a reinstall (like the save itself).
enum PurchaseLedgerFile {
    private static let key = "slingsummit.purchases.v1"

    static func load() -> PurchaseLedger {
        guard !LaunchConfig.shared.uiTest else { return PurchaseLedger() }
        return decode(UserDefaults.standard.data(forKey: key))
            .merged(with: decode(NSUbiquitousKeyValueStore.default.data(forKey: key)))
    }
    static func save(_ ledger: PurchaseLedger) {
        guard !LaunchConfig.shared.uiTest, let d = try? JSONEncoder().encode(ledger) else { return }
        UserDefaults.standard.set(d, forKey: key)
        #if !TESTER_MAX
        NSUbiquitousKeyValueStore.default.set(d, forKey: key)        // tester builds stay out of iCloud, as in GameStore
        #endif
    }
    private static func decode(_ d: Data?) -> PurchaseLedger {
        d.flatMap { try? JSONDecoder().decode(PurchaseLedger.self, from: $0) } ?? PurchaseLedger()
    }
}
