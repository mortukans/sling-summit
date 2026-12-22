// GameEvents.swift - THE CONTRACT between the agents. Only the lead changes this file.
//
// Whoever builds a feature POSTS what happened. Sound, haptics and tracking LISTEN. So the sound agent never has to edit
// the ride or a menu, and the ride agent never has to know that sound exists.
import Foundation

/// Once per frame while a ride runs, after the ride step. Sound, trail and speed dial read it.
struct RideFrame {
    var map: String, time: Double, dt: Double
    var d: Double, x: Double, y: Double
    var speed: Double                          // m/s along the track
    var inAir: Bool, surface: String           // "snow", "ice", "deep"
    var platform: String?                      // kind of the platform under Pip, or nil
    var progress: Double, glide: Double        // both 0...1. glide = GlideMeter.remaining
}

struct RideResult {
    var map: String, reward: Int, coins: Int, progress: Double, distance: Double, time: Double
    var finished: Bool, firstFinish: Bool, newBest: Bool, stars: Int, flakes: Int     // flakes: 4 bits
    var fellAt: Double?, minutesOnMap: Double, rideNumberOnMap: Int
}

enum GameEvent {
    // sling
    case pullStarted, pulled(Double), pullCancelled                                     // 0...1, every change
    case launched(power: Double, perfect: Bool)
    // ride
    case coin, target(coins: Int), flake(index: Int), gem
    case takeoff(airTime: Double, kicker: Bool)                                         // airTime = predicted seconds in the air
    case flipStarted, flipReady                                                         // turning over; upright enough to land
    case boost(crystal: Bool), ring, bonk                                               // pad; aurora ring; ran into a platform's wall
    case wheel(caught: Bool)                                                            // Great Wheel: caught, let go
    case landed(airTime: Double, hard: Bool, onTarget: Bool, platform: String?)         // exactly one per landing
    case flip, glideRefilled, glideLow, glideEmpty
    case hit(id: String?), hazardWarning(kind: String, x: Double), hazardPassed(kind: String, x: Double, lastOfSeries: Bool)
    case wipeout                                                                        // landed off balance; rideEnded follows
    case trapFell(id: String), rescued(id: String, paid: Bool)
    case magnet(on: Bool), rocket(on: Bool)
    case bigMoment(String)                                                              // "clockFace", "eruption", "sunshine", "train"
    case rideEnded(RideResult)
    // menus
    case button(Button), card(open: Bool), notEnoughCoins
    case countTick, countEnd, star(Int), doubled(coins: Int)
    case upgraded(Gear, level: Int, map: String), newLook(Gear, look: Int, map: String)
    case boxReady, boxWiggle, boxOpened(number: Int, coins: Int), boxSecond(coins: Int)
    case notificationQuestion(box: Int, yes: Bool), notifications(on: Bool)
    case mapOpened(String), purchase, wear, chestOpened
    case screen(String)                                                                 // "home", "levels", "ride", ...
    case paused(Bool)                                                                   // the ride pauses / goes on
    case videoStarted, videoEnded                                                       // sound fades out and in

    enum Button { case normal, play, back, toggle(on: Bool) }
}

@MainActor final class GameEvents {
    static let shared = GameEvents()
    private var listeners: [(GameEvent) -> Void] = [], frameListeners: [(RideFrame) -> Void] = []
    func listen(_ f: @escaping (GameEvent) -> Void) { listeners.append(f) }             // once, at app start
    func listenFrames(_ f: @escaping (RideFrame) -> Void) { frameListeners.append(f) }
    func post(_ e: GameEvent) { for f in listeners { f(e) } }
    func post(_ f: RideFrame) { for g in frameListeners { g(f) } }
}

/// Videos the player chooses. The ads agent writes the real one; everyone else uses FakeVideos until it is merged.
enum VideoPlace: String { case doubleIt, secondBox, rescue, freeRocket, dailyDouble, secondPush }
@MainActor protocol RewardVideos: AnyObject {
    func isReady(_ place: VideoPlace) -> Bool                  // false: hide the button
    func play(_ place: VideoPlace) async -> Bool               // true only when the reward is confirmed
}
@MainActor final class FakeVideos: RewardVideos {
    func isReady(_ place: VideoPlace) -> Bool { true }
    func play(_ place: VideoPlace) async -> Bool { true }
}

/// The only way to change a save. The save agent writes the real one (on disk); FakeSaves is for previews and tests.
@MainActor protocol Saves: AnyObject {
    func map(_ id: String) -> MapSave
    func change(_ id: String, _ edit: (inout MapSave) -> Void)     // written to disk before it returns
    var freeBox: FreeBoxSave { get set }
    var ridesEver: Int { get set }
    var minutesPlayed: Double { get set }
}
@MainActor final class FakeSaves: Saves {
    private var maps: [String: MapSave] = [:]
    func map(_ id: String) -> MapSave { maps[id] ?? MapSave() }
    func change(_ id: String, _ edit: (inout MapSave) -> Void) { var m = map(id); edit(&m); maps[id] = m }
    var freeBox = FreeBoxSave(), ridesEver = 0, minutesPlayed = 0.0
}

/// The map list. A new map = one line here + its folder. "LEVEL n OF 8" and the stars are counted from it, never typed.
struct MapEntry { let id: String, name: String, teaser: String, hasTraps: Bool }
let allMaps: [MapEntry] = [
    .init(id: "summit", name: "Frostfield Summit", teaser: "", hasTraps: false),
    .init(id: "harbor", name: "Frozen Harbor", teaser: "Hop the containers, leap the lighthouse", hasTraps: false),
    .init(id: "timber", name: "Timber Mill Run", teaser: "Ride the Great Wheel", hasTraps: false),
    .init(id: "aurora", name: "Crystal Observatory", teaser: "Fly through 17 rings of light", hasTraps: false),
    .init(id: "express", name: "Runaway Express", teaser: "Watch out for the train!", hasTraps: false),
    .init(id: "clockwork", name: "Clockwork Castle", teaser: "Every gear is moving", hasTraps: true),
    .init(id: "boiling", name: "Boiling Point", teaser: "Let the geysers throw you", hasTraps: true),
    .init(id: "stormridge", name: "Storm Ridge", teaser: "Hold on, here comes the wind", hasTraps: true),
]
