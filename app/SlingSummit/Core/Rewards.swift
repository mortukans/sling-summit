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
    static let day7Skin = "sled.berry"
    /// Day 7 once the sled is owned, from week 2 on. Placeholder; product owner to decide.
    static let day7Gems = 10
    /// Day 1…7 (design § 5.3).
    static func ladder(ownsBerry: Bool, coins: (Double) -> Int) -> [Reward] {
        [.coins(coins(day1Rides)), .gems(5), .rocket(2), .coins(coins(day4Rides)), .gems(10), .magnet(2),
         ownsBerry ? .gems(day7Gems) : .skin(day7Skin)]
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
}

enum GemPrices {
    static let rocket = 5, magnet = 5
    static let coinBundle = 100
}

enum AdRules {
    static let freeRocketsPerDay = 3
}
