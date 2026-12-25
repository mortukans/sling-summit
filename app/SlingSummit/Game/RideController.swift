// RideController.swift
// Sling Summit — one run from launch to result. Owns the course and the simulation,
// turns touches into launch power and steering, steps the sim at a fixed 60 Hz from
// the scene's frame callback, and publishes HUD values for the SwiftUI overlay.
// Everything that happens is posted once as a GameEvent (`report`); sound, haptics and tracking listen to that.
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
    /// Second Push isn't in the new design: an empty meter goes straight to the results. If it ever comes back,
    /// `acceptSecondPush` also has to give the glide meter something to ride on.
    static let secondPushEnabled = false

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
    var finger = (x: 0.0, y: 0.0)           // where the finger is, from where it touched
    var stickMiddle = 0.0                   // follows a finger that goes past full tilt
    var flipSwipe = FlipSwipe()
    var edgeWarned = false
    var touching = false
    static let flipsLandedKey = "slingsummit.flipsLanded"
    var needlePhase: Double = 0
    // what has been posted to GameEvents already
    var pulling = false
    var lastPulled = 0.0
    var flipTurning = false
    var wasOnWheel = false
    var warnedTrains = Set<Int>(), passedTrains = Set<Int>()
    var onTheTrain = false
    var flakesPosted = 0
    var hitsPosted = 0
    /// Predicted air time of a jump that isn't reported yet, because a kicker comes right after it.
    var hushedJump: Double?
    var magnetThisRun = false
    var rocketUsedThisRun = false
    var launched = false
    /// The last frame posted to GameEvents (map extras read it while drawing).
    var lastFrame: RideFrame? = nil
    /// The app went away while the rope was pulling: the ride waits behind the trap.
    var pauseAfterRope = false
    /// This ride has been paid and saved. finishRide() runs once.
    var paid = false
    /// ride.json, written while a player's ride runs; `payLeftover` pays it if the app was killed. nil in tests.
    static var recordFile: RunningRideFile? = AdsConfig.isTesting ? nil : RunningRideFile(
        url: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("ride.json"))
    static let recordEvery = 3.0        // seconds
    var recordAge = 0.0
    /// The player's ride in this process. It pays itself; the app calls `appWentAway` on it.
    static weak var running: RideController?
    #if DEBUG
    /// Tests: the ride the screen made last.
    static weak var newest: RideController?
    #endif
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
        let map = mode.level?.mapID ?? "summit"
        sim = RideController.makeSim(course: course, v2: courseV2, sling: store.gear(.sling, on: map), sled: store.gear(.sled, on: map),
                                     income: store.gear(.income, on: map), power: 0)
        rocketsLeft = store.save.boosters["rocket"] ?? 0
        if let at = LaunchConfig.shared.rideAt { freezeAt = at }
        #if DEBUG
        Self.newest = self
        #endif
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
    var club: Bool { store.save.clubActive || PurchaseService.shared.clubActive }

    // MARK: - Launch input (design § 4.1)

    func pullChanged(_ dy: CGFloat) {
        guard phase == .launch, !launched else { return }
        pull = max(0, dy)
        let raw = min(Launch.loadedMin, Double(pull) / Launch.pullForEightyPercent * Launch.loadedMin)
        if raw >= Launch.loadedMin - 1e-6 {
            if !loaded { loaded = true }
        } else {
            loaded = false
            power = raw
        }
        // how far the band is pulled: 1 = all the way (the needle swings), not the needle's power
        let share = loaded ? 1 : raw / Launch.loadedMin
        if share > 0 && !pulling { pulling = true; post(.pullStarted) }
        if pulling && share != lastPulled { lastPulled = share; post(.pulled(share)) }
    }

    /// Returns true if the launch happened (false = cancelled under 15 %).
    @discardableResult
    func release() -> Bool {
        guard phase == .launch, !launched else { return false }
        let p = power
        if p < Launch.cancelBelow {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { pull = 0; power = 0 }
            loaded = false
            if pulling { pulling = false; lastPulled = 0; post(.pullCancelled) }
            return false
        }
        launch(power: p)
        return true
    }

    func launch(power p: Double) {
        let s = store.save
        let map = store.map(mapID)
        sim = Self.makeSim(course: course, v2: courseV2, sling: store.gear(.sling, on: mapID), sled: store.gear(.sled, on: mapID),
                           income: store.gear(.income, on: mapID), power: p)
        sim.steerAssist = s.settings.steerAssist
        simV2?.freeSteer = bot == nil
        sim.quickStop = false        // tick() switches it on once Pip has been fast: a weak launch must not die at the sling
        // only a player's ride runs on the glide meter: the bot has to reach every place with any gear
        if bot == nil { simV2?.glide = GlideMeter(save: map, eco: store.economy(mapID)) }
        if s.armedMagnet, (s.boosters["magnet"] ?? 0) > 0 {
            sim.magnet = true; magnetThisRun = true
            store.save.boosters["magnet", default: 0] -= 1
            store.save.armedMagnet = false
        }
        prevState = sim.state
        pulling = false; flipTurning = false
        wasOnWheel = false; warnedTrains = []; passedTrains = []; onTheTrain = false
        flakesPosted = 0; hitsPosted = 0; hushedJump = nil
        launched = true
        let perfect = p >= Launch.perfectMin
        post(.launched(power: p, perfect: perfect))
        if magnetThisRun { post(.magnet(on: true)) }
        if perfect { show(.init(title: "PERFECT!", subtitle: nil, style: .perfect)) }
        withAnimation(.easeOut(duration: 0.2)) { pull = 0 }
        phase = .riding
        if case .level(let l) = mode { store.save.lastLevelPlayed = l.id }
        if bot == nil { Self.running = self }
        keepRecord()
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
        touching = true; finger = (0, 0); stickMiddle = 0
    }
    /// One finger does both: sideways steers, and in the air up/down flips (§ flips).
    func steerChanged(dx: CGFloat, dy: CGFloat = 0) {
        finger = (Double(dx), Double(dy))
        stickMiddle = FreeSteer.anchor(stickMiddle, finger: finger.x)
        let from = finger.x - stickMiddle
        stickOffset = CGFloat(from / FreeSteer.fullDrag * Steering.fullDeflection)      // the knob on the screen
        stickTarget = FreeSteer.stick(from)
    }
    /// The finger lifts: on the Great Wheel that lets go (from its earliest release angle on).
    func steerEnded() {
        if phase == .riding, simV2?.wheel != nil { simV2?.wheelLetGo = true }
        releaseStick()
    }
    func releaseStick() { stickTarget = 0; stickOffset = 0; stickVisible = false; touching = false; sim.flipInput = 0 }

    /// A quick swipe up in the air = front flip (+), down = backflip (−). Steering never starts one (FlipSwipe).
    func updateFlipInput(_ dt: Double) {
        let st = sim.state
        let ready = st.air > 0 && st.flipArmed
        sim.flipInput = flipSwipe.update(dt: dt, finger: ready && touching ? finger : nil)
        let hint = ready && UserDefaults.standard.integer(forKey: Self.flipsLandedKey) < 3 && bot == nil
        if hint != flipHint { flipHint = hint }
    }

    /// Pressed against the outside of a bend: he has a moment to steer back.
    private func warnAtTheEdge() {
        let e = sim.state.edge
        if e <= 0 { edgeWarned = false }
        guard e > 0.15, !edgeWarned, !sim.state.ended else { return }
        edgeWarned = true
        show(.init(title: "STEER!", subtitle: nil, style: .warn))
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
    }

    func fireRocket() {
        guard canRocket, sim.fireRocket() else { return }
        rocketUsedThisRun = true
        rocketsLeft -= 1
        store.save.boosters["rocket", default: 0] -= 1
        rocketActive = true
        post(.rocket(on: true))
        keepRecord()
    }
    /// Not on an empty meter: Pip is stopping and the rocket would be wasted.
    var canRocket: Bool { phase == .riding && !rocketUsedThisRun && rocketsLeft > 0 && (simV2?.glideLeft ?? 1) > 0 }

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
        // stick smoothing (first-order)
        let k = 1 - exp(-dt / 0.06)              // the rest of the smoothness is Pip's own sideways inertia
        stickSmoothed += (stickTarget - stickSmoothed) * k
        sim.stick = stickSmoothed
        updateFlipInput(dt)
        acc += dt
        var steps = 0
        while acc >= Physics.fixedStep && steps < 8 {
            acc -= Physics.fixedStep; steps += 1
            prevState = sim.state
            bot?.drive(sim)
            let events = sim.step()
            for e in events { handle(e) }
            report(events)
            if bot == nil, !sim.quickStop, sim.state.v > 10 { sim.quickStop = true }
            if let f = freezeAt, sim.state.d >= f { break }
            if sim.state.ended { break }
        }
        renderAlpha = acc / Physics.fixedStep
        warnAtTheEdge()
        updateRing(dt)
        if rocketActive && sim.state.rocketLeft <= 0 { rocketActive = false; post(.rocket(on: false)) }
        postFrame(dt)
        hudTimer += dt
        if hudTimer >= 0.05 { hudTimer = 0; publishHUD() }
        recordAge += dt
        if sim.state.ended { endOfRun() } else if recordAge >= Self.recordEvery { keepRecord() }
    }

    /// Once per frame, after the ride steps: sound, trail, speed dial and map extras read it.
    func postFrame(_ dt: Double) {
        guard let v2 = simV2 else { return }
        let s = v2.s
        let f = RideFrame(map: mapID, time: s.t, dt: dt, d: s.d, x: s.x, y: s.y, speed: s.v, inAir: s.air,
                          surface: v2.c.surface(s.d, s.x), platform: s.on.flatMap { id in v2.c.platforms.first { $0.id == id }?.kind },
                          progress: v2.progress, glide: v2.glideLeft)
        lastFrame = f
        GameEvents.shared.post(f)
    }

    /// For this screen: the renderer's effects and the banners. Everyone else hears about it from `report`.
    func handle(_ e: RideEvent) {
        onEvent?(e)
        switch e {
        case .trickLanded: show(.init(title: "TRICK!", subtitle: "+7 km/h on landing", style: .trick))
        case .wobbleLanding: show(.init(title: "Wobble!", subtitle: nil, style: .warn))
        case .checkpoint(let i): show(.init(title: "\([25, 50, 75][min(i, 2)]) %", subtitle: "Checkpoint", style: .checkpoint))
        case .milestone(let m): show(.init(title: "\(m * 500) m", subtitle: "+\(m * Rewards.milestoneBonusStep) coins", style: .milestone))
        case .target(let points, let bull):
            show(.init(title: bull ? "PERFECT!" : "NICE!", subtitle: "+\(payout(Double(points)).formatted()) coins", style: .perfect))
        case .flipLanded(let n):
            UserDefaults.standard.set(UserDefaults.standard.integer(forKey: Self.flipsLandedKey) + abs(n), forKey: Self.flipsLandedKey)
            show(flipBanner(n), for: 0.9)
        default: break
        }
    }

    // MARK: - GameEvents: every moment of the ride, once

    private func post(_ e: GameEvent) { GameEvents.shared.post(e) }

    /// What happened in one step of the ride. The touchdown comes first, then what it earned (target, flip, refill).
    /// A wipeout posts `wipeout` instead of `landed`.
    func report(_ events: [RideEvent]) {
        guard let v2 = simV2 else { return }
        if wasOnWheel && v2.wheel == nil { wasOnWheel = false; post(.wheel(caught: false)) }
        reportFlip(v2)
        var onTarget = false, kicked = false
        for e in events {
            if case .target = e { onTarget = true }
            if case .kicker = e { kicked = true }
        }
        for e in events {
            guard case .landed(let kind, let air) = e else { continue }
            if let predicted = hushedJump {         // a hop before a kicker he then missed
                hushedJump = nil
                guard air >= 0.3 else { continue }
                post(.takeoff(airTime: predicted, kicker: false))
            }
            post(.landed(airTime: air, hard: kind == .hard, onTarget: onTarget, platform: v2.plat?.kind))
        }
        for e in events {
            switch e {
            case .jump(let air):
                if kicked { break }
                if kickerFollows(v2) { hushedJump = air } else { post(.takeoff(airTime: air, kicker: false)) }
            case .kicker:
                hushedJump = nil
                post(.takeoff(airTime: v2.s.airPredicted, kicker: true))
            case .coin: post(.coin)
            case .gem: post(.gem)
            case .flake: reportFlake(v2)
            case .target(let points, _): post(.target(coins: points))
            case .flipLanded: post(.flip)
            case .pad: post(.boost(crystal: false))
            case .crystal: post(.boost(crystal: true))
            case .ring: post(.ring)
            case .bonk: post(.bonk)
            case .hit:
                post(.hit(id: hitsPosted < v2.hitIds.count ? v2.hitIds[hitsPosted] : nil))
                hitsPosted += 1
            case .crash: post(.wipeout)
            case .glideRefilled: post(.glideRefilled)
            case .glideLow: post(.glideLow)
            case .glideEmpty: post(.glideEmpty)
            default: break          // landed: above. finish, outOfSteam: rideEnded
            }
        }
        if !wasOnWheel && v2.wheel != nil { wasOnWheel = true; post(.wheel(caught: true)) }
        reportTrains(v2)
    }

    /// Off balance (past the angle he can land at), and upright enough again while still in the air.
    private func reportFlip(_ v2: RideSimV2) {
        let degrees = abs(remainder(v2.s.flip, 2 * .pi)) * 180 / .pi
        let turning = v2.s.air && v2.s.trickArmed && degrees > TrackV2.flipLandDeg
        guard turning != flipTurning else { return }
        flipTurning = turning
        if turning { post(.flipStarted) } else if v2.s.air { post(.flipReady) }
    }

    /// The snow often drops away just before a kicker's edge. That is one jump, and the kicker reports it.
    private func kickerFollows(_ v2: RideSimV2) -> Bool {
        let s = v2.s
        return v2.c.objects(between: s.d, s.d + 1).contains { o in
            guard o.type == "kicker", !v2.taken.contains(o.id), let x0 = o.x0, let x1 = o.x1 else { return false }
            return x0 <= s.x && s.x <= x1
        }
    }

    private func reportFlake(_ v2: RideSimV2) {
        let fresh = v2.flakeBits & ~flakesPosted
        guard fresh != 0 else { return }
        let i = fresh.trailingZeroBitCount
        flakesPosted |= 1 << i
        post(.flake(index: i))
    }

    /// Express: each oncoming train warns once and passes once; then the ride on the runaway train itself.
    private func reportTrains(_ v2: RideSimV2) {
        guard !v2.trains.isEmpty else { return }
        if let i = v2.trainWarningIndex, !warnedTrains.contains(i) {
            warnedTrains.insert(i)
            post(.hazardWarning(kind: "train", x: v2.trains[i].x))
        }
        for (i, t) in v2.trains.enumerated() where t.done && !passedTrains.contains(i) {
            passedTrains.insert(i)
            post(.hazardPassed(kind: "train", x: t.x, lastOfSeries: i == v2.trains.count - 1))
        }
        if !onTheTrain, let d = v2.c.data.marks["trainIn"], v2.s.d >= d { onTheTrain = true; post(.bigMoment("train")) }
    }

    // MARK: - Pause

    func pause() { guard phase == .riding else { return }; phase = .paused; releaseStick(); post(.paused(true)) }
    func resume() { guard phase == .paused else { return }; acc = 0; phase = .riding; post(.paused(false)) }

    // MARK: - The app goes away in the middle of a ride

    /// Home, a call, the app switcher: pauses like the pause button. If the app is killed now, the next start pays the ride.
    func appWentAway() {
        pause()
        if phase == .rescue, simV2?.rescue.pull != nil { pauseAfterRope = true }
        keepRecord()
    }

    /// This ride, as it is paid if it ends now.
    private var ridePay: RunningRide {
        let s = sim.state
        var level = ""
        if case .level(let l) = mode { level = l.id }
        return RunningRide(map: mapID, level: level, device: store.save.wallet.owner, paidBefore: store.save.ridesPaid(on: store.save.wallet.owner),
                           reward: rewardSoFar, coins: coinPoints, gems: s.gems, flakes: simV2?.flakeBits ?? 0, hits: s.hits, progress: sim.progress, distance: sim.distance, time: s.t)
    }

    private func keepRecord() {
        guard launched, !paid, bot == nil else { return }
        recordAge = 0
        Self.recordFile?.write(ridePay)
    }

    /// Once at app start, after AppParts.start: a ride the app was killed in is paid like one left from Pause.
    static func payLeftover(into store: GameStore) {
        if let r = running, !r.paid { return }          // only the window was closed: that ride still pays itself
        guard let file = recordFile else { return }
        guard let ride = file.unpaid(in: store.save) else { file.delete(); return }
        var sum = RunSummary()
        sum.setBest(distance: ride.distance, previous: store.progress(ride.level).bestDistance)
        if pay(ride, into: store) { file.delete() }
        let after = store.progress(ride.level)
        GameEvents.shared.post(.paused(true))           // it ended in a pause: no results, no sound for them
        GameEvents.shared.post(.rideEnded(RideResult(map: ride.map, reward: ride.reward, coins: ride.coins, progress: ride.progress,
                                                     distance: ride.distance, time: ride.time, finished: false, firstFinish: false,
                                                     newBest: sum.newBest, stars: after.stars, flakes: ride.flakes, fellAt: nil,
                                                     minutesOnMap: store.map(ride.map).minutes, rideNumberOnMap: after.runs)))
    }

    /// Everything a ride changes in the save, in one write. false: it isn't on the disk, so the record has to stay.
    private static func pay(_ ride: RunningRide, into store: GameStore, finished: Bool = false, fellAt: Double? = nil, tutorial: Bool = true) -> Bool {
        store.pay { save in
            save.endRide(ride, finished: finished, fellAt: fellAt)
            save.record(levelId: ride.level, distance: ride.distance, finished: finished, flakes: ride.flakes.nonzeroBitCount, hits: ride.hits)
            if tutorial { save.tutorialDone = true }
        }
    }

    // MARK: - End of run

    func endOfRun() {
        publishHUD()
        releaseStick()
        if offerRescue() { return }
        let s = sim.state
        if Self.secondPushEnabled && !s.finished && !s.crashed && !usedSecondPush && bot == nil && sim.distance > 30 {
            phase = .secondPushOffer
            return
        }
        finishRide()
    }

    func acceptSecondPush() {
        Task {
            let ok = await AppParts.videos.play(.secondPush)
            guard phase == .secondPushOffer else { return }
            guard ok else { declineSecondPush(); return }
            usedSecondPush = true
            sim.secondPush(power: 1.0)
            acc = 0
            phase = .riding
            post(.launched(power: 1, perfect: false))
        }
    }
    func declineSecondPush() { guard phase == .secondPushOffer else { return }; usedSecondPush = true; finishRide() }

    /// Left from Pause (restart, home): the ride counts and its coins are kept, but no result card.
    func quitRide() { if launched { finishRide(showCard: false) } }

    /// Coins for `points` on this map (`rideReward`), with the Income level this ride started with.
    func payout(_ points: Double) -> Int { rideReward(points: points, incomeLevel: sim.income, eco: store.economy(mapID)) }
    /// Coins picked up plus landing targets. Ring and flip coins aren't paid.
    var coinPoints: Int { simV2.map { $0.s.coins + $0.s.targetCoins } ?? 0 }
    /// What the ride pays if it ends now (the HUD's counter ends on the paid reward).
    var rewardSoFar: Int { payout(Double(coinPoints) + 100 * sim.progress) }

    /// The ONE place where a ride ends: pays and saves it, reports it, then opens the right result screen. Runs once per ride.
    func finishRide(showCard: Bool = true) {
        guard !paid else { return }
        let ride = ridePay
        paid = true
        // an empty glide meter is no fall, also when Pip came to rest in a trap
        let s = sim.state, fell = simV2?.trappedIn != nil && (simV2?.glideLeft ?? 1) > 0
        let fellAt = s.crashed || fell ? ride.progress : nil
        let firstFinish = s.finished && !store.map(mapID).finished
        let before = store.progress(ride.level)
        let saved = Self.pay(ride, into: store, finished: s.finished, fellAt: fellAt, tutorial: bot == nil)
        if saved && bot == nil { Self.recordFile?.delete() }     // after the payment, never before
        let after = store.progress(ride.level)

        var sum = RunSummary()
        sum.finished = s.finished
        sum.distance = ride.distance
        sum.length = course.endless ? 0 : course.length
        if let v = simV2 { sum.setReward(coins: v.s.coins, targetCoins: v.s.targetCoins, progress: ride.progress, incomeLevel: sim.income, eco: store.economy(mapID)) }
        sum.flakes = s.flakes
        sum.hits = s.hits
        sum.gems = s.gems
        sum.flips = s.flips
        sum.crashed = s.crashed
        sum.wentOver = s.wentOver
        sum.starsBefore = before.stars
        sum.starsAfter = after.stars
        sum.setBest(distance: ride.distance, previous: before.bestDistance)
        summary = sum
        if rocketActive { rocketActive = false; post(.rocket(on: false)) }
        if magnetThisRun { magnetThisRun = false; post(.magnet(on: false)) }
        #if TESTER_MAX || DEBUG
        MemoryMeter.note(mapID)
        #endif
        // Exactly once per ride, after the save: forced ads and tracking count on it.
        post(.rideEnded(RideResult(map: mapID, reward: ride.reward, coins: ride.coins, progress: ride.progress, distance: ride.distance, time: ride.time,
                                   finished: s.finished, firstFinish: firstFinish, newBest: sum.newBest, stars: after.stars, flakes: ride.flakes,
                                   fellAt: fellAt, minutesOnMap: store.map(mapID).minutes, rideNumberOnMap: after.runs)))
        if showCard { phase = s.finished ? .levelComplete : .results }
    }

    /// UI tests: play a whole run instantly with the bot and open its result screen.
    func previewRun(sling: Int? = nil, sled: Int? = nil, secondPushOffer: Bool = false, crash: Bool = false, stopAt: Double? = nil) {
        sim = Self.makeSim(course: course, v2: courseV2, sling: sling ?? store.gear(.sling, on: mapID), sled: sled ?? store.gear(.sled, on: mapID),
                           income: store.gear(.income, on: mapID), power: 1.0)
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
        postFrame(0)                    // map extras draw from the last frame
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
