// SoundRules.swift
// Sling Summit — which sound, loop, music and haptic belongs to which moment. No AVFoundation here: SoundEngine.swift
// plays, this file decides, so every rule can be unit-tested (SoundRulesTests) with a clock that runs in fast motion.
// The numbers come from Sounds/soundmap.json and the hand-off's 4-MUSIC-AND-SOUND.md.
// Owner: agent 8 (docs/OWNERS.md)

import Foundation

// MARK: - The two lists in Sounds/

/// One entry of manifest.json. kind: "one" (.wav), "loop" or "track" (.m4a with a .json beside it).
struct SoundInfo: Decodable { let group: String, kind: String; let set: String? }

/// <name>.json beside every .m4a: the exact frames of the loop inside the file.
struct LoopInfo: Decodable { let loopStart: Int, loopFrames: Int; let bpm: Double? }

/// soundmap.json: where the sounds belong.
struct SoundMap: Decodable {
    struct Spot: Decodable { let d: Double, sound: String, lead: Double, gain: Float }
    struct Zone: Decodable { let d0: Double, d1: Double, loop: String, gain: Float }
    struct Hazard: Decodable { let pass: String?, last: String?, warn: String?; let passLead: Double?, warnLead: Double? }
    struct Duck: Decodable { let sounds: [String]; let musicDb: Float; let attack: Double, hold: Double, release: Double }
    struct Ambience: Decodable {
        let d: Double, loop: String
        init(from decoder: Decoder) throws {        // [0, "amb_summit"]
            var c = try decoder.unkeyedContainer()
            d = try c.decode(Double.self)
            loop = try c.decode(String.self)
        }
    }
    struct World: Decodable { let ambience: [Ambience], spots: [Spot], loops: [Zone], music: String, sling: String }
    struct Rules: Decodable {
        let sameSetGap: Double, pipGap: Double, wheeGap: Double, coinChainReset: Double, hupDelay: Double
        let masterLimiterDb: Float
    }
    let rules: Rules
    let surfaces: [String: String], platforms: [String: String], platformLandings: [String: String]
    let hazards: [String: Hazard], duck: Duck, maps: [String: World]
}

/// manifest.json and soundmap.json together: names, variations, files.
struct SoundLibrary {
    let infos: [String: SoundInfo], map: SoundMap
    private let sets: [String: [String]]

    init(infos: [String: SoundInfo], map: SoundMap) {
        self.infos = infos
        self.map = map
        var found: [String: [String]] = [:]
        for (id, info) in infos { if let s = info.set { found[s, default: []].append(id) } }
        sets = found.mapValues { $0.sorted() }
    }
    init(folder: URL) throws {
        let d = JSONDecoder()
        self.init(infos: try d.decode([String: SoundInfo].self, from: Data(contentsOf: folder.appendingPathComponent("manifest.json"))),
                  map: try d.decode(SoundMap.self, from: Data(contentsOf: folder.appendingPathComponent("soundmap.json"))))
    }

    /// "land_soft" → its variations, "coin_3" → itself, unknown → nothing.
    func members(_ name: String) -> [String] { sets[name] ?? (infos[name] == nil ? [] : [name]) }
    func family(_ id: String) -> String { infos[id]?.set ?? id }
    func isPip(_ name: String) -> Bool { members(name).first.flatMap { infos[$0]?.group } == "pip" }   // not "pip_pop": a menu sound
    /// Path inside Sounds/.
    func file(_ id: String) -> String? { infos[id].map { "\($0.group)/\(id).\($0.kind == "one" ? "wav" : "m4a")" } }
    func world(_ mapID: String) -> SoundMap.World? { map.maps[mapID] ?? map.maps["summit"] }

    /// Short sounds of the menus, results and Pip: loaded at app start, kept.
    var alwaysLoaded: [String] {
        infos.filter { $0.value.kind == "one" && ["ui", "sting", "pip"].contains($0.value.group) && $0.key != "notify" }.keys.sorted()
    }
    /// Everything a ride on this map can start, except music and ambience (those are streamed from the file).
    func rideSounds(_ mapID: String) -> [String] {
        var names = infos.filter { $0.value.group == "ride" }.keys.sorted()
        if let w = world(mapID) {
            names += [w.sling] + w.spots.map(\.sound) + w.loops.map(\.loop)
        }
        names += map.platformLandings.values.sorted()
        if mapID == "timber" { names += ["wheel_catch", "wheel_release"] }
        if allMaps.first(where: { $0.id == mapID })?.hasTraps == true {
            for h in map.hazards.values { names += [h.pass, h.last, h.warn].compactMap { $0 } }
        }
        var seen = Set<String>()
        return names.flatMap { members($0) }.filter { seen.insert($0).inserted }
    }
}

