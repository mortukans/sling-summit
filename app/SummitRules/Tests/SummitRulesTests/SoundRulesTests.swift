// SoundRulesTests.swift
// Sling Summit — the sound rules, and the test mode: whole rides in fast motion that write down every sound that starts,
// compared with Sounds/soundmap.json and Sounds/manifest.json. Nothing here needs a speaker.

import XCTest
@testable import SummitRules

/// Writes down what the director asks for, on a clock that the test moves.
@MainActor final class SoundLog: SoundPlayer {
    struct Entry: Equatable { let time: Double, id: String }
    var time = 0.0
    var starts: [Entry] = [], ambiences: [Entry] = [], tracks: [Entry] = [], jumps: [Double] = []
    var loopsNow: [String: Float] = [:], loopsEver = Set<String>(), filesEver = Set<String>()
    var levels: (base: Float, lift: Float) = (1, 0), liftOn = false, ambienceNow: String?, trackNow: String?
    var haptics: [HapticKind] = [], holds = Set<SoundHold>(), inMemory = Set<String>()
    var notLoaded = Set<String>()                    // started without being loaded first: a hitch on a real iPhone

    func start(_ id: String, gain: Float, pan: Float) -> Double {
        starts.append(Entry(time: time, id: id))
        filesEver.insert(id)
        if !inMemory.contains(id) { notLoaded.insert(id) }
        return 1
    }
    func loop(_ id: String, volume: Float, rate: Float) {
        loopsNow[id] = volume > 0 ? volume : nil
        guard volume > 0 else { return }
        loopsEver.insert(id)
        filesEver.insert(id)
        if !inMemory.contains(id) { notLoaded.insert(id) }
    }
    func stopLoop(_ id: String) { loopsNow[id] = nil }
    func ambience(_ id: String?, fadeOut: Double, fadeIn: Double) {
        ambienceNow = id
        if let id { ambiences.append(Entry(time: time, id: id)); filesEver.insert(id) }
    }
    func music(_ track: String?, lift: Bool, fadeOut: Double) {
        trackNow = track
        liftOn = lift
        guard let track else { return }
        tracks.append(Entry(time: time, id: track))
        filesEver.insert(track + "_base")
        if lift { filesEver.insert(track + "_lift") }
    }
    func musicJump(to seconds: Double) { jumps.append(seconds) }
    func musicLevels(base: Float, lift: Float) { levels = (base, lift) }
    func load(_ ids: [String]) { inMemory = Set(ids) }
    func haptic(_ kind: HapticKind) { haptics.append(kind) }
    func hold(_ reason: SoundHold, _ on: Bool) { if on { holds.insert(reason) } else { holds.remove(reason) } }
}

final class SoundRulesTests: XCTestCase {
    static var folder: URL {
        Bundle.main.url(forResource: "Sounds", withExtension: nil)
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("SlingSummit/Resources/Sounds")
    }

    /// The director with a log instead of a speaker.
    @MainActor struct Bench {
        let library: SoundLibrary, log = SoundLog(), director: SoundDirector
        init(random: @escaping () -> Double = { Double.random(in: 0..<1) }) throws {
            library = try SoundLibrary(folder: SoundRulesTests.folder)
            let log = self.log
            director = SoundDirector(library: library, player: log, clock: { log.time }, random: random)
        }
        func wait(_ seconds: Double) {
            for _ in 0..<Int((seconds * 60).rounded()) { log.time += 1.0 / 60; director.tick(dt: 1.0 / 60) }
        }
        func ids(from i: Int = 0) -> [String] { log.starts[i...].map(\.id) }
        func frame(_ map: String, t: Double, d: Double, x: Double = 0, v: Double = 20, air: Bool = false, surface: String = "snow", platform: String? = nil) {
            director.frame(RideFrame(map: map, time: t, dt: 1.0 / 60, d: d, x: x, y: 0, speed: v, inAir: air, surface: surface,
                                     platform: platform, progress: 0, glide: 1))
        }
        /// Rides a map from top to bottom at a steady speed. Returns the time at which each sound started, with the distance.
        func ride(_ map: String, to end: Double, v: Double = 20) -> [(d: Double, id: String)] {
            var out: [(d: Double, id: String)] = [], n = log.starts.count, d = 0.0, t = 0.0
            while d < end {
                log.time += 1.0 / 60
                t += 1.0 / 60
                d += v / 60
                director.tick(dt: 1.0 / 60)
                frame(map, t: t, d: d, v: v)
                for s in log.starts[n...] { out.append((d: d, id: s.id)) }
                n = log.starts.count
            }
            return out
        }
        func result(_ map: String, finished: Bool, first: Bool = false, best: Bool = false) -> RideResult {
            RideResult(map: map, reward: 100, coins: 10, progress: finished ? 1 : 0.5, distance: 500, time: 40, finished: finished, firstFinish: first,
                       newBest: best, stars: 1, flakes: 0, fellAt: nil, minutesOnMap: 1, rideNumberOnMap: 1)
        }
    }

