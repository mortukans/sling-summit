// MovingThings+Files.swift
// Sling Summit — makes the list of moving things of a map: from its own file (moving.json, effects.json, objects.json) and
// from the hazards in the course file. How they move: MovingThings+Kinds.swift.
// Owner: agent 10 (docs/OWNERS.md)

import Foundation
import simd

extension MovingThings {
    static func load(_ course: CourseV2) -> [Item] {
        guard course.data.hard != nil else { return [] }
        var out: [Item] = []
        if let f = file(course, "moving", as: MovingFile.self) { out += clockwork(f, course) }
        if let f = file(course, "effects", as: EffectsFile.self) { out += effects(f) }
        if let f = file(course, "objects", in: "/objects", as: PlacementsFile.self) { out += placements(f, course) }
        out += ventsAndRocks(course)
        return out
    }

    private static func file<T: Decodable>(_ course: CourseV2, _ name: String, in folder: String = "", as type: T.Type) -> T? {
        guard let u = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "Art3D/\(course.artDir)\(folder)") else { return nil }
        do { return try JSONDecoder().decode(type, from: Data(contentsOf: u)) }
        catch { NSLog("MovingThings: %@/%@.json: %@", course.artDir, name, "\(error)"); return nil }
    }

    /// A line of a file: all its numbers and all its texts, whatever the kind needs.
    private struct Line: Decodable {
        var numbers: [String: Double] = [:], texts: [String: String] = [:], lists: [String: [Double]] = [:]
        private struct Key: CodingKey {
            let stringValue: String; var intValue: Int? { nil }
            init(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            for k in c.allKeys {
                if let n = try? c.decode(Double.self, forKey: k) { numbers[k.stringValue] = n }
                else if let t = try? c.decode(String.self, forKey: k) { texts[k.stringValue] = t }
                else if let l = try? c.decode([Double].self, forKey: k) { lists[k.stringValue] = l }
            }
        }
        var position: SIMD3<Float>? {
            guard let p = lists["pos"], p.count == 3 else { return nil }
            return SIMD3(Float(p[0]), Float(p[1]), Float(p[2]))
        }
        func item(key: String, kind: String, model: String?) -> Item? {
            guard let position else { return nil }
            var i = Item(key: key, kind: kind, model: model, hazard: texts["id"], d: numbers["d"], position: position)
            i.yaw = numbers["yaw"] ?? 0
            i.pitch = numbers["pitch"] ?? 0
            i.scale = numbers["scale"] ?? 1
            i.axis = texts["axis"] ?? "z"
            i.numbers = numbers
            return i
        }
    }

    // MARK: Clockwork Castle

    private struct MovingFile: Decodable { let hazards: [Line], moving: [Line] }

    private static func clockwork(_ f: MovingFile, _ course: CourseV2) -> [Item] {
        var out: [Item] = []
        for l in f.hazards {
            guard let id = l.texts["id"], let asset = l.texts["asset"] else { continue }
            if l.texts["moves"] == "platform" {
                guard let p = course.data.platforms.first(where: { $0.id == id }) else { continue }
                // the model's origin is the middle of the deck's upper edge
                var i = Item(key: id, kind: "platform", model: asset, hazard: id, d: p.d0, position: course.world(p.d0, (p.x0 + p.x1) / 2, p.y0))
                i.yaw = -course.heading(p.d0)
                out.append(i)
                continue
            }
            guard let h = course.data.hazards.first(where: { $0.id == id }) else { continue }
            if let leaves = l.lists["leaves"] {
                let at = h.d + (l.numbers["behind"] ?? 0)
                for (n, x) in leaves.enumerated() {
                    var i = Item(key: "\(id)#\(n)", kind: "door", model: asset, hazard: id, d: h.d, position: course.world(at, x, h.y))
                    i.yaw = -course.heading(h.d)
                    i.numbers = l.numbers
                    out.append(i)
                }
            } else {
                var i = Item(key: id, kind: h.name, model: asset, hazard: id, d: h.d, position: course.world(h.d, h.x, l.numbers["pivot"] ?? h.y))
                i.yaw = -course.heading(h.d)
                i.numbers = l.numbers
                out.append(i)
            }
        }
        // kickers on a sliding cog slide with it
        for o in course.objects where o.type == "kicker" {
            guard let on = o.on?.text, let p = course.data.platforms.first(where: { $0.id == on }) else { continue }
            var i = Item(key: o.id, kind: "kicker", model: "kicker", hazard: on, d: o.d, position: course.world(o.d, (p.x0 + p.x1) / 2, o.y))
            i.yaw = -course.heading(o.d)
            i.pitch = atan((p.y1 - p.y0) / (p.d1 - p.d0))
            i.numbers = ["width": p.x1 - p.x0 - 0.1, "lip": o.lipHeight ?? 1, "ramp": o.rampLength ?? 4]
            out.append(i)
        }
        for (n, l) in f.moving.enumerated() {
            if let kind = l.texts["kind"], let i = l.item(key: "moving\(n)", kind: kind, model: l.texts["asset"]) { out.append(i) }
        }
        return out
    }

    // MARK: Boiling Point

    private struct EffectsFile: Decodable { let effects: [Line], instances: [Line] }

    private static func effects(_ f: EffectsFile) -> [Item] {
        let models = ["steam": "obj_steamPuff", "smoke": "obj_steamPuff", "geyser": "obj_geyserPlume", "mudBubble": "obj_mudBubble"]
        var out: [Item] = []
        for (n, l) in f.effects.enumerated() {
            if let kind = l.texts["kind"], let i = l.item(key: "effect\(n)", kind: kind, model: models[kind]) { out.append(i) }
        }
        for (n, l) in f.instances.enumerated() {
            guard let object = l.texts["object"] else { continue }
            if let i = l.item(key: "instance\(n)", kind: object == "obj_campFlag" ? "campFlag" : "monkey", model: object) { out.append(i) }
        }
        return out
    }

    /// Vents, plumes, falling rocks and their shadows stand only in the course file.
    private static func ventsAndRocks(_ course: CourseV2) -> [Item] {
        var out: [Item] = []
        for h in course.data.hazards {
            func item(_ kind: String, _ model: String, lift: Double, flat: Bool) -> Item {
                var i = Item(key: "\(h.id)#\(kind)", kind: kind, model: model, hazard: h.id, d: h.d, position: course.world(h.d, h.x, h.y + lift))
                i.yaw = -course.heading(h.d)
                i.pitch = flat ? atan(slope(course, h)) : 0
                i.numbers = ["half": h.half ?? 1, "fall": h.fall ?? 1.5, "up": h.up ?? 0, "big": h.big ?? 0, "roof": h.name == "caveStone" ? 1 : 0]
                return i
            }
            switch h.name {
            case "geyser":
                out.append(item("vent", h.big != nil ? "obj_ventThunder" : h.asleep ? "obj_ventAsleep" : "obj_ventAwake", lift: 0.02, flat: true))
                if !h.asleep { out.append(item("plume", "obj_geyserPlume", lift: 0, flat: false)) }
            case "caveStone", "lavaBomb":
                out.append(item("rock", "obj_" + h.name, lift: 0, flat: false))
                out.append(item("rockShadow", "obj_warnShadow", lift: 0.06, flat: true))
            default: break                       // the others are in the map's own file
            }
        }
        return out
    }

    private static func slope(_ course: CourseV2, _ h: HazardSpot) -> Double {
        if let p = course.platformAt(h.d, h.x), abs(p.top - h.y) < 1 { return (p.p.y1 - p.p.y0) / (p.p.d1 - p.p.d0) }
        return (course.baseY(h.d + 0.6) - course.baseY(h.d - 0.6)) / 1.2
    }

    // MARK: Storm Ridge

    private struct PlacementsFile: Decodable { let placements: [Line] }

    private static func placements(_ f: PlacementsFile, _ course: CourseV2) -> [Item] {
        f.placements.enumerated().compactMap { n, l in
            guard let kind = l.texts["kind"], let object = l.texts["object"] else { return nil }
            var i = l.item(key: "placement\(n)", kind: kind, model: object == "smoke" ? nil : object)
            // turbines: where the blade has to be, sideways, when Pip arrives
            if kind == "turbine", let h = course.data.hazards.first(where: { $0.id == l.texts["id"] }) {
                i?.numbers["blade"] = h.arrivalX
                i?.numbers["speed"] = (h.amp ?? 0) * 2 * .pi / (h.period ?? 2.4) * cos(2 * .pi * (h.phase ?? 0))
            }
            return i
        }
    }
}
