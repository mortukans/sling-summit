// Sound.swift
// Sling Summit — placeholder sound, synthesised in code (no audio files yet).
// Wind rises with speed while riding; short one-shots for the sling, coins, pads, landings,
// hits, targets, rings, the train horn and the finish. Respects Settings → Sound effects and the silent
// switch (ambient session). The designer's real sounds replace `buffers` later; callers stay.

import AVFoundation

@MainActor
final class Sound {
    static let shared = Sound()

    enum Fx: CaseIterable { case stretch, snap, coin, gem, pad, crystal, jump, land, hardLand, hit, target, bull, ring, finish, upgrade, tap, horn }

    var enabled = true { didSet { if !enabled { setWind(speed: 0, airborne: false, active: false) } } }

    private let engine = AVAudioEngine()
    private var players: [AVAudioPlayerNode] = []
    private var next = 0
    private var buffers: [Fx: AVAudioPCMBuffer] = [:]
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private var started = false
    private var lastCoin: CFAbsoluteTime = 0

    private let wind = WindGen()

    private init() {}

    func start() {
        guard !started, !LaunchConfig.shared.uiTest else { return }
        started = true
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        for fx in Fx.allCases { buffers[fx] = Self.make(fx, format) }
        let windNode = WindGen.node(wind, format: format)
        engine.attach(windNode)
        engine.connect(windNode, to: engine.mainMixerNode, format: format)
        for _ in 0..<6 {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: engine.mainMixerNode, format: format)
            players.append(p)
        }
        engine.mainMixerNode.outputVolume = 0.8
        do { try engine.start(); players.forEach { $0.play() } } catch { started = false }
    }

    func play(_ fx: Fx) {
        guard enabled, started, let b = buffers[fx] else { return }
        if fx == .coin {   // a coin line should patter, not machine-gun
            let now = CFAbsoluteTimeGetCurrent()
            if now - lastCoin < 0.045 { return }
            lastCoin = now
        }
        let p = players[next]
        next = (next + 1) % players.count
        p.scheduleBuffer(b, at: nil, options: .interrupts)
        if !p.isPlaying { p.play() }
    }

    /// Wind: silent when stopped, loud near top speed, softer in the air.
    func setWind(speed: Double, airborne: Bool, active: Bool) {
        let k = active && enabled ? Float(min(1, max(0, (speed - 3) / 28))) : 0
        wind.target = k * k * (airborne ? 0.55 : 0.85) * 0.35
    }

    // MARK: synthesis

    private static func make(_ fx: Fx, _ f: AVAudioFormat) -> AVAudioPCMBuffer? {
        let sr = f.sampleRate
        func buffer(_ seconds: Double, _ sample: (Double, Double) -> Double) -> AVAudioPCMBuffer? {
            let n = AVAudioFrameCount(seconds * sr)
            guard let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: n), let d = b.floatChannelData?[0] else { return nil }
            b.frameLength = n
            for i in 0..<Int(n) { let t = Double(i) / sr; d[i] = Float(sample(t, Double(i) / Double(n))) }
            return b
        }
        var rng = SystemRandomNumberGenerator()
        func noise() -> Double { Double.random(in: -1...1, using: &rng) }
        func tone(_ hz: Double, _ t: Double) -> Double { sin(2 * .pi * hz * t) }
        func env(_ p: Double, attack: Double = 0.02, decay: Double = 4) -> Double { min(1, p / attack) * exp(-decay * p) }
        switch fx {
        case .stretch: return buffer(0.35) { t, p in tone(180 + 260 * p, t) * 0.18 * min(1, p * 8) * (1 - p) }
        case .snap:
            var lp = 0.0
            return buffer(0.55) { t, p in lp += (noise() - lp) * (0.5 - 0.45 * p); return lp * 0.9 * env(p, attack: 0.01, decay: 5) + tone(90 * (1 - p * 0.5), t) * 0.35 * exp(-9 * p) }
        case .coin: return buffer(0.16) { t, p in (p < 0.35 ? tone(1318, t) : tone(1975, t)) * 0.22 * env(p, attack: 0.01, decay: 3) }
        case .gem: return buffer(0.4) { t, p in (tone(1568, t) + tone(2349, t) * 0.6) * 0.16 * env(p, decay: 5) }
        case .pad: return buffer(0.4) { t, p in tone(300 + 900 * p, t) * 0.2 * env(p, attack: 0.05, decay: 3) }
        case .crystal: return buffer(0.5) { t, p in (tone(500 + 1200 * p, t) + tone(1000 + 2400 * p, t) * 0.4) * 0.17 * env(p, attack: 0.05, decay: 3) }
        case .jump:
            var lp = 0.0
            return buffer(0.45) { _, p in lp += (noise() - lp) * (0.08 + 0.25 * p); return lp * 0.8 * env(p, attack: 0.08, decay: 4) }
        case .land:
            var lp = 0.0
            return buffer(0.3) { t, p in lp += (noise() - lp) * 0.15; return (lp * 0.7 + tone(70, t) * 0.5) * env(p, attack: 0.005, decay: 10) }
        case .hardLand, .hit:
            var lp = 0.0
            return buffer(0.45) { t, p in lp += (noise() - lp) * 0.3; return (lp * 0.8 + tone(55, t) * 0.7) * env(p, attack: 0.003, decay: 8) }
        case .target: return buffer(0.5) { t, p in (tone(880, t) + tone(1320, t) * 0.5) * 0.2 * env(p, decay: 5) }
        case .bull: return buffer(0.8) { t, p in (p < 0.18 ? tone(1047, t) : p < 0.36 ? tone(1319, t) : tone(1568, t)) * 0.22 * env(p, decay: 3) }
        case .ring: return buffer(0.6) { t, p in (tone(1760 + 600 * p, t) * 0.6 + tone(2640, t) * 0.3) * 0.15 * env(p, decay: 4) }
        case .finish:
            return buffer(1.3) { t, p in
                let note = p < 0.15 ? 784.0 : p < 0.3 ? 988.0 : p < 0.45 ? 1175.0 : 1568.0
                return (tone(note, t) + tone(note / 2, t) * 0.4) * 0.2 * min(1, p * 30) * (p < 0.45 ? 1 : exp(-3 * (p - 0.45)))
            }
        case .upgrade: return buffer(0.9) { t, p in (tone(523 * pow(2, floor(p * 4) / 4), t) + tone(1046, t) * 0.2) * 0.2 * env(p, decay: 2) }
        case .tap: return buffer(0.06) { t, p in tone(900, t) * 0.12 * (1 - p) }
        case .horn:
            // a two-note train horn (minor third), reedy from a few odd harmonics, swelling in and out
            return buffer(1.2) { t, p in
                let swell = min(1, p / 0.08) * min(1, (1 - p) / 0.25)
                let reed = tone(277, t) + tone(831, t) * 0.3 + tone(1385, t) * 0.12 + tone(330, t) + tone(990, t) * 0.3 + tone(1650, t) * 0.12
                return reed * 0.09 * swell
            }
        }
    }
}

/// Filtered-noise wind, rendered on the audio thread (kept off the main actor).
final class WindGen: @unchecked Sendable {
    var target: Float = 0
    private var level: Float = 0, lp: Float = 0, lp2: Float = 0
    private var seed: UInt32 = 22_222

    static func node(_ g: WindGen, format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, frameCount, abl -> OSStatus in
            g.fill(abl, Int(frameCount))
            return noErr
        }
    }

    private func fill(_ abl: UnsafeMutablePointer<AudioBufferList>, _ n: Int) {
        let buf = UnsafeMutableAudioBufferListPointer(abl)
        guard let out = buf.first?.mData?.assumingMemoryBound(to: Float.self) else { return }
        for i in 0..<n {
            level += (target - level) * 0.0004
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let white = Float(Int32(bitPattern: seed)) / Float(Int32.max)
            // two one-pole low passes: a soft "whoosh", brighter as it gets louder
            let k = 0.02 + level * 0.06
            lp += (white - lp) * k
            lp2 += (lp - lp2) * k
            out[i] = lp2 * level * 2.2
        }
    }
}
