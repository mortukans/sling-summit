// Ads.swift
// Sling Summit — AdMob: rewarded videos the player chooses (RewardVideos, see AdsParts.swift) and one full-screen
// interstitial (video, image or playable) when leaving the results, only when ForcedAds.mayShow allows it.
// No Ads and Summit Club turn the interstitial off; Summit Club also gives the rewards without a video.
// Owner: agent 9 (docs/OWNERS.md)
//
// Consent: Google's UMP form (EU/UK/CH message set up in AdMob › Privacy & messaging) runs once the
// tutorial is done; ads are requested only when UMP says so. No App Tracking Transparency prompt:
// the app never reads the advertising identifier.
//
// TestFlight and Debug builds use Google's sample ad units, so testers never tap a real ad.
// UI tests and unit tests never touch the SDK: rewarded videos show the short TEST BREAK card instead.

import Observation
import SwiftUI
import UIKit
import GoogleMobileAds
import UserMessagingPlatform

enum AdsConfig {
    // AdMob › Apps › Sling Summit (ca-app-pub-8093231342012061~5606837748)
    static let realInterstitial = "ca-app-pub-8093231342012061/2381908605"   // "Between runs"
    static let realRewarded     = "ca-app-pub-8093231342012061/8776101577"   // "Bonus rewards"
    // Google's sample units (always fill, never pay)
    static let testInterstitial = "ca-app-pub-3940256099942544/4411468910"
    static let testRewarded     = "ca-app-pub-3940256099942544/1712485313"

    static var useTestUnits: Bool {
        #if DEBUG
        return true
        #else
        return isTestFlight
        #endif
    }
    static var interstitialID: String { useTestUnits ? testInterstitial : realInterstitial }
    static var rewardedID: String { useTestUnits ? testRewarded : realRewarded }

    /// TestFlight (and Xcode) installs carry a sandbox receipt; App Store installs don't.
    static var isTestFlight: Bool { Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt" }
    /// UI tests and unit tests never load the SDK.
    static var isTesting: Bool {
        LaunchConfig.shared.uiTest || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }
    /// UI tests with `-noVideo`: no video is loaded, like in airplane mode. Every video button must be hidden.
    static var testWithoutVideos: Bool { ProcessInfo.processInfo.arguments.contains("-noVideo") }
}

/// What the screens may know about videos. @Observable: a view that asks `isReady` updates by itself.
@MainActor @Observable
final class VideoState {
    var loaded = false
    var online = true
}

@MainActor
final class AdService: NSObject, ObservableObject, VideoSource {
    static let shared = AdService()

    /// Tests only: non-nil while the stand-in TEST BREAK card is on screen.
    @Published var showing: VideoPlace? = nil
    /// Settings shows "Ad privacy choices" when this is true (EEA/UK/CH).
    @Published private(set) var privacyOptionsRequired = false

    let state = VideoState()
    private var started = false
    private var gathering = false
    private var consentFailed = false                              // no answer from Google (offline): ask again later
    private var testVideo: CheckedContinuation<Bool, Never>?
    private var adClosed: CheckedContinuation<Void, Never>?
    private var earned = false
    private var failedToShow = false

    private lazy var interstitials = AdSlot<InterstitialAd>(load: { [unowned self] in
        let ad = try await InterstitialAd.load(with: AdsConfig.interstitialID, request: Request())
        ad.fullScreenContentDelegate = self
        return ad
    }, mayLoad: { [unowned self] in self.started && self.state.online }, changed: { _ in })

    private lazy var videos = AdSlot<RewardedAd>(load: { [unowned self] in
        let ad = try await RewardedAd.load(with: AdsConfig.rewardedID, request: Request())
        ad.fullScreenContentDelegate = self
        return ad
    }, mayLoad: { [unowned self] in self.started && self.state.online }, changed: { [unowned self] in self.state.loaded = $0 })

    // MARK: start

    /// Call after the tutorial. Shows the consent form where the law needs it, then starts the SDK
    /// and preloads one ad of each kind.
    func prepare() async {
        guard !AdsConfig.isTesting, !gathering, !started else { return }
        gathering = true
        defer { gathering = false }
        do {
            try await ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters())
            try await ConsentForm.loadAndPresentIfRequired(from: nil)
            consentFailed = false
        } catch {
            consentFailed = true
            // keep going: canRequestAds may still be true from an earlier launch
        }
        privacyOptionsRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
        startIfAllowed()
    }

    /// The first try was offline: ask again when the player is in a menu, never during a ride.
    func prepareAgainIfNeeded() {
        guard consentFailed, !started, state.online else { return }
        Task { await prepare() }
    }

    func presentPrivacyOptions() async {
        try? await ConsentForm.presentPrivacyOptionsForm(from: nil)
        startIfAllowed()
    }

