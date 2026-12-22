// RunSummary.swift
// Sling Summit — what the result cards show.
// Owner: agent 3 (docs/OWNERS.md)

import Foundation

struct RunSummary: Equatable {
    var finished = false
    var distance: Double = 0
    var length: Double = 0
    var coinsCollected = 0
    var coinValue = 0           // coins × 2
    var distanceBonus = 0
    var incomeBonus = 0
    var finishBonus = 0
    var flakes = 0
    var hits = 0
    var earned = 0              // before Triple it
    var flips = 0
    var crashed = false
    var newBest = false
    var oldBest: Double = 0
    var starsBefore = 0
    var starsAfter = 0
    var gems = 0
    var tripled = false

    /// Coin rows: each row is rounded on its own and `earned` is their sum, so the card always adds up.
    mutating func setCoins(collected: Int, distance: Double, finishBonus: Int, incomeLevel: Int) {
        coinsCollected = collected
        coinValue = collected * Rewards.coinValue
        distanceBonus = Int((distance * Rewards.coinsPerMetre).rounded())
        self.finishBonus = finishBonus
        let base = coinValue + distanceBonus + finishBonus
        incomeBonus = Int((Double(base) * 0.10 * Double(incomeLevel - 1)).rounded())
        earned = base + incomeBonus
    }

    /// `previous` is the best saved before this run. NEW BEST needs a longer distance in whole
    /// metres (what the card shows); a first run is never a new best.
    mutating func setBest(distance: Double, previous: Double) {
        oldBest = previous
        newBest = previous > 0 && Int(distance) > Int(previous)
    }
}
