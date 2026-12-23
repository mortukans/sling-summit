// LaunchConfig.swift
// Sling Summit — launch arguments used by UI tests and screenshot runs.
//   -uitest              in-memory save, no splash delay, no iCloud
//   -screen <code>       open a screen directly: 01…29 (design numbering), 04b/30/30b/30c free box, 90 all slings and sleds, 91 the fox
//   -seed <name>         starting save: new | early | mid | rich | late (see SeedSaves)
//   -ride <levelId>      for 08/09/10/12/13/14: which level (1-11, 1-12, 2-11, 3-11, 4-11), -at <metres> freezes the bot there
//   -forceDaily          daily reward is available even in the first session

import Foundation

final class LaunchConfig {
    static let shared = LaunchConfig()
    let uiTest: Bool
    let screen: String?
    let seed: String?
    let rideLevel: String?
    let rideAt: Double?
    let forceDaily: Bool
    /// -off trail,fog,…  leaves parts of the ride out, to see what costs memory (ProbeUITests)
    let off: Set<String>

    init(args: [String] = ProcessInfo.processInfo.arguments) {
        func value(_ k: String) -> String? { args.firstIndex(of: k).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
        uiTest = args.contains("-uitest")
        screen = value("-screen")
        seed = value("-seed")
        rideLevel = value("-ride")
        rideAt = value("-at").flatMap(Double.init)
        forceDaily = args.contains("-forceDaily")
        off = args.contains("-uitest") ? Set((value("-off") ?? "").split(separator: ",").map(String.init)) : []
    }
}
