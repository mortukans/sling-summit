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
}

extension GameStore {
    /// What the next free box holds.
    var freeBoxPrize: FreeBox.Prize {
        let maps = catalog.levels.filter { unlocked($0.id) }.map(\.mapID)
        return FreeBox.prize(current: currentMap, openMaps: maps) { self.map($0) }
    }

    /// Takes the box: coins, timer and counters go to disk in one write, before any animation. nil: it isn't ready.
    func takeFreeBox(now: Date = .now) -> FreeBoxGift? {
        var s = save
        var box = s.freeBox
        var gift = FreeBoxGift()
        switch freeBoxPrize {
        case .coins(let id):
            var m = s.maps[id] ?? MapSave()
            guard let coins = FreeBox.take(&box, into: &m, ridesEver: s.ridesEver, now: now) else { return nil }
            s.maps[id] = m
            gift.map = id
            gift.coins = coins
            gift.elsewhere = id != currentMap
        case .magnet:
            guard FreeBox.markTaken(&box, ridesEver: s.ridesEver, now: now) else { return nil }
            s.boosters["magnet", default: 0] += 1
        }
        s.freeBox = box
        gift.number = box.taken
        save = s
        return gift
    }

    /// One more box with the same content, only after the video is confirmed. False: it was used already.
    func takeExtraBox(_ gift: FreeBoxGift) -> Bool {
        var s = save
        var box = s.freeBox
        guard FreeBox.markExtra(&box) else { return false }
        if let id = gift.map {
            var m = s.maps[id] ?? MapSave()
            m.coins += gift.coins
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
        guard save.freeBox.extraAvailable else { return }
        save.freeBox.extraAvailable = false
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
