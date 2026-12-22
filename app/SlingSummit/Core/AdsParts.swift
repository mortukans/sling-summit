// AdsParts.swift
// Sling Summit — connects the ad network to the rest of the app: RewardVideos and the forced ads' rules.
// Owner: agent 9 (docs/OWNERS.md)

import Combine
import Observation
import UIKit

/// Started once by AppParts.
@MainActor
enum Ads {
    static let stage = AdStage()
    private static var lastRide = ForcedAdState()
    private static var network: AnyCancellable?

    static func start(store: GameStore) {
        AppParts.videos = GameVideos(source: AdService.shared, stage: stage, isClub: { [weak store] in store?.save.clubActive ?? false })
        lastRide.ridesSinceLast = store.save.runsSinceInterstitial
        GameEvents.shared.listen { [weak store] e in
            if let store { hear(e, store) }
        }
        guard !AdsConfig.isTesting else { return }
        network = NetworkMonitor.shared.$online.sink { AdService.shared.networkChanged(online: $0) }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in AdService.shared.loadAds() }
        }
    }

    private static func hear(_ e: GameEvent, _ store: GameStore) {
        switch e {
        case .rideEnded(let r):
            lastRide.rideEnded(map: r.map, firstFinish: r.firstFinish, levelOneFinished: levelOneFinished(store), minutesPlayed: Tracking.minutesPlayed)
            keepCount(store)
        case .boxOpened, .boxSecond: lastRide.boxOpened()
        case .screen(let name) where name != "ride": AdService.shared.prepareAgainIfNeeded()
        default: break
        }
    }

    // MARK: forced ads

    static func forcedAdMayShow(_ store: GameStore, goingHome: Bool) -> Bool {
        let boxWaiting = goingHome && FreeBox.remaining(store.freeBox, ridesEver: store.ridesEver) == 0
        return lastRide.mayShow(levelOneFinished: levelOneFinished(store), minutesPlayed: Tracking.minutesPlayed,
                                boxWaiting: boxWaiting, adsRemoved: store.save.purchasedNoAds || store.save.clubActive)
    }
    static func forcedAdShown(_ store: GameStore) {
        lastRide.shown()
        keepCount(store)
        Tracking.forcedAdShown()
    }
    private static func keepCount(_ store: GameStore) {
        if store.save.runsSinceInterstitial != lastRide.ridesSinceLast { store.save.runsSinceInterstitial = lastRide.ridesSinceLast }
    }
    private static func levelOneFinished(_ store: GameStore) -> Bool {
        store.map(allMaps[0].id).finished || store.progress(TrackV2.summitId).finished
    }
}

// MARK: - One ad at a time

/// The only door to a full-screen ad, chosen or forced. `videoEnded` always follows `videoStarted`.
@MainActor @Observable
final class AdStage {
    private(set) var busy = false

    /// False when another ad is on: then show nothing.
    func enter() -> Bool {
        guard !busy else { return false }
        busy = true
        GameEvents.shared.post(.videoStarted)
        return true
    }
    func leave() {
        guard busy else { return }
        busy = false
        GameEvents.shared.post(.videoEnded)
    }

    /// Runs `then` exactly once: at once without an ad, or after the ad. A tap while an ad is on (a double tap, or HOME
    /// after TRY AGAIN) is ignored, so nothing starts behind the ad. `ad` is asked only when no other ad is on.
    func leaveResults(ad: () -> (() async -> Void)?, then: @escaping () -> Void) {
        guard !busy else { return }
        guard let show = ad(), enter() else { then(); return }
        Task {
            await show()
            leave()
            then()
        }
    }
}

// MARK: - Videos the player chooses

/// Where the videos come from: AdService, or a stand-in in unit tests.
@MainActor protocol VideoSource: AnyObject {
    var videoReady: Bool { get }
    func showVideo(_ place: VideoPlace) async -> Bool        // true only when the network confirmed the reward
}

/// The real RewardVideos. A view that calls `isReady` in its body updates by itself when a video arrives or the phone goes offline.
@MainActor
final class GameVideos: RewardVideos {
    private let source: VideoSource, stage: AdStage, isClub: () -> Bool

    init(source: VideoSource, stage: AdStage, isClub: @escaping () -> Bool) {
        self.source = source; self.stage = stage; self.isClub = isClub
    }

    /// Summit Club: always, without a video.
    func isReady(_ place: VideoPlace) -> Bool { isClub() || (!stage.busy && source.videoReady) }

    func play(_ place: VideoPlace) async -> Bool {
        if isClub() { return true }
        guard source.videoReady, stage.enter() else { return false }
        let rewarded = await source.showVideo(place)
        Tracking.videoPlayed(place, rewarded: rewarded)
        stage.leave()
        return rewarded
    }
}

// MARK: - One ad, loaded early

/// Holds one loaded ad. Fetches the next one early, tries again after a failure (15 s, 30 s … 5 min)
/// and replaces an ad before Google lets it expire (1 hour).
@MainActor
final class AdSlot<Ad> {
    private let load: () async throws -> Ad
    private let mayLoad: () -> Bool
    private let changed: (Bool) -> Void
    private var ad: Ad?
    private var loading = false
    private var failures = 0
    private var later: Task<Void, Never>?

    init(load: @escaping () async throws -> Ad, mayLoad: @escaping () -> Bool, changed: @escaping (Bool) -> Void) {
        self.load = load; self.mayLoad = mayLoad; self.changed = changed
    }

    var isFull: Bool { ad != nil }

    func fill() {
        guard ad == nil, !loading, mayLoad() else { return }
        loading = true
        Task {
            let new = try? await load()
            loading = false
            ad = new
            if new != nil {
                failures = 0
                changed(true)
                again(after: 55 * 60, replace: true)
            } else {
                again(after: min(300, 15 * pow(2, Double(failures))), replace: false)
                failures += 1
            }
        }
    }

    /// The ad to show now. Each one can be shown once.
    func take() -> Ad? {
        guard let a = ad else { return nil }
        later?.cancel()
        ad = nil
        changed(false)
        return a
    }

    private func again(after seconds: Double, replace: Bool) {
        later?.cancel()
        later = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            if replace { _ = self.take() }
            self.fill()
        }
    }
}
