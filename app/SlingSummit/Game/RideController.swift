// RideController.swift
// Sling Summit — one run from launch to result. Owns the course and the RideSim,
// turns touches into launch power and steering, steps the sim at a fixed 60 Hz from
// the scene's frame callback, and publishes HUD values for the SwiftUI overlay.

import Foundation
import SwiftUI

enum RideMode: Equatable {
    case level(Level)
    case freeRide(theme: WorldTheme, time: TimeOfDay, weekly: Bool)

    var level: Level? { if case .level(let l) = self { l } else { nil } }
    var isFreeRide: Bool { if case .freeRide = self { true } else { false } }
}

enum TimeOfDay: String, CaseIterable, Codable {
    case day, golden, night
    var title: String { switch self { case .day: "Day"; case .golden: "Golden"; case .night: "Night" } }
    var icon: String { switch self { case .day: "icon.sun"; case .golden: "icon.sunset"; case .night: "icon.night" } }
    /// Which backdrop paints the sky.
    var skyTheme: WorldTheme { switch self { case .day: .frostfield; case .golden: .pinewood; case .night: .aurora } }
    static func `default`(for t: WorldTheme) -> TimeOfDay { switch t { case .frostfield: .day; case .pinewood: .golden; case .aurora: .night } }
}

struct RunSummary: Equatable {
    var finished = false
    var distance: Double = 0
    var length: Double = 0
    var coinsCollected = 0
    var coinValue = 0           // coins × 2
    var distanceBonus = 0
    var incomeBonus = 0
    var finishBonus = 0
    var flakes = 0
    var hits = 0
    var earned = 0              // before Triple it, after the Free Ride rate
    var milestoneBonus = 0
    var newBest = false
    var oldBest: Double = 0
    var starsBefore = 0
    var starsAfter = 0
    var gems = 0
    var tripled = false
}

@MainActor
final class RideController: ObservableObject {
    enum Phase: Equatable { case launch, riding, paused, secondPushOffer, results, levelComplete, newRecord }

    let mode: RideMode
    let course: Course
    private let generator: FreeRideGenerator?
    private unowned let store: GameStore
    let sky: WorldTheme

    @Published var phase: Phase = .launch
    // launch (screen 08)
    @Published var pull: CGFloat = 0            // pt dragged down
    @Published var power: Double = 0           // 0…1 shown on the arc
    @Published var loaded = false
    @Published var perfectFlash = false
    // HUD (09 / 16), refreshed ~20 Hz
    @Published var hudDistance: Double = 0
    @Published var hudSpeedKmh: Double = 0
    @Published var hudCoins = 0
    @Published var hudFlakes = 0
    @Published var hudProgress: Double = 0
    @Published var banner: Banner? = nil
    @Published var stickVisible = false
    @Published var stickOrigin: CGPoint = .zero
    @Published var stickOffset: CGFloat = 0
    @Published var rocketsLeft = 0
    @Published var rocketActive = false
    @Published var summary = RunSummary()
    @Published var usedSecondPush = false
    @Published var secondPushSeconds = 4

    struct Banner: Equatable { var id = UUID(); var title: String; var subtitle: String?; var style: Style
        enum Style { case trick, perfect, checkpoint, milestone, warn } }

    private(set) var sim: RideEngine
    /// Set for formatVersion 2 courses (Frostfield Summit).
    let courseV2: CourseV2?
    var simV2: RideSimV2? { sim as? RideSimV2 }
    var flakeTotal: Int { courseV2 != nil ? 4 : 3 }
    private var bot: BotDriver? = nil
    private var freezeAt: Double? = nil
    private var acc: Double = 0
    private var hudTimer: Double = 0
    private(set) var prevState = RideState()
    private(set) var renderAlpha: Double = 0
    private var stickTarget: Double = 0
    private var stickSmoothed: Double = 0
    private var needlePhase: Double = 0
    private var lastTickPower = 0
    private var pullTicks = 0
    private var magnetThisRun = false
    private var rocketUsedThisRun = false
    private(set) var launched = false
    /// Scene hooks for one-shot effects.
    var onEvent: ((RideEvent) -> Void)? = nil
    let bestBefore: Double

