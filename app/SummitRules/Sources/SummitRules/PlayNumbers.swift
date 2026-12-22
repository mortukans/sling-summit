// PlayNumbers.swift
// Sling Summit — pure parts of the ads and tracking work: the forced-ad counter, the play clock, the numbers the owner
// wants to see, and the check for a newer price file. No Apple framework, tested with `swift test`.
// Owner: agent 9 (docs/OWNERS.md)

import Foundation

// MARK: - Forced ads

/// What ForcedAds.mayShow needs to know about the last ride.
/// Rides count only once forced ads are allowed at all, so a new player gets "every 3rd run" from then on,
/// not an ad at the first exit after level 1.
struct ForcedAdState: Equatable {
    var ridesSinceLast = 0
    private(set) var firstFinishJustNow = false
    private(set) var boxJustOpened = false

    /// `levelOneFinished` and `minutesPlayed` as they are after the ride.
    mutating func rideEnded(map: String, firstFinish: Bool, levelOneFinished: Bool, minutesPlayed: Double) {
        firstFinishJustNow = firstFinish
        boxJustOpened = false
        let finishedLevelOneNow = firstFinish && map == allMaps[0].id
        ridesSinceLast = levelOneFinished && !finishedLevelOneNow && minutesPlayed >= 10 ? ridesSinceLast + 1 : 0
    }
    mutating func boxOpened() { boxJustOpened = true }
    mutating func shown() { ridesSinceLast = 0 }

    /// `boxWaiting`: the player is on the way to Home and the free box stands there, ready.
    func mayShow(levelOneFinished: Bool, minutesPlayed: Double, boxWaiting: Bool, adsRemoved: Bool) -> Bool {
        ForcedAds.mayShow(levelOneFinished: levelOneFinished, minutesPlayed: minutesPlayed, ridesSinceLast: ridesSinceLast,
                          firstFinishJustNow: firstFinishJustNow, freeBoxJustBeforeOrAfter: boxJustOpened || boxWaiting,
                          adsRemoved: adsRemoved)
    }
}

// MARK: - Play clock

/// Playing time: menus count, breaks don't. Every event and every ride frame is a sign of life; a longer silence
/// counts as `longestGap` seconds at most.
struct PlayClock {
    static let longestGap = 60.0
    private var last: Double?
    private var seconds = 0.0
    /// Counted, but not taken yet.
    var minutes: Double { seconds / 60 }

    mutating func activity(at now: Double) {
        if let last, now > last { seconds += min(now - last, Self.longestGap) }
        last = now
    }
    /// The app goes away or a video starts: nothing counts until the next activity.
    mutating func stop(at now: Double) { activity(at: now); last = nil }
    mutating func take() -> Double { defer { seconds = 0 }; return minutes }
}

// MARK: - The numbers (1-DEVELOPER.md, "Track these numbers")

struct PlayNumbers: Codable, Equatable {
    var maps: [String: OneMap] = [:]
    var days: [String: OneDay] = [:]                  // key "2026-12-22". The last key = the day the player stopped
    var answers: [Answer] = []                        // our own question about notifications
    var messagesSwitchedOn = 0, messagesSwitchedOff = 0
    var videos: [String: Video] = [:]                 // key: VideoPlace
    var forcedAds = 0

    struct OneMap: Codable, Equatable {
        var rides = 0, finishes = 0
        var minutes = 0.0                             // from the first ride to the first finish, then it stands still
        var ridesToFirstFinish: Int?, minutesToFirstFinish: Double?
        var endedAt: [Int: Int] = [:]                 // where rides end without a finish: 5 % slices of the map
        var fellAt: [Int: Int] = [:]                  // the same, only wipeouts and traps
        var doubleOffered = 0, doubleUsed = 0
        init() {}
    }
    struct OneDay: Codable, Equatable {
        var rides = 0, minutes = 0.0, boxes = 0, secondBoxes = 0
        init() {}
    }
    struct Answer: Codable, Equatable { let box: Int, yes: Bool }
    struct Video: Codable, Equatable {
        var started = 0, rewarded = 0
        init() {}
    }

    init() {}