    // MARK: small rules

    @MainActor func testEveryNameInTheSoundMapExists() async throws {
        let l = try SoundLibrary(folder: Self.folder), m = l.map
        var names: [String] = m.duck.sounds
        names += m.surfaces.values
        names += m.platforms.values
        names += m.platformLandings.values
        for h in m.hazards.values { names += [h.pass, h.last, h.warn].compactMap { $0 } }
        for w in m.maps.values {
            names += w.ambience.map(\.loop)
            names += w.spots.map(\.sound)
            names += w.loops.map(\.loop)
            names += ["\(w.music)_base", "\(w.music)_lift", w.sling]
        }
        for n in names { XCTAssertFalse(l.members(n).isEmpty, n) }
        XCTAssertEqual(Set(m.maps.keys), Set(allMaps.map(\.id)))
        for id in l.infos.keys {
            let file = Self.folder.appendingPathComponent(try XCTUnwrap(l.file(id)))
            // the pure tests also run where the sound files themselves aren't checked out
            if FileManager.default.fileExists(atPath: Self.folder.appendingPathComponent("ui").path) {
                XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), id)
            }
        }
    }

    @MainActor func testCoinChain() async throws {
        var c = CoinChain(reset: 1.2)
        let names = (0..<40).map { c.next(now: Double($0) * 0.1) }
        XCTAssertEqual(Array(names.prefix(12)), (1...12).map { "coin_\($0)" })
        XCTAssertEqual(Array(names[12..<20]), ["coin_run_1", "coin_run_2", "coin_run_3", "coin_run_4", "coin_run_5", "coin_run_6", "coin_run_1", "coin_run_2"])
        XCTAssertEqual(c.next(now: 3.9 + 1.1), "coin_run_5", "a short gap keeps the chain")
        XCTAssertEqual(c.next(now: 5.0 + 1.2), "coin_1")
    }

    @MainActor func testPullTicks() async throws {
        var t = PullTicks()
        XCTAssertNil(t.update(0.1))
        XCTAssertEqual(t.update(0.25), 1)
        XCTAssertNil(t.update(0.4))
        XCTAssertEqual(t.update(0.8), 3)
        XCTAssertEqual(t.update(1.0), 4)
        for p in [0.9, 0.8, 0.95, 1.0, 0.8, 1.0] { XCTAssertNil(t.update(p), "the swinging needle doesn't tick again") }
        XCTAssertNil(t.update(0.3))
        XCTAssertNil(t.update(0.5), "a tick comes again only after a full step back")
        XCTAssertNil(t.update(0.2))
        XCTAssertEqual(t.update(0.5), 2)
    }

    @MainActor func testVariationsNeverRepeat() async throws {
        var p = VariationPicker(), last = ""
        for i in 0..<200 {
            let id = p.pick("land_soft", from: ["a", "b", "c"], random: Double(i * 37 % 100) / 100) ?? ""
            XCTAssertNotEqual(id, last)
            last = id
        }
        XCTAssertEqual(p.pick("gem", from: ["gem"], random: 0.9), "gem")
        XCTAssertEqual(p.pick("gem", from: ["gem"], random: 0.9), "gem")
        XCTAssertNil(p.pick("x", from: [], random: 0))
    }

    @MainActor func testGaps() async throws {
        let b = try Bench()
        XCTAssertNotNil(b.director.play("hit"))
        b.wait(0.3)
        XCTAssertNil(b.director.play("hit"), "the same family not twice within 0.4 s")
        XCTAssertNotNil(b.director.play("boost"))
        b.wait(0.15)
        XCTAssertNotNil(b.director.play("hit"))
        for i in 1...6 { XCTAssertNotNil(b.director.play("coin_\(i)")) }
        for i in 1...3 { b.director.handle(.star(i)); b.wait(0.1) }
        XCTAssertEqual(Array(b.ids().suffix(3)), ["star_1", "star_2", "star_3"])
        let n = b.log.starts.count
        for _ in 0..<60 { b.director.handle(.countTick); b.wait(1.0 / 60) }
        XCTAssertLessThanOrEqual(b.log.starts.count - n, 16)
        XCTAssertGreaterThanOrEqual(b.log.starts.count - n, 14)
    }

    @MainActor func testPipHasOneMouth() async throws {
        let b = try Bench()
        XCTAssertNotNil(b.director.play("pip_whee"))
        b.wait(3)
        XCTAssertNil(b.director.play("pip_oof"))
        b.wait(1.1)
        XCTAssertNotNil(b.director.play("pip_oof"))
        b.wait(5)
        XCTAssertNil(b.director.play("pip_whee"), "wheee at most every 12 s")
        b.wait(3.1)
        XCTAssertNotNil(b.director.play("pip_whee"))
        XCTAssertNotNil(b.director.play("pip_pop"), "a menu sound, not Pip's voice")
    }

    @MainActor func testDuckingAndEnergy() async throws {
        let b = try Bench()
        b.director.play("gust_warn")
        b.wait(0.2)
        XCTAssertEqual(b.log.levels.base, 1, accuracy: 0.001, "gusts don't lower the music")
        b.director.play("volcano")
        b.wait(0.3)
        XCTAssertEqual(b.log.levels.base, decibels(-5), accuracy: 0.02)
        b.wait(8)
        XCTAssertEqual(b.log.levels.base, 1, accuracy: 0.02)
        XCTAssertEqual(MusicEnergy.at(speed: 15), 0)
        XCTAssertEqual(MusicEnergy.at(speed: 24), 1)
        var e = MusicEnergy()
        e.target = 1
        for _ in 0..<60 { _ = e.step(dt: 1.0 / 60) }
        XCTAssertEqual(e.level, 1, accuracy: 0.02)
        e.target = 0
        for _ in 0..<90 { _ = e.step(dt: 1.0 / 60) }
        XCTAssertEqual(e.level, 0.5, accuracy: 0.02)
    }

    // MARK: moments

    @MainActor func testLaunch() async throws {
        let b = try Bench()
        b.director.prepare(map: "harbor")
        b.director.handle(.screen("ride"))
        XCTAssertEqual(b.log.trackNow, "harbor")
        XCTAssertTrue(b.log.liftOn)
        b.director.handle(.pullStarted)
        for i in 0...20 { b.director.handle(.pulled(Double(i) / 20)); b.wait(0.02) }
        XCTAssertEqual(b.ids(), ["sling_tick_1", "sling_tick_2", "sling_tick_3", "sling_tick_4"])
        XCTAssertNotNil(b.log.loopsNow["sling_stretch"])
        let t = b.log.time
        b.director.handle(.launched(power: 1, perfect: true))
        XCTAssertNil(b.log.loopsNow["sling_stretch"])
        XCTAssertEqual(b.library.family(b.ids()[4]), "sling_release")
        XCTAssertEqual(b.ids()[5], "sling_harbor")
        b.wait(1)
        XCTAssertEqual(b.log.starts.last?.id, "pip_hup")
        XCTAssertEqual((b.log.starts.last?.time ?? 0) - t, 0.35, accuracy: 0.03)
        XCTAssertEqual(b.log.haptics.last, .perfect)
    }

    @MainActor func testOneSurfaceLoopAndNoneInTheAir() async throws {
        let b = try Bench(), m = b.library.map
        let slides = Set(m.surfaces.values).union(m.platforms.values)
        func now() -> [String] { b.log.loopsNow.keys.filter { slides.contains($0) } }
        var t = 0.0
        for (kind, loop) in m.platforms { t += 0.02; b.frame("summit", t: t, d: t, platform: kind); XCTAssertEqual(now(), [loop], kind) }
        for (kind, loop) in m.surfaces { t += 0.02; b.frame("summit", t: t, d: t, surface: kind); XCTAssertEqual(now(), [loop], kind) }
        b.frame("summit", t: t + 0.02, d: t, platform: "something new")
        XCTAssertEqual(now(), ["ride_snow"])
        b.frame("summit", t: t + 0.04, d: t, air: true)
        XCTAssertEqual(now(), [])
        XCTAssertNotNil(b.log.loopsNow["wind_air"])
        XCTAssertLessThanOrEqual(RideLoops.slide("ride_ice", speed: 60).rate, 1.25)
    }

    @MainActor func testLandings() async throws {
        let b = try Bench(random: { 0.99 })
        b.director.handle(.landed(airTime: 1.4, hard: true, onTarget: true, platform: "container"))
        XCTAssertEqual(b.ids().map { b.library.family($0) }, ["land_target"], "instead of the normal landing")
        b.wait(1)
        b.director.handle(.landed(airTime: 0.1, hard: false, onTarget: false, platform: nil))
        XCTAssertEqual(b.log.starts.count, 1)
        b.director.handle(.landed(airTime: 1, hard: false, onTarget: false, platform: "container"))
        XCTAssertEqual(b.ids(from: 1).map { b.library.family($0) }, ["land_soft", "harbor_boom"])
    }

    @MainActor func testPauseResultsAndHome() async throws {
        let b = try Bench()
        b.director.handle(.launched(power: 1, perfect: false))
        _ = b.ride("summit", to: 100)
        XCTAssertFalse(b.log.loopsNow.isEmpty)
        b.wait(0.5)
        XCTAssertTrue(b.log.loopsNow.isEmpty, "no frames: the ride stands still")
        _ = b.ride("summit", to: 100)
        b.director.handle(.paused(true))
        XCTAssertTrue(b.log.loopsNow.isEmpty)
        var n = b.log.starts.count
        b.director.handle(.rideEnded(b.result("summit", finished: false)))
        XCTAssertEqual(b.log.starts.count, n, "left from Pause: no results")
        XCTAssertNil(b.log.trackNow)

        b.director.handle(.launched(power: 1, perfect: false))
        _ = b.ride("summit", to: 100)
        n = b.log.starts.count
        b.director.handle(.rideEnded(b.result("summit", finished: true, first: true, best: true)))
        XCTAssertEqual(b.ids(from: n), ["win_first"])
        b.frame("summit", t: 9999, d: 200)
        XCTAssertTrue(b.log.loopsNow.isEmpty, "frames after the end are silent")
        b.wait(4)
        XCTAssertEqual(b.log.trackNow, "home")
        XCTAssertFalse(b.log.liftOn, "in menus only home_base")
        b.director.handle(.screen("home"))
        XCTAssertEqual(b.log.ambienceNow, "amb_home")
        XCTAssertFalse(b.log.filesEver.contains("home_lift"))
    }

    @MainActor func testSwitches() async throws {
        let b = try Bench()
        b.director.handle(.screen("home"))
        b.director.switches(sound: true, music: false, haptics: false)
        XCTAssertNil(b.log.trackNow)
        XCTAssertEqual(b.log.ambienceNow, "amb_home")
        b.director.handle(.purchase)
        XCTAssertEqual(b.ids(), ["purchase"])
        XCTAssertTrue(b.log.haptics.isEmpty)
        b.director.switches(sound: false, music: true, haptics: true)
        XCTAssertEqual(b.log.trackNow, "home")
        XCTAssertNil(b.log.ambienceNow)
        b.wait(1)
        b.director.handle(.purchase)
        XCTAssertEqual(b.log.starts.count, 1)
        XCTAssertEqual(b.log.haptics, [.success])
        b.director.switches(sound: false, music: false, haptics: true)
        XCTAssertTrue(b.log.holds.contains(.switchedOff))
        b.director.switches(sound: true, music: true, haptics: true)
        XCTAssertTrue(b.log.holds.isEmpty)
        b.director.otherAudio(true)
        XCTAssertNil(b.log.trackNow, "the player's own music plays")
        XCTAssertEqual(b.log.ambienceNow, "amb_home")
        b.director.otherAudio(false)
        XCTAssertEqual(b.log.trackNow, "home")
    }

    @MainActor func testVideoPair() async throws {
        let b = try Bench()
        b.director.handle(.screen("home"))
        b.director.handle(.videoStarted)
        XCTAssertEqual(b.log.holds, [.video])
        b.director.handle(.videoEnded)
        XCTAssertTrue(b.log.holds.isEmpty)
        XCTAssertEqual(b.log.trackNow, "home")
    }

    @MainActor func testLightning() async throws {
        let b = try Bench()
        for i in 0..<6 {
            b.director.handle(.hazardWarning(kind: "lightning", x: 1))
            b.wait(1.4)
            b.director.handle(.hazardPassed(kind: "lightning", x: 1, lastOfSeries: i == 5))
            b.wait(0.2)
        }
        XCTAssertEqual(b.ids().filter { $0 == "lightning_warn" }.count, 6)
        XCTAssertEqual(b.ids().filter { b.library.family($0) == "thunder_short" }.count, 5)
        XCTAssertEqual(b.ids().last, "thunder_1")
        b.director.handle(.hazardWarning(kind: "train", x: 1))
        XCTAssertEqual(b.log.haptics.last, .hit, "the oncoming train buzzes; its horn comes by distance")
    }

    // MARK: the test mode

    /// Rides every map from top to bottom and compares each start with soundmap.json: right sound, right place, once.
    @MainActor func testRidesPlayWhatTheSoundMapSays() async throws {
        for (id, world) in try SoundLibrary(folder: Self.folder).map.maps {
            let b = try Bench(), v = 20.0
            b.director.prepare(map: id)
            b.director.handle(.screen("ride"))
            b.director.handle(.launched(power: 1, perfect: false))
            let places: [Double] = world.ambience.map(\.d) + world.spots.map(\.d) + world.loops.map(\.d1)
            let end = 60 + (places.max() ?? 0)
            var heard = b.ride(id, to: end, v: v).filter { $0.id != "pip_hup" }
            var last: [String: Double] = [:]
            for s in world.spots.sorted(by: { $0.d - $0.lead * v < $1.d - $1.lead * v }) where !SoundDirector.fromEvents.contains(s.sound) {
                let at = s.d - s.lead * v, family = b.library.family(b.library.members(s.sound)[0])
                if let l = last[family], (at - l) / v < b.library.map.rules.sameSetGap { continue }    // the double-hit rule
                last[family] = at
                let i = heard.firstIndex { b.library.members(s.sound).contains($0.id) && abs($0.d - at) < 1 }
                XCTAssertNotNil(i, "\(id): \(s.sound) at \(s.d) m")
                if let i { heard.remove(at: i) }
            }
            XCTAssertTrue(heard.isEmpty, "\(id): not in the list, or twice: \(heard)")
            XCTAssertEqual(b.log.ambiences.map(\.id), world.ambience.map(\.loop), id)
            XCTAssertEqual(Set(world.loops.map(\.loop)).subtracting(b.log.loopsEver), [], id)
            XCTAssertEqual(b.log.tracks.map(\.id), [world.music], id)
            XCTAssertEqual(b.log.jumps, id == "stormridge" ? [70.6] : [], id)
            XCTAssertEqual(b.log.notLoaded, [], "\(id): loaded before the ride")
        }
    }

    /// Everything the game can do, once. Every file of manifest.json must have been played, except the named ones.
    @MainActor func testEveryFileIsPlayed() async throws {
        var seed: UInt32 = 7
        let b = try Bench(random: { seed = seed &* 1_664_525 &+ 1_013_904_223; return Double(seed >> 8) / Double(1 << 24) }), m = b.library.map
        func post(_ e: GameEvent, _ seconds: Double = 0.5) { b.director.handle(e); b.wait(seconds) }
        // sets need several goes until every variation came
        func often(_ e: GameEvent, _ seconds: Double = 0.5) { for _ in 0..<40 { post(e, seconds) } }

        post(.screen("home"))
        for e: GameEvent in [.button(.play), .button(.back), .button(.toggle(on: true)), .button(.toggle(on: false)), .card(open: true), .card(open: false),
                             .countTick, .countEnd, .star(1), .star(2), .star(3), .doubled(coins: 10),
                             .upgraded(.sling, level: 5, map: "summit"), .upgraded(.sled, level: 2, map: "summit"), .upgraded(.income, level: 2, map: "summit"),
                             .newLook(.sling, look: 2, map: "summit"), .boxReady, .boxWiggle, .boxOpened(number: 1, coins: 10), .boxSecond(coins: 10),
                             .mapOpened("harbor"), .purchase, .chestOpened] { post(e, 5) }
        post(.notEnoughCoins, 5)
        post(.wear, 5)
        often(.button(.normal))
        for map in allMaps.map(\.id) + ["boiling", "boiling", "boiling"] {      // ten mud bubbles per ride, four variations
            b.director.prepare(map: map)
            post(.screen("loading"))
            post(.screen("ride"))
            post(.pullStarted)
            for i in 0...20 { post(.pulled(Double(i) / 20), 0.02) }
            post(.launched(power: 1, perfect: true), 0)
            _ = b.ride(map, to: 2900)
            post(.rideEnded(b.result(map, finished: map == "summit" || map == "harbor", first: map == "summit", best: map == "timber")), 6)
        }
        // a ride with every event, on the map with everything in memory
        b.director.prepare(map: "stormridge")
        post(.launched(power: 1, perfect: false), 5)
        for kind in m.platforms.keys { b.frame("stormridge", t: 1, d: 1, platform: kind) }
        for kind in m.surfaces.keys { b.frame("stormridge", t: 1, d: 1, surface: kind) }
        post(.magnet(on: true))
        post(.rocket(on: true))
        b.frame("stormridge", t: 1.1, d: 1, air: true)
        for i in 0..<4 { post(.flake(index: i)) }
        for _ in 0..<30 { post(.coin, 0.1) }
        for e: GameEvent in [.gem, .ring, .flip, .glideLow, .glideEmpty, .wipeout, .trapFell(id: "t"), .rescued(id: "t", paid: false),
                             .wheel(caught: true), .wheel(caught: false)] { post(e, 5) }
        for e: GameEvent in [.takeoff(airTime: 0.5, kicker: true), .takeoff(airTime: 0.5, kicker: false), .flipStarted, .boost(crystal: true), .boost(crystal: false),
                             .hit(id: "rock001"), .hit(id: "snowman001"), .glideRefilled, .landed(airTime: 1, hard: true, onTarget: false, platform: nil),
                             .landed(airTime: 1, hard: false, onTarget: true, platform: nil)] { often(e) }
        for _ in 0..<40 { post(.takeoff(airTime: 2, kicker: true), 13); post(.target(coins: 5), 13) }
        for p in m.platformLandings.keys { often(.landed(airTime: 1, hard: false, onTarget: false, platform: p)) }
        for k in m.hazards.keys {
            often(.hazardWarning(kind: k, x: 1))
            often(.hazardPassed(kind: k, x: -1, lastOfSeries: false))
            often(.hazardPassed(kind: k, x: 1, lastOfSeries: true))
        }
        var t = 2.0
        for i in 0..<60 { t += 0.8; b.log.time += 0.8; b.frame("stormridge", t: t, d: 2, x: i % 2 == 0 ? 0 : 1) }

        // home_lift: menus play only the quiet layer. notify: iOS plays notify.caf. pip_pop: the document gives it no moment.
        XCTAssertEqual(Set(b.library.infos.keys).subtracting(b.log.filesEver).sorted(), ["home_lift", "notify", "pip_pop"])
        XCTAssertEqual(b.log.filesEver.subtracting(b.library.infos.keys), [])
    }
}
