// GearText.swift
// Sling Summit — names, icons and texts of the three upgrades.
// Owner: agent 4 (docs/OWNERS.md). The old prices (cost, maxLevel 40) go away with agent 1's and 4's work.

import Foundation

typealias UpgradeKind = Gear

extension Gear: Identifiable {
    var id: String { rawValue }

    static let maxLevel = 40

    /// Coins to go from `level` to `level + 1`, rounded to 5.
    func cost(from level: Int) -> Int {
        let (base, growth): (Double, Double) = switch self {
        case .sling: (160, 1.12)
        case .sled: (190, 1.12)
        case .income: (220, 1.18)
        }
        return Int((base * pow(growth, Double(level - 1)) / 5).rounded()) * 5
    }

    var title: String { switch self { case .sling: "Sling"; case .sled: "Sled"; case .income: "Income" } }
    var icon: String { switch self { case .sling: "icon.sling"; case .sled: "icon.sled"; case .income: "icon.income" } }

    /// Short text on the upgrade card.
    func statText(level: Int) -> String {
        switch self {
        case .sling: String(format: "Launch %.1f", launchSpeed(level))
        case .sled: "Glide \(Int(((1 + Sled.frictionStepPerLevel * Double(level - 1)) * 100).rounded()))%"
        case .income: String(format: "Coins ×%.1f", 1 + 0.1 * Double(level - 1))
        }
    }

    /// Before → after line on the upgrade sheet (screen 05).
    func detail(level: Int) -> (label: String, before: String, after: String, unit: String) {
        switch self {
        case .sling: ("Launch speed", String(format: "%.1f", launchSpeed(level)), String(format: "%.1f", launchSpeed(level + 1)), "m/s")
        case .sled: ("Glide", "\(Int(((1 + Sled.frictionStepPerLevel * Double(level - 1)) * 100).rounded()))", "\(Int(((1 + Sled.frictionStepPerLevel * Double(level)) * 100).rounded()))", "%")
        case .income: ("Coins per run", String(format: "×%.1f", 1 + 0.1 * Double(level - 1)), String(format: "×%.1f", 1 + 0.1 * Double(level)), "")
        }
    }

    var blurb: String {
        switch self {
        case .sling: "A stronger band launches Pip faster: +10 % launch speed per level."
        case .sled: "A slicker sled keeps its speed longer on flats and uphills."
        case .income: "Every coin, metre and finish bonus pays 10 % more per level."
        }
    }

    private func launchSpeed(_ level: Int) -> Double { Launch.baseSpeed * (1 + Launch.speedPerSlingLevel * Double(level - 1)) }
}
