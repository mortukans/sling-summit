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
    /// Start of the last subscription week whose gems were paid. An App Store date, never this phone's clock.
    var clubPaidWeek: Date? = nil

    // MARK: one-time purchases

    /// Puts what was bought into the save, once per transaction. Finish the transaction only after the save is written.
    /// Gems and Rockets go in with the transaction as their receipt, so the save itself refuses a second helping, also when
    /// the app closed before this ledger was written.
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

        if let pack = Products.gemPacks.first(where: { $0.id == r.productID }) {
            save.credit("gems", pack.gems * max(1, r.quantity), receipt: key)
        }
        if r.productID == Products.noAds { save.purchasedNoAds = true }
        if r.productID == Products.starterPack {
            save.purchasedStarter = true
            save.credit("gems", Self.starterGems, receipt: key)
            save.ownedSkins.insert(Self.starterSled)
            save.credit("rocket", Self.starterRockets, receipt: key)
        }
        return .granted
    }

    // MARK: what the player owns right now

    /// Brings the save in line with the App Store: No Ads and the Starter Pack's sled come back after a reinstall (its gems
    /// and Rockets don't), the Club ends when the subscription does, and its weekly gems arrive.
    /// `clubPeriods` and `trustedNow` come from what Apple signed; without a signed time no gems are due.
    mutating func sync(owned: Set<String>, clubPeriods: [DateInterval], trustedNow: Date?, to save: inout SaveData) {
        if owned.contains(Products.noAds) { save.purchasedNoAds = true }
        if owned.contains(Products.starterPack) { save.purchasedStarter = true; save.ownedSkins.insert(Self.starterSled) }
        save.clubActive = !owned.isDisjoint(with: Products.club)
        guard let trustedNow else { return }
        let due = Self.clubWeeks(after: clubPaidWeek, periods: clubPeriods, trustedNow: trustedNow)
        // the week's own start is its receipt: two phones that were both offline pay the same week with the same receipt, once
        for w in due { save.credit("gems", Self.clubGems, receipt: "club-\(Int(w.timeIntervalSince1970))") }
        clubPaidWeek = due.last ?? clubPaidWeek
    }

    /// The weeks to pay now, by their start: the first when the subscription starts, then one every 7 days of paid time that
    /// has really passed, also if the game wasn't opened. Two paid weeks never start less than 7 days apart, so nothing is
    /// paid twice, whatever the periods look like (renewals, a change of plan, a break).
    static func clubWeeks(after paid: Date?, periods: [DateInterval], trustedNow: Date) -> [Date] {
        var weeks: [Date] = [], last = paid
        for p in periods.sorted(by: { $0.start < $1.start }) {
            var start = max(p.start, last?.addingTimeInterval(week) ?? p.start)
            while start < p.end, start <= trustedNow {
                weeks.append(start)
                last = start
                start = start.addingTimeInterval(week)
            }
        }
        return weeks
    }

    // MARK: two copies

    func merged(with other: PurchaseLedger) -> PurchaseLedger {
        var m = self
        m.granted.formUnion(other.granted)
        m.clubPaidWeek = [clubPaidWeek, other.clubPaidWeek].compactMap { $0 }.max()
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
