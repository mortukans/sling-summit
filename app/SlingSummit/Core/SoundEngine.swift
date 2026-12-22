// SoundEngine.swift
// Sling Summit — plays files with AVAudioEngine. It knows nothing about the game: SoundDirector (SoundRules.swift) decides.
//
// The graph is built once, all players are pooled:
//   20 voices (short sounds) ┐
//   14 loops + varispeed     ┴ effects ┐
//   3 beds (streamed)        ─ ambience ┼ main mixer ─ peak limiter ─ out (−1 dB) ─ speaker
//   2 decks × base + lift    ─ music    ┘
// Short sounds and loops are decoded into memory while the map loads. Music and ambience are read from the file a few
// seconds ahead: decoded they would need 60 to 80 MB per track.
// Owner: agent 8 (docs/OWNERS.md)

import AVFoundation
import AudioToolbox
import Combine
import QuartzCore
import UIKit

// MARK: - Files

/// A decoded sound. Never changed after loading, so it may cross threads.
struct SoundBuffer: @unchecked Sendable {
    let pcm: AVAudioPCMBuffer
    var seconds: Double { Double(pcm.frameLength) / SoundFiles.rate }
}

enum SoundFiles {
    static let rate = 44_100.0
    static let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
    /// One piece of streamed music or ambience: 2 s.
    static let piece: AVAudioFrameCount = 88_200

    static func loopInfo(_ url: URL) -> LoopInfo? {
        guard let d = try? Data(contentsOf: url.deletingPathExtension().appendingPathExtension("json")) else { return nil }
        return try? JSONDecoder().decode(LoopInfo.self, from: d)
    }

    /// Reads `count` frames from the current position as stereo. What the file can't give stays silent, so two layers keep step.
    static func read(_ file: AVAudioFile, _ count: AVAudioFrameCount) -> AVAudioPCMBuffer? {
        guard count > 0, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count), let dst = out.floatChannelData else { return nil }
        out.frameLength = count
        var done: AVAudioFrameCount = 0
        while done < count {
            guard let part = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: count - done),
                  (try? file.read(into: part, frameCount: count - done)) != nil,
                  part.frameLength > 0, let src = part.floatChannelData else { break }
            let channels = Int(part.format.channelCount)
            for c in 0..<2 {
                (dst[c] + Int(done)).update(from: src[min(c, channels - 1)], count: Int(part.frameLength))
            }
            done += part.frameLength
        }
        guard done > 0 else { return nil }
        if done < count { for c in 0..<2 { (dst[c] + Int(done)).update(repeating: 0, count: Int(count - done)) } }
        return out
    }

    /// A whole .wav, or exactly the loop inside an .m4a.
    static func decode(_ url: URL) -> SoundBuffer? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        var count = AVAudioFrameCount(file.length)
        if url.pathExtension == "m4a" {
            guard let i = loopInfo(url), i.loopFrames > 0, AVAudioFramePosition(i.loopStart + i.loopFrames) <= file.length else { return nil }
            file.framePosition = AVAudioFramePosition(i.loopStart)
            count = AVAudioFrameCount(i.loopFrames)
        }
        return read(file, count).map { SoundBuffer(pcm: $0) }
    }
}

/// Reads the exact loop of one or two files (music: base + lift, always together) piece by piece, round and round.
/// Used by one background task at a time.
final class LoopReader: @unchecked Sendable {
    let seconds: Double, bpm: Double?
    private let files: [AVAudioFile], start: AVAudioFramePosition, frames: AVAudioFramePosition
    private var pos: AVAudioFramePosition, seek = true

    init?(urls: [URL], at second: Double) {
        guard let first = urls.first, let info = SoundFiles.loopInfo(first), info.loopFrames > 0 else { return nil }
        let open = urls.compactMap { try? AVAudioFile(forReading: $0) }
        guard open.count == urls.count else { return nil }
        files = open
        start = AVAudioFramePosition(info.loopStart)
        frames = AVAudioFramePosition(info.loopFrames)
        pos = AVAudioFramePosition(max(0, second) * SoundFiles.rate) % AVAudioFramePosition(info.loopFrames)
        seconds = Double(info.loopFrames) / SoundFiles.rate
        bpm = info.bpm
    }