// MARK: - Small rules

func decibels(_ db: Float) -> Float { Float(pow(10, Double(db) / 20)) }

/// No double hits, and one mouth for Pip.
struct SoundGate {
    /// Coins and sling ticks may follow each other as fast as they like.
    static let free: Set<String> = ["coin", "coin_run", "sling_tick"]
    /// Star 1, 2, 3 and flake 1-4 are steps of one melody: only the same step is a double hit.
    static let steps: Set<String> = ["star", "flake"]
    /// The coin counter ticks at most 15 times per second.
    static let countGap = 1.0 / 15 - 0.002

    private let rules: SoundMap.Rules
    private var last: [String: Double] = [:], lastPip = -99.0, lastWhee = -99.0
    init(rules: SoundMap.Rules) { self.rules = rules }

    mutating func allows(_ name: String, family: String, isPip: Bool, now: Double) -> Bool {
        let key = Self.steps.contains(family) ? name : family
        let gap = Self.free.contains(family) ? 0 : family == "count_tick" ? Self.countGap : rules.sameSetGap
        if let t = last[key], now - t < gap { return false }
        if isPip {
            // the "hup!" belongs to the launch and always comes
            if now - lastPip < rules.pipGap, family != "pip_hup" { return false }
            if family == "pip_whee" {
                if now - lastWhee < rules.wheeGap { return false }
                lastWhee = now
            }
            lastPip = now
        }
        last[key] = now
        return true
    }
}

/// A random variation, never the same twice in a row.
struct VariationPicker {
    private var last: [String: String] = [:]
    init() {}
    /// random: 0..<1
    mutating func pick(_ name: String, from ids: [String], random: Double) -> String? {
        let options = ids.count > 1 ? ids.filter { $0 != last[name] } : ids
        guard !options.isEmpty else { return nil }
        let id = options[min(options.count - 1, max(0, Int(random * Double(options.count))))]
        last[name] = id
        return id
    }
}

/// Coins 1 to 12 climb, then the soft figure 1-6 repeats. Back to 1 after a pause.
struct CoinChain {
    let reset: Double
    private var count = 0, last = -99.0
    init(reset: Double) { self.reset = reset }
    mutating func next(now: Double) -> String {
        count = now - last < reset ? count + 1 : 1
        last = now
        return count <= 12 ? "coin_\(count)" : "coin_run_\((count - 13) % 6 + 1)"
    }
}

/// The ratchet while pulling: a tick at 25, 50, 75 and 100 %. The swinging needle (80-100 %) doesn't repeat the last one.
struct PullTicks {
    private var step = 0
    init() {}
    mutating func update(_ pull: Double) -> Int? {
        while step > 0, pull < max(0.05, Double(step - 1) * 0.25) { step -= 1 }
        let reached = min(4, max(0, Int((pull + 0.005) * 4)))
        guard reached > step else { return nil }
        step = reached
        return reached
    }
}

/// Big moments lower the music and let it come back.
struct Ducker {
    let rule: SoundMap.Duck
    private var until = -99.0
    private(set) var gain: Float = 1
    init(rule: SoundMap.Duck) { self.rule = rule }
    mutating func trigger(now: Double, length: Double) { until = max(until, now + rule.hold + 0.35 * length) }
    mutating func step(now: Double, dt: Double) -> Float {
        let want = now < until ? decibels(rule.musicDb) : 1
        gain += (want - gain) * Float(min(1, dt / (want < gain ? rule.attack : rule.release)))
        return gain
    }
}

/// The second music layer: in over about 1 s, out over about 3 s.
struct MusicEnergy {
    var target = 0.0
    private(set) var level = 0.0
    init() {}
    static func at(speed: Double) -> Double { min(1, max(0, (speed - 15) / 9)) }
    mutating func step(dt: Double) -> Float {
        level = target > level ? min(target, level + dt) : max(target, level - dt / 3)
        return Float(level)
    }
}

