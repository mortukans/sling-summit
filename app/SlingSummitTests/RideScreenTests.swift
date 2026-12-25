// RideScreenTests.swift
// Sling Summit — the real ride screen in a window: a full-screen ad over it, a thumb that stays down during a rescue, and
// that nothing of a ride stays in memory after it.

import RealityKit
import SwiftUI
import XCTest
@testable import SlingSummit

@MainActor
final class RideScreenTests: XCTestCase {
    private var window: UIWindow?
    private var kept: GameStore?            // a ride doesn't hold its store

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    /// The part of RootView that shows a ride.
    private struct Screen: View {
        @EnvironmentObject var router: Router
        var body: some View {
            if case .ride(let m) = router.route { RideView(mode: m) } else { Color.black }
        }
    }

    /// The app that hosts the tests may open its own first ride (the tutorial) right after its start.
    private static var settled = false

    private func open(_ view: some View) async throws -> UIViewController {
        if !Self.settled { Self.settled = true; await wait(6) }
        RideController.newest = nil
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let w = UIWindow(windowScene: scene), host = UIHostingController(rootView: view)
        w.rootViewController = host
        w.makeKeyAndVisible()
        window = w
        return host
    }

    private func wait(_ seconds: Double, until done: () -> Bool = { false }) async {
        let end = Date.now.addingTimeInterval(seconds)
        while !done(), Date.now < end { try? await Task.sleep(for: .milliseconds(50)) }
    }

    /// A full-screen page over the app, like an ad.
    private static func cover(_ vc: UIViewController) async {
        let ad = UIViewController()
        ad.view.backgroundColor = .red
        ad.modalPresentationStyle = .fullScreen
        await withCheckedContinuation { k in vc.present(ad, animated: false) { k.resume() } }
        try? await Task.sleep(for: .seconds(1))
        await withCheckedContinuation { k in ad.dismiss(animated: false) { k.resume() } }
        try? await Task.sleep(for: .milliseconds(200))
    }

    private final class FullScreenVideos: RewardVideos {
        let vc: UIViewController
        init(_ vc: UIViewController) { self.vc = vc }
        func isReady(_ place: VideoPlace) -> Bool { true }
        func play(_ place: VideoPlace) async -> Bool { await RideScreenTests.cover(vc); return true }
    }

    private func storeWithGear() -> GameStore {
        let store = GameStore(inMemory: true)
        store.save.allLevelsOpen = true
        store.save.tutorialDone = true
        for m in allMaps { store.change(m.id) { $0.maxOut() } }
        kept = store
        return store
    }
    private func level(_ map: String, _ store: GameStore) throws -> Level { try XCTUnwrap(store.catalog.levels.first { $0.mapID == map }) }

    private func fall(_ c: RideController) throws {
        let sim = try XCTUnwrap(c.simV2), trap = try XCTUnwrap(sim.c.data.hard?.traps.last)
        sim.s.d = trap.d0 + 5; sim.s.y = sim.c.baseY(sim.s.d); sim.s.air = false; sim.s.v = 0
        sim.trappedIn = trap; sim.s.ended = true
    }

    // MARK: ads

    func testARescueForAVideoGoesOnAfterTheAd() async throws {
        let store = storeWithGear(), router = Router(), old = AppParts.videos
        router.route = .ride(.level(try level("clockwork", store)))
        let host = try await open(Screen().environmentObject(store).environmentObject(router))
        AppParts.videos = FullScreenVideos(host)
        defer { AppParts.videos = old }
        await wait(20) { RideController.newest?.pipScreen != nil }
        let c = try XCTUnwrap(RideController.newest)
        c.launch(power: 1)
        try fall(c)
        await wait(10) { c.asksForRescue }
        XCTAssertTrue(c.asksForRescue)
        c.rescueForVideo()
        await wait(25) { c.phase == .riding }
        XCTAssertEqual(c.phase, .riding, "stuck after the ad")
        XCTAssertFalse(c.paid, "the ad ended the ride")
        XCTAssertEqual(store.ridesEver, 0)
        // really leaving still pays, once
        router.go(.home)
        await wait(5) { c.paid }
        XCTAssertTrue(c.paid)
        XCTAssertEqual(store.ridesEver, 1)
    }

    /// An ad over the app is no new start of the app.
    func testAnAdDoesNotStartTheAppAgain() async throws {
        let store = storeWithGear(), router = Router(), saves = AppParts.saves, videos = AppParts.videos
        defer { AppParts.saves = saves; AppParts.videos = videos }
        router.route = .settings
        let host = try await open(RootView().environmentObject(store).environmentObject(router))
        await wait(5) { store.save.sessions == 1 }
        XCTAssertEqual(store.save.sessions, 1)
        await Self.cover(host)
        await wait(1)
        XCTAssertEqual(store.save.sessions, 1)
    }

    /// The free box message is tapped while an ad covers the ride.
    func testLeavingUnderAnAdPaysTheRide() async throws {
        let store = storeWithGear(), router = Router(), saves = AppParts.saves, videos = AppParts.videos
        defer { AppParts.saves = saves; AppParts.videos = videos }
        router.route = .ride(.level(try level("clockwork", store)))
        let host = try await open(RootView().environmentObject(store).environmentObject(router))
        await wait(20) { RideController.newest?.pipScreen != nil }
        try XCTUnwrap(RideController.newest).launch(power: 1)
        await wait(1)
        let ad = UIViewController()
        ad.modalPresentationStyle = .fullScreen
        await withCheckedContinuation { k in host.present(ad, animated: false) { k.resume() } }
        await wait(1)
        XCTAssertEqual(store.ridesEver, 0)
        router.route = .settings
        await wait(5) { store.ridesEver > 0 }
        XCTAssertEqual(store.ridesEver, 1)
        await withCheckedContinuation { k in ad.dismiss(animated: false) { k.resume() } }
        await wait(1)
        XCTAssertEqual(store.ridesEver, 1)
    }