    init(mode: RideMode, store: GameStore) {
        self.mode = mode
        self.store = store
        switch mode {
        case .level(let l):
            course = Course(level: l); generator = nil; sky = l.theme
            bestBefore = store.progress(l.id).bestDistance
        case .freeRide(let theme, let time, let weekly):
            let seed = weekly ? FreeRideGenerator.weeklySeed(theme: theme) : UInt64.random(in: 1...UInt64(Int32.max))
            let g = FreeRideGenerator(seed: seed, worldsUnlocked: theme.world, theme: theme)
            g.ensure(upTo: 0)
            course = g.course; generator = g; sky = time.skyTheme
            bestBefore = store.save.freeRideBest[theme.rawValue] ?? 0
        }
        courseV2 = mode.level.flatMap { $0.formatVersion == 2 ? CourseV2.forLevel($0.id) : nil }
        let s = store.save
        sim = RideController.makeSim(course: course, v2: courseV2, sling: s.level(.sling), sled: s.level(.sled), income: s.level(.income), power: 0)
        rocketsLeft = (s.boosters["rocket"] ?? 0)
        if let at = LaunchConfig.shared.rideAt { freezeAt = at }
    }

    static func makeSim(course: Course, v2: CourseV2?, sling: Int, sled: Int, income: Int, power: Double) -> RideEngine {
        if let v2 {
            let e = RideSimV2(course: v2, sling: sling, sled: sled, income: income, power: power)
            e.finishBonus = course.finishBonus
            return e
        }
        return RideSim(course: course, sling: sling, sled: sled, income: income, power: power)
    }

    var levelTitle: String {
        switch mode {
        case .level(let l): "\(l.id) · \(l.name)"
        case .freeRide(let t, _, _): "Free Ride · \(t.title)"
        }
    }
    var state: RideState { sim.state }
    /// Equipped sled for the 3D ride (`sled_<key>.usdz`).
    var sledKey: String { store.save.equippedSled().sledKey ?? "classic" }
    var riderKey: String? { store.save.riderKey }
    var slingLevel: Int { store.level(.sling) }
    var club: Bool { store.save.clubActive || PurchaseService.shared.clubActive }

    // MARK: - Launch input (design § 4.1)

    func pullChanged(_ dy: CGFloat) {
        guard phase == .launch, !launched else { return }
        pull = max(0, dy)
        let raw = min(Launch.loadedMin, Double(pull) / Launch.pullForEightyPercent * Launch.loadedMin)
        if raw >= Launch.loadedMin - 1e-6 {
            if !loaded { loaded = true; Haptic.loaded(); Sound.shared.play(.stretch) }
        } else {
            loaded = false
            power = raw
        }
        let tick = Int(power * 10)
        if tick != lastTickPower { lastTickPower = tick; Haptic.pullTick() }
    }

    /// Returns true if the launch happened (false = cancelled under 15 %).
    @discardableResult
    func release() -> Bool {
        guard phase == .launch, !launched else { return false }
        let p = loaded ? power : power
        if p < Launch.cancelBelow {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { pull = 0; power = 0 }
            loaded = false
            return false
        }
        launch(power: p)
        return true
    }

    func launch(power p: Double) {
        let s = store.save
        sim = Self.makeSim(course: course, v2: courseV2, sling: s.level(.sling), sled: s.level(.sled), income: s.level(.income), power: p)
        sim.steerAssist = s.settings.steerAssist
        sim.quickStop = true
        if s.armedMagnet, (s.boosters["magnet"] ?? 0) > 0 {
            sim.magnet = true; magnetThisRun = true
            store.save.boosters["magnet", default: 0] -= 1
            store.save.armedMagnet = false
        }
        prevState = sim.state
        launched = true
        Haptic.release()
        Sound.shared.play(.snap)
        if p >= Launch.perfectMin {
            Haptic.success()
            show(.init(title: "PERFECT!", subtitle: nil, style: .perfect))
        }
        withAnimation(.easeOut(duration: 0.2)) { pull = 0 }
        phase = .riding
        if case .level(let l) = mode { store.save.lastLevelPlayed = l.id }
    }