/// Volume and pitch of the loops that follow the ride.
enum RideLoops {
    static func surface(_ map: SoundMap, surface: String, platform: String?) -> String {
        if let p = platform { return map.platforms[p] ?? "ride_snow" }
        return map.surfaces[surface] ?? "ride_snow"
    }
    static func slide(_ id: String, speed: Double) -> (volume: Float, rate: Float) {
        let s = min(1.4, max(0, speed / 22))
        return (Float(min(1, pow(s, 1.2) * 1.1)), Float(min(id == "ride_ice" ? 1.25 : 1.6, 0.75 + 0.45 * s)))
    }
    static func wind(speed: Double, inAir: Bool) -> (volume: Float, rate: Float) {
        let s = min(1.4, max(0, speed / 22)), k = min(1.2, max(0, (speed - 12) / 18))
        return (Float(min(1, pow(k, 1.5) * (inAir ? 0.6 : 1))), Float(0.85 + 0.3 * s))
    }
    /// 0...1: in over the first 12 m, out over the 8 m after the end. The bubbling before a geyser grows until it blows.
    static func zone(_ z: SoundMap.Zone, d: Double) -> Float {
<<<<<<< HEAD
        guard d >= z.d0 else { return 0 }
        let rise = z.loop == "geyser_warn" ? 0.35 + 0.65 * (d - z.d0) / max(1, z.d1 - z.d0) : (d - z.d0) / 12
        return Float(min(1, max(0, rise)) * min(1, max(0, (z.d1 - d) / 8 + 1))) * decibels(z.gain)
=======
        let fadeIn: Double = min(1, max(0, (d - z.d0) / 12))
        let fadeOut: Double = min(1, max(0, (z.d1 - d) / 8 + 1))
        return Float(fadeIn * fadeOut) * decibels(z.gain)
>>>>>>> build-a
    }
    static func stretch(_ pull: Double) -> (volume: Float, rate: Float) {
        let p = min(1, max(0, pull))
        return (Float(0.4 + 0.6 * p), Float(0.8 + 0.5 * p))
    }
}

/// Levels 6-8: plans the warning and the hit of every hazard in ride time, so that a pause, the rope or slow motion moves
/// them along. `GameEvent.hazardWarning` comes HazardWatch.lead (2 s) before Pip is expected at the hazard.
struct HazardPlan {
    /// When the player SEES it happen, in seconds before Pip gets there (HazardPose.swift, the bolt in MovingThings+Kinds.swift).
    /// The lead times of soundmap.json count from that moment: they are the run-up inside each file.
    static let seen: [String: Double] = ["door": 0.45, "caveStone": 0.3, "lavaBomb": 0.3, "lightning": 0.13]

    struct Sound: Equatable { let kind: String, x: Double, isWarning: Bool }
    private struct Item { let kind: String, x: Double, warnAt: Double?, passAt: Double; var warned = false, passed = false, behind = false }
    private var items: [Item] = []
    init() {}

    mutating func announce(_ kind: String, x: Double, rule: SoundMap.Hazard, now: Double) {
        let hit = now + HazardWatch.lead - (Self.seen[kind] ?? 0)
        items.append(Item(kind: kind, x: x, warnAt: rule.warn == nil ? nil : hit - (rule.warnLead ?? 0), passAt: hit - (rule.passLead ?? 0)))
    }
    /// What starts now. Every frame, with the time of the ride.
    mutating func due(now: Double) -> [Sound] {
        var out: [Sound] = []
        defer { items.removeAll { $0.behind && $0.passed } }
        for i in items.indices {
            if let t = items[i].warnAt, !items[i].warned, now >= t {
                items[i].warned = true
                out.append(Sound(kind: items[i].kind, x: items[i].x, isWarning: true))
            }
            if !items[i].passed, now >= items[i].passAt {
                items[i].passed = true
                out.append(Sound(kind: items[i].kind, x: items[i].x, isWarning: false))
            }
        }
        return out
    }
    /// Pip is past it. True: its sound must come now, because nobody announced it or it was announced late (right behind a
    /// rescue point). When Pip is only a little faster than expected, the drawing strikes just behind him: the sound waits for it.
    mutating func passed(_ kind: String, x: Double, now: Double) -> Bool {
        guard let i = items.firstIndex(where: { $0.kind == kind && $0.x == x && !$0.behind }) else { return true }
        if !items[i].passed, items[i].passAt - now < 0.3 { items[i].behind = true; items[i].warned = true; return false }
        return !items.remove(at: i).passed
    }
    /// Another one of this kind is still to come.
    func waits(_ kind: String) -> Bool { items.contains { $0.kind == kind && !$0.passed } }
}

