// MovingThings+Kinds.swift
// Sling Summit — how each kind of moving thing moves. Agents 12, 13 and 14 replace single ones with `things.motion(kind)`.
// Owner: agent 10 (docs/OWNERS.md)

import RealityKit
import UIKit

extension MovingThings {
    func standardMotions() {
        hazardMotions()
        clockworkMotions()
        boilingMotions()
        stormMotions()
        range["turbine"] = (behind: 30, ahead: 330)
        range["bridge"] = (behind: 100, ahead: 250)          // decks: up to 90 m long, `d` is their upper edge
        range["platform"] = (behind: 80, ahead: 250)
        range["static"] = (behind: 600, ahead: 600)          // the mountains and the rainbow behind the finish
        range["rainbow"] = (behind: 600, ahead: 600)
        range["cloudsea"] = (behind: 330, ahead: 330)
    }

    private static let tau = 2 * Double.pi
    private static func turn(_ e: Entity, _ angle: Double, _ axis: SIMD3<Float> = [0, 0, 1]) {
        e.orientation *= simd_quatf(angle: Float(angle.truncatingRemainder(dividingBy: tau)), axis: axis)
    }
    private static func axis(_ name: String) -> SIMD3<Float> { name == "x" ? [1, 0, 0] : name == "y" ? [0, 1, 0] : [0, 0, 1] }
    /// Moves along the item's own directions (x = across the track, −z = downhill).
    private static func move(_ e: Entity, _ item: Item, _ by: SIMD3<Double>) {
        e.position += simd_quatf(angle: Float(item.yaw), axis: [0, 1, 0]).act(SIMD3<Float>(by))
    }

    // MARK: things that hit or carry Pip

    private func hazardMotions() {
        for kind in ["pendulum", "clockHand"] {
            motion(kind) { e, item, now, _ in
                Self.turn(e, asin(max(-1, min(1, (now?.sideways ?? 0) / max(1, item["length"])))))
            }
        }
        motion("rollingCog") { e, item, now, _ in
            let x = now?.sideways ?? 0
            Self.move(e, item, [x, 0, 0])
            Self.turn(e, -x / max(0.1, item["radius"]))
        }
        motion("door") { e, item, now, m in
            let shut = now.map { HazardPoses.doorShut($0, time: m.time) } ?? 0.42
            e.position.y += Float(item["lift"] * (1 - shut))
        }
        model("kicker") { [course] item in                       // unit size, origin at the lip: scaled to this kicker
            let e = Art3D.shared.instance(MovingThings.folder(course), "kicker")
            e?.scale = [Float(item["width"]), Float(item["lip"]), Float(item["ramp"])]
            return e
        }
        for kind in ["platform", "bridge", "kicker"] {
            motion(kind) { e, item, now, _ in
                let x = now?.sideways ?? 0
                Self.move(e, item, [x, 0, 0])
                if kind == "bridge" { Self.turn(e, x * 0.035) }
            }
        }
        // the rotor's rest pose has one blade straight down
        motion("turbine") { e, item, now, m in
            guard let now else { return }
            let reach = max(1, item["reach"])
            Self.turn(e, asin(max(-1, min(1, item["blade"] / reach))) - item["speed"] / reach * now.eta)
        }
        motion("ring") { e, _, now, m in
            guard let now, now.locked, now.eta > 0.05, now.eta < 2 else { e.isEnabled = false; return }
            let u = 1 - now.eta / 2
            e.isEnabled = true
            e.scale *= Float(1 + 0.25 * (1 - HazardPoses.ease(u * 3)))
            let blink = m.reduceMotion ? 1 : 0.55 + 0.45 * sin(m.time * (10 + 26 * u))
            e.components.set(OpacityComponent(opacity: Float(0.45 + 0.55 * u * blink)))
        }
        motion("bolt") { e, _, now, _ in
            guard let now, now.locked else { e.isEnabled = false; return }
            let t = 0.13 - now.eta                               // seconds since the strike
            e.isEnabled = t >= 0 && t < 0.24 && !(t > 0.09 && t < 0.13)
        }
    }

    // MARK: Clockwork Castle