    /// One buffer per file, all of the same length. A piece ends at the loop point; the next one starts at the loop start.
    func next(_ count: AVAudioFrameCount) -> [SoundBuffer]? {
        let n = min(AVAudioFramePosition(count), frames - pos)
        var out: [SoundBuffer] = []
        for f in files {
            if seek { f.framePosition = start + pos }
            guard let b = SoundFiles.read(f, AVAudioFrameCount(n)) else { return nil }
            out.append(SoundBuffer(pcm: b))
        }
        pos += n
        seek = pos >= frames
        if seek { pos = 0 }
        return out
    }
}

// MARK: - The graph

@MainActor private final class Voice {
    let player = AVAudioPlayerNode()
    var endsAt = 0.0
}

@MainActor private final class LoopChannel {
    let player = AVAudioPlayerNode(), speed = AVAudioUnitVarispeed()
    var name = "", target: Float = 0, level: Float = 0
}

/// A bed (one file) or a music deck (base + lift), streamed.
@MainActor private final class StreamChannel {
    let players: [AVAudioPlayerNode]
    var name = "", urls: [URL] = []
    var target: Float = 0, level: Float = 0, fade = 1.0          // fade: seconds from 0 to 1
    var reader: LoopReader?, busy = false, token = 0
    var from = 0.0, position = 0.0, startedAt = 0.0              // seconds in the loop, host seconds
    var waits = false                                            // ready, starts on a beat as soon as the music runs
    var scheduled = 0.0                                          // seconds handed to the players since the start
    init(files: Int) { players = (0..<files).map { _ in AVAudioPlayerNode() } }
}

@MainActor private final class AudioGraph {
    let engine = AVAudioEngine()
    let music = AVAudioMixerNode(), ambience = AVAudioMixerNode(), effects = AVAudioMixerNode(), out = AVAudioMixerNode()
    let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
        componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
    let voices: [Voice], loops: [LoopChannel], beds: [StreamChannel], decks: [StreamChannel]
    var streams: [StreamChannel] { beds + decks }
    private var connected: AVAudioFormat?

    init(offline: Bool) {
        voices = (0..<20).map { _ in Voice() }
        loops = (0..<14).map { _ in LoopChannel() }
        beds = (0..<3).map { _ in StreamChannel(files: 1) }
        decks = (0..<2).map { _ in StreamChannel(files: 2) }
        if offline {
            do { try engine.enableManualRenderingMode(.offline, format: SoundFiles.format, maximumFrameCount: 4096) }
            catch { NSLog("Sound: no offline rendering, %@", error.localizedDescription) }
        }
        let format = SoundFiles.format
        for n in [music, ambience, effects, out] { engine.attach(n) }
        engine.attach(limiter)
        for v in voices { engine.attach(v.player); engine.connect(v.player, to: effects, format: format) }
        for l in loops {
            engine.attach(l.player)
            engine.attach(l.speed)
            engine.connect(l.player, to: l.speed, format: format)
            engine.connect(l.speed, to: effects, format: format)
        }
        for b in beds { for p in b.players { engine.attach(p); engine.connect(p, to: ambience, format: format) } }
        for d in decks { for p in d.players { engine.attach(p); engine.connect(p, to: music, format: format) } }
        for m in [effects, ambience, music] { engine.connect(m, to: engine.mainMixerNode, format: format) }
        connectOutput()
    }