/// Sounds at fixed places, each once per ride. lead = seconds before Pip gets there.
struct SpotRunner {
    private var fired = Set<Int>()
    init() {}
    mutating func due(_ spots: [SoundMap.Spot], d: Double, speed: Double) -> [SoundMap.Spot] {
        var out: [SoundMap.Spot] = []
        for (i, s) in spots.enumerated() where !fired.contains(i) && d >= s.d - s.lead * max(8, speed) {
            fired.insert(i)
            if d < s.d + 10 { out.append(s) }       // a ride that starts further down doesn't play what is behind it
        }
        return out
    }
}

// MARK: - What the player can do

enum HapticKind: Equatable { case tick, light, medium, heavy, perfect, success, coin, pad, hit, fanfare }

/// Why everything is silent at the moment.
enum SoundHold: Hashable { case video, background, interruption, switchedOff }

/// SoundEngine plays it; the tests write it down.
@MainActor protocol SoundPlayer: AnyObject {
    /// Starts one file now. Returns its length in seconds, 0 if it can't be played.
    func start(_ id: String, gain: Float, pan: Float) -> Double
    /// The wanted volume (0...1) of a loop; it fades there by itself. 0 ends it.
    func loop(_ id: String, volume: Float, rate: Float)
    func stopLoop(_ id: String)                                                 // at once
    func ambience(_ id: String?, fadeOut: Double, fadeIn: Double)
    /// Both layers start at the same moment. The same track again changes nothing.
    func music(_ track: String?, lift: Bool, fadeOut: Double)
    func musicJump(to seconds: Double)                                          // short cross-fade inside the running track
    func musicLevels(base: Float, lift: Float)                                  // every tick
    func load(_ ids: [String])                                                  // these stay in memory, all others leave it
    func haptic(_ kind: HapticKind)
    func hold(_ reason: SoundHold, _ on: Bool)
}

// MARK: - The director

/// Hears every GameEvent and RideFrame and tells the player what to do.
@MainActor final class SoundDirector {
    /// Loops that tick at 120 per minute: they start on a beat of the music (Clockwork Castle).
    nonisolated static let ticking: Set<String> = ["amb_clockwork", "amb_clockwork_hall", "cog_roll"]
    /// Played from `GameEvent.wheel`, at the moment of the real catch, not at a fixed place.
    static let fromEvents: Set<String> = ["wheel_catch", "wheel_release"]
    /// Pip says "wheee" on jumps of at least this many seconds.
    static let wheeAirTime = 1.0

    let library: SoundLibrary
    /// Every sound that starts, with its file name (the -soundlog launch argument and the tests).
    var onStart: ((String) -> Void)?
    /// The map the player is on, for the moments before the first frame of a ride.
    var currentMap: () -> String = { "summit" }
    /// The hazards of a map's course file: which lightning is the last of its series.
    var hazardSpots: (String) -> [HazardSpot] = { _ in [] }

    private let player: SoundPlayer
    private let clock: () -> Double, random: () -> Double
    private var gate: SoundGate, picker = VariationPicker(), duck: Ducker, energy = MusicEnergy()
    private var later: [(time: Double, name: String)] = []
    private var unknown = Set<String>()

    private(set) var soundOn = true
    private var musicOn = true, hapticsOn = true, otherAudio = false
    private var wantedMusic: String?, wantedAmbience: String?
    private var menuMusicAt: Double?

    // the ride
    private var hazards = HazardPlan(), rideD = 0.0, rideSpeed = 0.0
    private var volcano = false, erupted = false                  // its boom has come; the player has seen it
    private var slowUntil = -99.0, breath = 0.0                    // slow motion through the clock face, 0...1
    private var trapAt = -99.0
    private var sureMap: String?, nextMap: String?, rideMap: String?    // told by the app; loaded; on screen
    private var rideOver = true, paused = false, silent = true
    private var rideTime = -1.0, lastFrameAt = -99.0
    private var spots = SpotRunner(), coins: CoinChain, ticks = PullTicks()
    private var lastX: Double?, lastCarve = -99.0, sunshine = false
    private var magnet = false, rocket = false

    init(library: SoundLibrary, player: SoundPlayer, clock: @escaping () -> Double, random: @escaping () -> Double = { Double.random(in: 0..<1) }) {
        self.library = library
        self.player = player
        self.clock = clock
        self.random = random
        gate = SoundGate(rules: library.map.rules)
        duck = Ducker(rule: library.map.duck)
        coins = CoinChain(reset: library.map.rules.coinChainReset)
        player.load(library.alwaysLoaded)
    }

    // MARK: Settings and the phone