    private func clockworkMotions() {
        for kind in ["tick", "hand"] {
            motion(kind) { e, item, _, m in                       // jumps on with every tick, two a second
                let n = m.time / 0.5
                let steps = n.rounded(.down) + HazardPoses.ease((n - n.rounded(.down)) * 6)
                Self.turn(e, (item["phase"] + steps * 0.5 * item["rpm"] / 60) * Self.tau, Self.axis(item.axis))
            }
        }
        motion("spin") { e, item, _, m in
            Self.turn(e, (m.time * item["rpm"] / 60 + item["phase"]) * Self.tau, Self.axis(item.axis))
        }
        motion("pump") { e, item, _, m in e.position.y += Float(1.4 * sin((m.time * item["rpm"] / 60 + item["phase"]) * Self.tau)) }
        motion("bell") { e, item, _, m in Self.turn(e, 0.12 * sin(2.6 * m.time + item["phase"] * 6)) }
        motion("flame") { e, item, _, m in
            let t = m.time + item.dice * 7
            let wide: Double = 1 + 0.08 * sin(t * 17), high: Double = 1 + 0.16 * sin(t * 13) + 0.07 * sin(t * 29)
            e.scale *= SIMD3<Float>(Float(wide), Float(high), 1)
            Self.turn(e, 2 * t, [0, 1, 0])
        }
        motion("flag") { e, item, _, m in Self.turn(e, 0.25 * sin(1.3 * m.time + item.dice * 6), [0, 1, 0]) }

        // the clock face opens when Pip flies off the clock's lip
        let lip = course.data.marks["clockLip"] ?? .infinity
        func opened(_ m: Moment) -> Double { m.secondsSince(lip).map { HazardPoses.ease($0 / 0.9) } ?? 0 }
        motion("clockRing") { e, item, _, m in
            Self.turn(e, (m.time * item["rpm"] / 60 + item["phase"]) * Self.tau + opened(m) * item["rpm"] * 3)
        }
        motion("iris") { e, item, _, m in Self.turn(e, item["phase"] * Self.tau + item["open"] * .pi / 180 * opened(m)) }
        motion("finishFlag") { e, item, _, m in
            e.position.y -= Float(item["low"] * (1 - HazardPoses.ease((m.sinceFinish ?? 0) / 1.2)))
        }
    }

    // MARK: Boiling Point

