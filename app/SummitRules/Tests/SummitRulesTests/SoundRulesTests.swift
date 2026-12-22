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
        // six strikes, 1.2 s apart. The warning event comes 2 s before Pip, so two are always on their way.
        var t = 0.0
        for n in 0..<(60 * 10) {
            t += 1.0 / 60
            b.log.time += 1.0 / 60
            b.director.tick(dt: 1.0 / 60)
            b.frame("stormridge", t: t, d: t)
            for i in 0..<6 {
                if n == i * 72 { b.director.handle(.hazardWarning(kind: "lightning", x: Double(i))) }
                if n == i * 72 + 120 { b.director.handle(.hazardPassed(kind: "lightning", x: Double(i), lastOfSeries: i == 5)) }
            }
        }
        XCTAssertEqual(b.ids().filter { $0 == "lightning_warn" }.count, 6)
        XCTAssertEqual(b.ids().filter { b.library.family($0) == "thunder_short" }.count, 5)
        XCTAssertEqual(b.ids().last, "thunder_1")
        b.director.handle(.hazardWarning(kind: "train", x: 1))
        XCTAssertEqual(b.log.haptics.last, .hit, "the oncoming train buzzes; its horn comes by distance")
    }

    // MARK: levels 6-8

    /// The recorded rides of the real rules (SummitRules/Tests/…/vectors).
    private struct Recording: Decodable {
        struct Row: Decodable {
            var before: RideBody, after: RideBody
            init(from decoder: Decoder) throws {
                var c = try decoder.unkeyedContainer()
                func body(_ known: Double?) throws -> RideBody {
                    let t = try c.decode(Double.self), d = try c.decode(Double.self), x = try c.decode(Double.self), y = try c.decode(Double.self)
                    let v = try c.decode(Double.self), air = try c.decode(Double.self) == 1
                    let on: String? = try c.decodeNil() ? nil : try c.decode(String.self)
                    let maxX: Double
                    if let known { maxX = known } else { maxX = try c.decode(Double.self) }
                    return RideBody(time: t, d: d, x: x, y: y, speed: v, inAir: air, platform: on, maxX: maxX)
                }
                before = try body(nil)
                _ = try c.decode(Double.self)
                after = try body(before.maxX)
            }
        }
        let launchSpeed: Double, rows: [Row]
    }
    private func vector<T: Decodable>(_ name: String, as type: T.Type) throws -> T {
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let file = [here.appendingPathComponent("vectors"), here.deletingLastPathComponent().appendingPathComponent("SummitRules/Tests/SummitRulesTests/vectors")]
            .map { $0.appendingPathComponent(name + ".json") }.first { FileManager.default.fileExists(atPath: $0.path) }
        guard let file else { throw XCTSkip("\(name).json is not on this machine") }
        return try JSONDecoder().decode(type, from: Data(contentsOf: file))
    }

    /// One full recorded ride per map with the real hazard clocks: every hazard and every place sounds when the player sees it
    /// happen, none is missing and none comes twice.
    @MainActor func testHardMapsPlayEveryHazardOnceAndInTime() async throws {
        for map in ["clockwork", "boiling", "stormridge"] {
            let r = try vector("ride-\(map)-hits", as: Recording.self), course = try vector("course-\(map)", as: HardCourse.self)
            let spots = try vector("course-\(map)", as: HazardList.self).spots
            let b = try Bench(), rules = b.library.map, world = try XCTUnwrap(rules.maps[map])
            b.director.hazardSpots = { _ in spots }
            b.director.prepare(map: map)
            b.director.handle(.screen("ride"))
            b.director.handle(.launched(power: 1, perfect: false))
            var ride = HardRide(course: course, launchSpeed: r.launchSpeed), watch = HazardWatch(spots)
            var expected: [(time: Double, name: String, slack: Double)] = [], waiting = world.spots
            for row in r.rows {
                var body = row.before
                let a = row.after
                ride.before(&body, dt: 1.0 / 60)
                _ = ride.after(a, from: row.before.d)
                b.log.time = a.time
                b.director.tick(dt: 1.0 / 60)
                b.frame(map, t: a.time, d: a.d, v: a.speed, air: a.inAir)
                for s in waiting where a.d >= s.d - s.lead * max(8, a.speed) { expected.append((time: a.time, name: s.sound, slack: 0.02)) }
                waiting.removeAll { a.d >= $0.d - $0.lead * max(8, a.speed) }
                for n in watch.step(clock: ride.clock, from: row.before.d, d: a.d, time: a.time) {
                    switch n {
                    case .warning(_, let kind, let x): b.director.handle(.hazardWarning(kind: kind, x: x))
                    case .passed(let id, let kind, let x, let lastOne):
                        b.director.handle(.hazardPassed(kind: kind, x: x, lastOfSeries: lastOne))
                        // two side by side at the end are both the last
                        let at = try XCTUnwrap(spots.first { $0.id == id }).d
                        let last = !spots.contains { $0.name == kind && $0.d > at && $0.d - at < 4 * max(8, a.speed) }
                        guard let h = rules.hazards[kind] else { continue }
                        // the locked clock of the drawing says when it really happened
                        let hit = a.time - (ride.clock.phase(id, period: 1, time: a.time) ?? 0) - (HazardPlan.seen[kind] ?? 0)
                        if let w = h.warn { expected.append((time: hit - (h.warnLead ?? 0), name: w, slack: 0.12)) }
                        if let p = last ? h.last ?? h.pass : h.pass { expected.append((time: hit - (h.passLead ?? 0), name: p, slack: 0.12)) }
                    }
                }
            }
            XCTAssertTrue(waiting.isEmpty, map)
            expected.sort { $0.time < $1.time }
            var heard = b.log.starts.filter { s in !["pip_", "carve", "sling_"].contains { s.id.hasPrefix($0) } }
            var last: [String: Double] = [:], count = 0
            for e in expected {
                let ids = b.library.members(e.name), family = b.library.family(ids[0])
                if let l = last[family], e.time - l < rules.rules.sameSetGap { continue }        // two doors or bolts side by side: one sound
                last[family] = e.time
                count += 1
                let i = heard.firstIndex { ids.contains($0.id) && abs($0.time - e.time) <= e.slack }
                XCTAssertNotNil(i, "\(map): \(e.name) at \(e.time) s, heard: \(heard.filter { abs($0.time - e.time) < 2 })")
                if let i { heard.remove(at: i) }
            }
            XCTAssertTrue(heard.isEmpty, "\(map): twice, or not in the list: \(heard)")
            XCTAssertEqual(b.log.starts.filter { $0.id == "thunder_1" }.count, map == "stormridge" ? 1 : 0)
            XCTAssertEqual(b.log.notLoaded, [], map)
            print("\(map): \(count) sounds of places and hazards, each once and in time")
        }
    }

    /// Everything the course files need is in the lists: hazards, platforms, surfaces, the files in memory.
    @MainActor func testHardMapsAreCoveredByTheLists() async throws {
        let l = try SoundLibrary(folder: Self.folder)
        for map in ["clockwork", "boiling", "stormridge"] {
            let loaded = Set(l.alwaysLoaded + l.rideSounds(map)), world = try XCTUnwrap(l.map.maps[map])
            var names = world.spots.map(\.sound) + world.loops.map(\.loop)
            for s in try vector("course-\(map)", as: HazardList.self).spots where s.name != "geyser" {
                let h = try XCTUnwrap(l.map.hazards[s.name], "\(map): \(s.name)")
                names += [h.pass, h.last, h.warn].compactMap { $0 }
            }
            for n in names { for id in l.members(n) { XCTAssertTrue(loaded.contains(id), "\(map): \(id)") } }
        }
    }

    @MainActor func testHazardsFollowTheRideNotTheClock() async throws {
        let b = try Bench()
        var t = 0.0
        func ride(_ seconds: Double) {
            for _ in 0..<Int((seconds * 60).rounded()) { t += 1.0 / 60; b.wait(1.0 / 60); b.frame("clockwork", t: t, d: t) }
        }
        ride(1)
        b.director.handle(.hazardWarning(kind: "door", x: 2))
        ride(0.5)
        b.wait(5)                                            // Pause
        XCTAssertEqual(b.ids(), [])
        ride(0.25)
        XCTAssertEqual(b.ids(), ["door_rattle"])             // 0.84 s before it shuts, which is 0.45 s before Pip
        ride(0.75)
        XCTAssertEqual(b.ids().filter { $0.hasPrefix("door_slam") }.count, 0)
        ride(0.1)
        XCTAssertEqual(b.ids().filter { $0.hasPrefix("door_slam") }.count, 1)
        b.director.handle(.hazardPassed(kind: "door", x: 2, lastOfSeries: true))
        ride(1)
        XCTAssertEqual(b.log.starts.count, 2, "not twice")

        b.director.handle(.hazardWarning(kind: "pendulum", x: 0))
        ride(1)
        b.director.handle(.hazardPassed(kind: "pendulum", x: 0, lastOfSeries: true))
        XCTAssertEqual(b.log.starts.count, 3, "Pip was faster: it comes now")
        ride(2)
        XCTAssertEqual(b.log.starts.count, 3)

        // a fall: what was planned is forgotten, the hazards behind the rescue point come with new events
        b.director.handle(.hazardWarning(kind: "door", x: 2))
        b.director.handle(.trapFell(id: "t"))
        b.wait(1.7)
        b.director.handle(.rescued(id: "t", paid: false))
        ride(3)
        XCTAssertEqual(b.ids(from: 3), ["trap_fall", "pip_gasp", "rescue"])
    }

    @MainActor func testBigMoments() async throws {
        let b = try Bench()
        b.director.prepare(map: "clockwork")
        b.director.handle(.launched(power: 1, perfect: false))
        _ = b.ride("clockwork", to: 1770, v: 24)
        XCTAssertGreaterThan(b.log.levels.lift, 0.5)
        b.director.handle(.bigMoment("clockFace"))
        for _ in 0..<30 { b.log.time += 1.0 / 60; b.director.tick(dt: 1.0 / 60) }
        XCTAssertEqual(b.log.levels.lift, 0, accuracy: 0.001, "the upper layer holds its breath")
        XCTAssertGreaterThan(b.log.levels.base, 0.5, "the beat goes on")

        // the volcano: by distance, or with the event after a fall into the crater; never twice
        for falls in [false, true] {
            let v = try Bench()
            v.director.handle(.launched(power: 1, perfect: false))
            _ = v.ride("boiling", to: 2100)
            if falls { v.director.handle(.trapFell(id: "trap7")); v.wait(2) }
            v.director.handle(.bigMoment("eruption"))
            XCTAssertEqual(v.ids().filter { $0 == "volcano" }.count, falls ? 2 : 1)
        }
        let s = try Bench()
        s.director.handle(.launched(power: 1, perfect: false))
        _ = s.ride("stormridge", to: 2260)
        XCTAssertEqual(s.log.ambienceNow, "amb_storm_above")
        XCTAssertNil(s.log.loopsNow["gust_loop"], "no storm above the clouds")
        s.director.handle(.bigMoment("sunshine"))
        XCTAssertEqual(s.log.jumps, [70.6])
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
        var t = 2.0
        for k in m.hazards.keys {
            often(.hazardPassed(kind: k, x: -1, lastOfSeries: false))
            often(.hazardPassed(kind: k, x: 1, lastOfSeries: true))
            post(.hazardWarning(kind: k, x: 1), 0)
            for _ in 0..<150 { t += 1.0 / 60; b.wait(1.0 / 60); b.frame("stormridge", t: t, d: 2) }
        }
        for i in 0..<60 { t += 0.8; b.log.time += 0.8; b.frame("stormridge", t: t, d: 2, x: i % 2 == 0 ? 0 : 1) }

        // home_lift: menus play only the quiet layer. notify: iOS plays notify.caf. pip_pop: the document gives it no moment.
        XCTAssertEqual(Set(b.library.infos.keys).subtracting(b.log.filesEver).sorted(), ["home_lift", "notify", "pip_pop"])
        XCTAssertEqual(b.log.filesEver.subtracting(b.library.infos.keys), [])
    }
}