    func switches(sound: Bool, music: Bool, haptics: Bool) {
        hapticsOn = haptics
        let changed = sound != soundOn || music != musicOn
        soundOn = sound
        musicOn = music
        guard changed else { return }
        if !sound { silenceRide(); player.stopLoop("sling_stretch"); later = [] }
        player.hold(.switchedOff, !sound && !music)
        applyAmbience(fadeOut: 0.1, fadeIn: 0.5)
        applyMusic(fadeOut: 0.1)
    }
    /// The player's own music runs: ours stays off, the sounds stay on.
    func otherAudio(_ on: Bool) {
        guard on != otherAudio else { return }
        otherAudio = on
        applyMusic(fadeOut: 0.5)
    }
    /// The player lost everything (iOS restarted its audio): start music and ambience again.
    func restore() {
        applyAmbience(fadeOut: 0.1, fadeIn: 0.5)
        applyMusic(fadeOut: 0.1)
    }

    private func applyMusic(fadeOut: Double) {
        let track = musicOn && !otherAudio ? wantedMusic : nil
        player.music(track, lift: track != nil && track != "home", fadeOut: fadeOut)     // menus: only home_base
    }
    private func applyAmbience(fadeOut: Double, fadeIn: Double) {
        player.ambience(soundOn ? wantedAmbience : nil, fadeOut: fadeOut, fadeIn: fadeIn)
    }
    private func music(_ track: String?, fadeOut: Double) {
        guard track != wantedMusic else { return }
        wantedMusic = track
        applyMusic(fadeOut: fadeOut)
    }
    private func ambience(_ id: String?, fadeOut: Double = 1.4, fadeIn: Double = 1.4) {
        guard id != wantedAmbience else { return }
        wantedAmbience = id
        applyAmbience(fadeOut: fadeOut, fadeIn: fadeIn)
    }

    // MARK: Short sounds

    /// name: a file or a set of variations. Returns the length, nil if a rule or the switch kept it silent.
    @discardableResult
    func play(_ name: String, gain: Float = 0, pan: Float = 0) -> Double? {
        let ids = library.members(name)
        guard let first = ids.first else {
            if unknown.insert(name).inserted { NSLog("Sound: \"%@\" is not in manifest.json", name) }
            return nil
        }
        let now = clock()
        guard soundOn, gate.allows(name, family: library.family(first), isPip: library.isPip(name), now: now),
              let id = picker.pick(name, from: ids, random: random()) else { return nil }
        let length = player.start(id, gain: gain, pan: pan)
        onStart?(id)
        if library.map.duck.sounds.contains(name) || library.map.duck.sounds.contains(id) { duck.trigger(now: now, length: length) }
        return length
    }
    private func play(_ name: String, after seconds: Double) { later.append((clock() + seconds, name)) }
    private func haptic(_ k: HapticKind) { if hapticsOn { player.haptic(k) } }

    // MARK: Every tick (also in menus)

    func tick(dt: Double) {
        let now = clock()
        if !later.isEmpty {
            let due = later.filter { $0.time <= now }
            later.removeAll { $0.time <= now }
            for s in due { play(s.name) }
        }
        // no frames: the ride stands still (pause, rescue question, results)
        if !silent, now - lastFrameAt > 0.25 { silenceRide() }
        if let t = menuMusicAt, now >= t {
            menuMusicAt = nil
            music("home", fadeOut: 0.5)
        }
        // the clock face: the upper layer holds its breath, the beat goes on (the castle's hands tick with it)
        breath = now < slowUntil ? min(1, breath + dt / 0.15) : max(0, breath - dt / 0.5)
        let duckGain = duck.step(now: now, dt: dt)
        player.musicLevels(base: duckGain, lift: energy.step(dt: dt) * duckGain * Float(1 - breath))
    }

    // MARK: Screens

    /// The loading screen of a ride: load the map's sounds now, not during the ride.
    func prepare(map: String) {
        sureMap = map
        load(map: map)
    }
    private func load(map: String) {
        nextMap = map
        player.load(library.alwaysLoaded + library.rideSounds(map))
        if wantedMusic == "home" { music(nil, fadeOut: 0.8) }
        ambience(nil, fadeOut: 0.8)
    }

    private func menu(atHome: Bool) {
        sureMap = nil
        nextMap = nil
        rideMap = nil
        rideOver = true
        paused = false
        menuMusicAt = nil
        silenceRide()
        player.stopLoop("sling_stretch")
        ambience(atHome ? "amb_home" : nil)
        music("home", fadeOut: 0.8)
    }