    private func boilingMotions() {
        motion("plume") { e, item, now, m in
            guard let now else { e.isEnabled = false; return }
            let big = item["big"] > 0, ahead = (item.d ?? 0) - m.d
            // a low, restless jet that grows a little when Pip comes near; the real one while the rules let the vent throw him
            let near: Double = ahead > 0 && ahead < 60 ? 0.9 * (1 - ahead / 60) : 0
            let slow: Double = 0.35 * sin(m.time * 6 + (item.d ?? 0)), quick: Double = 0.25 * sin(m.time * 11.3)
            let low: Double = (0.75 + slow + quick + near) * (big ? 2.2 : 1)
            let high: Double = big ? 17 : 4.5 + item["up"] * 0.42
            let h: Double = max(0.15, low + (high - low) * now.burst)
            let w: Double = (big ? 2.3 : 1.35) * (0.8 + 0.1 * now.burst)
            e.isEnabled = true
            e.scale = [Float(w), Float(h), Float(w)]
        }
        motion("rock") { e, item, now, m in
            guard let now else { e.isEnabled = false; return }
            let roof = item["roof"] > 0, r = HazardPoses.rock(now, fall: item["fall"], fromRoof: roof), g = r.left
            e.isEnabled = r.visible
            let from: SIMD3<Double> = roof ? SIMD3(0, 8.2 * g * g, 0) : SIMD3(9 * g, 46 * g, -26 * g)
            Self.move(e, item, from)
            Self.turn(e, 3 * g, [1, 0, 0])
            Self.turn(e, (item.d ?? 0) + 2 * g, [0, 1, 0])
        }
        model("rockShadow") { item in
            guard let e = Art3D.shared.instance("boiling/objects", "obj_warnShadow") else { return nil }
            var dark = UnlitMaterial(color: UIColor(red: 0.043, green: 0.039, blue: 0.047, alpha: 1))
            dark.blending = .transparent(opacity: 0.62)
            RideModels.forEach(e) { $0.model?.materials = [dark] }
            return e
        }
        motion("rockShadow") { e, item, now, _ in
            let s = now.map { HazardPoses.rock($0, fall: item["fall"], fromRoof: item["roof"] > 0).shadow } ?? 0
            e.isEnabled = s > 0
            let w = Float(item["half"] * 1.2 * (0.35 + 0.65 * s))
            e.scale = [w, 1, w]
        }
        motion("geyser") { e, item, _, m in                        // small ones beside the track
            let p = (m.time / max(0.5, item["period"]) + item["phase"]).truncatingRemainder(dividingBy: 1)
            let h = p < 0.35 ? sin(p / 0.35 * .pi) * item["size"] : 0
            e.isEnabled = h > 0.05
            e.scale = [Float(item["size"] * 0.2), Float(max(0.05, h)), Float(item["size"] * 0.2)]
        }
        motion("mudBubble") { e, item, _, m in
            let p = (m.time / max(0.5, item["period"]) + item["phase"]).truncatingRemainder(dividingBy: 1)
            e.isEnabled = p < 0.82
            e.scale = SIMD3(repeating: Float(max(0.02, item["size"] * sin(p / 0.82 * .pi / 2))))
        }
        for kind in ["steam", "smoke"] {
            motion(kind) { e, item, _, m in                       // one soft card that rises, grows, fades and starts again
                let life = 2.6, p = (m.time / life + item.dice).truncatingRemainder(dividingBy: 1)
                e.position.y += Float(item["rise"] * life * p)
                let to = m.camera - e.position
                e.orientation = simd_quatf(angle: atan2(to.x, to.z), axis: [0, 1, 0])
                e.scale = SIMD3(repeating: Float(max(0.3, item["size"]) * (0.5 + 0.8 * p)))
                e.components.set(OpacityComponent(opacity: Float(0.7 * sin(.pi * p))))
            }
        }
        motion("campFlag") { e, item, _, m in Self.turn(e, 0.2 * sin(1.6 * m.time + item.dice * 6), [0, 1, 0]) }
    }

    // MARK: Storm Ridge

    private func stormMotions() {
        let course = self.course
        let isStorm = course.artDir == "stormridge"
        if isStorm {
            motion("flag") { e, item, _, m in
                let d = item.d ?? 0, w = m.wind(d), g = abs(w), sign: Double = w < 0 ? -1 : 1, t = m.time, ph = item.dice * 6
                if item.model == "bunting" {
                    Self.turn(e, 0.25 * sign * g + 0.12 * sin(t * 3 + ph), [1, 0, 0])
                    return
                }
                // streams with the wind across the track; hangs slack and swings around when there is little
                let slack: Double = max(0, 1 - g) * 0.8 * sign * (0.7 + 0.3 * sin(t * 1.3 + ph))
                let along: Double = sign < 0 ? .pi : 0
                let yaw: Double = along - course.heading(d) - slack - 0.1 * sin(t * 6 + ph)
                e.orientation = simd_quatf(angle: Float(yaw), axis: [0, 1, 0])
                Self.turn(e, item.model == "windsock" ? -max(0, 1 - g) - 0.06 * sin(t * 7 + ph) : 0.05 * sin(t * 9 + ph))
            }
            motion("spin") { e, item, _, m in                      // anemometer; an even speed, so that a gust never makes it jump
                Self.turn(e, -m.time * 8 + item.dice * 6, [0, 1, 0])
            }
            motion("fire") { e, item, _, m in
                let t = m.time + item.dice * 7
                let wide: Double = 1.05 + 0.1 * sin(t * 17), high: Double = 1.15 + 0.25 * sin(t * 13) + 0.1 * sin(t * 29)
                Self.turn(e, 0.7 * t, [0, 1, 0])
                e.scale *= SIMD3<Float>(Float(wide), Float(high), 1.05)
            }
        }
        motion("tree") { e, item, _, m in
            let d = item.d ?? 0, w = m.wind(d)
            e.orientation = simd_quatf(angle: Float(-course.heading(d)), axis: [0, 1, 0])
            Self.turn(e, -(0.09 * w + 0.02 * abs(w) * sin(m.time * 5 + item.dice * 6)))
        }
    }
}
