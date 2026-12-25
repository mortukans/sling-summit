// RideTouch.swift
// Sling Summit — what one finger on the ride screen does: pull the sling, steer and flip, or nothing. RideView feeds it the
// drag gesture. Its own file, so that it can be tested without a screen.
// Owner: agent 3 (docs/OWNERS.md)

import CoreGraphics

@MainActor
struct RideTouch {
    enum Mode { case none, pull, steer, ignore }
    private(set) var mode = Mode.none
    /// Where the finger was when steering began: not always where it touched, see `moved`.
    private var steerFrom = CGSize.zero

    /// The finger touched or moved. `onButton`: it touched the speed dial or the Rocket. `height`: of the ride screen.
    mutating func moved(from start: CGPoint, to place: CGPoint, height: CGFloat, onButton: Bool, _ c: RideController) {
        let way = CGSize(width: place.x - start.x, height: place.y - start.y)
        if mode == .none {
            switch c.phase {
            case .launch:
                mode = start.y > height * 0.4 ? .pull : .ignore
            case .riding:
                // in the air the whole screen flips (swipe up / down); on the ground the lower part steers
                if !onButton && (c.state.air > 0 || start.y > height * 0.45) { mode = .steer; steerFrom = .zero; c.steerBegan(at: start) }
                else { mode = .ignore }
            case .rescue:
                // put down while the rope pulls: it steers as soon as Pip rides again
                if !onButton && start.y > height * 0.45 { mode = .steer; steerFrom = .zero } else { mode = .ignore }
            default: mode = .ignore
            }
        }
        switch mode {
        case .pull: c.pullChanged(way.height)
        case .steer:
            guard c.phase == .riding else { break }
            // the thumb was down while the rope pulled Pip out: steering starts from where it is now
            if !c.touching { steerFrom = way; c.steerBegan(at: place) }
            c.steerChanged(dx: way.width - steerFrom.width, dy: way.height - steerFrom.height)
        default: break
        }
    }

    mutating func ended(_ c: RideController) {
        switch mode {
        case .pull: c.release()
        case .steer: c.steerEnded()
        default: break
        }
        mode = .none
    }
}