    private func openRide(_ map: String) {
        guard let w = library.world(map) else { return }
        if nextMap != map { load(map: map) }
        rideMap = map
        menuMusicAt = nil
        energy.target = 0
        ambience(w.ambience.first?.loop)
        music(w.music, fadeOut: 0.5)
    }

    private func beginRide(_ map: String) {
        openRide(map)
        rideOver = false
        paused = false
        rideTime = -1
        spots = SpotRunner()
        coins = CoinChain(reset: library.map.rules.coinChainReset)
        lastX = nil
        sunshine = false
        hazards = HazardPlan()
        volcano = false
        erupted = false
        slowUntil = -99
    }

    /// All loops of the ride fade out, the music goes back to its quiet layer. The next frame brings them back.
    private func silenceRide() {
        silent = true
        lastX = nil                                                  // the rope sets Pip down somewhere else
        energy.target = 0
        for id in rideLoopIDs { player.loop(id, volume: 0, rate: 1) }
    }
    private var rideLoopIDs: Set<String> {
        var ids = Set(library.map.surfaces.values).union(library.map.platforms.values)
        ids.formUnion(["wind_speed", "wind_air", "magnet_loop", "rocket_loop"])
        if let m = rideMap, let w = library.world(m) { ids.formUnion(w.loops.map(\.loop)) }
        return ids
    }

    // MARK: Every frame of a ride

    func frame(_ f: RideFrame) {
        let newRide = f.map != rideMap || f.time < rideTime
        if rideOver && !newRide && rideTime >= 0 { return }          // the last frames after the end
        if rideOver || newRide { beginRide(f.map) }
        rideTime = f.time
        rideD = f.d
        rideSpeed = f.speed
        lastFrameAt = clock()
        guard !paused, let w = library.world(f.map) else { return }
        silent = false
        energy.target = MusicEnergy.at(speed: f.speed)
        place(w, d: f.d)
        for h in hazards.due(now: f.time) { play(h) }
        guard soundOn else { return }
        let slowed = Float(1 - 0.3 * breath)                         // slow motion: the wind drops too

        // exactly one surface loop, none in the air
        let now = RideLoops.surface(library.map, surface: f.surface, platform: f.platform)
        for id in Set(library.map.surfaces.values).union(library.map.platforms.values) {
            let s = RideLoops.slide(id, speed: f.speed)
            player.loop(id, volume: id == now && !f.inAir ? s.volume : 0, rate: s.rate)
        }
        let wind = RideLoops.wind(speed: f.speed, inAir: f.inAir)
        player.loop("wind_speed", volume: wind.volume, rate: wind.rate * slowed)
        player.loop("wind_air", volume: f.inAir ? 0.9 : 0, rate: slowed)
        player.loop("magnet_loop", volume: magnet ? 1 : 0, rate: 1)
        player.loop("rocket_loop", volume: rocket ? 1 : 0, rate: 1)

        // the place
        let aboveStorm = wantedAmbience == "amb_storm_above"
        var zones: [String: Float] = [:]                              // the same loop can be used at several places
        for z in w.loops { zones[z.loop] = max(zones[z.loop] ?? 0, aboveStorm ? 0 : RideLoops.zone(z, d: f.d)) }
        for (id, volume) in zones { player.loop(id, volume: volume, rate: 1) }
        for s in spots.due(w.spots, d: f.d, speed: f.speed) where !Self.fromEvents.contains(s.sound) {
            if s.sound == "volcano" { if volcano { continue }; volcano = true }
            play(s.sound, gain: s.gain)
        }

        // snow spray when steering hard
        if let x = lastX, abs(f.x - x) / max(f.dt, 0.001) > 5.5, !f.inAir, f.time - lastCarve > 0.7 || f.time < lastCarve {
            lastCarve = f.time
            play("carve", gain: -2)
        }
        lastX = f.x
    }

    /// The background of the place Pip is at.
    private func place(_ w: SoundMap.World, d: Double) {
        guard let here = w.ambience.last(where: { $0.d <= d })?.loop, here != wantedAmbience else { return }
        guard here == "amb_storm_above" else { ambience(here); return }
        // through the clouds: the storm stops, the sun and the big theme come
        ambience(here, fadeOut: 0.3, fadeIn: 2.5)
        guard !sunshine else { return }
        sunshine = true
        if w.music == wantedMusic { player.musicJump(to: 70.6) }
    }

    // MARK: Every event

