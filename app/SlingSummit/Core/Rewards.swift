// Rewards.swift
// Sling Summit — daily gift, chests, gem prices. Coins are counted in rides on the player's map (1-DEVELOPER.md, "Other coin
// rewards"); GameStore turns them into coins: `store.dailyLadder`, `store.chest(forLevel:)`.
// Owner: agent 1 (docs/OWNERS.md)

import Foundation

enum DailyRewards {
    enum Reward: Equatable { case coins(Int), gems(Int), rocket(Int), magnet(Int), skin(String)
        var title: String {
            switch self {
            case .coins(let n): "\(n) coins"
            case .gems(let n): "\(n) gems"
            case .rocket(let n): "Rocket ×\(n)"
            case .magnet(let n): "Magnet ×\(n)"
            case .skin: "Berry Tube"
            }
        }
        var icon: String {
            switch self {
            case .coins: "icon.coin"; case .gems: "icon.gem"; case .rocket: "icon.rocket"
            case .magnet: "icon.magnet"; case .skin: "sled.berry"
            }
        }
    }
    /// Rides on day 1 and day 4. Proposal; product owner to confirm.
    static let day1Rides = 1.0, day4Rides = 2.0
    /// Day 1…7 (design § 5.3).
    static func ladder(coins: (Double) -> Int) -> [Reward] {
        [.coins(coins(day1Rides)), .gems(5), .rocket(2), .coins(coins(day4Rides)), .gems(10), .magnet(2), .skin("sled.berry")]
    }
    // old, remove after merge: store.dailyLadder
    @MainActor static var ladder: [Reward] {
        (AppParts.saves as? GameStore)?.dailyLadder ?? ladder(coins: { MapSave().coins(forRides: $0) })
    }
}

/// A chest the first time each level is finished.
enum ChestRewards {
    /// The same on every map: a ride is worth the same everywhere. Proposal; product owner to confirm.
    static let rides = 2.0
    static func contents(forLevel id: String, coins: (Double) -> Int) -> [DailyRewards.Reward] {
        let n = LevelCatalog.shared.level(id)?.index ?? 1
        return [.coins(coins(rides)), .gems(10 * n), .rocket(1)]
    }
    // old, remove after merge: store.chest(forLevel:)
    @MainActor static func contents(forLevel id: String) -> [DailyRewards.Reward] {
        (AppParts.saves as? GameStore)?.chest(forLevel: id) ?? contents(forLevel: id, coins: { MapSave().coins(forRides: $0) })
    }
}

enum GemPrices {
    static let rocket = 5, magnet = 5
    static let coinBundle = 100
}

enum AdRules {
    /// One full-screen ad (video or playable) when leaving the results of every 3rd run.
    static let interstitialEveryRuns = 3
    static let freeRocketsPerDay = 3
}
