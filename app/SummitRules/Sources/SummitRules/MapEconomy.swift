// MapEconomy.swift - the per-map economy. Same rules as kit/economy.py. Pure logic, NOT compiled.
import Foundation

enum Gear: String, Codable, CaseIterable { case sling, sled, income }
/// Without this a [Gear: Int] is written as an array in random order instead of {"sling": 1, ...}.
extension Gear: CodingKeyRepresentable {}

/// One file per map: economy/<map>.json, made by kit/economy.py. Load it from the map's own download, never hard-code it.
struct MapEconomy: Codable {
    let level: Int, targetMinutes: Double, plannedRides: Double
    let coinUnit: Double                    // coins paid per point (see ridePoints)
    let prices: [String: [Int]]             // 9 prices: level 1 to 2 ... 9 to 10
    /// nil at level 10 (or if the file has no such price).
    func price(_ g: Gear, from level: Int) -> Int? {
        guard level >= 1, level < MapSave.maxGear, let p = prices[g.rawValue], level <= p.count else { return nil }
        return p[level - 1]
    }

    /// `read` returns the contents of economy/<id>.json. A map without a readable file uses the newest map that has one:
    /// `from` then differs from `map`, and the caller writes that to the log.
    static func find(_ map: String, read: (String) -> Data?) -> (economy: MapEconomy, from: String)? {
        for id in [map] + allMaps.map(\.id).reversed() {
            if let d = read(id), let e = try? JSONDecoder().decode(MapEconomy.self, from: d) { return (e, id) }
        }
        return nil
    }
}

extension KeyedDecodingContainer {
    /// Reading a save: a missing or broken field costs only that field.
    func read<T: Decodable>(_ key: Key, _ fallback: T) -> T { (try? decodeIfPresent(T.self, forKey: key)) ?? fallback }
    /// The same for every entry of a dictionary: one broken entry costs only that entry.
    func readEach<T: Decodable>(_ key: Key, _ fallback: [String: T]) -> [String: T] {
        (try? decodeIfPresent([String: Lossy<T>].self, forKey: key))?.compactMapValues(\.value) ?? fallback
    }
}
struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

/// Saved once per map id. Going back to an old map restores exactly this.
struct MapSave: Codable, Equatable {
    var gear: [Gear: Int] = [.sling: 1, .sled: 1, .income: 1]
    var coins = 0
    var ridesBeforeFirstFinish = 0
    var failsAtSpot: [Int: Int] = [:]       // spot = 5 % slices of the map
    var finished = false
    var ridesSinceVideo = 0                 // +1 after every ride. DOUBLE IT is available from 3; back to 0 when it is used
    var lastRewards: [Int] = []             // the last 3 ride rewards, WITHOUT video doubling (used by the free box)
    var flakes = 0                          // best set of golden flakes, 4 bits: 0b0101 = first and third
    var minutes = 0.0                       // playing time on this map, only while the app is open

    static let maxGear = 10