    // MARK: memory

    private struct Left { weak var ride: RideController?; weak var view: ARView?; weak var world: Entity? }

    private func arView(in v: UIView?) -> ARView? {
        guard let v else { return nil }
        if let a = v as? ARView { return a }
        for s in v.subviews { if let a = arView(in: s) { return a } }
        return nil
    }
    private func startRide() throws -> Left {
        let c = try XCTUnwrap(RideController.newest), v = try XCTUnwrap(arView(in: window))
        c.launch(power: 1)
        return Left(ride: c, view: v, world: v.scene.anchors.first)
    }

    func testNothingOfARideStaysInMemory() async throws {
        let store = storeWithGear(), router = Router()
        router.route = .home
        _ = try await open(Screen().environmentObject(store).environmentObject(router))
        for m in allMaps {
            RideController.newest = nil
            router.route = .ride(.level(try level(m.id, store)))
            await wait(20) { RideController.newest?.pipScreen != nil }
            let left = try startRide()
            await wait(2)
            XCTAssertNotNil(left.world, m.id)
            router.route = .home
            await wait(10) { left.ride == nil && left.view == nil && left.world == nil }
            XCTAssertNil(left.ride, "\(m.id): the ride")
            XCTAssertNil(left.view, "\(m.id): the 3D view")
            XCTAssertNil(left.world, "\(m.id): the 3D world")
        }
    }

    // MARK: the thumb

    private let h: CGFloat = 800
    private func ridden() throws -> (RideController, GameStore) {
        let store = storeWithGear()
        store.save.gems = 100
        let c = RideController(mode: .level(try level("clockwork", store)), store: store)
        c.launch(power: 1)
        return (c, store)
    }
    private func pullOut(_ c: RideController, during: () -> Void = {}) {
        c.rescueForGems()
        XCTAssertEqual(c.phase, .rescue)
        c.updateHardMap(dt: 0.1, reduceMotion: false)
        during()
        for _ in 0..<30 { c.updateHardMap(dt: 0.1, reduceMotion: false) }
        XCTAssertEqual(c.phase, .riding)
    }
    /// Steers right with the finger that is down, then flips with it in the air.
    private func steersAndFlips(_ c: RideController, _ touch: inout RideTouch, from start: CGPoint, at now: CGPoint) throws {
        touch.moved(from: start, to: now, height: h, onButton: false, c)
        XCTAssertEqual(c.stickTarget, 0, "the middle is where the thumb is now")
        touch.moved(from: start, to: CGPoint(x: now.x + 100, y: now.y), height: h, onButton: false, c)
        XCTAssertGreaterThan(c.stickTarget, 0.3)
        let sim = try XCTUnwrap(c.simV2)
        sim.s.air = true; sim.s.trickArmed = true
        var flipped = false
        for i in 0..<8 {
            touch.moved(from: start, to: CGPoint(x: now.x + 100, y: now.y - 12 * CGFloat(i)), height: h, onButton: false, c)
            c.updateFlipInput(1.0 / 60)
            if c.sim.flipInput > 0 { flipped = true }
        }
        XCTAssertTrue(flipped)
    }

    func testAThumbHeldDownDuringARescueSteersAndFlipsAfterwards() throws {
        let (c, store) = try ridden()
        defer { c.quitRide() }
        var touch = RideTouch()
        let start = CGPoint(x: 200, y: 600)
        touch.moved(from: start, to: start, height: h, onButton: false, c)
        touch.moved(from: start, to: CGPoint(x: 120, y: 620), height: h, onButton: false, c)
        XCTAssertLessThan(c.stickTarget, 0)
        try fall(c)
        c.tick(dt: Physics.fixedStep)
        XCTAssertTrue(c.asksForRescue)
        pullOut(c) { touch.moved(from: start, to: CGPoint(x: 90, y: 640), height: h, onButton: false, c) }
        XCTAssertEqual(store.save.gems, 100 - RescueRules.gems)
        try steersAndFlips(c, &touch, from: start, at: CGPoint(x: 90, y: 640))
    }

    /// The usual way: he taps PULL ME OUT and puts the thumb back while the rope still pulls.
    func testAThumbPutDownDuringTheRopeSteersAndFlipsAfterwards() throws {
        let (c, store) = try ridden()
        XCTAssertEqual(store.save.gems, 100)
        defer { c.quitRide() }
        try fall(c)
        c.tick(dt: Physics.fixedStep)
        var touch = RideTouch()
        let start = CGPoint(x: 200, y: 600)
        pullOut(c) {
            touch.moved(from: start, to: start, height: h, onButton: false, c)
            XCTAssertFalse(c.stickVisible)
        }
        try steersAndFlips(c, &touch, from: start, at: CGPoint(x: 210, y: 610))
        touch.ended(c)
        XCTAssertEqual(c.stickTarget, 0)
    }
}
