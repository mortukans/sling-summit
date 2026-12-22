// GameSound.swift
// Sling Summit — hears every GameEvent and RideFrame and plays the music, sounds and haptics for it.
// SoundRules.swift decides what, SoundEngine.swift plays it. Launch argument -soundlog writes every started sound to the log.
// Owner: agent 8 (docs/OWNERS.md)

import Combine
import Foundation

@MainActor
enum GameSound {
    private static var engine: SoundEngine?
    private static var director: SoundDirector?
    private static var settings: AnyCancellable?

    static func start(store: GameStore) {
        guard director == nil, !LaunchConfig.shared.uiTest else { return }
        guard let folder = Bundle.main.url(forResource: "Sounds", withExtension: nil), let library = try? SoundLibrary(folder: folder) else {
            NSLog("Sound: the folder Sounds is missing or broken")
            return
        }
        let e = SoundEngine(library: library, folder: folder)
        let d = SoundDirector(library: library, player: e, clock: { ProcessInfo.processInfo.systemUptime })
        d.currentMap = { [weak store] in store?.currentMap ?? "summit" }
        d.hazardSpots = { map in CourseV2.maps.first { $0.dir == map }.flatMap { CourseV2.forLevel($0.levelId) }?.data.hazards ?? [] }
        e.onTick = { [weak d] dt in d?.tick(dt: dt) }
        e.onReset = { [weak d] in d?.restore() }
        e.onOtherAudio = { [weak d] on in d?.otherAudio(on) }
        if ProcessInfo.processInfo.arguments.contains("-soundlog") {
            let t0 = ProcessInfo.processInfo.systemUptime
            d.onStart = { NSLog("SOUND %.2f s %@", ProcessInfo.processInfo.systemUptime - t0, $0) }
        }
        engine = e
        ClockworkExtras.musicBeat = { [weak e] in e?.beat(of: "clockwork") }
        director = d
        // the switches in Settings and Pause work at once
        settings = store.$save.map(\.settings).removeDuplicates().sink { [weak d] s in
            d?.switches(sound: s.sound, music: s.music, haptics: s.haptics)
        }
        GameEvents.shared.listen { [weak d] e in d?.handle(e) }
        GameEvents.shared.listenFrames { [weak d] f in d?.frame(f) }
        e.begin()
    }

    /// The loading screen of a ride calls this with the map that comes: its sounds are then in memory before the ride.
    static func prepare(map: String) { director?.prepare(map: map) }
}
