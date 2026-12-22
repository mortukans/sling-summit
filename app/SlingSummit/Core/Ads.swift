// Ads.swift
// Sling Summit — AdMob: rewarded videos for the bonus buttons (Triple it, Second Push, free Rocket,
// daily ×2) and one full-screen interstitial (video, image or playable) when leaving the results of
// every 3rd run. No Ads and Summit Club turn the interstitial off; Summit Club also skips rewarded
// videos and gives the reward at once.
//
// Consent: Google's UMP form (EU/UK/CH message set up in AdMob › Privacy & messaging) runs once the
// tutorial is done; ads are requested only when UMP says so. No App Tracking Transparency prompt:
// the app never reads the advertising identifier.
//
// TestFlight and Debug builds use Google's sample ad units, so testers never tap a real ad.
// UI tests and unit tests never touch the SDK: rewarded flows show the short TEST BREAK card instead.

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
}

@MainActor
final class AdService: NSObject, ObservableObject {
    static let shared = AdService()

    enum Placement: String { case tripleIt = "Triple it", secondPush = "Second Push", freeRocket = "Free Rocket", dailyDouble = "Daily ×2" }

    /// Tests only: non-nil while the stand-in TEST BREAK card is on screen.
    @Published var showing: Placement? = nil
    /// Settings shows "Ad privacy choices" when this is true (EEA/UK/CH).
    @Published private(set) var privacyOptionsRequired = false

    private var started = false
    private var gathering = false
    private var interstitial: InterstitialAd?
    private var rewarded: RewardedAd?
    private var loadingInterstitial = false
    private var loadingRewarded = false
    private var testCompletion: ((Bool) -> Void)?
    private var rewardCompletion: ((Bool) -> Void)?
    private var earned = false
    private var afterInterstitial: (() -> Void)?
    private var soundWasOn = true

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
        } catch {
            // keep going: canRequestAds may still be true from an earlier launch
        }
        privacyOptionsRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
        startIfAllowed()
    }

    func presentPrivacyOptions() async {
        try? await ConsentForm.presentPrivacyOptionsForm(from: nil)
        startIfAllowed()
    }

    private func startIfAllowed() {
        guard ConsentInformation.shared.canRequestAds, !started else { return }
        started = true
        MobileAds.shared.start { [weak self] _ in
            Task { @MainActor in self?.loadInterstitial(); self?.loadRewarded() }
        }
    }

    private func loadInterstitial() {
        guard started, interstitial == nil, !loadingInterstitial else { return }
        loadingInterstitial = true
        Task {
            defer { loadingInterstitial = false }
            if let ad = try? await InterstitialAd.load(with: AdsConfig.interstitialID, request: Request()) {
                ad.fullScreenContentDelegate = self
                interstitial = ad
            }
        }
    }

    private func loadRewarded() {
        guard started, rewarded == nil, !loadingRewarded else { return }
        loadingRewarded = true
        Task {
            defer { loadingRewarded = false }
            if let ad = try? await RewardedAd.load(with: AdsConfig.rewardedID, request: Request()) {
                ad.fullScreenContentDelegate = self
                rewarded = ad
            }
        }
    }

    // MARK: rewarded

    /// Summit Club gets the reward without a video. Completion is false when no video could play
    /// (offline, no fill); callers then show their "Video not ready" card.
    func showRewarded(_ p: Placement, club: Bool, completion: @escaping (Bool) -> Void) {
        if club { completion(true); return }
        if AdsConfig.isTesting {
            testCompletion = completion
            showing = p
            return
        }
        guard NetworkMonitor.shared.online, let ad = rewarded, let vc = Self.topViewController() else {
            loadRewarded()
            completion(false)
            return
        }
        rewarded = nil
        earned = false
        rewardCompletion = completion
        muteGame()
        ad.present(from: vc) { [weak self] in
            Task { @MainActor in self?.earned = true }
        }
    }

    /// Tests only: the TEST BREAK card finished or was skipped.
    func finish(rewarded ok: Bool) {
        showing = nil
        let c = testCompletion; testCompletion = nil
        c?(ok)
    }

    // MARK: interstitial

    /// Count a finished run (not the tutorial ride).
    func countRun(_ store: GameStore) {
        store.save.runsSinceInterstitial += 1
    }

    /// Leaving the results: every 3rd run shows one full-screen ad first, then `then` runs.
    /// No Ads, Summit Club, tests, or no ad ready → `then` runs straight away (the count is kept,
    /// so the next exit tries again).
    func betweenRuns(_ store: GameStore, then: @escaping () -> Void) {
        let adFree = store.save.purchasedNoAds || store.save.clubActive
        guard !adFree, !AdsConfig.isTesting,
              store.save.runsSinceInterstitial >= AdRules.interstitialEveryRuns else { then(); return }
        guard NetworkMonitor.shared.online, let ad = interstitial, let vc = Self.topViewController() else {
            loadInterstitial()
            then()
            return
        }
        interstitial = nil
        store.save.runsSinceInterstitial = 0
        afterInterstitial = then
        muteGame()
        ad.present(from: vc)
    }

    // MARK: helpers

    private func muteGame() {
        soundWasOn = Sound.shared.enabled
        Sound.shared.enabled = false
    }

    private func unmuteGame() { Sound.shared.enabled = soundWasOn }

    private func closed() {
        unmuteGame()
        if let c = rewardCompletion {
            rewardCompletion = nil
            let ok = earned
            // let the ad's dismiss animation finish before the reward UI updates
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { c(ok) }
        }
        if let next = afterInterstitial {
            afterInterstitial = nil
            next()
        }
        loadInterstitial()
        loadRewarded()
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
        Task { @MainActor in self.closed() }
    }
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