    func handle(_ e: GameEvent) {
        switch e {
        // sling
        case .pullStarted:
            if rideOver { openRide(rideMap ?? sureMap ?? currentMap()) }
            ticks = PullTicks()
            stretch(0)
        case .pulled(let p):
            stretch(p)
            if let step = ticks.update(p) { play("sling_tick_\(step)"); haptic(step == 4 ? .medium : .tick) }
        case .pullCancelled:
            ticks = PullTicks()
            player.stopLoop("sling_stretch")
        case .launched(_, let perfect):
            player.hold(.video, false)
            player.stopLoop("sling_stretch")
            let map = rideMap ?? sureMap ?? currentMap()
            beginRide(map)
            play("sling_release")
            if let w = library.world(map) { play(w.sling) }
            play("pip_hup", after: library.map.rules.hupDelay)
            haptic(perfect ? .perfect : .heavy)

        // ride
        case .coin: play(coins.next(now: clock()), gain: -1); haptic(.coin)
        case .target: play("pip_cheer"); haptic(.success)             // the sound itself is land_target, from `landed`
        case .flake(let i): play("flake_\(min(4, max(1, i + 1)))"); haptic(.success)
        case .gem: play("gem"); haptic(.success)
        case .takeoff(let air, let kicker):
            if kicker { play("kicker"); haptic(.medium) } else if air > 0.25 { play("takeoff") }
            if air >= Self.wheeAirTime { play("pip_whee") }
        case .flipStarted: play("flip_whoosh")
        case .flipReady: haptic(.tick)
        case .flip: play("flip_landed"); haptic(.success)
        case .boost(let crystal): play(crystal ? "bounce" : "boost"); haptic(.pad)
        case .ring: play("ring"); haptic(.pad)
        case .bonk: play("hit"); play("pip_oof", gain: -3); haptic(.hit)
        case .hit(let id):
            play(id?.hasPrefix("snowman") == true ? "snow_burst" : "hit")
            play("pip_oof", gain: -3)
            haptic(.hit)
        case .wheel(let caught): play(caught ? "wheel_catch" : "wheel_release"); haptic(caught ? .medium : .heavy)
        case .landed(let air, let hard, let onTarget, let platform): land(air, hard: hard, onTarget: onTarget, platform: platform)
        case .glideRefilled: play("refill")
        case .glideLow: play("glide_low"); haptic(.light)
        case .glideEmpty: play("out_of_steam")
        case .hazardWarning(let kind, let x):
            if kind == "train" { haptic(.hit) }                       // its horn stands in soundmap.json, by distance
            if let rule = library.map.hazards[kind] { hazards.announce(kind, x: x, rule: rule, now: max(0, rideTime)) }
        case .hazardPassed(let kind, let x, let last):
            if library.map.hazards[kind] != nil, hazards.passed(kind, x: x, now: max(0, rideTime)) {
                strike(kind, x: x, last: isLast(kind, x: x) ?? last)
            }
        case .wipeout: play("tumble"); haptic(.hit)
        case .trapFell:
            play("trap_fall")
            play("pip_gasp")
            haptic(.hit)
            hazards = HazardPlan()                                    // the hazards behind the rescue point announce themselves again
            if !erupted { volcano = false }                           // the volcano waits for him, too
            trapAt = clock()
        case .rescued:
            play("rescue", after: max(0, trapAt + 0.3 - clock()))      // free rescue: the pull (1.7 s) begins with the fall
            haptic(.success)
        case .magnet(let on): magnet = on
        case .rocket(let on): rocket = on; if on { haptic(.pad) }
        case .bigMoment(let what):                                    // the sounds stand in soundmap.json, by distance
            haptic(.heavy)
            if what == "clockFace" { slowUntil = clock() + 1 }
            if what == "eruption" {
                erupted = true
                if !volcano { volcano = true; play("volcano") }
            }
        case .rideEnded(let r): end(r)

        // menus
        case .button(let b): button(b)
        case .card(let open): play(open ? "open" : "close")
        case .notEnoughCoins: play("no"); play("pip_hmm", after: 0.3); haptic(.light)
        case .countTick: play("count_tick")
        case .countEnd: play("count_end")
        case .star(let n): play("star_\(min(3, max(1, n)))"); haptic(.light)
        case .doubled: play("double"); haptic(.success)
        case .upgraded(let gear, _, _):
            switch gear {
            case .sling: play("upgrade_1")
            case .sled: play("upgrade_2")
            case .income: play("upgrade_3")
            }
            haptic(.success)
        case .newLook: play("new_look"); play("pip_cheer", after: 0.6); haptic(.success)
        case .boxReady: play("box_ready")
        case .boxWiggle: play("box_wiggle"); haptic(.light)
        case .boxOpened: play("box_open"); play("coins_fly", after: 0.9); haptic(.success)
        case .boxSecond: play("box_second"); play("coins_fly", after: 0.9); haptic(.success)
        case .mapOpened: play("unlock"); haptic(.success)
        case .purchase: play("purchase"); haptic(.success)
        case .wear: play("wear"); play("pip_giggle", after: 0.3); haptic(.light)
        case .chestOpened: play("chest_open"); haptic(.success)
        case .notificationQuestion, .notifications: break
        case .screen(let name): screen(name)
        case .paused(let on):
            paused = on
            if on { silenceRide() }
        case .videoStarted: player.hold(.video, true)
        case .videoEnded: player.hold(.video, false)
        }
    }

