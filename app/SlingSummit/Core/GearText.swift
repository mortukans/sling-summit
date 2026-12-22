// GearText.swift
// Sling Summit — names, icons and texts of the three upgrades. They show the result (how far down the mountain),
// never physics. Prices come from economy/<map>.json, the steps from GlideMeter.
// Owner: agent 4 (docs/OWNERS.md). The old prices (cost, maxLevel 40) go away after the merges (agent 1).

import SwiftUI
import UIKit

typealias UpgradeKind = Gear

extension Gear: Identifiable {
    var id: String { rawValue }

    static let maxLevel = 40    // old system, see above

    /// Old system, see above. The new price: GameStore.price(_:on:).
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

    /// Every map: level 1 to 10.
    static let topLevel = 10
    /// More coins per Income level (the same 0.12 as in rideReward).
    static let incomeStep = 0.12

    /// How far one full glide meter carries Pip, as a share of the mountain. Without the quiet help: that is never shown.
    static func reach(sling: Int, sled: Int) -> Double {
        min(1, GlideMeter.start + GlideMeter.perSled * Double(sled - 1) + GlideMeter.perSling * Double(sling - 1))
    }

    /// The two short lines on the upgrade card: what the next level adds.
    func cardLines(level: Int) -> [String] {
        guard level < Self.topLevel else { return ["Top", "level"] }
        return switch self {
        case .sling: ["Reach", "+" + Self.percent(GlideMeter.perSling)]
        case .sled: ["Reach", "+" + Self.percent(GlideMeter.perSled)]
        case .income: ["Coins", "+" + Self.percent(Self.incomeStep)]
        }
    }

    /// Before → after on the upgrade sheet; `after` is nil at the top level.
    func detail(gear: [Gear: Int]) -> (label: String, before: String, after: String?) {
        let level = gear[self] ?? 1, more = level < Self.topLevel
        if self == .income {
            func pay(_ l: Int) -> String { "+" + Self.whole(Self.incomeStep * Double(l - 1)) }
            return ("Coins per ride", pay(level), more ? pay(level + 1) : nil)
        }
        func far(_ add: Int) -> String {
            Self.whole(Self.reach(sling: (gear[.sling] ?? 1) + (self == .sling ? add : 0), sled: (gear[.sled] ?? 1) + (self == .sled ? add : 0)))
        }
        return ("Reach", far(0), more ? far(1) : nil)
    }

    var blurb: String {
        switch self {
        case .sling: "A stronger sling carries Pip further down this mountain."
        case .sled: "A better sled glides much longer before the snow slows it."
        case .income: "Every ride on this mountain pays more coins."
        }
    }

    /// The level that brings the next new model: 5, then 10. Income has no model.
    func nextLookLevel(after level: Int) -> Int? {
        guard self != .income else { return nil }
        return level < 5 ? 5 : level < 10 ? 10 : nil
    }

    private static func percent(_ v: Double) -> String { String(format: "%g", (v * 1000).rounded() / 10) + "%" }
    private static func whole(_ v: Double) -> String { "\(Int((v * 100 + 1e-6).rounded()))%" }
}

/// The picture of a map's own sling or sled at an upgrade level: gear/icons/icon.<sling|sled>.<map>.<look>.png.
struct GearIcon: View {
    let gear: Gear
    let map: String
    let level: Int
    var body: some View {
        if gear != .income, let i = Self.image("icon.\(gear.rawValue).\(GearLook.sets.contains(map) ? map : "summit").\(GearLook.look(level: level))") {
            // the pictures have a wide empty border
            Image(uiImage: i).resizable().scaledToFit().scaleEffect(1.3)
        } else {
            Image(gear.icon).resizable().scaledToFit()
        }
    }

    private static var cache: [String: UIImage] = [:]
    private static func image(_ name: String) -> UIImage? {
        if let i = cache[name] { return i }
        guard let u = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "gear/icons"),
              let full = UIImage(contentsOfFile: u.path) else { return nil }
        let small = full.preparingThumbnail(of: CGSize(width: 256, height: 256)) ?? full
        cache[name] = small
        return small
    }
}
