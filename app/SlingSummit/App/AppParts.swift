// AppParts.swift
// Sling Summit — the shared parts, and the listeners that hear every GameEvent. Started once by RootView.
// Owner: lead (docs/OWNERS.md)

import Foundation

@MainActor
enum AppParts {
    /// The one save (GameStore). Set by RootView before anything runs.
    static var saves: Saves = FakeSaves()
    /// Reward videos the player chooses (agent 9 replaces the fake).
    static var videos: RewardVideos = FakeVideos()

    static func start(store: GameStore) {
        saves = store
        GameSound.start(store: store)       // agent 8: music, sounds, haptics
        Ads.start(store: store)             // agent 9: sets `videos`, forced ads
        Tracking.start(store: store)        // agent 9
        FreeBoxNotifications.start(store: store)   // agent 4
    }
}
