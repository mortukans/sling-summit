// BotPlanner.swift
// Sling Summit — the bot for tests, previews and recordings: follows the course's racing line (validate.py), which
// keeps clear of the oncoming trains, and lets go of the Great Wheel at its perfect angle (`aBot`).
// Owner: agent 2 (docs/OWNERS.md)

import Foundation
@testable import SummitRules

final class BotDriver {
    /// Call once before every `sim.step()`.
    func drive(_ e: RideEngine) { (e as? RideSimV2)?.followLine = true }
}
