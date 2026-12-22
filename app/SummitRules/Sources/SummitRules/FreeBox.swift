// FreeBox.swift - rules of the free box: timer, value, when to ask about notifications. Pure logic.
// Sending the notification: App/FreeBoxNotifications.swift
import Foundation

/// Saved once for the whole game (not per map).
struct FreeBoxSave: Codable, Equatable {
    var lastTaken: Date?                 // nil = never taken
    var taken = 0                        // free boxes only, extra boxes don't count
    var extraAvailable = false           // true from taking a free box until DONE or the extra box
    var messagesOn = true                // the switch in our Settings screen

    init() {}
    /// Tolerant: a field added later must never destroy an old save.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lastTaken = try c.decodeIfPresent(Date.self, forKey: .lastTaken)
        taken = try c.decodeIfPresent(Int.self, forKey: .taken) ?? 0
        extraAvailable = try c.decodeIfPresent(Bool.self, forKey: .extraAvailable) ?? false
        messagesOn = try c.decodeIfPresent(Bool.self, forKey: .messagesOn) ?? true
    }
}

enum FreeBox {
    static let normalInterval: TimeInterval = 15 * 60
    /// Always `normalInterval`, except in tester builds with the 20-second switch (FreeBoxTester in the app).
    static var interval: TimeInterval = normalInterval
    static let rides = 3
    static let notificationID = "freeBox"

    // MARK: Timer
    static func remaining(_ s: FreeBoxSave, ridesEver: Int, now: Date = .now) -> TimeInterval? {
        guard ridesEver > 0 else { return nil }                       // hidden until the first ride is done
        guard let last = s.lastTaken else { return 0 }
        return min(interval, max(0, interval - now.timeIntervalSince(last)))   // never longer than one interval
    }
    /// Call on launch and when the app becomes active: a clock set back must not lock the box.
    static func repairClock(_ s: inout FreeBoxSave, now: Date = .now) {
        if let last = s.lastTaken, last > now { s.lastTaken = now }
    }

    // MARK: What is in it
    enum Prize: Equatable { case coins(map: String), magnet }
    /// The current map's coins. Fully upgraded there: coins for the newest open map that still needs some.
    /// Every open map fully upgraded: one Magnet. `openMaps` in play order, the newest last.
    static func prize(current: String, openMaps: [String], save: (String) -> MapSave) -> Prize {
        if !save(current).fullyUpgraded { return .coins(map: current) }
        if let newest = openMaps.last(where: { !save($0).fullyUpgraded }) { return .coins(map: newest) }
        return .magnet
    }

    // MARK: Value
    static func value(_ map: MapSave) -> Int {
        let r = map.lastRewards.suffix(3)
        let average = r.isEmpty ? 300 : Double(r.reduce(0, +)) / Double(r.count)
        return Int((Double(rides) * average / 10).rounded()) * 10
    }

    // MARK: Taking it. Save to disk right after this call, before the animation starts.
    static func take(_ s: inout FreeBoxSave, into map: inout MapSave, ridesEver: Int, now: Date = .now) -> Int? {
        guard markTaken(&s, ridesEver: ridesEver, now: now) else { return nil }
        let coins = value(map)
        map.coins += coins
        return coins
    }
    /// The box with a Magnet (Prize.magnet): only the timer and the counters. True: give one Magnet.
    static func markTaken(_ s: inout FreeBoxSave, ridesEver: Int, now: Date = .now) -> Bool {
        guard remaining(s, ridesEver: ridesEver, now: now) == 0 else { return false }
        s.lastTaken = now; s.taken += 1; s.extraAvailable = true
        return true
    }
    /// Call only after the ad network confirms the reward. Pass the same coins the free box had.
    static func takeExtra(_ s: inout FreeBoxSave, into map: inout MapSave, coins: Int) {
        if markExtra(&s) { map.coins += coins }
    }
    /// The extra box with a Magnet. True: give one more Magnet.
    static func markExtra(_ s: inout FreeBoxSave) -> Bool {
        guard s.extraAvailable else { return false }
        s.extraAvailable = false
        return true
    }

    // MARK: Our own question: 1st box, not 2nd, 3rd, then every 5th (8, 13, 18 ...)
    static func shouldAsk(taken: Int, alreadyAllowed: Bool) -> Bool {
        guard !alreadyAllowed else { return false }
        return taken == 1 || (taken >= 3 && (taken - 3) % 5 == 0)
    }

    // MARK: Notification: one per taken box, quiet 21:00-9:00
    static func fireDate(taken: Date, calendar: Calendar = .current) -> Date {
        let d = taken.addingTimeInterval(interval), h = calendar.component(.hour, from: d)
        guard h >= 21 || h < 9 else { return d }
        return calendar.nextDate(after: d, matching: DateComponents(hour: 9, minute: 0), matchingPolicy: .nextTime) ?? d
    }
}

extension MapSave {
    /// Sling, Sled and Income are all at level 10: coins are of no use on this map any more.
    var fullyUpgraded: Bool { Gear.allCases.allSatisfy { gear[$0, default: 1] >= 10 } }
}
