// RideController.swift
// Sling Summit — one run from launch to result. Owns the course and the simulation,
// turns touches into launch power and steering, steps the sim at a fixed 60 Hz from
// the scene's frame callback, and publishes HUD values for the SwiftUI overlay.
// Owner: agent 2 (docs/OWNERS.md); RideController+HUD.swift belongs to agent 3.

import Foundation
import SwiftUI

enum RideMode: Equatable {
    case level(Level)

    var level: Level? { if case .level(let l) = self { l } else { nil } }
}

@MainActor
final class RideController: ObservableObject {
    enum Phase: Equatable { case launch, riding, paused, rescue, secondPushOffer, results, levelComplete }

    let mode: RideMode
    let course: Course
    unowned let store: GameStore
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
        var coins: Int? = nil; var speedKmh: Int? = nil       // a landed flip's reward chips (10c)
        enum Style { case trick, perfect, checkpoint, milestone, warn } }
    /// Show the flip hint while airborne (first few flips ever).
    @Published var flipHint = false
    /// Pip's body centre in screen points, set by the 3D renderer every frame (nil in the 2D fallback).
    var pipScreen: CGPoint? = nil
    /// The landing ring around Pip while he flips (10b).
    let ring = FlipRing()
    var ringSinceLanding: Double? = nil

    var sim: RideEngine
    /// Set for formatVersion 2 courses (Frostfield Summit).
    let courseV2: CourseV2?
    var simV2: RideSimV2? { sim as? RideSimV2 }
    var flakeTotal: Int { courseV2 != nil ? 4 : 3 }
    var bot: BotDriver? = nil
    var freezeAt: Double? = nil
    var acc: Double = 0
    var hudTimer: Double = 0
    var prevState = RideState()
    var renderAlpha: Double = 0
    var stickTarget: Double = 0
    var stickSmoothed: Double = 0
    // flips: vertical drag since takeoff (or since the touch began in the air)
    var dragDY: Double = 0
    var flipOriginDY: Double? = nil
    var touching = false
    var wasAirborne = false
    static let flipsLandedKey = "slingsummit.flipsLanded"
    var needlePhase: Double = 0
    var lastTickPower = 0
    var pullTicks = 0
    var wasOnWheel = false
    var warnedTrains = Set<Int>()
    var magnetThisRun = false
    var rocketUsedThisRun = false
    var launched = false
    /// The last frame posted to GameEvents (map extras read it while drawing).
    var lastFrame: RideFrame? = nil
    /// This ride has been paid and saved. finishRide() runs once.
    var paid = false
    /// UI tests (screen 10): the posed flip keeps its ring even where the frozen frame is not airborne.
    var ringPinned: Double?
    /// Scene hooks for one-shot effects.
    var onEvent: ((RideEvent) -> Void)? = nil
    let bestBefore: Double

    init(mode: RideMode, store: GameStore) {
        self.mode = mode
        self.store = store
        switch mode {
        case .level(let l):
            course = Course(level: l); sky = l.theme
            bestBefore = store.progress(l.id).bestDistance
        }
        courseV2 = mode.level.flatMap { $0.formatVersion == 2 ? CourseV2.forLevel($0.id) : nil }
        let s = store.save
        sim = RideController.makeSim(course: course, v2: courseV2, sling: s.level(.sling), sled: s.level(.sled), income: s.level(.income), power: 0)
        rocketsLeft = (s.boosters["rocket"] ?? 0)
        if let at = LaunchConfig.shared.rideAt { freezeAt = at }
    }

    /// Map id for saves, economy, gear and sounds: "summit", "harbor", …
    var mapID: String { mode.level?.mapID ?? "summit" }

    static func makeSim(course: Course, v2: CourseV2?, sling: Int, sled: Int, income: Int, power: Double) -> RideEngine {
        guard let v2 else { fatalError("no course") }      // levels without a course file never get into LevelCatalog
        let e = RideSimV2(course: v2, sling: sling, sled: sled, income: income, power: power)
        e.finishBonus = course.finishBonus
        return e
    }

    var levelTitle: String {
        switch mode {
        case .level(let l): "Level \(l.index) · \(l.name)"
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
        wasOnWheel = false; warnedTrains = []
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

    func steerBegan(at p: CGPoint) {
        stickOrigin = p; stickVisible = true; stickOffset = 0
        touching = true; dragDY = 0
        flipOriginDY = sim.state.air > 0 ? 0 : nil
    }
    /// One finger does both: sideways steers, and in the air up/down flips (§ flips).
    func steerChanged(dx: CGFloat, dy: CGFloat = 0) {
        stickOffset = max(-Steering.fullDeflection, min(Steering.fullDeflection, dx))
        stickTarget = Double(stickOffset) / Steering.fullDeflection
        dragDY = Double(dy)
    }
    /// The finger lifts: on the Great Wheel that lets go (from its earliest release angle on).
    func steerEnded() {
        if phase == .riding, simV2?.wheel != nil { simV2?.wheelLetGo = true }
        releaseStick()
    }
    func releaseStick() { stickTarget = 0; stickOffset = 0; stickVisible = false; touching = false; dragDY = 0; flipOriginDY = nil; sim.flipInput = 0 }

    /// Drag up = front flip (+), down = backflip (−), measured from where the finger was at takeoff.
    func updateFlipInput() {
        let st = sim.state
        let airborne = st.air > 0
        if airborne && !wasAirborne { flipOriginDY = touching ? dragDY : nil }
        if !airborne { flipOriginDY = nil }
        wasAirborne = airborne
        if airborne, st.flipArmed, touching {
            if flipOriginDY == nil { flipOriginDY = dragDY }
            let d = -(dragDY - (flipOriginDY ?? 0)) / TrackV2.flipFullDrag
            sim.flipInput = abs(d) < 0.12 ? 0 : max(-1, min(1, d))
        } else {
            sim.flipInput = 0
        }
        let hint = airborne && st.flipArmed && UserDefaults.standard.integer(forKey: Self.flipsLandedKey) < 3 && bot == nil
        if hint != flipHint { flipHint = hint }
    }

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
        if let f = freezeAt, sim.state.d >= f { renderAlpha = 1; publishHUD(); updateRing(dt); return }
        // stick smoothing (first-order, 0.12 s)
        let k = 1 - exp(-dt / Steering.smoothing)
        stickSmoothed += (stickTarget - stickSmoothed) * k
        sim.stick = stickSmoothed
        updateFlipInput()
        acc += dt
        var steps = 0
        while acc >= Physics.fixedStep && steps < 8 {
            acc -= Physics.fixedStep; steps += 1
            prevState = sim.state
            bot?.drive(sim)
            for e in sim.step() { handle(e) }
            if let f = freezeAt, sim.state.d >= f { break }
            if sim.state.ended { break }
        }
        renderAlpha = acc / Physics.fixedStep
        mechanicsFeedback()
        updateRing(dt)
        Sound.shared.setWind(speed: sim.state.v, airborne: sim.state.air > 0, active: phase == .riding)
        if rocketActive && sim.state.rocketLeft <= 0 { rocketActive = false }
        postFrame(dt)
        hudTimer += dt
        if hudTimer >= 0.05 { hudTimer = 0; publishHUD() }
        if sim.state.ended { endOfRun() }
    }

    /// Once per frame, after the ride steps: sound, trail, speed dial and map extras read it.
    func postFrame(_ dt: Double) {
        guard let v2 = simV2 else { return }
        let s = v2.s
        let f = RideFrame(map: mapID, time: s.t, dt: dt, d: s.d, x: s.x, y: s.y, speed: s.v, inAir: s.air,
                          surface: v2.c.surface(s.d, s.x), platform: s.on.flatMap { id in v2.c.platforms.first { $0.id == id }?.kind },
                          progress: v2.progress, glide: 1)      // agent 2: glide = GlideMeter.remaining
        lastFrame = f
        GameEvents.shared.post(f)
    }

    /// Great Wheel catch: a thump. Oncoming train: horn and a warning buzz, once per train.
    func mechanicsFeedback() {
        guard let v2 = simV2 else { return }
        let onWheel = v2.wheel != nil
        if onWheel && !wasOnWheel { Haptic.loaded(); Sound.shared.play(.land) }
        wasOnWheel = onWheel
        if let i = v2.trainWarningIndex, !warnedTrains.contains(i) {
            warnedTrains.insert(i)
            Haptic.hit(); Sound.shared.play(.horn)
        }
    }

    func handle(_ e: RideEvent) {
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
        case .flipLanded(let n):
            Haptic.success(); Sound.shared.play(.target)
            UserDefaults.standard.set(UserDefaults.standard.integer(forKey: Self.flipsLandedKey) + abs(n), forKey: Self.flipsLandedKey)
            show(flipBanner(n), for: 0.9)
        case .crash:
            Haptic.hit(); Sound.shared.play(.hardLand)
        default: break
        }
    }

    // MARK: - Pause

    func pause() { guard phase == .riding else { return }; phase = .paused; releaseStick(); Sound.shared.setWind(speed: 0, airborne: false, active: false) }
    func resume() { guard phase == .paused else { return }; acc = 0; phase = .riding }

    // MARK: - End of run

    func endOfRun() {
        Sound.shared.setWind(speed: 0, airborne: false, active: false)
        publishHUD()
        releaseStick()
        let s = sim.state
        if !s.finished && !s.crashed && !usedSecondPush && bot == nil && sim.distance > 30 {
            phase = .secondPushOffer
            return
        }
        finishRide()
    }

    func acceptSecondPush() {
        AdService.shared.showRewarded(.secondPush, club: club) { [weak self] ok in
            guard let self, self.phase == .secondPushOffer else { return }
            if ok {
                self.usedSecondPush = true
                self.sim.secondPush(power: 1.0)
                self.acc = 0
                self.phase = .riding
                Haptic.release()
            } else { self.declineSecondPush() }
        }
    }
    func declineSecondPush() { guard phase == .secondPushOffer else { return }; usedSecondPush = true; finishRide() }

    /// Left from Pause (restart, home): the ride counts and its coins are kept, but no result card.
    func quitRide() { if launched { finishRide(showCard: false) } }

    /// The ONE place where a ride ends: applies it to the save and opens the right result screen. Runs once per ride.
    func finishRide(showCard: Bool = true) {
        guard !paid else { return }
        paid = true
        let s = sim.state
        var sum = RunSummary()
        sum.finished = s.finished
        sum.distance = sim.distance
        sum.length = course.endless ? 0 : course.length
        sum.setCoins(collected: s.coins, distance: sim.distance, finishBonus: s.finished ? course.finishBonus : 0, incomeLevel: sim.income)
        sum.flakes = s.flakes
        sum.hits = s.hits
        sum.gems = s.gems
        sum.flips = s.flips
        sum.crashed = s.crashed
        switch mode {
        case .level(let l):
            let before = store.progress(l.id)       // read before record() saves this run
            sum.starsBefore = before.stars
            sum.setBest(distance: sim.distance, previous: before.bestDistance)
            store.save.record(levelId: l.id, distance: sim.distance, finished: s.finished, flakes: s.flakes, hits: s.hits)
            sum.starsAfter = store.progress(l.id).stars
        }
        summary = sum
        store.save.coins += sum.earned
        store.save.gems += s.gems
        if bot == nil {
            if store.save.tutorialDone { AdService.shared.countRun(store) }   // the tutorial ride never counts
            store.save.tutorialDone = true
        }
        if showCard { phase = s.finished ? .levelComplete : .results }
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
    func previewRun(sling: Int? = nil, sled: Int? = nil, secondPushOffer: Bool = false, crash: Bool = false, stopAt: Double? = nil) {
        let s = store.save
        sim = Self.makeSim(course: course, v2: courseV2, sling: sling ?? s.level(.sling), sled: sled ?? s.level(.sled), income: s.level(.income), power: 1.0)
        launched = true
        let driver = BotDriver()
        while !sim.state.ended && sim.state.t < 600 {
            if let f = stopAt, sim.state.d >= f * course.length { simV2?.previewStop(); break }
            driver.drive(sim)
            sim.step()
        }
        prevState = sim.state
        renderAlpha = 1
        publishHUD()
        if secondPushOffer && !sim.state.finished { phase = .secondPushOffer; return }
        finishRide()
        if crash { simV2?.previewCrash(); summary.crashed = true; summary.finished = false; phase = .results }
    }

    /// UI tests: freeze the bot at a distance (the HUD screens).
    func previewFreeze(at d: Double, pausing: Bool = false) {
        autopilot(freezeAt: d)
        let driver = BotDriver()
        while sim.state.d < d && !sim.state.ended {
            driver.drive(sim); prevState = sim.state
            for e in sim.step() where e != .coin { _ = e }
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
    /// UI tests: the rider frozen mid-flip with the flip hint showing.
    func previewFlip(_ angle: Double) { simV2?.previewFlip(angle); prevState = sim.state; flipHint = true; ringPinned = angle == 0 ? nil : angle }
    /// UI tests: the banner of a landed flip (n turns, + = front).
    func previewFlipBanner(_ n: Int) { banner = flipBanner(n) }

}
