// LevelCatalog.swift
// Sling Summit — the levels in play order.
// Owner: lead (docs/OWNERS.md)

import Foundation

final class LevelCatalog {
    static let shared = LevelCatalog()
    let levels: [Level]
    private let byId: [String: Level]

    /// The big mountains in play order (`CourseV2.maps`): Level 1 Frostfield Summit … Level 5 Runaway Express.
    init() {
        levels = Level.v2Levels
        byId = Dictionary(uniqueKeysWithValues: levels.map { ($0.id, $0) })
    }
    func level(_ id: String) -> Level? { byId[id] }
    func previous(of id: String) -> Level? {
        guard let i = levels.firstIndex(where: { $0.id == id }), i > 0 else { return nil }
        return levels[i - 1]
    }
    func next(of id: String) -> Level? {
        guard let i = levels.firstIndex(where: { $0.id == id }), i + 1 < levels.count else { return nil }
        return levels[i + 1]
    }
}
