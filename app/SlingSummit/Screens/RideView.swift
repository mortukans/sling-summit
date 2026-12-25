// RideView.swift
// Sling Summit — the ride screen: owns the ride, takes the touches and puts the parts on top of the 3D view.
// Parts: RideLaunch (02, 03, 08), RideHUD (09, 16), RideFlipLayer (10), ResultsCard (13, 13b), LevelCompleteCard (14),
// SecondPushCard (12), ResultParts. Owner: agent 3 (docs/OWNERS.md)

import SwiftUI
import Combine
import RealityKit

struct RideView: View {
    let mode: RideMode
    @EnvironmentObject var store: GameStore
    var body: some View { RideScreen(mode: mode, store: store) }
}

/// Owns the controller and its renderer for one ride. Built once per screen (StateObject),
/// so parent re-renders never create a second 3D scene.
@MainActor
private final class RideStage: ObservableObject {
    let controller: RideController
    let renderer: Ride3DRenderer?
    private var relay: AnyCancellable?
    /// The 3D scene is on the screen. Until then the picture of the loading screen stays, or the player sees an empty sky.
    @Published private(set) var shown = false

    init(mode: RideMode, store: GameStore) {
        let ctrl = RideController(mode: mode, store: store)
        controller = ctrl
        let reduce = UIAccessibility.isReduceMotionEnabled
        renderer = Ride3DRenderer(controller: ctrl, reduceMotion: reduce)
        relay = ctrl.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        renderer?.onShown = { [weak self] in withAnimation(.easeOut(duration: 0.25)) { self?.shown = true } }
    }
}

private struct RideScreen: View {
    @StateObject private var stage: RideStage
    private var c: RideController { stage.controller }
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var dragMode: DragMode = .none
    /// Where the finger was when steering began: not always where it touched, see `onDrag`.
    @State private var steerFrom: CGSize = .zero
    @State private var tutorial: Tutorial? = nil
    enum DragMode { case none, pull, steer, ignore }
    enum Tutorial { case pull, steer }

    init(mode: RideMode, store: GameStore) {
        _stage = StateObject(wrappedValue: RideStage(mode: mode, store: store))
    }

