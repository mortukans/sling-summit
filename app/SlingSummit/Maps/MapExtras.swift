// MapExtras.swift
// Sling Summit — what only one map has (levels 6–8): the clock face, the volcano, the storm. One folder per map under
// Maps/, each with one class that conforms to MapExtras. Nothing else in the app knows about them.
// Owner: lead (docs/OWNERS.md)

import RealityKit

@MainActor
protocol MapExtras: AnyObject {
    /// Once, after the map's first chunks, sky and rider are in the scene. Add entities under `ride.root`.
    func load(in ride: Ride3DRenderer)
    /// Every drawn frame. `frame` is the last ride step (see GameEvents.swift).
    func update(_ frame: RideFrame, in ride: Ride3DRenderer)
    /// The ride screen closes: drop entities and subscriptions.
    func unload()
}

/// nil for maps without extras.
@MainActor
func mapExtras(for mapID: String) -> MapExtras? {
    switch mapID {
    case "clockwork": ClockworkExtras()
    case "boiling": BoilingExtras()
    case "stormridge": StormExtras()
    default: nil
    }
}
