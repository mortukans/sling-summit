// FreeBox.swift - rules of the free box: timer, value, when to ask about notifications. Pure logic, NOT compiled.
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
    static let interval: TimeInterval = 15 * 60
    static let rides = 3
    static let notificationID = "freeBox"

    // MARK: Timer
    static func remaining(_ s: FreeBoxSave, ridesEver: Int, now: Date = .now) -> TimeInterval? {
        guard ridesEver > 0 else { return nil }                       // hidden until the first ride is done
        guard let last = s.lastTaken else { return 0 }
        return max(0, interval - now.timeIntervalSince(last))
    }
    /// Call on launch and when the app becomes active: a clock set back must not lock the box.
    static func repairClock(_ s: inout FreeBoxSave, now: Date = .now) {
        if let last = s.lastTaken, last > now { s.lastTaken = now }
    }

    // MARK: Value
    static func value(_ map: MapSave) -> Int {
        let r = map.lastRewards.suffix(3)
        let average = r.isEmpty ? 300 : Double(r.reduce(0, +)) / Double(r.count)
        return Int((Double(rides) * average / 10).rounded()) * 10
    }

    // MARK: Taking it. Save to disk right after this call, before the animation starts.
    static func take(_ s: inout FreeBoxSave, into map: inout MapSave, ridesEver: Int, now: Date = .now) -> Int? {
        guard remaining(s, ridesEver: ridesEver, now: now) == 0 else { return nil }
        let coins = value(map)
        map.coins += coins
        s.lastTaken = now; s.taken += 1; s.extraAvailable = true
        return coins
    }
    /// Call only after the ad network confirms the reward. Pass the same coins the free box had.
    static func takeExtra(_ s: inout FreeBoxSave, into map: inout MapSave, coins: Int) {
        guard s.extraAvailable else { return }
        map.coins += coins; s.extraAvailable = false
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
