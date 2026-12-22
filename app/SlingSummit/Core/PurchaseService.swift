// PurchaseService.swift
// Sling Summit — purchases (StoreKit 2). What a purchase gives: PurchaseLedger.swift.
// Owner: agent 7 (docs/OWNERS.md)

import Foundation
import Combine
import StoreKit
import UIKit

// MARK: - Purchases (StoreKit 2)

/// Every transaction goes through `settle`: grant, write the save, remember the transaction, and only then finish it.
/// If the app closes in between, the App Store delivers the transaction again at the next launch.
@MainActor
final class PurchaseService: ObservableObject {
    static let shared = PurchaseService()
    @Published private(set) var products: [String: Product] = [:]
    @Published private(set) var entitlements: Set<String> = []
    private var ledger = PurchaseLedgerFile.load()
    private var updates: Task<Void, Never>? = nil
    /// The Club just bought here: the App Store's own list can lag behind by a moment.
    private var newClub: (id: String, until: Date)? = nil
    /// The real save. Nil only before RootView has started `AppParts`; then transactions stay open and come again.
    private var store: GameStore? { AppParts.saves as? GameStore }

    func start() {
        guard updates == nil else { return }
        // purchases approved later (Ask to Buy), made on another device, renewed, refunded, or interrupted last time
        updates = Task { [weak self] in
            for await r in StoreKit.Transaction.updates {
                guard case .verified(let t) = r else { continue }
                await self?.settle(t)
                await self?.refreshEntitlements()
            }
        }
        Task { await load() }
        Task { await refreshEntitlements() }
        // a subscription that ends sends no message: look again whenever the player comes back
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.refreshEntitlements() }
        }
    }

    func load() async {
        if let ps = try? await Product.products(for: Products.all) {
            products = Dictionary(uniqueKeysWithValues: ps.map { ($0.id, $0) })
        }
    }

    private func settle(_ t: StoreKit.Transaction) async {
        guard let store else { return }
        if t.revocationDate != nil, newClub?.id == t.productID { newClub = nil }
        var save = store.save
        let outcome = ledger.grant(PurchaseRecord(id: t.id, originalID: t.originalID, productID: t.productID,
                                                  quantity: t.purchasedQuantity, revoked: t.revocationDate != nil), to: &save)
        guard outcome != .unknownProduct else { return }
        if save != store.save { store.save = save }                  // on disk before the next line
        if outcome == .granted { PurchaseLedgerFile.save(ledger) }
        await t.finish()
    }

    func refreshEntitlements() async {
        var owned = Set<String>()
        for await r in StoreKit.Transaction.currentEntitlements {
            if case .verified(let t) = r, t.revocationDate == nil { owned.insert(t.productID) }
        }
        // first what was paid but never granted, so that a new Starter Pack is not mistaken for a restored one
        for await r in StoreKit.Transaction.unfinished {
            if case .verified(let t) = r { await settle(t) }
        }
        if let c = newClub, c.until > .now { owned.insert(c.id) }
        var periods: [DateInterval] = []
        if !owned.isDisjoint(with: Products.club) {
            for await r in StoreKit.Transaction.all {
                guard case .verified(let t) = r, Products.club.contains(t.productID), t.revocationDate == nil,
                      let end = t.expirationDate, end > t.purchaseDate else { continue }
                periods.append(DateInterval(start: t.purchaseDate, end: end))
            }
        }
        entitlements = owned
        guard let store else { return }
        ledger = ledger.merged(with: PurchaseLedgerFile.load())      // iCloud may have arrived since the launch
        let before = ledger
        var save = store.save
        ledger.sync(owned: owned, clubPeriods: periods, to: &save)
        if save != store.save { store.save = save }
        if ledger != before { PurchaseLedgerFile.save(ledger) }
    }

    enum Outcome { case success, cancelled, pending, failed(String) }

    /// On success the items are already in the save.
    func buy(_ id: String) async -> Outcome {
        guard let p = products[id] else { return .failed("This item is not on sale right now. You were not charged.") }
        do {
            switch try await p.purchase() {
            case .success(let v):
                guard case .verified(let t) = v else { return .failed("The App Store could not verify this purchase.") }
                if Products.club.contains(id), let until = t.expirationDate { newClub = (id, until) }
                await settle(t)
                await refreshEntitlements()
                return .success
            case .userCancelled: return .cancelled
            case .pending: return .pending
            @unknown default: return .failed("The App Store gave no clear answer. If you were charged, your items arrive by themselves.")
            }
        } catch { return .failed("\(error.localizedDescription) If you were charged, your items arrive by themselves.") }
    }

    /// Everything that can come back is in the save when this returns.
    func restore() async -> Bool {
        do { try await AppStore.sync() } catch { return false }
        await refreshEntitlements()
        return true
    }

    var clubActive: Bool { !entitlements.isDisjoint(with: Products.club) }
}
