// RideController+Rescue.swift
// Sling Summit — a fall into a snow trap (levels 6–8): free rescue, question, or the end of the ride; then the rope.
// RideController calls offerRescue() when a ride ends. Ride3DMechanics calls updateHardMap() every frame.
// Owner: agent 10 (docs/OWNERS.md)

import Foundation

enum RescueRules {
    /// Gems for a rescue. NOT from the hand-off: it names no price. The owner has to decide.
    static let gems = 10
    /// After this many falls at the same spot one rescue there is free.
    static let fallsForFreeRescue = 4
    /// Seconds the rope pulls. The hazards behind the rescue point are announced when it starts.
    static let pullTime = 1.7
}

extension RideController {
    /// The ride has ended. true = Pip lies in a trap and is rescued, or the player is asked: don't show the results yet.
    func offerRescue() -> Bool {
        guard !paid, let v2 = simV2, let trap = v2.trappedIn else { return false }
        GameEvents.shared.post(.trapFell(id: trap.id))
        guard bot == nil, ridesOn(after: trap) else { return false }
        let save = store.map(mapID), spot = Int(v2.progress * 20)      // the same 5 % slices as MapSave.endRide
        if !save.finished, save.failsAtSpot[spot, default: 0] >= RescueRules.fallsForFreeRescue {
            store.change(mapID) { $0.failsAtSpot[spot] = 0 }
            startPull(trap, paid: false)
            return true
        }
        if v2.rescue.freeUsed < freeRescues(save: save, eco: store.economy(mapID)) {
            v2.rescue.freeUsed += 1
            startPull(trap, paid: false)
            return true
        }
        guard !v2.rescue.bought, canPayRescueWithGems || canPayRescueWithVideo else { return false }
        phase = .rescue
        return true
    }

    /// The glide meter still has something left at the rescue point. Without it Pip would stop again at once: such a ride is
    /// over, and nobody may pay gems or watch a video for it.
    func ridesOn(after trap: SnowTrap) -> Bool {
        guard let v2 = simV2, let meter = v2.glide else { return true }
        return meter.remaining(progress: min(1, trap.rescue / v2.finish)) > 0
    }

    var canPayRescueWithGems: Bool { store.save.gems >= RescueRules.gems }
    var canPayRescueWithVideo: Bool { AppParts.videos.isReady(.rescue) }
    /// The card is up (false while the rope pulls).
    var asksForRescue: Bool { phase == .rescue && simV2?.trappedIn != nil }

    func rescueForGems() {
        guard asksForRescue, let v2 = simV2, !v2.rescue.asking, let trap = v2.trappedIn, store.spendGems(RescueRules.gems) else { return }
        v2.rescue.bought = true
        startPull(trap, paid: true)
    }

    func rescueForVideo() {
        guard asksForRescue, let v2 = simV2, !v2.rescue.asking, let trap = v2.trappedIn else { return }
        v2.rescue.asking = true
        Task { @MainActor [weak self] in
            let watched = await AppParts.videos.play(.rescue)
            guard let self, self.simV2 === v2 else { return }
            v2.rescue.asking = false
            guard self.asksForRescue else { return }
            guard watched else { self.finishRide(); return }
            v2.rescue.bought = true
            self.startPull(trap, paid: true)
        }
    }

    func declineRescue() {
        guard asksForRescue, simV2?.rescue.asking == false else { return }
        finishRide()
    }

    // MARK: the rope

    /// The sim is behind the trap at once; what the player sees travels there (`prevState` is what the renderer draws).
    private func startPull(_ trap: SnowTrap, paid: Bool) {
        guard let v2 = simV2 else { return }
        let from = sim.state
        v2.pullOut(of: trap)
        v2.rescue.pull = RescueState.Pull(trap: trap, paid: paid, from: from)
        GameEvents.shared.post(.rescued(id: trap.id, paid: paid))        // now, so the rope sounds while it pulls
        prevState = from
        renderAlpha = 0
        phase = .rescue                          // also when the card was up: the overlay looks again and goes away
    }

    /// Every drawn frame, before the moving things are drawn.
    func updateHardMap(dt: Double, reduceMotion: Bool) {
        guard let v2 = simV2, v2.hardRide != nil else { return }
        postHazardNews(v2)
        guard phase == .rescue, var pull = v2.rescue.pull else { return }
        pull.time += min(dt, 0.1)
        v2.rescue.pull = pull
        let k = pull.time / RescueRules.pullTime
        guard k < 1 else {
            v2.rescue.pull = nil
            prevState = sim.state
            acc = 0; renderAlpha = 0
            phase = .riding
            if pauseAfterRope { pauseAfterRope = false; pause() }
            return
        }
        prevState = Self.onRope(from: pull.from, to: sim.state, k: reduceMotion ? 1 : k, course: v2.c)
        renderAlpha = 0
    }

    /// Up first, then along the track and down onto the deck. Heights are measured from the slope, so he never dips into it.
    static func onRope(from a: RideState, to b: RideState, k: Double, course: CourseV2) -> RideState {
        let along = HazardPoses.ease((k - 0.12) / 0.88), up = HazardPoses.ease(k / 0.55)
        var r = b
        r.d = a.d + (b.d - a.d) * along
        r.x = a.x + (b.x - a.x) * along
        let ha = a.y - course.baseY(a.d), hb = b.y - course.baseY(b.d)
        r.y = course.baseY(r.d) + ha + (hb - ha) * up + 5 * sin(.pi * min(1, max(0, k)))
        return r
    }

    private func postHazardNews(_ v2: RideSimV2) {
        guard !v2.rescue.news.isEmpty else { return }
        for n in v2.rescue.news where n.time > v2.s.t - 0.5 {       // a test ride that jumped ahead must not play them all at once
            switch n.what {
            case .warning(_, let kind, let x): GameEvents.shared.post(.hazardWarning(kind: kind, x: x))
            case .passed(_, let kind, let x, let last): GameEvents.shared.post(.hazardPassed(kind: kind, x: x, lastOfSeries: last))
            }
        }
        v2.rescue.news = []
    }

    // MARK: test screens

    /// UI tests: the question, with Pip at the first trap of the map.
    func previewRescue() {
        guard let trap = simV2?.c.data.hard?.traps.first else { return }
        previewFreeze(at: trap.d0 + 1)          // makes a new sim
        simV2?.trappedIn = trap
        phase = .rescue
    }
}