    private func startIfAllowed() {
        guard ConsentInformation.shared.canRequestAds, !started else { return }
        started = true
        MobileAds.shared.start { [weak self] _ in
            Task { @MainActor in self?.loadAds() }
        }
    }

    /// Does nothing for an ad that is loaded, loading, or not allowed yet.
    func loadAds() {
        guard started else { return }
        interstitials.fill()
        videos.fill()
    }

    func networkChanged(online: Bool) {
        guard state.online != online else { return }
        state.online = online
        if online { loadAds() }
    }

    // MARK: rewarded (VideoSource)

    var videoReady: Bool {
        if AdsConfig.isTesting { return !AdsConfig.testWithoutVideos }
        return state.online && state.loaded
    }

    /// True only when the network confirmed the reward. Closed early, failed or nothing loaded: false.
    func showVideo(_ place: VideoPlace) async -> Bool {
        if AdsConfig.isTesting {
            guard testVideo == nil else { return false }
            return await withCheckedContinuation { c in
                testVideo = c
                showing = place
            }
        }
        guard let vc = Self.topViewController(), let ad = videos.take() else { loadAds(); return false }
        earned = false
        await untilClosed(over: vc) {
            ad.present(from: vc) { [weak self] in
                Task { @MainActor in self?.earned = true }
            }
        }
        // let the ad's dismiss animation finish before the reward appears; a late confirmation still counts
        try? await Task.sleep(for: .milliseconds(200))
        return earned
    }

    /// Tests only: the TEST BREAK card finished or was skipped.
    func finish(rewarded ok: Bool) {
        showing = nil
        let c = testVideo; testVideo = nil
        c?.resume(returning: ok)
    }

    // MARK: interstitial

    /// Leaving the results: when the rules allow it, one full-screen ad first, then `then` runs.
    /// Not allowed, or no ad ready: `then` runs straight away (the count is kept, so the next exit tries again).
    /// `goingHome`: false for Retry and Next. On the way to Home a waiting free box holds the ad back.
    func betweenRuns(_ store: GameStore, goingHome: Bool = true, then: @escaping () -> Void) {
        guard !AdsConfig.isTesting, state.online, Ads.forcedAdMayShow(store, goingHome: goingHome),
              let vc = Self.topViewController(), interstitials.isFull, Ads.stage.enter() else { then(); return }
        guard let ad = interstitials.take() else { Ads.stage.leave(); then(); return }
        Task {
            await untilClosed(over: vc) { ad.present(from: vc) }
            if !failedToShow { Ads.forcedAdShown(store) }
            Ads.stage.leave()
            then()
        }
    }

    // MARK: helpers

    /// Shows an ad and waits until it is gone, also when it could not be shown. Loads the next one meanwhile.
    private func untilClosed(over vc: UIViewController, show: () -> Void) async {
        failedToShow = false
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            adClosed = c
            show()
            loadAds()
            watch(vc)
        }
    }

    private func closed() {
        let c = adClosed; adClosed = nil
        c?.resume()
        loadAds()
    }

    /// Safety net: if the SDK never reports the end, the game must not stay silent and blocked.
    private func watch(_ vc: UIViewController) {
        Task { [weak self] in
            var gone = 0
            while let self, self.adClosed != nil {
                try? await Task.sleep(for: .seconds(1))
                gone = vc.presentedViewController == nil ? gone + 1 : 0
                if gone >= 5 { self.closed() }
            }
        }
    }

    static func topViewController() -> UIViewController? {
        let root = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }.first
        var vc = root
        while let p = vc?.presentedViewController { vc = p }
        return vc
    }
}

extension AdService: FullScreenContentDelegate {
    nonisolated func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        Task { @MainActor in self.closed() }
    }
    nonisolated func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        Task { @MainActor in self.failedToShow = true; self.closed() }
    }
}

// MARK: - Old calls. Delete this block after the merges of agents 2, 3, 4 and 7: they use AppParts.videos.

extension AdService {
    enum Placement {
        case tripleIt, secondPush, freeRocket, dailyDouble
        var place: VideoPlace {
            switch self { case .tripleIt: .doubleIt; case .secondPush: .secondPush; case .freeRocket: .freeRocket; case .dailyDouble: .dailyDouble }
        }
    }
    func showRewarded(_ p: Placement, club: Bool, completion: @escaping (Bool) -> Void) {
        if club { completion(true); return }
        Task { completion(await AppParts.videos.play(p.place)) }
    }
    /// Rides are counted from `rideEnded` (AdsParts.swift).
    func countRun(_ store: GameStore) { }
}

/// Settings row, shown only where consent rules require a way to change choices.
struct AdPrivacyChoicesRow: View {
    @ObservedObject private var ads = AdService.shared
    var body: some View {
        if ads.privacyOptionsRequired {
            Hairline()
            LinkRow(icon: "icon.doc", title: "Ad privacy choices") {
                Task { await ads.presentPrivacyOptions() }
            }
        }
    }
}