    static func day(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// A ride begins. The minutes of a map count from its first ride.
    mutating func rideStarted(map: String) { if maps[map] == nil { maps[map] = OneMap() } }

    mutating func played(minutes: Double, map: String, day: String) {
        days[day, default: OneDay()].minutes += minutes
        if let m = maps[map], m.finishes == 0 { maps[map]?.minutes += minutes }
    }

    /// Call `played` for the last minutes before `hear(.rideEnded)`.
    mutating func hear(_ e: GameEvent, day: String) {
        switch e {
        case .rideEnded(let r):
            days[day, default: OneDay()].rides += 1
            var m = maps[r.map] ?? OneMap()
            m.rides += 1
            if r.finished {
                m.finishes += 1
                if r.firstFinish { m.ridesToFirstFinish = m.rides; m.minutesToFirstFinish = m.minutes }
            } else {
                m.endedAt[Self.slice(r.progress), default: 0] += 1
                if let p = r.fellAt { m.fellAt[Self.slice(p), default: 0] += 1 }
            }
            maps[r.map] = m
        case .boxOpened: days[day, default: OneDay()].boxes += 1
        case .boxSecond: days[day, default: OneDay()].secondBoxes += 1
        case .notificationQuestion(let box, let yes): answers.append(Answer(box: box, yes: yes))
        case .notifications(let on): if on { messagesSwitchedOn += 1 } else { messagesSwitchedOff += 1 }
        default: break
        }
    }
    mutating func doubleOffered(map: String) { maps[map, default: OneMap()].doubleOffered += 1 }
    mutating func doubleUsed(map: String) { maps[map, default: OneMap()].doubleUsed += 1 }
    mutating func video(_ place: VideoPlace, rewarded: Bool) {
        videos[place.rawValue, default: Video()].started += 1
        if rewarded { videos[place.rawValue, default: Video()].rewarded += 1 }
    }

    private static func slice(_ p: Double) -> Int { p.isFinite ? min(19, max(0, Int(p * 20))) : 0 }

    /// For reading on the phone. `plan`: planned minutes per map.
    func text(plan: [String: Double] = [:]) -> String {
        func places(_ d: [Int: Int]) -> String {
            d.isEmpty ? "-" : d.sorted { $0.key < $1.key }.map { "\($0.key * 5) %: \($0.value)" }.joined(separator: ", ")
        }
        func number(_ d: Double) -> String { String(format: "%.1f", d) }
        var out: [String] = []
        for entry in allMaps {
            guard let m = maps[entry.id] else { continue }
            out.append(entry.name.uppercased())
            let planned = plan[entry.id].map { ", planned \(number($0))" } ?? ""
            if let rides = m.ridesToFirstFinish, let minutes = m.minutesToFirstFinish {
                out.append("First finish: ride \(rides), \(number(minutes)) minutes\(planned)")
            } else if m.finishes == 0 {
                out.append("Not finished yet: \(m.rides) rides, \(number(m.minutes)) minutes\(planned)")
            }
            out.append("Rides \(m.rides), finished \(m.finishes)")
            out.append("Rides end at: \(places(m.endedAt))")
            out.append("Falls at: \(places(m.fellAt))")
            out.append("DOUBLE IT: offered \(m.doubleOffered), used \(m.doubleUsed)")
            out.append("")
        }
        out.append("DAYS")
        for (day, d) in days.sorted(by: { $0.key < $1.key }) {
            out.append("\(day): \(d.rides) rides, \(number(d.minutes)) minutes, \(d.boxes) boxes, \(d.secondBoxes) second boxes")
        }
        out += ["", "MESSAGES"]
        out.append("Answers: " + (answers.isEmpty ? "-" : answers.map { "box \($0.box) \($0.yes ? "yes" : "no")" }.joined(separator: ", ")))
        out.append("Switched on \(messagesSwitchedOn), off \(messagesSwitchedOff)")
        out += ["", "VIDEOS"]
        for (place, v) in videos.sorted(by: { $0.key < $1.key }) { out.append("\(place): \(v.started) started, \(v.rewarded) rewarded") }
        out.append("Forced ads: \(forcedAds)")
        return out.joined(separator: "\n")
    }
}

// Tolerant, like the save: a field added later must not throw the old numbers away.
private extension KeyedDecodingContainer {
    func value<T: Decodable>(_ key: Key, or old: T) -> T { (try? decodeIfPresent(T.self, forKey: key)) ?? old }
}
extension PlayNumbers {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        maps = c.value(.maps, or: [:]); days = c.value(.days, or: [:]); answers = c.value(.answers, or: [])
        messagesSwitchedOn = c.value(.messagesSwitchedOn, or: 0); messagesSwitchedOff = c.value(.messagesSwitchedOff, or: 0)
        videos = c.value(.videos, or: [:]); forcedAds = c.value(.forcedAds, or: 0)
    }
}
extension PlayNumbers.OneMap {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rides = c.value(.rides, or: 0); finishes = c.value(.finishes, or: 0); minutes = c.value(.minutes, or: 0)
        ridesToFirstFinish = c.value(.ridesToFirstFinish, or: nil); minutesToFirstFinish = c.value(.minutesToFirstFinish, or: nil)
        endedAt = c.value(.endedAt, or: [:]); fellAt = c.value(.fellAt, or: [:])
        doubleOffered = c.value(.doubleOffered, or: 0); doubleUsed = c.value(.doubleUsed, or: 0)
    }
}
extension PlayNumbers.OneDay {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rides = c.value(.rides, or: 0); minutes = c.value(.minutes, or: 0)
        boxes = c.value(.boxes, or: 0); secondBoxes = c.value(.secondBoxes, or: 0)
    }
}
extension PlayNumbers.Video {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        started = c.value(.started, or: 0); rewarded = c.value(.rewarded, or: 0)
    }
}

// MARK: - Newer prices

/// economy/<map>.json from a server: the same file plus "version": 1, 2, 3 … (the file in the app has none = 0).
/// A broken or unsuitable file is refused as a whole, then the one in the app stays.
enum EconomyUpdate {
    private struct Version: Decodable { let version: Int? }
    static func version(_ file: Data) -> Int { ((try? JSONDecoder().decode(Version.self, from: file))?.version) ?? 0 }

    static func newer(_ file: Data, than app: Data) -> MapEconomy? {
        guard version(file) > version(app),
              let new = try? JSONDecoder().decode(MapEconomy.self, from: file),
              let old = try? JSONDecoder().decode(MapEconomy.self, from: app),
              new.level == old.level, new.coinUnit > 0, new.plannedRides > 0, new.targetMinutes > 0 else { return nil }
        for g in Gear.allCases {
            guard let p = new.prices[g.rawValue], p.count == 9, p.allSatisfy({ $0 > 0 }), p == p.sorted() else { return nil }
        }
        return new
    }
}
