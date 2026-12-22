// Ride3DMechanics.swift
// Sling Summit — the 3D side of the build 12 map mechanics, owned by Ride3DRenderer (formatVersion 2 maps):
// Timber's Great Wheel turning (and carrying Pip on a paddle) and Express's two oncoming trains with headlights.
// On levels 6–8 also everything that turns, swings or slides (`things`, MovingThings.swift) and the rescue rope.
// RideSimV2 owns the rules; this file only draws them. Aurora's rings are ordinary course objects (Ride3D).

import RealityKit
import UIKit

@MainActor
final class RideMechanics3D {
    private let course: CourseV2
    private let root: Entity

    // the Great Wheel: model origin = hub, turns about its local X axis; paddles every 30° from local +Z
    private struct Wheel { let w: GreatWheel; let holder: Entity; let spin: Entity }
    private var wheels: [Wheel] = []
    private var spin = 0.0                    // model angle about X (rad); a paddle at angle φ sits at φ − spin
    private var omega = TrackV2.wheelIdleSpin
    private var paddle: Double? = nil         // paddle offset (k · 30°) chosen at the catch
    private var snapError = 0.0               // eases the idle angle onto that paddle

    // oncoming trains: one loco + carriages each, a headlight on the loco
    private struct TrainCars { let index: Int; let cars: [(e: Entity, offset: Double, half: Double)]; let headlight: SpotLight }
    private var trains: [TrainCars] = []
    private let tunnelEnd: Double?            // trains only show inside the tunnel (before the viaduct gap)

    /// Levels 6–8: the moving things. Map extras change them here (see the top of MovingThings.swift).
    let things: MovingThings?
    private var rope: ModelEntity?
    private let camera: Entity?

    private static let paddleStep = Double.pi / 6
    private static let locoFront = 6.9, firstCarriage = 21.6, carriageStep = 16.0

    /// nil when the map has none of these mechanics.
    init?(course: CourseV2, root: Entity) {
        guard !course.wheels.isEmpty || course.trainMeets != nil || course.data.hard != nil else { return nil }
        self.course = course
        self.root = root
        things = MovingThings(course: course, root: root)
        camera = root.children.first { $0 is PerspectiveCamera }
        tunnelEnd = course.data.marks["gapLip"].map { $0 - 6 }
        let a = Art3D.shared
        for w in course.wheels {
            guard let model = a.instance("timber/objects", "timber_greatWheel") else { continue }
            let holder = Entity(), spin = Entity()
            spin.addChild(model)
            holder.addChild(spin)
            holder.position = course.world(w.cd, w.x, w.cy)
            holder.orientation = Self.yaw(course.heading(w.cd))
            root.addChild(holder)
            wheels.append(Wheel(w: w, holder: holder, spin: spin))
        }
        if let meets = course.trainMeets {
            for (i, t) in OncomingTrain.pair(meetA: meets.a, meetB: meets.b).enumerated() {
                if let cars = makeTrain(t, index: i) { trains.append(cars) }
            }
        }
    }

    private func makeTrain(_ t: OncomingTrain, index: Int) -> TrainCars? {
        let a = Art3D.shared
        guard let loco = a.instance("express/objects", "express_loco") else { return nil }
        var cars: [(e: Entity, offset: Double, half: Double)] = [(holder(loco), Self.locoFront, 7)]
        var k = 0
        while 14 + Double(k) * Self.carriageStep < t.length, let car = a.instance("express/objects", "express_carriage") {
            cars.append((holder(car), Self.firstCarriage + Double(k) * Self.carriageStep, 8))
            k += 1
        }
        // the loco faces uphill (holder −Z): a lamp on its nose and a spot shining down the tunnel at Pip
        let lamp = ModelEntity(mesh: .generateSphere(radius: 0.32), materials: [UnlitMaterial(color: UIColor(red: 1, green: 0.93, blue: 0.7, alpha: 1))])
        lamp.position = [0, 2.5, -7.0]
        let spot = SpotLight()
        spot.light.color = UIColor(red: 1, green: 0.9, blue: 0.7, alpha: 1)
        spot.light.innerAngleInDegrees = 18
        spot.light.outerAngleInDegrees = 42
        spot.light.attenuationRadius = 120
        spot.position = [0, 2.6, -7.3]
        spot.orientation = simd_quatf(angle: -0.06, axis: [1, 0, 0])
        cars[0].e.addChild(lamp)
        cars[0].e.addChild(spot)
        return TrainCars(index: index, cars: cars, headlight: spot)
    }