    /// UI tests / previews: launch Perfect and let the bot drive (optionally freezing at a distance).
    func autopilot(freezeAt d: Double?) {
        bot = BotDriver()
        freezeAt = d
        launch(power: 1.0)
    }

    // MARK: - Steering (§ 4.2)

    func steerBegan(at p: CGPoint) { stickOrigin = p; stickVisible = true; stickOffset = 0 }
    func steerChanged(dx: CGFloat) {
        stickOffset = max(-Steering.fullDeflection, min(Steering.fullDeflection, dx))
        stickTarget = Double(stickOffset) / Steering.fullDeflection
    }
    func steerEnded() { stickTarget = 0; stickOffset = 0; stickVisible = false }

    func tapInAir() { if sim.state.air > 0 { sim.tap() } }

    func fireRocket() {
        guard phase == .riding, !rocketUsedThisRun, rocketsLeft > 0, sim.fireRocket() else { return }
        rocketUsedThisRun = true
        rocketsLeft -= 1
        store.save.boosters["rocket", default: 0] -= 1
        rocketActive = true
        Haptic.pad()
    }
    var canRocket: Bool { phase == .riding && !rocketUsedThisRun && rocketsLeft > 0 }

    // MARK: - Frame loop

    /// Called by the scene every frame with the real frame time.
    func tick(dt rawDt: Double) {
        let dt = min(rawDt, 0.1)
        if phase == .launch {
            if loaded {
                needlePhase += dt * Launch.needleHz * 2 * .pi
                power = Launch.loadedMin + (1 - Launch.loadedMin) * (0.5 - 0.5 * cos(needlePhase))
            }
            return
        }
        guard phase == .riding else { return }
        if let f = freezeAt, sim.state.d >= f { renderAlpha = 1; publishHUD(); return }
        // stick smoothing (first-order, 0.12 s)
        let k = 1 - exp(-dt / Steering.smoothing)
        stickSmoothed += (stickTarget - stickSmoothed) * k
        sim.stick = stickSmoothed
        acc += dt
        var steps = 0
        while acc >= Physics.fixedStep && steps < 8 {
            acc -= Physics.fixedStep; steps += 1
            prevState = sim.state
            bot?.drive(sim)
            for e in sim.step() { handle(e) }
            generator?.ensure(upTo: sim.state.d)
            if let f = freezeAt, sim.state.d >= f { break }
            if sim.state.ended { break }
        }
        renderAlpha = acc / Physics.fixedStep
        Sound.shared.setWind(speed: sim.state.v, airborne: sim.state.air > 0, active: phase == .riding)
        if rocketActive && sim.state.rocketLeft <= 0 { rocketActive = false }
        hudTimer += dt
        if hudTimer >= 0.05 { hudTimer = 0; publishHUD() }
        if sim.state.ended { endOfRun() }
    }

    private func publishHUD() {
        let s = sim.state
        hudDistance = sim.distance
        hudSpeedKmh = max(0, s.v) * 3.6
        hudCoins = coinsSoFar
        hudFlakes = s.flakes
        hudProgress = sim.progress
    }

    private var coinsSoFar: Int {
        let incomeMult = 1 + 0.10 * Double(sim.income - 1)
        var c = (Double(sim.state.coins * Rewards.coinValue) + sim.distance * Rewards.coinsPerMetre) * incomeMult
        if mode.isFreeRide && !club { c *= Rewards.freeRideRate }
        return Int(c.rounded())
    }

