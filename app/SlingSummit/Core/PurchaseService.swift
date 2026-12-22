// PurchaseService.swift
// Sling Summit — purchases (StoreKit 2).
// Owner: agent 7 (docs/OWNERS.md)

import Foundation
import SwiftUI
import StoreKit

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
