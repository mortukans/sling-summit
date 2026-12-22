// FreeBox.swift - rules of the free box: timer, value, when to ask about notifications. Pure logic.
// Sending the notification: App/FreeBoxNotifications.swift
import Foundation

/// A clock the player can't set: seconds since the app first looked after this start of the device, sleep included. Two of
/// them can only be compared when `boot` is the same: a restart, or another device through iCloud, has its own.
/// It is saved and goes to iCloud, so it never holds the device's uptime itself (Apple's rule 35F9.1: elapsed time only).
struct BoxClock: Codable, Equatable {
    var boot: String
    var seconds: Double
}

/// Makes a BoxClock from the device's uptime. Kept on this device only.
struct BootLog: Codable, Equatable {
    var boot: String
    var first: Double                    // the uptime at the first look after this start
    var last: Double                     // and at the latest look: a smaller one now means the device restarted
    static func read(_ log: inout BootLog?, uptime: Double) -> BoxClock {
        var l = log.flatMap { $0.last <= uptime ? $0 : nil } ?? BootLog(boot: UUID().uuidString, first: uptime, last: uptime)
        l.last = uptime
        log = l
        return BoxClock(boot: l.boot, seconds: uptime - l.first)
    }
}

/// What a box held. map nil = a Magnet.
struct BoxContent: Codable, Equatable {
    var map: String?
    var coins = 0
    var device: String?                  // the phone that opened the box: iCloud must not offer its extra box on a second one
    var offeredAgain = false             // after the app was closed on the open box the offer comes back one time
}

/// Saved once for the whole game (not per map).
struct FreeBoxSave: Codable, Equatable {
    var lastTaken: Date?                 // nil = never taken
    var taken = 0                        // free boxes only, extra boxes don't count
    var extraAvailable = false           // true from taking a free box until DONE or the extra box
    var messagesOn = true                // the switch in our Settings screen
    var extra: BoxContent?               // what the extra box holds, while extraAvailable: it survives a killed app
    var takenClock: BoxClock?            // lastTaken on the clock nobody can set

    init() {}
    /// Tolerant: a field added later must never destroy an old save.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lastTaken = try c.decodeIfPresent(Date.self, forKey: .lastTaken)
        taken = try c.decodeIfPresent(Int.self, forKey: .taken) ?? 0
        extraAvailable = try c.decodeIfPresent(Bool.self, forKey: .extraAvailable) ?? false
        messagesOn = try c.decodeIfPresent(Bool.self, forKey: .messagesOn) ?? true
        extra = (try? c.decodeIfPresent(BoxContent.self, forKey: .extra)) ?? nil
        takenClock = (try? c.decodeIfPresent(BoxClock.self, forKey: .takenClock)) ?? nil
    }
}

enum FreeBox {
    static let normalInterval: TimeInterval = 15 * 60
    /// Always `normalInterval`, except in tester builds with the 20-second switch (FreeBoxTester in the app).
    static var interval: TimeInterval = normalInterval
    static let rides = 3
    static let notificationID = "freeBox"

