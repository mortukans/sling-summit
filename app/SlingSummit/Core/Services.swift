// Services.swift
// Sling Summit — haptics, purchases (StoreKit 2), rewarded "ads" and network state.
//
// Ads: there is no ad network in this build. `AdService` shows a clearly labelled
// test break and then grants the reward, so every rewarded flow (Triple it, Second
// Push, free Rocket, daily ×2) can be tested on TestFlight. Interstitials are off
// until AdMob is wired (design § 9.1). Replace `AdService.showRewarded` with the
// Google Mobile Ads SDK call; the callers do not change.

import Foundation
import SwiftUI
import StoreKit
import Network
import UIKit

// MARK: - Haptics (design § 4.4)

@MainActor
enum Haptic {
    static var enabled = true
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let select = UISelectionFeedbackGenerator()
    private static let note = UINotificationFeedbackGenerator()
    private static var lastCoin = Date.distantPast

    static func pullTick() { guard enabled else { return }; select.selectionChanged() }
    static func loaded() { guard enabled else { return }; medium.impactOccurred() }
    static func release() { guard enabled else { return }; heavy.impactOccurred() }
    static func success() { guard enabled else { return }; note.notificationOccurred(.success) }
    static func tap() { guard enabled else { return }; light.impactOccurred() }
    static func coin() {
        guard enabled, Date.now.timeIntervalSince(lastCoin) >= HapticPattern.coinMinInterval else { return }
        lastCoin = .now; light.impactOccurred(intensity: 0.7)
    }
    static func pad() {
        guard enabled else { return }
        medium.impactOccurred(intensity: 0.5)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { medium.impactOccurred(intensity: 0.9) }
    }
    static func hit() {
        guard enabled else { return }
        heavy.impactOccurred()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { rigid.impactOccurred() }
    }
    static func fanfare() {
        guard enabled else { return }
        for i in 0..<3 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.12 * Double(i)) { medium.impactOccurred() } }
    }
}

// MARK: - Network

@MainActor
final class NetworkMonitor: ObservableObject {
    static let shared = NetworkMonitor()
    @Published private(set) var online = true
    private let monitor = NWPathMonitor()
    private init() {
        monitor.pathUpdateHandler = { path in
            let ok = path.status == .satisfied
            Task { @MainActor in NetworkMonitor.shared.online = ok }
        }
        monitor.start(queue: DispatchQueue(label: "net"))
    }
}

// MARK: - Rewarded breaks (test stand-in until AdMob)

@MainActor
final class AdService: ObservableObject {
    static let shared = AdService()
    /// Non-nil while a break is on screen; the root view shows `TestAdView`.
    @Published var showing: Placement? = nil
    private var completion: ((Bool) -> Void)? = nil

    enum Placement: String { case tripleIt = "Triple it", secondPush = "Second Push", freeRocket = "Free Rocket", dailyDouble = "Daily ×2" }

    /// Summit Club skips rewarded ads and gives the reward instantly (design § 9.2).
    func showRewarded(_ p: Placement, club: Bool, completion: @escaping (Bool) -> Void) {
        if club { completion(true); return }
        guard NetworkMonitor.shared.online || LaunchConfig.shared.uiTest else { completion(false); return }
        self.completion = completion
        showing = p
    }
    func finish(rewarded: Bool) {
        showing = nil
        let c = completion; completion = nil
        c?(rewarded)
    }
}

// MARK: - Purchases (StoreKit 2)

@MainActor
final class PurchaseService: ObservableObject {
    static let shared = PurchaseService()
    @Published private(set) var products: [String: Product] = [:]
    @Published private(set) var loaded = false
    @Published private(set) var entitlements: Set<String> = []
    private var updates: Task<Void, Never>? = nil

    func start() {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await r in Transaction.updates { if case .verified(let t) = r { await t.finish(); await self?.refreshEntitlements() } }
        }
        Task { await load(); await refreshEntitlements() }
    }

    func load() async {
        if let ps = try? await Product.products(for: Products.all) {
            products = Dictionary(uniqueKeysWithValues: ps.map { ($0.id, $0) })
        }
        loaded = true
    }

    func refreshEntitlements() async {
        var s = Set<String>()
        for await r in Transaction.currentEntitlements { if case .verified(let t) = r, t.revocationDate == nil { s.insert(t.productID) } }
        entitlements = s
    }

    enum Outcome { case success, cancelled, pending, failed(String) }

    func buy(_ id: String) async -> Outcome {
        guard let p = products[id] else { return .failed("This item is not on sale in the App Store yet.") }
        do {
            switch try await p.purchase() {
            case .success(let v):
                guard case .verified(let t) = v else { return .failed("The App Store could not verify this purchase.") }
                await t.finish(); await refreshEntitlements()
                return .success
            case .userCancelled: return .cancelled
            case .pending: return .pending
            @unknown default: return .failed("Unknown result")
            }
        } catch { return .failed(error.localizedDescription) }
    }

    func restore() async -> Bool {
        do { try await AppStore.sync(); await refreshEntitlements(); return true } catch { return false }
    }

    var clubActive: Bool { entitlements.contains(Products.clubMonthly) || entitlements.contains(Products.clubYearly) }
}
