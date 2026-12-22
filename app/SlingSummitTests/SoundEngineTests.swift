// SoundEngineTests.swift
// Sling Summit — the real AVAudioEngine graph without a speaker: every file opens, twenty sounds, a loop and both music
// layers together stay under full scale, and loops and streamed music have no gap where they start again.

import AVFoundation
import XCTest
@testable import SlingSummit

@MainActor final class SoundEngineTests: XCTestCase {
    private func make() throws -> (engine: SoundEngine, library: SoundLibrary, folder: URL) {
        let folder = try XCTUnwrap(Bundle.main.url(forResource: "Sounds", withExtension: nil))
        let library = try SoundLibrary(folder: folder)
        let engine = SoundEngine(library: library, folder: folder, offline: true)
        engine.musicLevels(base: 1, lift: 1)
        return (engine, library, folder)
    }

    func testEveryFileOpens() throws {
        let folder = try make().folder, library = try make().library
        for (id, info) in library.infos {
            let url = folder.appendingPathComponent(try XCTUnwrap(library.file(id)))
            let file = try AVAudioFile(forReading: url)
            XCTAssertEqual(file.processingFormat.sampleRate, SoundFiles.rate, id)
            guard info.kind != "one" else { continue }
            let loop = try XCTUnwrap(SoundFiles.loopInfo(url), id)
            XCTAssertLessThanOrEqual(AVAudioFramePosition(loop.loopStart + loop.loopFrames), file.length, id)
        }
        XCTAssertNil(SoundFiles.decode(folder.appendingPathComponent("ui/not there.wav")), "a missing file is no crash")
    }

    /// The first-day test of the card: one loop, music with both layers, twenty sounds at once. The limiter holds.
    func testTwentySoundsLoopAndMusic() async throws {
        let (engine, _, _) = try make()
        let loud = ["sling_release_1", "sling_release_2", "sling_summit", "land_hard_1", "land_hard_2", "land_hard_3", "hit_1", "hit_2", "hit_3", "boost_1",
                    "boost_2", "win", "win_first", "volcano", "thunder_1", "geyser_big", "iris_open", "express_horn", "express_pass", "clock_strike"]
        engine.load(loud + ["ride_snow"])
        engine.music("summit", lift: true, fadeOut: 0.5)
        engine.ambience("amb_summit", fadeOut: 1, fadeIn: 1)
        _ = try await engine.render(2) { _ in engine.loop("ride_snow", volume: 1, rate: 1) }
        for id in loud { XCTAssertGreaterThan(engine.start(id, gain: 0, pan: 0), 0, id) }
        let peaks = try await engine.render(4) { _ in engine.loop("ride_snow", volume: 1, rate: 1) }
        let top = peaks.max() ?? 0
        XCTAssertGreaterThan(top, 0.3, "something plays")
        XCTAssertLessThan(top, 1, "never over full scale")
        XCTAssertEqual(engine.start("no such sound", gain: 0, pan: 0), 0)
    }

    /// ride_snow is 6 s long: two loop points in 14 s. A gap would be a block of silence.
    func testShortLoopHasNoGap() async throws {
        let (engine, _, _) = try make()
        engine.load(["ride_snow"])
        let peaks = try await engine.render(14) { _ in engine.loop("ride_snow", volume: 1, rate: 1) }
        let steady = peaks.dropFirst(60)
        let average = steady.reduce(0, +) / Float(steady.count)
        XCTAssertGreaterThan(average, 0.005)
        XCTAssertGreaterThan(steady.min() ?? 0, average * 0.15)
    }

    /// amb_storm (36 s) is streamed in pieces of 2 s: no gap between the pieces nor at the loop point.
    func testStreamHasNoGap() async throws {
        let (engine, _, _) = try make()
        engine.ambience("amb_storm", fadeOut: 0.1, fadeIn: 0.1)
        let peaks = try await engine.render(40)
        let steady = peaks.dropFirst(60)
        let average = steady.reduce(0, +) / Float(steady.count)
        XCTAssertGreaterThan(average, 0.005)
        XCTAssertGreaterThan(steady.min() ?? 0, average * 0.1)
        engine.ambience(nil, fadeOut: 0.2, fadeIn: 0)
        let after = try await engine.render(1)
        XCTAssertLessThan(after.last ?? 1, 0.001, "faded out")
    }

    /// The reader gives the loop, piece by piece, and starts again at its first sample. After a jump the AAC decoder
    /// differs a little (up to 0.004) from decoding straight through; a wrong position would differ far more.
    func testReaderGoesRound() throws {
        let folder = try make().folder
        let url = folder.appendingPathComponent("ride/ride_ice.m4a")                 // 7 s
        let whole = try XCTUnwrap(SoundFiles.decode(url)), reader = try XCTUnwrap(LoopReader(urls: [url], at: 0))
        let a = try XCTUnwrap(whole.pcm.floatChannelData)
        var pos = 0, pieces = 0
        while pieces < 5 {                                                           // 2 + 2 + 2 + 1 s, then the start again
            let b = try XCTUnwrap(reader.next(SoundFiles.piece)?.first).pcm, x = try XCTUnwrap(b.floatChannelData)
            for i in stride(from: 0, to: Int(b.frameLength), by: 97) { XCTAssertEqual(x[0][i], a[0][pos + i], accuracy: 0.01) }
            pos = (pos + Int(b.frameLength)) % Int(whole.pcm.frameLength)
            pieces += 1
        }
        XCTAssertEqual(pos, Int(SoundFiles.piece))
        XCTAssertEqual(whole.seconds, 7, accuracy: 0.001)
    }

    /// A video or a phone call: silence, and afterwards the music goes on.
    func testHoldAndGoOn() async throws {
        let (engine, _, _) = try make()
        engine.ambience("amb_storm", fadeOut: 0.1, fadeIn: 0.1)
        _ = try await engine.render(2)
        engine.hold(.video, true)
        let quiet = try await engine.render(1)
        XCTAssertEqual(quiet.last ?? 1, 0)
        engine.hold(.video, false)
        let again = try await engine.render(2)
        XCTAssertGreaterThan(again.last ?? 0, 0.001)
    }

    /// The reward sound comes right after `videoEnded`, before the engine runs again: it is played, not lost.
    /// A video that fails at once (started and ended in the same moment) leaves everything playing.
    func testRewardSoundAfterVideo() async throws {
        let (engine, _, _) = try make()
        engine.load(["double"])
        _ = try await engine.render(1.5)
        engine.hold(.video, true)
        let quiet = try await engine.render(1)
        XCTAssertEqual(quiet.last ?? 1, 0)
        engine.hold(.video, false)
        XCTAssertGreaterThan(engine.start("double", gain: 0, pan: 0), 0)
        let reward = try await engine.render(1)
        XCTAssertGreaterThan(reward.max() ?? 0, 0.01)
        engine.hold(.video, true)
        engine.hold(.video, false)
        engine.ambience("amb_storm", fadeOut: 0.1, fadeIn: 0.1)
        let after = try await engine.render(1)
        XCTAssertGreaterThan(after.last ?? 0, 0.001)
    }
}
