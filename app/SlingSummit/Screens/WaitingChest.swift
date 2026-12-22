// WaitingChest.swift
// Sling Summit — the first-finish chest waits in the save until it is opened: after NEXT, after HOME, and after the app was
// closed on the Level complete card. ChestOpenView pays it and marks it as opened, once.
// Owner: agent 3 (docs/OWNERS.md)

import SwiftUI

extension GameStore {
    /// The first finished level whose chest was never opened. Read from the save, never remembered anywhere else.
    var waitingChest: String? {
        catalog.levels.first { progress($0.id).finished && !save.chestsOpened.contains($0.id) }?.id
    }
}

extension Router {
    /// Home, with a waiting chest on top.
    func goHome(_ store: GameStore) {
        go(.home)
        if let id = store.waitingChest { show(.chest(id)) }
    }
}

extension View {
    /// For Home: opens a waiting chest as soon as no other card is open. Several chests open one after the other.
    func opensWaitingChest() -> some View { modifier(WaitingChestOpener()) }
}

private struct WaitingChestOpener: ViewModifier {
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    func body(content: Content) -> some View {
        content.task(id: router.overlay == nil) {
            // Home first; a card that opens together with it (daily gift, upgrade) goes before the chest
            do { try await Task.sleep(nanoseconds: 400_000_000) } catch { return }
            guard router.route == .home, router.overlay == nil, let id = store.waitingChest else { return }
            router.show(.chest(id))
        }
    }
}
