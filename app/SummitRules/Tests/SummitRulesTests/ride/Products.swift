// Products.swift
// Sling Summit — App Store product ids and gem packs.
// Owner: agent 7 (docs/OWNERS.md)

import Foundation
@testable import SummitRules

enum Products {
    static let noAds = "lv.slingsummit.noads"                 // non-consumable €4.99
    static let starterPack = "lv.slingsummit.starter"         // non-consumable €2.99
    static let gemsS = "lv.slingsummit.gems80"                // €0.99, 70 gems (id keeps its original amount)
    static let gemsM = "lv.slingsummit.gems450"               // €4.99
    static let gemsL = "lv.slingsummit.gems1000"              // €9.99, 1,200 gems
    static let gemsXL = "lv.slingsummit.gems2200"             // €19.99, 2,900 gems
    static let clubMonthly = "lv.slingsummit.club.monthly"    // €3.99 / month, no trial
    static let clubYearly = "lv.slingsummit.club.yearly"      // €24.99 / year, 3-day free trial
    static let gemPacks: [(id: String, gems: Int, tag: String?)] = [(gemsS, 70, nil), (gemsM, 450, "POPULAR"), (gemsL, 1200, nil), (gemsXL, 2900, "BEST VALUE")]
    /// The coin bundle for `GemPrices.coinBundle` gems, in rides on the player's map. At 300 coins a ride: 1,200, as before.
    static let coinBundleRides = 4.0
    static let club: Set<String> = [clubMonthly, clubYearly]
    static let all = [noAds, starterPack, gemsS, gemsM, gemsL, gemsXL, clubMonthly, clubYearly]
}