    // MARK: Timer
    /// With `clock`: the time that really went by. Without it, or when the device restarted: the wall clock.
    static func remaining(_ s: FreeBoxSave, ridesEver: Int, now: Date = .now, clock: BoxClock? = nil) -> TimeInterval? {
        guard ridesEver > 0 else { return nil }                       // hidden until the first ride is done
        guard let last = s.lastTaken else { return 0 }
        let waited = realWait(s, clock: clock) ?? now.timeIntervalSince(last)
        return min(interval, max(0, interval - waited))               // never longer than one interval
    }
    private static func realWait(_ s: FreeBoxSave, clock: BoxClock?) -> TimeInterval? {
        guard let from = s.takenClock, let to = clock, from.boot == to.boot, to.seconds >= from.seconds else { return nil }
        return to.seconds - from.seconds
    }
    /// Call on launch, when the app becomes active and when the clock changes. A clock set back must not lock the box, a
    /// clock set forward must not open it: `lastTaken` follows the time that really went by. After a restart (or with a
    /// save from another device) the wall clock decides once, and from then on the real one again.
    static func repairClock(_ s: inout FreeBoxSave, now: Date = .now, clock: BoxClock? = nil) {
        guard let last = s.lastTaken else { return }
        if let waited = realWait(s, clock: clock) {
            let real = now.addingTimeInterval(-waited)
            if abs(real.timeIntervalSince(last)) > 5 { s.lastTaken = real }        // small corrections by the network don't count
            return
        }
        if last > now { s.lastTaken = now }
        if let clock { s.takenClock = BoxClock(boot: clock.boot, seconds: clock.seconds - max(0, now.timeIntervalSince(last))) }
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
    static func take(_ s: inout FreeBoxSave, into map: inout MapSave, mapID: String? = nil, ridesEver: Int, now: Date = .now,
                     clock: BoxClock? = nil) -> Int? {
        guard markTaken(&s, ridesEver: ridesEver, now: now, clock: clock) else { return nil }
        let coins = value(map)
        map.coins += coins
        s.extra = mapID.map { BoxContent(map: $0, coins: coins) }
        return coins
    }
    /// The box with a Magnet (Prize.magnet): only the timer and the counters. True: give one Magnet.
    static func markTaken(_ s: inout FreeBoxSave, ridesEver: Int, now: Date = .now, clock: BoxClock? = nil) -> Bool {
        guard remaining(s, ridesEver: ridesEver, now: now, clock: clock) == 0 else { return false }
        s.lastTaken = now; s.takenClock = clock; s.taken += 1; s.extraAvailable = true
        s.extra = BoxContent()
        return true
    }
    /// Call only after the ad network confirms the reward. Pass the same coins the free box had.
    static func takeExtra(_ s: inout FreeBoxSave, into map: inout MapSave, coins: Int) {
        if markExtra(&s) { map.coins += coins }
    }
    /// The extra box with a Magnet. True: give one more Magnet.
    static func markExtra(_ s: inout FreeBoxSave) -> Bool {
        guard s.extraAvailable else { return false }
        s.extraAvailable = false; s.extra = nil
        return true
    }
    /// The extra box as the save knows it. nil: used, DONE was tapped, or the box was opened on another phone.
    static func waitingExtra(_ s: FreeBoxSave, device: String? = nil) -> BoxContent? {
        guard s.extraAvailable, let e = s.extra, e.device == device else { return nil }
        return e
    }
    /// The app was closed on the open box: its extra box comes back, once. Save `s` before showing the offer.
    static func offerAgain(_ s: inout FreeBoxSave, device: String? = nil) -> BoxContent? {
        guard let e = waitingExtra(s, device: device), !e.offeredAgain else { return nil }
        s.extra?.offeredAgain = true
        return e
    }

    // MARK: Our own question: 1st box, not 2nd, 3rd, then every 5th (8, 13, 18 ...)
    static func shouldAsk(taken: Int, alreadyAllowed: Bool) -> Bool {
        guard !alreadyAllowed else { return false }
        return taken == 1 || (taken >= 3 && (taken - 3) % 5 == 0)
    }

    // MARK: Notification: one per taken box, quiet 21:00-9:00
    static func fireDate(taken: Date, calendar: Calendar = .current) -> Date {
        let d = taken.addingTimeInterval(interval)
        guard let nine = morning(taken: taken, calendar: calendar) else { return d }
        return calendar.nextDate(after: d, matching: nine, matchingPolicy: .nextTime) ?? d
    }
    /// The box gets ready in the quiet hours: its message comes at the next 9:00 of wherever the player is by then. Only hour
    /// and minute, no date: a date could be over already after a flight east, and the message would never come. It can't come
    /// too early: between taking the box and getting it ready there is no 9:00, or it would be ready in the daytime.
    static func morning(taken: Date, calendar: Calendar = .current) -> DateComponents? {
        let h = calendar.component(.hour, from: taken.addingTimeInterval(interval))
        return h >= 21 || h < 9 ? DateComponents(hour: 9, minute: 0) : nil
    }
}

extension MapSave {
    /// Sling, Sled and Income are all at level 10: coins are of no use on this map any more.
    var fullyUpgraded: Bool { Gear.allCases.allSatisfy { gear[$0, default: 1] >= 10 } }
}