    private func play(_ h: HazardPlan.Sound) {
        guard h.isWarning else { strike(h.kind, x: h.x, last: isLast(h.kind, x: h.x) ?? !hazards.waits(h.kind)); return }
        if let n = library.map.hazards[h.kind]?.warn, play(n, pan: side(h.x)) != nil || !soundOn { haptic(.light) }
    }
    private func strike(_ kind: String, x: Double, last: Bool) {
        guard let h = library.map.hazards[kind], let n = last ? h.last ?? h.pass : h.pass else { return }
        if play(n, pan: side(x)) != nil || !soundOn, kind == "lightning" { haptic(.heavy) }
    }
    /// No other one of this kind follows within 4 s: HazardWatch's rule, but the sound needs it before Pip is there, and two
    /// side by side are both the last. nil: not in the course file.
    private func isLast(_ kind: String, x: Double) -> Bool? {
        let all = hazardSpots(rideMap ?? "").filter { $0.name == kind }
        guard let me = all.first(where: { abs($0.arrivalX - x) < 0.01 && $0.d > rideD - 12 }) else { return nil }
        return !all.contains { $0.d > me.d && $0.d - me.d < 4 * max(8, rideSpeed) }
    }

    private func side(_ x: Double) -> Float { x > 0 ? 0.35 : -0.35 }
    private func stretch(_ pull: Double) {
        guard soundOn else { return }
        let s = RideLoops.stretch(pull)
        player.loop("sling_stretch", volume: s.volume, rate: s.rate)
    }

    private func button(_ b: GameEvent.Button) {
        switch b {
        case .normal: play("tap")
        case .play: play("tap_play"); haptic(.light)
        case .back: play("back")
        case .toggle(let on): play(on ? "toggle_on" : "toggle_off"); haptic(.light)
        }
    }

    private func screen(_ name: String) {
        switch name {
        case "home": menu(atHome: true)
        case "levels", "shop", "wardrobe", "settings": menu(atHome: false)
        case "loading": load(map: sureMap ?? currentMap())
        case "ride": openRide(sureMap ?? nextMap ?? currentMap())
        default: break                                               // cards and results stay on what plays now
        }
    }

    private func land(_ air: Double, hard: Bool, onTarget: Bool, platform: String?) {
        if onTarget { play("land_target"); return }                  // instead of the normal landing, never both
        guard air > 0.25 else { return }
        play(hard ? "land_hard" : "land_soft", gain: air > 0.5 ? 0 : -5)
        if let p = platform, let extra = library.map.platformLandings[p] { play(extra, gain: -1) }
        if hard {
            haptic(.hit)
            if random() < 0.4 { play("pip_oof", gain: -3) }
        } else if air > 0.5 { haptic(.light) }
    }

    private func end(_ r: RideResult) {
        let left = paused                                            // left from Pause: no results, no sting
        rideOver = true
        paused = false
        magnet = false
        rocket = false
        later = []
        sureMap = nil
        silenceRide()
        music(nil, fadeOut: 1)
        guard !left else { return }
        let length = play(r.finished ? (r.firstFinish ? "win_first" : "win") : r.newBest ? "new_best" : "run_end") ?? 0
        if r.finished || r.newBest { play("pip_cheer", after: 1) } else { play("pip_sigh", after: 0.6) }
        haptic(r.finished ? .fanfare : r.newBest ? .success : .light)
        menuMusicAt = clock() + max(length, 1.5) + 0.3               // the results are a menu: home_base after the sting
    }
}
