// Rewards.swift
// Sling Summit — daily gift, chests, gem prices.
// Owner: agent 1 (docs/OWNERS.md)

import Foundation

enum DailyRewards {
    // Day 1…7 (design § 5.3). Proposal; product owner to confirm.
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
    static let ladder: [Reward] = [.coins(100), .gems(5), .rocket(2), .coins(300), .gems(10), .magnet(2), .skin("sled.berry")]
}

/// Chest after finishing x-05 and x-10 for the first time (design § 7.2). Values are proposals.
enum ChestRewards {
    /// A chest the first time each level is finished; later levels pay more.
    static func contents(forLevel id: String) -> [DailyRewards.Reward] {
        let n = LevelCatalog.shared.level(id)?.index ?? 1
        return [.coins(500 * n), .gems(10 * n), .rocket(1)]
    }
}

enum GemPrices {
    static let rocket = 5, magnet = 5
    static let coinBundle = 100      // gems → 1,500 coins × world number
}

enum AdRules {
    /// One full-screen ad (video or playable) when leaving the results of every 3rd run.
    static let interstitialEveryRuns = 3
    static let freeRocketsPerDay = 3
}