    private func handle(_ e: RideEvent) {
        onEvent?(e)
        switch e {
        case .coin: Haptic.coin(); Sound.shared.play(.coin)
        case .gem, .flake: Haptic.success(); Sound.shared.play(.gem)
        case .pad: Haptic.pad(); Sound.shared.play(.pad)
        case .crystal: Haptic.pad(); Sound.shared.play(.crystal)
        case .hit: Haptic.hit(); Sound.shared.play(.hit)
        case .jump: Sound.shared.play(.jump)
        case .trickLanded:
            Haptic.success()
            show(.init(title: "TRICK!", subtitle: "+7 km/h on landing", style: .trick))
        case .wobbleLanding: show(.init(title: "Wobble!", subtitle: "Tap earlier for a trick", style: .warn))
        case .checkpoint(let i): show(.init(title: "\([25, 50, 75][min(i, 2)]) %", subtitle: "Checkpoint", style: .checkpoint))
        case .milestone(let m): show(.init(title: "\(m * 500) m", subtitle: "+\(m * Rewards.milestoneBonusStep) coins", style: .milestone))
        case .finish: Haptic.fanfare(); Sound.shared.play(.finish)
        case .kicker: Haptic.release(); Sound.shared.play(.jump)
        case .landed(let k, _):
            if k == .hard { Haptic.hit(); Sound.shared.play(.hardLand) } else { Sound.shared.play(.land); if k == .clean { Haptic.pad() } }
        case .target(let coins, let bull):
            Haptic.success(); Sound.shared.play(bull ? .bull : .target)
            show(.init(title: bull ? "PERFECT!" : "NICE!", subtitle: "+\(coins * Rewards.coinValue) coins", style: .perfect))
        case .bonk: Haptic.hit(); Sound.shared.play(.hit)
        case .ring: Haptic.pad(); Sound.shared.play(.ring)
        default: break
        }
    }