    /// The end of the chain runs at the rate of the speaker or headphones, which can change; the main mixer converts.
    func connectOutput() {
        let hardware = engine.outputNode.outputFormat(forBus: 0).sampleRate
        guard let f = AVAudioFormat(standardFormatWithSampleRate: hardware > 0 ? hardware : SoundFiles.rate, channels: 2), f != connected else { return }
        engine.connect(engine.mainMixerNode, to: limiter, fromBus: 0, toBus: 0, format: f)
        engine.connect(limiter, to: out, fromBus: 0, toBus: 0, format: f)
        engine.connect(out, to: engine.outputNode, fromBus: 0, toBus: 0, format: f)
        connected = f
    }
}

// MARK: - The engine

@MainActor final class SoundEngine: SoundPlayer {
    /// Called every tick after the engine's own work.
    var onTick: ((Double) -> Void)?
    /// iOS threw the audio system away and we built a new one: music and ambience must be asked for again.
    var onReset: (() -> Void)?
    /// Another app plays music (true) or stopped (false).
    var onOtherAudio: ((Bool) -> Void)?
    let haptics = HapticPlayer()

    private let library: SoundLibrary, folder: URL, offline: Bool
    private var graph: AudioGraph
    private var buffers: [String: SoundBuffer] = [:], loading = Set<String>(), wanted = Set<String>()
    private var waiting: [String: (gain: Float, pan: Float, time: Double)] = [:]
    private var holds = Set<SoundHold>(), sessionReady = false, sessionTask = 0, nextTry = 0.0, failed = false, latency = 0.0
    private var master: Float = 1, base: Float = 1, lift: Float = 0
    private var link: CADisplayLink?, lastTick = 0.0, offlineTime = 0.0
    private var watching = Set<AnyCancellable>()

    /// Seconds of music and ambience that are always ready ahead of the player.
    private static let ahead = 6.0

    init(library: SoundLibrary, folder: URL, offline: Bool = false) {
        self.library = library
        self.folder = folder
        self.offline = offline
        graph = AudioGraph(offline: offline)
    }

    var now: Double { offline ? offlineTime : CACurrentMediaTime() }
    private var running: Bool { graph.engine.isRunning }

    // MARK: Start, stop, trouble