    init() {}
    /// Tolerant: a missing or broken field costs only that field.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        for (k, level) in c.readEach(.gear, [String: Int]()) { if let g = Gear(rawValue: k) { gear[g] = min(Self.maxGear, max(1, level)) } }
        coins = max(0, c.read(.coins, 0))
        ridesBeforeFirstFinish = c.read(.ridesBeforeFirstFinish, 0)
        failsAtSpot = c.read(.failsAtSpot, [:])
        finished = c.read(.finished, false)
        ridesSinceVideo = c.read(.ridesSinceVideo, 0)
        lastRewards = c.read(.lastRewards, [])
        flakes = c.read(.flakes, 0)
        minutes = c.read(.minutes, 0)
    }
    /// Call once at the end of every ride, before the results appear. fellAt: progress (0...1) where Pip fell into a trap or
    /// wiped out; nil when he finished or the glide meter was empty.
    mutating func endRide(reward: Int, didFinish: Bool, fellAt: Double?) {
        coins += reward; lastRewards = Array((lastRewards + [reward]).suffix(3)); ridesSinceVideo += 1
        if didFinish { finished = true; return }
        if !finished { ridesBeforeFirstFinish += 1; if let p = fellAt { failsAtSpot[Int(p * 20), default: 0] += 1 } }
    }

    var fullyUpgraded: Bool { Gear.allCases.allSatisfy { gear[$0, default: 1] >= Self.maxGear } }
    mutating func maxOut() { for g in Gear.allCases { gear[g] = Self.maxGear } }

    /// Rewards from other places (daily gift, chests, packs): rides x the average of the last 3 rides. 300 a ride before the first one.
    func coins(forRides rides: Double) -> Int {
        let r = lastRewards.suffix(3), average = r.isEmpty ? 300 : Double(r.reduce(0, +)) / Double(r.count)
        return Int((rides * average / 10).rounded()) * 10
    }

    /// Coins in hand + coins already spent on gear. Never goes down while playing: the copy with more is further along.
    func worth(_ eco: MapEconomy) -> Int {
        coins + Gear.allCases.reduce(0) { sum, g in
            sum + (1..<max(1, gear[g, default: 1])).reduce(0) { $0 + (eco.price(g, from: $1) ?? 0) }
        }
    }
    /// The same map on two devices. Gear and coins stay together (from the copy that is further along), so nothing is paid twice.
    func merged(with other: MapSave, eco: MapEconomy) -> MapSave {
        var m = other.worth(eco) > worth(eco) ? other : self
        m.finished = finished || other.finished
        m.flakes = other.flakes.nonzeroBitCount > flakes.nonzeroBitCount ? other.flakes : flakes
        m.minutes = max(minutes, other.minutes)
        m.ridesBeforeFirstFinish = max(ridesBeforeFirstFinish, other.ridesBeforeFirstFinish)
        return m
    }
}

enum DoubleIt {                                                    // DOUBLE IT on the results screen
    static func available(_ s: MapSave) -> Bool { s.ridesSinceVideo >= 3 }          // also hide it when no video is loaded
    /// Only after the ad network confirms the reward. Doesn't touch lastRewards: the free box must not grow.
    static func use(_ s: inout MapSave, reward: Int) { guard available(s) else { return }; s.coins += reward; s.ridesSinceVideo = 0 }
}

enum ForcedAds {                                                   // full-screen ads the player didn't ask for
    static func mayShow(levelOneFinished: Bool, minutesPlayed: Double, ridesSinceLast: Int, firstFinishJustNow: Bool,
                        freeBoxJustBeforeOrAfter: Bool, adsRemoved: Bool) -> Bool {
        !adsRemoved && levelOneFinished && minutesPlayed >= 10 && ridesSinceLast >= 3 && !firstFinishJustNow && !freeBoxJustBeforeOrAfter
    }
}

struct GlideMeter {
    static let start = 0.30, perSled = 0.055, perSling = 0.030, refillCap = 0.15
    static let cleanLanding = 0.004, target = 0.008, flip = 0.015
    private(set) var capacity: Double, refilled = 0.0

    init(save: MapSave, eco: MapEconomy) {
        let late = Double(save.ridesBeforeFirstFinish + 1) - 1.25 * eco.plannedRides
        let help = save.finished ? 0 : min(0.30, max(0, late) * 0.02)          // quiet help, never shown
        capacity = Self.start + Self.perSled * Double(save.gear[.sled, default: 1] - 1)
                 + Self.perSling * Double(save.gear[.sling, default: 1] - 1) + help
    }
    mutating func refill(_ amount: Double) { refilled = min(Self.refillCap, refilled + amount) }
    /// progress = distance / map length. 1 = full, 0 = empty: then slow Pip to a stop within about 40 m, only on the ground.
    func remaining(progress: Double) -> Double { max(0, (capacity + refilled - progress) / (capacity + refilled)) }
}

/// Rescues available in this ride (after a fall into a snow trap).
func freeRescues(save: MapSave, eco: MapEconomy) -> Int {
    guard !save.finished else { return 0 }
    let late = Double(save.ridesBeforeFirstFinish + 1) - 1.25 * eco.plannedRides
    return late >= 0 ? 1 + Int(late / 2) : 0
}   // plus one, whenever failsAtSpot[spot] has reached 4; reset that spot afterwards

/// points = coins picked up + landing target coins + 100 x progress (0...1)
func rideReward(points: Double, incomeLevel: Int, eco: MapEconomy) -> Int {
    Int((points * eco.coinUnit * (1 + 0.12 * Double(incomeLevel - 1))).rounded())
}
