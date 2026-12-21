// GameCenter.swift
// Sling Summit — weekly Free Ride leaderboards (one per world, design § 5.4).
// The boards are recurring in App Store Connect (7 days, Monday 00:00 UTC), the same
// week as FreeRideGenerator.weeklySeed, so everyone on a board rode the same mountain.
// Sign-in is optional: without it the game works the same and the Ranks screen shows
// only the player's own best.

import Foundation
import GameKit

@MainActor
final class GameCenterService: ObservableObject {
    static let shared = GameCenterService()

    struct Row: Identifiable, Hashable {
        let id: String
        let rank: Int
        let name: String
        let meters: Int
        let isMe: Bool
    }

    @Published private(set) var signedIn = false
    @Published private(set) var rows: [WorldTheme: [Row]] = [:]
    @Published private(set) var loading = false

    static func boardID(_ t: WorldTheme) -> String { "lv.slingsummit.weekly.\(t.rawValue)" }

    func start() {
        guard !LaunchConfig.shared.uiTest else { return }
        GKLocalPlayer.local.authenticateHandler = { vc, _ in
            Task { @MainActor in
                if let vc { Self.present(vc) }
                self.signedIn = GKLocalPlayer.local.isAuthenticated
                GKAccessPoint.shared.isActive = false
            }
        }
    }

    /// Weekly mountain rides only: random Free Rides are a different course.
    func submit(meters: Double, theme: WorldTheme) {
        guard GKLocalPlayer.local.isAuthenticated, meters >= 1 else { return }
        Task {
            try? await GKLeaderboard.submitScore(Int(meters), context: 0, player: GKLocalPlayer.local,
                                                 leaderboardIDs: [Self.boardID(theme)])
        }
    }

    func load(_ theme: WorldTheme) async {
        guard GKLocalPlayer.local.isAuthenticated else { return }
        loading = true
        defer { loading = false }
        guard let board = try? await GKLeaderboard.loadLeaderboards(IDs: [Self.boardID(theme)]).first,
              let (me, entries, _) = try? await board.loadEntries(for: .global, timeScope: .allTime, range: NSRange(location: 1, length: 50))
        else { return }
        let myID = GKLocalPlayer.local.gamePlayerID
        var list = entries.filter { $0.rank > 0 && $0.score > 0 }
            .map { Row(id: $0.player.gamePlayerID, rank: $0.rank, name: $0.player.displayName, meters: $0.score, isMe: $0.player.gamePlayerID == myID) }
        if let me, me.rank > 0, me.score > 0, !list.contains(where: { $0.isMe }) {
            list.append(Row(id: me.player.gamePlayerID, rank: me.rank, name: me.player.displayName, meters: me.score, isMe: true))
        }
        rows[theme] = list
    }

    private static func present(_ vc: UIViewController) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.keyWindow?.rootViewController
        while let p = top?.presentedViewController { top = p }
        top?.present(vc, animated: true)
    }
}