    func begin() {
        watch()
        let proxy = TickProxy { [weak self] in self?.frame() }
        let l = CADisplayLink(target: proxy, selector: #selector(TickProxy.tick))
        l.add(to: .main, forMode: .common)
        link = l
        openSession(first: true)
    }

    /// The silent switch is respected and the player's own music goes on. Can take a moment, so not on the main thread.
    private func openSession(first: Bool = false) {
        sessionReady = false
        sessionTask += 1
        let task = sessionTask
        Task.detached(priority: .userInitiated) { [weak self] in
            let s = AVAudioSession.sharedInstance()
            do {
                try s.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
                try s.setActive(true)
            } catch { NSLog("Sound: audio session, %@", error.localizedDescription) }
            let other = s.isOtherAudioPlaying
            await self?.sessionOpened(task, otherAudio: other)
        }
    }
    private func sessionOpened(_ task: Int, otherAudio: Bool) {
        guard task == sessionTask else { return }
        sessionReady = true
        nextTry = 0
        onOtherAudio?(otherAudio)
        startIfAllowed()
    }

    private func startIfAllowed() {
        guard holds.isEmpty, sessionReady || offline, !running, now >= nextTry else { return }
        nextTry = now + 1                                        // if it fails, once a second
        graph.connectOutput()
        graph.engine.prepare()
        do { try graph.engine.start() } catch {
            if !failed { NSLog("Sound: engine, %@", error.localizedDescription) }
            failed = true
            return
        }
        guard running else { return }
        failed = false
        latency = offline ? 0 : AVAudioSession.sharedInstance().outputLatency
        // Players forget everything when the engine stops: start all of them again, music where it was.
        for v in graph.voices { v.player.stop(); v.endsAt = 0; v.player.play() }
        for l in graph.loops where !l.name.isEmpty { startLoop(l) }
        for s in graph.streams where !s.name.isEmpty { open(s, at: s.position) }
        for (id, w) in waiting where buffers[id] != nil {
            waiting[id] = nil
            if now - w.time < 1 { _ = start(id, gain: w.gain, pan: w.pan) }
        }
    }

    func hold(_ reason: SoundHold, _ on: Bool) {
        if on {
            guard holds.insert(reason).inserted else { return }
            if reason != .video && reason != .switchedOff { stop() }                      // those two fade out in tick()
        } else {
            guard holds.remove(reason) != nil, holds.isEmpty else { return }
            // a video ad may have changed the session
            if offline { startIfAllowed() } else if !running || reason == .video { openSession() }
        }
    }
    private func stop() {
        for s in graph.streams { s.token += 1; s.busy = false; s.reader = nil }
        graph.engine.stop()
        master = 0
    }

    private func watch() {
        func on(_ name: Notification.Name, _ act: @escaping (Notification) -> Void) {
            NotificationCenter.default.publisher(for: name).receive(on: DispatchQueue.main).sink(receiveValue: act).store(in: &watching)
        }
        on(AVAudioSession.interruptionNotification) { [weak self] n in                    // phone call, Siri, alarm
            let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            self?.hold(.interruption, raw == AVAudioSession.InterruptionType.began.rawValue)
        }
        on(.AVAudioEngineConfigurationChange) { [weak self] _ in                          // headphones in or out: it has stopped itself
            self?.nextTry = 0
        }
        on(AVAudioSession.routeChangeNotification) { [weak self] _ in self?.nextTry = 0 }
        on(AVAudioSession.mediaServicesWereResetNotification) { [weak self] _ in self?.rebuild() }
        on(AVAudioSession.silenceSecondaryAudioHintNotification) { [weak self] n in       // own music started or stopped
            let raw = n.userInfo?[AVAudioSessionSilenceSecondaryAudioHintTypeKey] as? UInt
            self?.onOtherAudio?(raw == AVAudioSession.SilenceSecondaryAudioHintType.begin.rawValue)
        }
        on(UIApplication.didEnterBackgroundNotification) { [weak self] _ in self?.hold(.background, true) }
        on(UIApplication.didBecomeActiveNotification) { [weak self] _ in
            self?.hold(.interruption, false)                                              // iOS doesn't always send the end of one
            self?.hold(.background, false)
        }
    }

    /// After a media services reset every audio object is dead. The decoded sounds are plain memory and stay.
    private func rebuild() {
        stop()
        graph = AudioGraph(offline: offline)
        onReset?()
        openSession()
    }

    // MARK: Every tick

    private func frame() {
        let t = now, dt = min(0.1, max(0, t - lastTick))
        lastTick = t
        tick(dt)
        onTick?(dt)
    }

    func tick(_ dt: Double) {
        if holds.isEmpty { startIfAllowed() }
        // everything together: out before a video or when both switches are off, in again after it
        let want: Float = holds.isEmpty ? 1 : 0
        master = want > master ? min(1, master + Float(dt / 0.4)) : max(want, master - Float(dt / 0.25))
        graph.out.outputVolume = master * decibels(library.map.rules.masterLimiterDb)
        if !holds.isEmpty, master == 0, running { stop() }
        guard running else { return }

        for l in graph.loops where !l.name.isEmpty {
            l.level += (l.target - l.level) * Float(min(1, 14 * dt))
            if l.target == 0, l.level < 0.002 { end(l) } else { l.player.volume = l.level }
        }
        for s in graph.streams where !s.name.isEmpty {
            let step = Float(dt / max(0.01, s.fade))
            s.level = s.target > s.level ? min(s.target, s.level + step) : max(s.target, s.level - step)
            if s.target == 0, s.level == 0 { end(s); continue }
            if s.waits, !musicOpens { s.waits = false; run(s) }
            feed(s)
        }
        for b in graph.beds { for p in b.players { p.volume = b.level } }
        for d in graph.decks {
            d.players[0].volume = d.level * base
            d.players[1].volume = d.level * lift
        }
    }

    // MARK: Short sounds

    func start(_ id: String, gain: Float, pan: Float) -> Double {
        guard let b = buffers[id] else {
            // not in memory yet: load it and play it if that was quick enough
            waiting[id] = (gain: gain, pan: pan, time: now)
            wanted.insert(id)
            fetch([id])
            return 0
        }
        guard holds.isEmpty else { return 0 }
        guard running else {
            // the engine is just coming back, for example the reward sound right after a video: play it then
            waiting[id] = (gain: gain, pan: pan, time: now)
            return b.seconds
        }
        guard let v = graph.voices.min(by: { $0.endsAt < $1.endsAt }) else { return 0 }
        v.endsAt = now + b.seconds + 0.05                        // the voice that is free, or the first that will be
        v.player.volume = decibels(gain)
        v.player.pan = pan
        v.player.scheduleBuffer(b.pcm, at: nil, options: .interrupts)
        if !v.player.isPlaying { v.player.play() }
        return b.seconds
    }

    // MARK: Loading

    func load(_ ids: [String]) {
        wanted = Set(ids)
        buffers = buffers.filter { wanted.contains($0.key) }     // a loop that still fades out keeps its own reference
        fetch(ids)
    }
    private func fetch(_ ids: [String]) {
        let missing: [(String, URL)] = ids.compactMap { id in
            guard buffers[id] == nil, !loading.contains(id), let u = url(id) else { return nil }
            return (id, u)
        }
        guard !missing.isEmpty else { return }
        loading.formUnion(missing.map(\.0))
        Task.detached(priority: .userInitiated) { [weak self] in
            for (id, url) in missing { await self?.loaded(id, SoundFiles.decode(url)) }
        }
    }
    private func loaded(_ id: String, _ b: SoundBuffer?) {
        loading.remove(id)
        guard let b else { NSLog("Sound: can't read %@", id); waiting[id] = nil; return }
        guard wanted.contains(id) else { return }                // another map was opened meanwhile
        buffers[id] = b
        if let w = waiting.removeValue(forKey: id), now - w.time < 0.25 { _ = start(id, gain: w.gain, pan: w.pan) }
    }
    private func url(_ id: String) -> URL? { library.file(id).map { folder.appendingPathComponent($0) } }

    // MARK: Loops

    func loop(_ id: String, volume: Float, rate: Float) {
        if let l = graph.loops.first(where: { $0.name == id }) {
            l.target = min(1, max(0, volume))
            l.speed.rate = min(1.6, max(0.6, rate))
            return
        }
        guard volume > 0.001, running else { return }
        guard buffers[id] != nil else { wanted.insert(id); fetch([id]); return }     // starts as soon as it is there
        guard let l = graph.loops.first(where: { $0.name.isEmpty }) else { return }
        l.name = id
        l.target = min(1, max(0, volume))
        l.level = 0
        l.speed.rate = min(1.6, max(0.6, rate))
        startLoop(l)
    }
    private func startLoop(_ l: LoopChannel) {
        l.player.stop()
        guard running, let b = buffers[l.name] else { l.name = ""; return }
        l.player.volume = l.level
        l.player.scheduleBuffer(b.pcm, at: nil, options: .loops)
        l.player.play(at: SoundDirector.ticking.contains(l.name) ? nextBeat() : nil)
    }
    private func end(_ l: LoopChannel) {
        l.player.stop()
        l.name = ""
        l.target = 0
        l.level = 0
    }
    func stopLoop(_ id: String) {
        // a few milliseconds of fade, or it clicks
        if let l = graph.loops.first(where: { $0.name == id }) { l.target = 0; l.level *= 0.3 }
    }

    // MARK: Music and ambience

    func ambience(_ id: String?, fadeOut: Double, fadeIn: Double) {
        change(graph.beds, to: id, files: id.map { [$0] } ?? [], fadeOut: fadeOut, fadeIn: fadeIn)
    }
    func music(_ track: String?, lift: Bool, fadeOut: Double) {
        let files = track.map { lift ? ["\($0)_base", "\($0)_lift"] : ["\($0)_base"] } ?? []
        change(graph.decks, to: track, files: files, fadeOut: fadeOut, fadeIn: 0.5)
    }
    func musicLevels(base: Float, lift: Float) {
        self.base = base
        self.lift = lift
    }
    func musicJump(to seconds: Double) {
        guard let old = graph.decks.first(where: { !$0.name.isEmpty && $0.target > 0 }) else { return }
        let name = old.name, urls = old.urls
        old.target = 0
        old.fade = 0.6
        guard let new = graph.decks.first(where: { $0 !== old }) else { return }
        assign(new, name: name, urls: urls, at: seconds, fadeIn: 0.6)
    }

    private func change(_ pool: [StreamChannel], to name: String?, files: [String], fadeOut: Double, fadeIn: Double) {
        let same = pool.first { $0.name == name && $0.target > 0 } ?? pool.first { $0.name == name && !$0.name.isEmpty }
        for s in pool where s !== same && !s.name.isEmpty { s.target = 0; s.fade = fadeOut }
        guard let name else { return }
        if let same {
            if same.target == 0 { same.target = 1; same.fade = fadeIn }
            return
        }
        let urls = files.compactMap { url($0) }
        guard !urls.isEmpty, urls.count == files.count, let s = pool.min(by: { ($0.name.isEmpty ? -1 : $0.level) < ($1.name.isEmpty ? -1 : $1.level) }) else {
            NSLog("Sound: no file for %@", name)
            return
        }
        assign(s, name: name, urls: urls, at: 0, fadeIn: fadeIn)
    }
    private func assign(_ s: StreamChannel, name: String, urls: [URL], at seconds: Double, fadeIn: Double) {
        s.name = name
        s.urls = urls
        s.level = 0
        s.target = 1
        s.fade = fadeIn
        s.position = seconds
        open(s, at: seconds)                                     // while the engine stands still, its start does this
    }
    private func end(_ s: StreamChannel) {
        s.token += 1
        s.players.forEach { $0.stop() }
        s.reader = nil
        s.busy = false
        s.waits = false
        s.name = ""
        s.urls = []
    }

    private func open(_ s: StreamChannel, at seconds: Double) {
        s.token += 1
        s.players.forEach { $0.stop() }
        s.reader = nil
        s.scheduled = 0
        s.startedAt = 0
        s.waits = false
        s.from = seconds
        guard running else { s.busy = false; return }
        s.busy = true
        let token = s.token, urls = s.urls
        Task.detached(priority: .userInitiated) { [weak self] in
            let reader = LoopReader(urls: urls, at: seconds)
            let first = reader?.next(SoundFiles.piece)
            await self?.opened(s, token, reader, first)
        }
    }
    private func opened(_ s: StreamChannel, _ token: Int, _ reader: LoopReader?, _ first: [SoundBuffer]?) {
        guard s.token == token else { return }
        s.busy = false
        guard running, let reader, let first else { return }
        s.reader = reader
        schedule(s, first)
        s.waits = SoundDirector.ticking.contains(s.name) && musicOpens        // tick() starts it then
        if !s.waits { run(s) }
    }
    /// The music has been asked for and starts in a moment.
    private var musicOpens: Bool { !offline && graph.decks.contains { $0.target > 0 && $0.busy && $0.startedAt == 0 } }
    private func run(_ s: StreamChannel) {
        guard running else { return }
        // both layers at exactly the same moment
        let onBeat = SoundDirector.ticking.contains(s.name) ? nextBeat() : nil
        let when = offline ? nil : onBeat ?? AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: hostNow + 0.05))
        s.startedAt = when.map { AVAudioTime.seconds(forHostTime: $0.hostTime) } ?? 0
        for p in s.players.prefix(s.urls.count) { p.play(at: when) }
    }
    private func schedule(_ s: StreamChannel, _ part: [SoundBuffer]) {
        for (p, b) in zip(s.players, part) { p.scheduleBuffer(b.pcm, at: nil, options: []) }
        s.scheduled += part.first?.seconds ?? 0
    }

    /// Keeps the players filled. Reading happens in the background, everything about players here.
    private func feed(_ s: StreamChannel) {
        guard let reader = s.reader else { return }
        var played = 0.0
        if let p = s.players.first, let t = p.lastRenderTime, let pt = p.playerTime(forNodeTime: t), pt.sampleRate > 0 {
            played = max(0, Double(pt.sampleTime) / pt.sampleRate)
            s.position = (s.from + played).truncatingRemainder(dividingBy: reader.seconds)
        }
        guard !s.busy, s.scheduled - played < Self.ahead else { return }
        s.busy = true
        let token = s.token
        Task.detached(priority: .userInitiated) { [weak self] in
            let part = reader.next(SoundFiles.piece)
            await self?.fed(s, token, part)
        }
    }
    private func fed(_ s: StreamChannel, _ token: Int, _ part: [SoundBuffer]?) {
        guard s.token == token else { return }
        s.busy = false
        if let part { schedule(s, part) } else { s.reader = nil }
    }

    private var hostNow: Double { AVAudioTime.seconds(forHostTime: mach_absolute_time()) }
    /// Beats of this track that the player has heard so far, nil while it doesn't play. Headphones without a cable are late: `latency`.
    func beat(of track: String) -> Double? {
        guard running, !offline, let m = graph.decks.first(where: { $0.name == track && $0.target > 0 && $0.startedAt > 0 }),
              let bpm = m.reader?.bpm, bpm > 0 else { return nil }
        return (m.from + hostNow - m.startedAt - latency) * bpm / 60
    }
    /// The next beat of the running music, nil without music.
    private func nextBeat() -> AVAudioTime? {
        guard !offline, let m = graph.decks.first(where: { $0.target > 0 && $0.startedAt > 0 }), let bpm = m.reader?.bpm, bpm > 0 else { return nil }
        let soon = hostNow + 0.06, beat = 60 / bpm
        let into = (m.from + soon - m.startedAt).truncatingRemainder(dividingBy: beat)
        return AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: soon + (into < 0 ? -into : beat - into)))
    }

    func haptic(_ kind: HapticKind) { haptics.play(kind) }

    // MARK: Test mode without a speaker

    #if DEBUG
    /// Renders the next seconds as fast as possible (offline engines only) and returns the peak of every 1024 frames.
    func render(_ seconds: Double, each: ((Double) -> Void)? = nil) async throws -> [Float] {
        guard offline, let out = AVAudioPCMBuffer(pcmFormat: SoundFiles.format, frameCapacity: 1024) else { return [] }
        var peaks: [Float] = []
        for _ in 0..<Int(seconds * SoundFiles.rate / 1024) {
            let dt = 1024 / SoundFiles.rate
            offlineTime += dt
            tick(dt)
            onTick?(dt)
            each?(offlineTime)
            while !loading.isEmpty || graph.streams.contains(where: { $0.busy }) { try await Task.sleep(nanoseconds: 500_000) }
            guard running, try graph.engine.renderOffline(1024, to: out) == .success, let ch = out.floatChannelData else { peaks.append(0); continue }
            var peak: Float = 0
            for c in 0..<2 { for i in 0..<Int(out.frameLength) { peak = max(peak, abs(ch[c][i])) } }
            peaks.append(peak)
        }
        return peaks
    }
    #endif
}

/// CADisplayLink holds its target: this one lets the engine go.
@MainActor private final class TickProxy: NSObject {
    private let act: () -> Void
    init(_ act: @escaping () -> Void) { self.act = act }
    @objc func tick() { act() }
}