    private func show(_ b: Banner) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { banner = b }
        let id = b.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            if self?.banner?.id == id { withAnimation(.easeOut(duration: 0.25)) { self?.banner = nil } }
        }
    }

    // MARK: - Pause

    func pause() { guard phase == .riding else { return }; phase = .paused; steerEnded(); Sound.shared.setWind(speed: 0, airborne: false, active: false) }
    func resume() { guard phase == .paused else { return }; acc = 0; phase = .riding }

    // MARK: - End of run

    private func endOfRun() {
        Sound.shared.setWind(speed: 0, airborne: false, active: false)
        publishHUD()
        steerEnded()
        let s = sim.state
        if !s.finished && !usedSecondPush && !mode.isFreeRide && bot == nil && sim.distance > 30 {
            phase = .secondPushOffer
            return
        }
        finishRun()
    }

    func acceptSecondPush() {
        AdService.shared.showRewarded(.secondPush, club: club) { [weak self] ok in
            guard let self else { return }
            if ok {
                self.usedSecondPush = true
                self.sim.secondPush(power: 1.0)
                self.acc = 0
                self.phase = .riding
                Haptic.release()
            } else { self.declineSecondPush() }
        }
    }
    func declineSecondPush() { usedSecondPush = true; finishRun() }

    /// Applies the run to the save and opens the right result screen.
    private func finishRun() {
        let s = sim.state
        let incomeMult = 1 + 0.10 * Double(sim.income - 1)
        var sum = RunSummary()
        sum.finished = s.finished
        sum.distance = sim.distance
        sum.length = course.endless ? 0 : course.length
        sum.coinsCollected = s.coins
        sum.coinValue = s.coins * Rewards.coinValue
        sum.distanceBonus = Int((sim.distance * Rewards.coinsPerMetre).rounded())
        sum.finishBonus = s.finished ? course.finishBonus : 0
        let base = Double(sum.coinValue + sum.distanceBonus + sum.finishBonus)
        sum.incomeBonus = Int((base * (incomeMult - 1)).rounded())
        sum.flakes = s.flakes
        sum.hits = s.hits
        sum.gems = s.gems
        var earned = sim.earnedCoins
        sum.oldBest = bestBefore
        switch mode {
        case .level(let l):
            sum.starsBefore = store.progress(l.id).stars
            sum.newBest = store.save.record(levelId: l.id, distance: sim.distance, finished: s.finished, flakes: s.flakes, hits: s.hits) && bestBefore > 0
            sum.starsAfter = store.progress(l.id).stars
        case .freeRide(let theme, _, let weekly):
            if weekly, bot == nil { GameCenterService.shared.submit(meters: sim.distance, theme: theme) }
            if !club { earned = Int((Double(earned) * Rewards.freeRideRate).rounded()) }
            let milestones = Int(sim.distance / Rewards.milestoneEvery)
            sum.milestoneBonus = (1...max(1, milestones)).reduce(0) { $0 + (milestones > 0 ? $1 * Rewards.milestoneBonusStep : 0) }
            earned += sum.milestoneBonus
            sum.newBest = sim.distance > bestBefore
            if sum.newBest { store.save.freeRideBest[theme.rawValue] = sim.distance }
        }
        sum.earned = earned
        summary = sum
        store.save.coins += earned
        store.save.gems += s.gems
        if bot == nil { store.save.tutorialDone = true }
        if mode.isFreeRide { phase = sum.newBest ? .newRecord : .results }
        else { phase = s.finished ? .levelComplete : .results }
    }

    func tripleIt(completion: @escaping (Bool) -> Void) {
        guard !summary.tripled else { return }
        AdService.shared.showRewarded(.tripleIt, club: club) { [weak self] ok in
            guard let self else { return }
            if ok {
                self.store.save.coins += self.summary.earned * 2
                self.summary.tripled = true
                Haptic.success()
            }
            completion(ok)
        }
    }

    /// UI tests: play a whole run instantly with the bot and open its result screen.
    func previewRun(sling: Int? = nil, sled: Int? = nil, forceRecord: Bool = false, secondPushOffer: Bool = false) {
        let s = store.save
        sim = Self.makeSim(course: course, v2: courseV2, sling: sling ?? s.level(.sling), sled: sled ?? s.level(.sled), income: s.level(.income), power: 1.0)
        launched = true
        let driver = BotDriver()
        while !sim.state.ended && sim.state.t < 600 {
            driver.drive(sim)
            sim.step()
            generator?.ensure(upTo: sim.state.d)
        }
        prevState = sim.state
        renderAlpha = 1
        publishHUD()
        if secondPushOffer && !sim.state.finished { phase = .secondPushOffer; return }
        finishRun()
        if forceRecord && mode.isFreeRide { summary.newBest = true; phase = .newRecord }
    }

    /// UI tests: freeze the bot at a distance (the HUD screens).
    func previewFreeze(at d: Double, pausing: Bool = false) {
        autopilot(freezeAt: d)
        let driver = BotDriver()
        while sim.state.d < d && !sim.state.ended {
            driver.drive(sim); prevState = sim.state
            for e in sim.step() where e != .coin { _ = e }
            generator?.ensure(upTo: sim.state.d)
        }
        renderAlpha = 1
        publishHUD()
        if pausing { phase = .paused }
    }

    /// UI tests: show the launch screen at a loaded pull.
    func previewPull() {
        pullChanged(Launch.pullForEightyPercent + 10)
        needlePhase = 2.2
        power = 0.95
    }

    func previewBanner(_ title: String, _ sub: String?) { banner = .init(title: title, subtitle: sub, style: .trick) }

    /// Hint for the results card after 2 failed runs in a row.
    var hint: String? {
        guard case .level(let l) = mode else { return nil }
        let p = store.progress(l.id)
        guard p.failedRunsInARow >= 2, !l.hints.isEmpty else { return nil }
        return l.hints[(p.failedRunsInARow - 2) % l.hints.count]
    }

    /// Cheapest upgrade that should help (results card suggestion).
    var suggestedUpgrade: UpgradeKind? {
        guard case .level(let l) = mode else { return nil }
        let sling = store.level(.sling), sled = store.level(.sled)
        if sling >= l.targetTier && sled >= l.targetTier { return nil }
        return sling <= sled ? .sling : .sled
    }
}
