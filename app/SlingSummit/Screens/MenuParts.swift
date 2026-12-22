// MenuParts.swift
// Sling Summit — what the menus share: the map list as the player sees it, coin rewards counted in rides, menu events.
// Owner: agent 7 (docs/OWNERS.md)

import SwiftUI

// MARK: - The map list

/// Built from `allMaps`: a new line there changes "LEVEL n OF m", the star total, the chapters and the Levels screen.
struct MapMenu {
    struct Row: Identifiable {
        let number: Int
        let map: MapEntry
        var id: String { map.id }
    }
    struct Chapter: Identifiable {
        let number: Int
        let rows: [Row]
        var id: Int { number }
        var title: String { "Chapter \(number) · Levels \(rows.first?.number ?? 0)–\(rows.last?.number ?? 0)" }
    }
    static let mapsPerChapter = 5

    let total: Int
    /// Only maps that are in this build; the others stay behind "New mountain coming soon".
    let rows: [Row]

    init(maps: [MapEntry] = allMaps, inThisBuild: (String) -> Bool = { Level.of(map: $0) != nil }) {
        total = maps.count
        rows = maps.enumerated().filter { inThisBuild($0.element.id) }.map { Row(number: $0.offset + 1, map: $0.element) }
    }

    var maxStars: Int { total * 3 }
    var chapters: [Chapter] {
        Dictionary(grouping: rows) { ($0.number - 1) / Self.mapsPerChapter }
            .sorted { $0.key < $1.key }
            .map { Chapter(number: $0.key + 1, rows: $0.value) }
    }
    func number(of mapID: String) -> Int { rows.first { $0.id == mapID }?.number ?? 1 }
    /// "LEVEL 2 OF 8"
    func title(of mapID: String) -> String { "LEVEL \(number(of: mapID)) OF \(total)" }
    static func name(of mapID: String) -> String { allMaps.first { $0.id == mapID }?.name ?? "this mountain" }
}

// MARK: - Golden flakes

extension GameStore {
    /// The best set of golden flakes on a level, one entry per flake.
    func flakes(on level: Level) -> [Bool] {
        let bits = progress(level.id).starFlakes ? ~0 : map(level.mapID).flakes
        return (0..<Level.flakesPerLevel).map { bits & (1 << $0) != 0 }
    }
}

// MARK: - Coins counted in rides

extension GameStore {
    /// "worth 2 rides on Frozen Harbor": the map that gets gift coins, and its own average ride. To the nearest half ride,
    /// because the coins themselves are rounded to tens.
    func worth(coins: Int) -> String {
        let map = coinMap ?? currentMap
        let rides = (2 * Double(coins) / Double(max(1, self.coins(forRides: 1, on: map)))).rounded() / 2
        let n = rides.formatted(.number.precision(.fractionLength(0...1)))
        return "worth \(n) \(rides == 1 ? "ride" : "rides") on \(MapMenu.name(of: map))"
    }
}

// MARK: - One payment, one write

extension GameStore {
    /// The gems go and the goods come in the same write. false: not enough gems, nothing changed.
    func payGems(_ price: Int, for goods: (inout SaveData) -> Void) -> Bool {
        guard save.gems >= price else { return false }
        pay { s in
            s.gems -= price
            goods(&s)
        }
        return true
    }
}

// MARK: - Events

/// The menus only post what happened; sound, haptics and tracking listen.
@MainActor
enum MenuPost {
    static func button(_ b: GameEvent.Button = .normal) { GameEvents.shared.post(.button(b)) }
}

extension View {
    func postsScreen(_ name: String) -> some View { onAppear { GameEvents.shared.post(.screen(name)) } }
    func postsCard() -> some View {
        onAppear { GameEvents.shared.post(.card(open: true)) }
            .onDisappear { GameEvents.shared.post(.card(open: false)) }
    }
    func postsToggle(_ value: Bool) -> some View { onChange(of: value) { _, on in MenuPost.button(.toggle(on: on)) } }
}