    private func holder(_ model: Entity) -> Entity {
        let h = Entity()
        h.addChild(model)
        h.isEnabled = false
        root.addChild(h)
        return h
    }

    private static func yaw(_ heading: Double) -> simd_quatf { simd_quatf(angle: Float(-heading), axis: [0, 1, 0]) }

    // MARK: per frame

    func update(_ c: RideController, st: RideState, pipD: Double, dt: Double) {
        guard let sim = c.simV2 else { return }
        updateWheels(sim, st: st, pipD: pipD, dt: dt)
        updateTrains(sim, c: c, pipD: pipD)
        guard sim.hardRide != nil else { return }
        c.updateHardMap(dt: dt, reduceMotion: UIAccessibility.isReduceMotionEnabled)
        things?.update(c, sim: sim, st: st, pipD: pipD, dt: dt, camera: camera?.position ?? .zero)
        updateRope(sim, st: st, pipD: pipD)
    }

    /// The rope that pulls Pip out of a snow trap: from his back straight up out of the picture.
    private func updateRope(_ sim: RideSimV2, st: RideState, pipD: Double) {
        guard sim.rescue.pull != nil else { rope?.isEnabled = false; return }
        if rope == nil {
            let color = UIColor(red: 0.79, green: 0.62, blue: 0.38, alpha: 1)
            let e = ModelEntity(mesh: .generateCylinder(height: Self.ropeLength, radius: 0.045),
                                materials: [SimpleMaterial(color: color, roughness: 1, isMetallic: false)])
            RideModels.noShadow(e)
            root.addChild(e)
            rope = e
        }
        rope?.isEnabled = true
        rope?.position = course.world(pipD, st.x, st.y + 1) + SIMD3<Float>(0, Self.ropeLength / 2, 0)
    }
    private static let ropeLength: Float = 30

    /// Idles at 0.32 rad/s; on the catch it lines a paddle up with Pip and turns with him (his drawn position,
    /// so they never drift apart); after the release it winds down to idle again.
    private func updateWheels(_ sim: RideSimV2, st: RideState, pipD: Double, dt: Double) {
        for wh in wheels {
            wh.holder.isEnabled = wh.w.cd > pipD - 80 && wh.w.cd < pipD + 320
            if let ride = sim.wheel, ride.w.id == wh.w.id {
                let a = atan2(st.y - wh.w.cy, wh.w.cd - st.d)
                let p = paddle ?? ((spin + a) / Self.paddleStep).rounded() * Self.paddleStep
                if paddle == nil { paddle = p; snapError = spin - (p - a) }
                snapError *= exp(-dt / 0.1)
                spin = p - a + snapError
                omega = ride.omega
            } else {
                paddle = nil
                spin -= omega * dt
                omega += (TrackV2.wheelIdleSpin - omega) * min(1, dt * 0.6)
            }
            wh.spin.orientation = simd_quatf(angle: Float(spin), axis: [1, 0, 0])
        }
    }

    /// Cars sit on the rails at their course distance, facing uphill; the headlight brightens as the train closes in.
    private func updateTrains(_ sim: RideSimV2, c: RideController, pipD: Double) {
        let warning = sim.trainWarningIndex
        for cars in trains where cars.index < sim.trains.count {
            let t = sim.trains[cars.index]
            guard let f0 = t.front else { cars.cars.forEach { $0.e.isEnabled = false }; continue }
            // the sim is one step ahead of the drawn Pip: draw the train where it was at the same moment
            let front = f0 + OncomingTrain.speed * Physics.fixedStep * (1 - c.renderAlpha)
            for car in cars.cars {
                let d = front + car.offset
                let inTunnel = tunnelEnd.map { d - car.half <= $0 } ?? true
                let visible = inTunnel && d > pipD - 40 && d < pipD + 220
                car.e.isEnabled = visible
                guard visible else { continue }
                let slope = course.baseY(d + 0.5) - course.baseY(d - 0.5)
                car.e.position = course.world(d, t.x, course.baseY(d) + 0.12)
                car.e.orientation = Self.yaw(course.heading(d)) * simd_quatf(angle: Float(atan(slope)), axis: [1, 0, 0])
                    * simd_quatf(angle: .pi, axis: [0, 1, 0])
            }
            let near: Double = max(0.15, min(1, 1 - (front - pipD) / 190))
            let peak: Double = warning == cars.index ? 90_000 : 45_000
            cars.headlight.light.intensity = Float(peak * near)
        }
    }
}
