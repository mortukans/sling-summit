// Skins.swift
// Sling Summit — riders, sleds, hats, scarves (looks only; never change stats).
// Owner: agent 7 (docs/OWNERS.md)

import Foundation

// MARK: - Skins (looks only; never change stats)

enum Rarity: String, Codable { case common, rare, epic, legendary
    var title: String { rawValue.uppercased() }
}

struct Skin: Identifiable, Hashable {
    enum Slot: String, Codable, CaseIterable { case rider, sled, hat, scarf
        var title: String { switch self { case .rider: "Riders"; case .hat: "Hats"; case .scarf: "Scarves"; case .sled: "Sleds" } }
    }
    enum Source: Hashable { case `default`, gems(Int), daily(Int), starterPack }
    let id: String
    let slot: Slot
    let name: String
    let rarity: Rarity
    let source: Source
    let asset: String          // wardrobe card image
    var sledKey: String? = nil // pip.back.<key> / pip.tube.<key>
    var riderKey: String? = nil // Art3D/riders/rider_<key>.usdz

    static let all: [Skin] = [
        .init(id: "sled.classic", slot: .sled, name: "Classic Tube", rarity: .common, source: .default, asset: "sled.classic", sledKey: nil),
        .init(id: "sled.berry", slot: .sled, name: "Berry Tube", rarity: .rare, source: .daily(7), asset: "sled.berry", sledKey: "berry"),
        .init(id: "sled.mint", slot: .sled, name: "Mint Racer", rarity: .rare, source: .starterPack, asset: "sled.mint", sledKey: "mint"),
        .init(id: "sled.crystal", slot: .sled, name: "Crystal Disc", rarity: .epic, source: .gems(400), asset: "sled.crystal", sledKey: "crystal"),
        .init(id: "sled.golden", slot: .sled, name: "Golden Saucer", rarity: .legendary, source: .gems(900), asset: "sled.golden", sledKey: "golden"),
        .init(id: "sled.oak", slot: .sled, name: "Oak Toboggan", rarity: .common, source: .gems(50), asset: "sled.oak", sledKey: "oak"),
        .init(id: "rider.pip", slot: .rider, name: "Pip", rarity: .common, source: .default, asset: "rider.pip"),
        .init(id: "rider.husky", slot: .rider, name: "Husky", rarity: .rare, source: .gems(150), asset: "rider.husky", riderKey: "husky"),
        .init(id: "rider.fox", slot: .rider, name: "Fox", rarity: .rare, source: .gems(200), asset: "rider.fox", riderKey: "fox"),
        .init(id: "rider.owl", slot: .rider, name: "Snowy Owl", rarity: .epic, source: .gems(350), asset: "rider.owl", riderKey: "owl"),
        .init(id: "rider.reindeer", slot: .rider, name: "Reindeer", rarity: .epic, source: .gems(450), asset: "rider.reindeer", riderKey: "reindeer"),
        .init(id: "rider.seal", slot: .rider, name: "Seal Pup", rarity: .epic, source: .gems(500), asset: "rider.seal", riderKey: "seal"),
        .init(id: "rider.goat", slot: .rider, name: "Mountain Goat", rarity: .legendary, source: .gems(800), asset: "rider.goat", riderKey: "goat"),
        .init(id: "hat.goggles", slot: .hat, name: "Ski Goggles", rarity: .common, source: .default, asset: "pip.front"),
        .init(id: "hat.beanie", slot: .hat, name: "Bobble Beanie", rarity: .rare, source: .gems(150), asset: "pip.beanie"),
        .init(id: "scarf.mint", slot: .scarf, name: "Mint Knit", rarity: .common, source: .default, asset: "icon.scarf"),
    ]
    static func byId(_ id: String) -> Skin? { all.first { $0.id == id } }
    static let riderKeys: [String] = all.compactMap(\.riderKey)
}
