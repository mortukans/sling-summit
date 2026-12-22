// Tracking.swift
// Sling Summit — counts what 1-DEVELOPER.md "Track these numbers" asks for, by listening to GameEvents.
// Nothing leaves the phone: the numbers go into one local file that tester builds can show and share (Screens/NumbersPage.swift).
// Owner: agent 9 (docs/OWNERS.md)

import QuartzCore
import UIKit

/// Gets the numbers after every change that matters. Today only the file on this phone. An analytics service would be a second
/// one in `Tracking.outputs`, and would need the owner's OK, a new privacy label and docs/privacy.html.
@MainActor protocol NumbersOutput { func changed(_ n: PlayNumbers) }

/// Started once by AppParts.
@MainActor
enum Tracking {
    private(set) static var numbers = PlayNumbers()
    private static var outputs: [NumbersOutput] = []
    private static weak var store: GameStore?
    private static var clock = PlayClock()
    private static var map = allMaps[0].id           // where the time goes
    private static var riding = false
    private static var rideMap = allMaps[0].id       // the last ride
    private static var offerOpen = false             // results are coming: was DOUBLE IT on them?

    /// Playing time ever, up to this moment. This is the only place that writes `store.minutesPlayed`.
    static var minutesPlayed: Double { (store?.minutesPlayed ?? 0) + clock.minutes }

    static func start(store: GameStore) {
        self.store = store
        map = store.currentMap
        if !AdsConfig.isTesting {                    // tests count in memory only
            let file = NumbersFile()
            numbers = file.read() ?? PlayNumbers()
            outputs = [file]
        }
        GameEvents.shared.listen { hear($0) }
        GameEvents.shared.listenFrames { hear($0) }
        clock.activity(at: CACurrentMediaTime())
        NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { pause() }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { clock.activity(at: CACurrentMediaTime()) }
        }
    }

    /// "Reset everything": the next ride is the first one of a new measurement. Also empties the file.
    /// Goes together with the reset of the save, before or after it.
    static func reset() {
        numbers = PlayNumbers()
        clock = PlayClock()                          // time not saved yet belongs to the old measurement
        clock.activity(at: CACurrentMediaTime())
        map = allMaps[0].id
        rideMap = map
        riding = false
        offerOpen = false
        send()
    }

    // MARK: listening

    private static func hear(_ f: RideFrame) {
        clock.activity(at: CACurrentMediaTime())
        guard !riding || f.map != map else { return }
        keepTime()                                   // the menu time before belongs to the old map
        riding = true
        map = f.map
        numbers.rideStarted(map: f.map)
    }

    private static func hear(_ e: GameEvent) {
        let now = CACurrentMediaTime()
        if case .videoStarted = e { clock.stop(at: now) } else { clock.activity(at: now) }
        switch e {
        case .rideEnded(let r):
            keepTime()
            riding = false
            rideMap = r.map
            offerOpen = true
            count(e)
        case .countTick, .countEnd, .star: resultsAreUp(used: false)
        case .doubled:
            resultsAreUp(used: true)
            numbers.doubleUsed(map: rideMap)
            send()
        case .screen(let name) where name != "ride":
            keepTime()
            offerOpen = false
            if let store { map = store.currentMap }
        case .boxOpened, .boxSecond, .notificationQuestion, .notifications: count(e)
        default: break
        }
    }

    /// First sign that the results are on the screen. A ride left from Pause has none, so nothing was offered.
    private static func resultsAreUp(used: Bool) {
        guard offerOpen else { return }
        offerOpen = false
        guard let store, used || (DoubleIt.available(store.map(rideMap)) && AppParts.videos.isReady(.doubleIt)) else { return }
        numbers.doubleOffered(map: rideMap)
        if !used { send() }
    }

    // MARK: from the ads

    static func videoPlayed(_ place: VideoPlace, rewarded: Bool) { numbers.video(place, rewarded: rewarded); send() }
    static func forcedAdShown() { numbers.forcedAds += 1; send() }

    // MARK: helpers

    private static func count(_ e: GameEvent) { numbers.hear(e, day: PlayNumbers.day(.now)); send() }
    private static func send() { for o in outputs { o.changed(numbers) } }

    /// Writes the save, so never in the middle of a ride.
    private static func keepTime() {
        let minutes = clock.take()
        guard minutes > 0 else { return }
        store?.minutesPlayed += minutes
        store?.change(map) { $0.minutes += minutes }
        numbers.played(minutes: minutes, map: map, day: PlayNumbers.day(.now))
    }
    private static func pause() {
        clock.stop(at: CACurrentMediaTime())
        keepTime()
        send()
    }
}

/// Application Support/numbers.json. Not in iCloud and not in backups.
struct NumbersFile: NumbersOutput {
    static var url: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("numbers.json")
    }
    func read() -> PlayNumbers? {
        guard let d = try? Data(contentsOf: Self.url) else { return nil }
        return try? JSONDecoder().decode(PlayNumbers.self, from: d)
    }
    func changed(_ n: PlayNumbers) {
        let json = JSONEncoder()
        json.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let d = try? json.encode(n) else { return }
        var url = Self.url
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? d.write(to: url, options: .atomic)
        var local = URLResourceValues()
        local.isExcludedFromBackup = true
        try? url.setResourceValues(local)
    }
}
