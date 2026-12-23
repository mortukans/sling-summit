// MapList.swift
// Sling Summit — the bundled maps: map id (summit, harbor …) ↔ level id (1-11, 1-12 …) ↔ art, and the level cards.
// Owner: lead (docs/OWNERS.md)

import Foundation

extension CourseV2 {
    /// The bundled formatVersion 2 maps in play order: level id → (art folder, JSON name, chunk prefix, world, index, blurb,
    /// par time in s; nil = length / 17.5 m/s).
    struct MapInfo {
        /// `dir` is the map id used by SummitRules, economy/, gear/ and Sounds/ (summit, harbor …).
        let levelId: String; let dir: String; let json: String; let chunkPrefix: String; let world: Int; let index: Int; let teaches: String; let sky: String?
        var par: Int? = nil
    }
    static let maps: [MapInfo] = [
        .init(levelId: "1-11", dir: "summit", json: "frostfield_summit", chunkPrefix: "frostfield_summit_chunk_", world: 1, index: 11,
              teaches: "The whole mountain: jumps, ice pillars, rooftops, a halfpipe and the big ski jump.", sky: nil),
        .init(levelId: "1-12", dir: "harbor", json: "harbor", chunkPrefix: "harbor_chunk_", world: 1, index: 12,
              teaches: "Town stairs, container hops, a crane launch, an icebreaker and the lighthouse leap.", sky: nil),
        .init(levelId: "2-11", dir: "timber", json: "timber", chunkPrefix: "timber_chunk_", world: 2, index: 11,
              teaches: "The log flume, the sawmill roofs, the broken trestle and the Great Wheel: hold on, let go in the green!", sky: nil, par: 96),
        .init(levelId: "3-11", dir: "aurora", json: "aurora", chunkPrefix: "aurora_chunk_", world: 3, index: 11,
              teaches: "A crystal cave, spire hops, an ice bridge, the observatory and the telescope launch. Fly through the aurora rings!", sky: "tex_aurora_sky", par: 70),
        .init(levelId: "4-11", dir: "express", json: "express", chunkPrefix: "express_chunk_", world: 4, index: 11,
              teaches: "Dodge the oncoming trains in the tunnel, then the falling viaduct, the ice flume, the snow shed and the station leap.", sky: nil, par: 90),
        .init(levelId: "5-11", dir: "clockwork", json: "clockwork", chunkPrefix: "clockwork_chunk_", world: 5, index: 11,
              teaches: "Swinging pendulums, sliding cogs and closing doors, then the leap through the clock face.", sky: nil, par: 124),
        .init(levelId: "6-11", dir: "boiling", json: "boiling", chunkPrefix: "boiling_chunk_", world: 6, index: 11,
              teaches: "Let the geysers throw you, pick one of three routes and fly over the crater.", sky: nil, par: 139),
        .init(levelId: "7-11", dir: "stormridge", json: "stormridge", chunkPrefix: "stormridge_chunk_", world: 7, index: 11,
              teaches: "Narrow ridges and side wind, then up through the storm into the sun.", sky: nil, par: 145),
    ]

    static var cache: [String: CourseV2] = [:]
    static func forLevel(_ id: String) -> CourseV2? {
        if let c = cache[id] { return c }
        guard let m = maps.first(where: { $0.levelId == id }),
              let url = Bundle.main.url(forResource: m.json, withExtension: "json", subdirectory: "Art3D/\(m.dir)"),
              let d = try? Data(contentsOf: url), let data = try? JSONDecoder().decode(CourseV2Data.self, from: d) else { return nil }
        let c = CourseV2(data: data)
        c.artDir = m.dir; c.chunkPrefix = m.chunkPrefix; c.customSky = m.sky
        cache[id] = c
        return c
    }
    /// The bundled Frostfield Summit (nil if the 3D art is missing).
    static var summit: CourseV2? { forLevel(TrackV2.summitId) }
}

extension Level {
    /// Map id for saves, economy, gear and sounds: "summit", "harbor", …
    var mapID: String { CourseV2.maps.first { $0.levelId == id }?.dir ?? "summit" }
    /// The level that shows a map id (nil if that map isn't in this build).
    static func of(map: String) -> Level? { CourseV2.maps.first { $0.dir == map }.flatMap { m in LevelCatalog.shared.level(m.levelId) } }

    /// Golden flakes hidden on every level (the flake star needs all of them).
    static let flakesPerLevel = 4

    /// The bundled formatVersion 2 maps as level cards (the ride loads `CourseV2.forLevel`).
    /// Numbered 1…n in play order (the ids keep their original names so saves carry over).
    static let v2Levels: [Level] = CourseV2.maps.enumerated().compactMap { i, m in
        guard let c = CourseV2.forLevel(m.levelId) else { return nil }
        let theme = WorldTheme.of(world: m.world)
        return Level(formatVersion: 2, id: m.levelId, world: m.world, worldName: theme.title, index: i + 1,
                     name: c.data.name, teaches: m.teaches,
                     length: c.length, targetTier: 1, firstRunFinish: true, finishBonus: 600, trackHalfWidth: 6,
                     theme: theme, profile: [], surfaces: [], checkpoints: [], objects: [],
                     intendedSolution: "", hints: ["Steer onto the blue kickers: they always land you safely.",
                                                   "On long jumps, swipe up for a front flip or down for a backflip and hold. Let go before you land.",
                                                   "Land in the middle of the targets for 20 coins."],
                     parSeconds: m.par ?? Int((c.length / 17.5).rounded()))
    }
    static var summit: Level? { v2Levels.first { $0.id == TrackV2.summitId } }
}