    var body: some View {
        GeometryReader { g in
            ZStack {
                if let renderer = stage.renderer {
                    Ride3DView(renderer: renderer)
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                } else {
                    MapMissingCard { router.go(.home) }
                }
                touchLayer(g)
                switch c.phase {
                case .launch: LaunchOverlay(c: c, size: g.size, tutorial: tutorial == .pull, back: { GameEvents.shared.post(.button(.back)); router.go(.home) })
                case .riding, .paused, .rescue: hud(g)
                default: EmptyView()
                }
                // only after PERFECT! has faded out: both sit in the same place
                if c.phase == .riding, tutorial == .steer, c.banner == nil {
                    SteerTutorial().allowsHitTesting(false).dynamicTypeSize(...DynamicTypeSize.xLarge)
                        .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.25)), removal: .opacity))
                        .task { await endSteerTutorial() }
                }
                if c.phase == .riding { FlipLayer(ring: c.ring, hint: c.flipHint, size: g.size, inset: g.safeAreaInsets, floor: g.size.height - HUDSize.bottomPad(g) - HUDSize.gauge).dynamicTypeSize(...DynamicTypeSize.xLarge) }
                RideMechanicsOverlay(c: c).dynamicTypeSize(...DynamicTypeSize.xLarge)
                if c.stickVisible && c.phase == .riding { stick }
                if let b = c.banner, c.phase == .riding || c.phase == .paused { RideBannerView(banner: b).allowsHitTesting(false).dynamicTypeSize(...DynamicTypeSize.xLarge) }
                RescueOverlay(c: c)
                phaseCards(g)
                if stage.renderer != nil && !stage.shown {
                    SceneBackground(name: "key.port.\(c.mapID)", alignment: .bottom)
                        .accessibilityElement(children: .ignore).accessibilityLabel("Loading").accessibilityIdentifier("ride.cover")
                        .transition(.opacity)
                }
            }
        }
        .onAppear(perform: start)
        .onDisappear {
            c.quitRide()        // left in the middle of a ride (a tapped free box message): paid once, nothing after the results
            stage.renderer?.stop()
        }
        .onChange(of: c.phase) { _, p in
            if p == .riding, tutorial == .pull { tutorial = .steer }
            if p == .levelComplete || p == .results { tutorial = nil }
            UIAccessibility.post(notification: .announcement, argument: announcement(p))
        }
    }

    /// The steering card goes 5 seconds after it became visible. Screenshots keep it.
    private func endSteerTutorial() async {
        guard !LaunchConfig.shared.uiTest else { return }
        do { try await Task.sleep(nanoseconds: 5_000_000_000) } catch { return }
        withAnimation(.easeOut(duration: 0.25)) { tutorial = nil }
    }

    private func announcement(_ p: RideController.Phase) -> String {
        switch p {
        case .results: c.summary.crashed ? "Wipeout. \(Int(c.summary.distance)) metres." : "Run over. \(Int(c.summary.distance)) metres."
        case .levelComplete: "Level complete."
        case .secondPushOffer: "Out of steam."
        default: ""
        }
    }

    private func start() {
        GlideHUD.shared.show(1)
        GameEvents.shared.post(.screen("ride"))
        let cfg = LaunchConfig.shared
        if case .level(let l) = c.mode, l.id == store.catalog.levels.first?.id, !store.save.tutorialDone { tutorial = .pull }
        guard cfg.uiTest, let code = cfg.screen else { return }
        switch code {
        case "02": tutorial = .pull
        case "03": tutorial = .steer; c.previewFreeze(at: cfg.rideAt ?? 64)
        case "08": c.previewPull()
        case "09":
            if (cfg.rideAt ?? 0) >= 99_999 { c.autopilot(freezeAt: nil) }   // live bot run (CI screen recording)
            else { c.previewFreeze(at: cfg.rideAt ?? 212) }
        case "10":
            c.previewFreeze(at: cfg.rideAt ?? 238)
            c.previewFlip(-2.3)
        case "10a":
            c.previewFreeze(at: cfg.rideAt ?? 238)
            c.previewFlip(0)
        case "10c":
            c.previewFreeze(at: cfg.rideAt ?? 271)
            c.previewFlipBanner(2)
        case "11": c.previewFreeze(at: cfg.rideAt ?? 212, pausing: true)
        case "12": c.previewRun(sling: 1, sled: 1, secondPushOffer: true, stopAt: 0.7)
        case "13": c.previewRun(sling: 1, sled: 1, stopAt: 0.7)       // past the "early" seed's 62 % best: NEW BEST
        case "13b": c.previewRun(sling: 1, sled: 1, crash: true, stopAt: 0.42)
        case "14": c.previewRun()
        case "15": c.previewRescue()
        default: break
        }
    }

    // MARK: touches

    private func touchLayer(_ g: GeometryProxy) -> some View {
        Color.clear.contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { v in onDrag(v, g) }
                .onEnded { v in onEnd(v, g) })
            .accessibilityElement()
            .accessibilityLabel(c.phase == .launch ? "Sling. Drag down to pull, let go to launch." : "Slope. Drag left or right to steer. On long jumps swipe up to front flip or down to backflip.")
            .accessibilityAddTraits(.allowsDirectInteraction)
    }

    private func inButtonFrames(_ p: CGPoint, _ g: GeometryProxy) -> Bool {
        let s = g.size, bottom = s.height - HUDSize.bottomPad(g), m = SSMetrics.screenMargin
        let gauge = CGRect(x: m, y: bottom - HUDSize.gauge, width: HUDSize.gauge, height: HUDSize.gauge)
        let rocket = CGRect(x: s.width - m - HUDSize.rocket, y: bottom - HUDSize.rocket, width: HUDSize.rocket, height: HUDSize.rocket)
        return gauge.insetBy(dx: -6, dy: -6).contains(p) || rocket.insetBy(dx: -6, dy: -6).contains(p)
    }

    private func onDrag(_ v: DragGesture.Value, _ g: GeometryProxy) {
        let h = g.size.height
        if dragMode == .none {
            switch c.phase {
            case .launch:
                dragMode = v.startLocation.y > h * 0.4 ? .pull : .ignore
            case .riding:
                // in the air the whole screen flips (swipe up / down); on the ground the lower part steers
                if !inButtonFrames(v.startLocation, g) && (c.state.air > 0 || v.startLocation.y > h * 0.45) { dragMode = .steer; steerFrom = .zero; c.steerBegan(at: v.startLocation) }
                else { dragMode = .ignore }
            default: dragMode = .ignore
            }
        }
        switch dragMode {
        case .pull: c.pullChanged(v.translation.height)
        case .steer:
            guard c.phase == .riding else { break }
            // the thumb stayed down while the rope pulled Pip out: steering starts again from where it is now
            if !c.touching { steerFrom = v.translation; c.steerBegan(at: v.location) }
            c.steerChanged(dx: v.translation.width - steerFrom.width, dy: v.translation.height - steerFrom.height)
        default: break
        }
    }

    private func onEnd(_ v: DragGesture.Value, _ g: GeometryProxy) {
        switch dragMode {
        case .pull: c.release()
        case .steer: c.steerEnded()
        default: break
        }
        dragMode = .none
    }

    private var stick: some View {
        ZStack {
            Circle().strokeBorder(.white.opacity(0.55), lineWidth: 3).frame(width: 124, height: 124)
                .background(Circle().fill(.white.opacity(0.12)))
            Circle().fill(.white.opacity(0.9)).frame(width: 54, height: 54)
                .shadow(color: SSColor.ink.opacity(0.3), radius: 6, y: 3)
                .offset(x: c.stickOffset)
        }
        .position(c.stickOrigin)
        .allowsHitTesting(false)
        .transition(.opacity)
        .accessibilityHidden(true)
    }

    // MARK: HUD (09 / 16)

    private func hud(_ g: GeometryProxy) -> some View {
        ZStack {
            VStack(spacing: 4) {
                TopBarLayout {
                    GlassIconButton(asset: "icon.pause", label: A11y.pause, size: 44) { GameEvents.shared.post(.button(.normal)); c.pause() }
                    VStack(spacing: -4) {
                        // 31 pt number, 20 pt unit: "9,999 m" fits beside a 5-digit coin pill, even on the SE
                        Text("\(Text(Int(c.hudDistance).formatted()).font(SSFont.display(31)))\(Text(" m").font(SSFont.display(20)))")
                            .foregroundStyle(.white).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).titleShadow()
                            .accessibilityIdentifier("hud.distance")
                        HStack(spacing: 5) {
                            ForEach(0..<c.flakeTotal, id: \.self) { i in
                                Image("icon.flake").resizable().frame(width: 20, height: 20).opacity(i < c.hudFlakes ? 1 : 0.35)
                            }
                        }.accessibilityElement().accessibilityLabel("\(c.hudFlakes) of \(c.flakeTotal) golden flakes")
                    }
                    HStack(spacing: 6) {
                        Image("icon.coin").resizable().frame(width: 24, height: 24)
                        Text("+\(c.hudCoins.formatted())").font(SSFont.display(20)).monospacedDigit().foregroundStyle(.white).lineLimit(1).fixedSize()
                    }
                    .padding(.leading, 7).padding(.trailing, 12).frame(height: 36)
                    .background(Capsule().fill(SSColor.ink.opacity(0.86)).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
                    .accessibilityElement(children: .combine).accessibilityLabel("\(c.hudCoins) coins this run")
                }
                Spacer()
                HStack(alignment: .bottom) {
                    SpeedGauge(kmh: c.hudSpeedKmh)
                    Spacer()
                    RocketButton(count: c.rocketsLeft, enabled: c.canRocket, active: c.rocketActive) { c.fireRocket() }
                }
            }
            .padding(.horizontal, SSMetrics.screenMargin)
            .padding(.top, 6)
            .padding(.bottom, HUDSize.bottomPad(g))
            .dynamicTypeSize(...DynamicTypeSize.large)      // fixed sizes: larger text would leave the dial and the pills
            ProgressRail(progress: c.hudProgress, best: c.bestBefore / max(1, c.course.length), checkpoints: [0.25, 0.5, 0.75])
                .frame(width: 32, height: g.size.height * 0.43)
                .position(x: g.size.width - 28, y: g.size.height * 0.18 + g.size.height * 0.215)
                .dynamicTypeSize(...DynamicTypeSize.large)
            if c.phase == .paused { PauseCard(c: c) }
        }
    }

    // MARK: result cards

    @ViewBuilder private func phaseCards(_ g: GeometryProxy) -> some View {
        switch c.phase {
        case .secondPushOffer: SecondPushCard(c: c).transition(.scale(scale: 0.9).combined(with: .opacity))
        case .results: ResultsCard(c: c, done: { leave(goingHome: true) { router.goHome(store) } }, retry: retry, upgrade: { k in router.go(.home); router.show(.upgrade(k)) })
            .transition(.move(edge: .bottom).combined(with: .opacity))
        case .levelComplete: LevelCompleteCard(c: c, next: nextLevel, home: { leave(goingHome: true) { router.goHome(store) } })
            .transition(.opacity)
            .onAppear { if g.size.height >= SSMetrics.compactHeight { hideRider() } }
        default: EmptyView()
        }
    }

    /// Level complete shows a large picture of the rider: the one in the 3D world must not look out from behind it.
    private func hideRider() {
        stage.renderer?.pipRig.isEnabled = false
        stage.renderer?.shadow?.isEnabled = false
    }

    /// Leaving a finished run: a full-screen ad comes first when the rules allow one (Core/Ads.swift).
    private func leave(goingHome: Bool, _ go: @escaping () -> Void) {
        AdService.shared.betweenRuns(store, goingHome: goingHome, then: go)
    }

    /// Start over on the same level.
    private func retry() {
        guard case .level(let l) = c.mode else { return }
        leave(goingHome: false) { router.play(.level(l)) }      // through the loading card, so the ride view is rebuilt
    }

    private func nextLevel() { leave(goingHome: false, goNext) }

    private func goNext() {
        guard case .level(let l) = c.mode else { return }
        // the first finish: its chest opens on Home, which already shows the next level
        if store.waitingChest != nil { router.goHome(store); return }
        if let n = store.catalog.next(of: l.id), store.unlocked(n.id) { router.play(.level(n)) }
        else { router.go(.levels) }
    }
}
