// FreeBoxGift.swift
// Sling Summit — taking the free box: which map gets the coins, one write to disk, and the 20-second switch for testers.
// The rules are in SummitRules/FreeBox.swift. Owner: agent 4 (docs/OWNERS.md)

import Foundation

/// What was in the box that was just opened. The coins are saved already.
struct FreeBoxGift: Equatable {
    /// The map that got the coins; nil = the box held a Magnet.
    var map: String?
    var coins = 0
    /// The current map is fully upgraded: the coins went to the newest open map.
    var elsewhere = false
    /// 1 = the first free box ever. Extra boxes from videos don't count.
    var number = 0
    /// The app was closed on the open box: only the extra box is still to come.
    var again = false
}

/// The clock no setting changes (BoxClock), and a random name for this phone. Both logs stay on this device.
@MainActor
enum DeviceClock {
    private static let logKey = "freeBox.bootLog", deviceKey = "freeBox.device"

    static func read() -> BoxClock {
        let d = UserDefaults.standard
        var log = d.data(forKey: logKey).flatMap { try? JSONDecoder().decode(BootLog.self, from: $0) }
        // this one goes on while the phone sleeps
        let uptime = Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9
        let now = BootLog.read(&log, uptime: uptime)
        if let data = try? JSONEncoder().encode(log) { d.set(data, forKey: logKey) }
        return now
    }

    static let device: String = {
        if let id = UserDefaults.standard.string(forKey: deviceKey) { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: deviceKey)
        return id
    }()
}

extension GameStore {
    /// What the next free box holds.
    var freeBoxPrize: FreeBox.Prize {
        let maps = catalog.levels.filter { unlocked($0.id) }.map(\.mapID)
        return FreeBox.prize(current: currentMap, openMaps: maps) { self.map($0) }
    }

    /// Takes the box: coins, timer and counters go to disk in one write, before any animation. nil: it isn't ready.
    func takeFreeBox(now: Date = .now) -> FreeBoxGift? {
        let clock = DeviceClock.read()
        var s = save
        var box = s.freeBox
        var gift = FreeBoxGift()
        switch freeBoxPrize {
        case .coins(let id):
            var m = s.maps[id] ?? MapSave()
            guard let coins = FreeBox.take(&box, into: &m, mapID: id, ridesEver: s.ridesEver, now: now, clock: clock) else { return nil }
            s.maps[id] = m
            gift.map = id
            gift.coins = coins
            gift.elsewhere = id != currentMap
        case .magnet:
            guard FreeBox.markTaken(&box, ridesEver: s.ridesEver, now: now, clock: clock) else { return nil }
            s.boosters["magnet", default: 0] += 1
        }
        box.extra?.device = DeviceClock.device
        s.freeBox = box
        gift.number = box.taken
        save = s
        return gift
    }

    /// The open box still has its extra box.
    var extraBoxWaiting: Bool { FreeBox.waitingExtra(save.freeBox, device: DeviceClock.device) != nil }

    /// The app was closed on the open box: its extra box, if it was neither used nor turned down with DONE. Comes back once;
    /// that is saved here, before the offer shows.
    func offerExtraAgain() -> FreeBoxGift? {
        var box = save.freeBox
        guard let e = FreeBox.offerAgain(&box, device: DeviceClock.device) else { return nil }
        save.freeBox = box
        return FreeBoxGift(map: e.map, coins: e.coins, elsewhere: e.map != nil && e.map != currentMap, number: save.freeBox.taken, again: true)
    }

    /// One more box with the same content, only after the video is confirmed. The save knows what is in it and whether it is
    /// still there. False: it was used already.
    func takeExtraBox() -> Bool {
        var s = save
        var box = s.freeBox
        guard let e = FreeBox.waitingExtra(box, device: DeviceClock.device), FreeBox.markExtra(&box) else { return false }
        if let id = e.map {
            var m = s.maps[id] ?? MapSave()
            m.coins += e.coins
            s.maps[id] = m
        } else {
            s.boosters["magnet", default: 0] += 1
        }
        s.freeBox = box
        save = s
        return true
    }

    /// DONE: the extra box is gone until the next free box.
    func closeFreeBox() {
        var box = save.freeBox
        if FreeBox.markExtra(&box) { save.freeBox = box }
    }
}

#if TESTER_MAX
/// Tester builds only (Settings › Tester): the box is ready after 20 seconds instead of 15 minutes.
@MainActor
enum FreeBoxTester {
    /// The switch writes this key (@AppStorage in SettingsView).
    static let key = "tester.fastBox"
    /// At app start and whenever a setting changes. True: the time changed, plan the message again.
    static func apply() -> Bool {
        let wanted: TimeInterval = UserDefaults.standard.bool(forKey: key) ? 20 : FreeBox.normalInterval
        defer { FreeBox.interval = wanted }
        return FreeBox.interval != wanted
    }
}
#endif
