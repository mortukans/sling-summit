// RunSummary.swift
// Sling Summit — what the result cards show.
// Owner: agent 3 (docs/OWNERS.md)

import Foundation

struct RunSummary: Equatable {
    enum DoubleState { case open, playing, done }

    var finished = false
    var distance: Double = 0
    var length: Double = 0
    var flakes = 0
    var hits = 0
    var flips = 0
    var crashed = false
    var newBest = false
    var oldBest: Double = 0
    var starsBefore = 0
    var starsAfter = 0
    var gems = 0

    // The ride's coins, filled by setReward. The four values add up to `earned`.
    var coinsCollected = 0      // coins picked up
    var targetCoins = 0         // points from landing targets
    var progress: Double = 0    // 0…1 of the map
    var incomeLevel = 1
    var coinValue = 0           // paid for coinsCollected
    var targetValue = 0         // paid for targetCoins
    var progressValue = 0       // paid for the distance
    var incomeBonus = 0         // what Income adds
    var earned = 0              // the ride's reward, without DOUBLE IT

    /// DOUBLE IT for this ride: still open, its video is playing, or used.
    var double: DoubleState = .open
    /// What the player got for this ride so far.
    var total: Int { double == .done ? earned * 2 : earned }

    /// The reward of `rideReward`, split into rows. Every row is a difference of rounded sums, so the rows always add up.
    mutating func setReward(coins: Int, targetCoins: Int, progress: Double, incomeLevel: Int, eco: MapEconomy) {
        let share = min(1, max(0, progress))
        let found = Double(coins + targetCoins)
        coinsCollected = coins
        self.targetCoins = targetCoins
        self.progress = share
        self.incomeLevel = incomeLevel
        let coinsOnly = rideReward(points: Double(coins), incomeLevel: 1, eco: eco)
        let withTargets = rideReward(points: found, incomeLevel: 1, eco: eco)
        let base = rideReward(points: found + 100 * share, incomeLevel: 1, eco: eco)
        earned = rideReward(points: found + 100 * share, incomeLevel: incomeLevel, eco: eco)
        coinValue = coinsOnly
        targetValue = withTargets - coinsOnly
        progressValue = base - withTargets
        incomeBonus = earned - base
    }

    /// `previous` is the best saved before this run. NEW BEST needs a longer distance in whole
    /// metres (what the card shows); a first run is never a new best.
    mutating func setBest(distance: Double, previous: Double) {
        oldBest = previous
        newBest = previous > 0 && Int(distance) > Int(previous)
    }

    // MARK: old reward — goes away as soon as RideController.finishRide calls setReward

    var distanceBonus = 0
    var finishBonus = 0
    var tripled = false

    mutating func setCoins(collected: Int, distance: Double, finishBonus: Int, incomeLevel: Int) {
        coinsCollected = collected
        coinValue = collected * Rewards.coinValue
        distanceBonus = Int((distance * Rewards.coinsPerMetre).rounded())
        self.finishBonus = finishBonus
        self.incomeLevel = incomeLevel
        progress = length > 0 ? min(1, distance / length) : 0
        progressValue = distanceBonus + finishBonus
        let base = coinValue + progressValue
        incomeBonus = Int((Double(base) * 0.10 * Double(incomeLevel - 1)).rounded())
        earned = base + incomeBonus
    }
}
