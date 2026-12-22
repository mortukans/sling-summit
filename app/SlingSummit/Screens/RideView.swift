// RideView.swift
// Sling Summit — screens 02/03 (tutorials), 08 Launch, 09/16 Ride HUD, 10 Trick,
// 11 Pause, 12 Second Push, 13 Run results, 14 Level complete, 17 New record.
// Ride3DRenderer (RealityKit) draws the world, or the SpriteKit RideScene as a fallback;
// everything here is SwiftUI on top.

import SwiftUI
import SpriteKit
import Combine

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
    let scene: RideScene?
    private var relay: AnyCancellable?

    init(mode: RideMode, store: GameStore) {
        let ctrl = RideController(mode: mode, store: store)
        controller = ctrl
        let reduce = UIAccessibility.isReduceMotionEnabled
        var r: Ride3DRenderer? = nil
        // 3D ride when the art is bundled; the 2.5D SpriteKit scene otherwise
        if Art3D.available && !LaunchConfig.shared.force2D {
            let candidate = Ride3DRenderer(controller: ctrl, reduceMotion: reduce)
            if candidate.ready { r = candidate } else { candidate.stop() }
        }
        renderer = r
        if r == nil {
            let s = RideScene(size: CGSize(width: 393, height: 852), course: ctrl.course, skyTheme: ctrl.sky,
                              pipAsset: store.save.pipBackAsset, reduceMotion: reduce)
            s.controller = ctrl
            scene = s
        } else {
            scene = nil
        }
        relay = ctrl.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }
}

private struct RideScreen: View {
    @StateObject private var stage: RideStage
    private var c: RideController { stage.controller }
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var dragMode: DragMode = .none
    @State private var tutorial: Tutorial? = nil
    @State private var showError: ErrorInfo? = nil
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
                } else if let scene = stage.scene {
                    SpriteView(scene: scene, preferredFramesPerSecond: 60, options: [.ignoresSiblingOrder])
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                }
                touchLayer(g)
                switch c.phase {
                case .launch: LaunchOverlay(c: c, size: g.size, tutorial: tutorial == .pull, flatSling: stage.renderer == nil, back: { router.go(.home) })
                case .riding, .paused: hud(g)
                default: EmptyView()
                }
                if c.phase == .riding, tutorial == .steer { SteerTutorial().allowsHitTesting(false) }
                if c.phase == .riding { FlipLayer(ring: c.ring, hint: c.flipHint, size: g.size, inset: g.safeAreaInsets, floor: g.size.height - HUDSize.bottomPad(g) - HUDSize.gauge) }
                RideMechanicsOverlay(c: c)
                if c.stickVisible && c.phase == .riding { stick }
                if let b = c.banner, c.phase == .riding || c.phase == .paused { BannerView(banner: b).allowsHitTesting(false) }
                phaseCards(g)
                if let e = showError { ErrorCard(info: e, retry: { showError = nil; triple() }, other: { showError = nil }) }
            }
        }
        .onAppear(perform: start)
        .onDisappear { stage.renderer?.stop() }
        .onChange(of: c.phase) { _, p in
            if p == .riding, tutorial == .pull { tutorial = .steer; DispatchQueue.main.asyncAfter(deadline: .now() + 5) { if tutorial == .steer { tutorial = nil } } }
            if p == .levelComplete || p == .results { tutorial = nil }
            UIAccessibility.post(notification: .announcement, argument: announcement(p))
        }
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
            .accessibilityLabel(c.phase == .launch ? "Sling. Drag down to pull, let go to launch." : "Slope. Drag left or right to steer. On long jumps drag up to front flip or down to backflip.")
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
                // in the air the whole screen flips (drag up / down); on the ground the lower part steers
                if !inButtonFrames(v.startLocation, g) && (c.state.air > 0 || v.startLocation.y > h * 0.45) { dragMode = .steer; c.steerBegan(at: v.startLocation) }
                else { dragMode = .ignore }
            default: dragMode = .ignore
            }
        }
        switch dragMode {
        case .pull: c.pullChanged(v.translation.height)
        case .steer: c.steerChanged(dx: v.translation.width, dy: v.translation.height)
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
                    GlassIconButton(asset: "icon.pause", label: A11y.pause, size: 44) { c.pause() }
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
            ProgressRail(progress: c.hudProgress, best: c.bestBefore / max(1, c.course.length), checkpoints: [0.25, 0.5, 0.75])
                .frame(width: 32, height: g.size.height * 0.43)
                .position(x: g.size.width - 28, y: g.size.height * 0.18 + g.size.height * 0.215)
            if c.phase == .paused { PauseCard(c: c) }
        }
    }

    // MARK: result cards

    @ViewBuilder private func phaseCards(_ g: GeometryProxy) -> some View {
        switch c.phase {
        case .secondPushOffer: SecondPushCard(c: c).transition(.scale(scale: 0.9).combined(with: .opacity))
        case .results: ResultsCard(c: c, triple: triple, done: { leave { router.go(.home) } }, retry: retry, upgrade: { k in router.go(.home); router.show(.upgrade(k)) })
            .transition(.move(edge: .bottom).combined(with: .opacity))
        case .levelComplete: LevelCompleteCard(c: c, triple: triple, next: nextLevel, home: { leave { router.go(.home) } })
            .transition(.opacity)
        default: EmptyView()
        }
    }

    private func triple() {
        c.tripleIt { ok in
            if !ok { showError = ErrorInfo(title: "Video not ready", message: "We couldn't load a bonus video. Your \(c.summary.earned) coins are safe.", retryTitle: "Retry", actionTitle: "Collect \(c.summary.earned)") }
        }
    }

    /// Start over on the same level.
    /// Leaving a finished run: every 3rd run shows one full-screen ad first (Core/Ads.swift).
    private func leave(_ go: @escaping () -> Void) {
        AdService.shared.betweenRuns(store, then: go)
    }

    private func retry() {
        guard case .level(let l) = c.mode else { return }
        leave { router.play(.level(l)) }      // through the loading card, so the ride view is rebuilt
    }

    private func nextLevel() { leave(goNext) }

    private func goNext() {
        guard case .level(let l) = c.mode else { return }
        // a chest the first time each level is finished
        if !store.save.chestsOpened.contains(l.id) {
            router.go(.home); router.show(.chest(l.id)); return
        }
        if let n = store.catalog.next(of: l.id), store.unlocked(n.id) { router.play(.level(n)) }
        else { router.go(.levels) }
    }
}

// MARK: - Launch (08) and pull tutorial (02)

private struct LaunchOverlay: View {
    @ObservedObject var c: RideController
    let size: CGSize
    let tutorial: Bool
    /// The 2D posts only for the SpriteKit fallback; the 3D ride draws a real sling.
    var flatSling = true
    var back: () -> Void

    var body: some View {
        ZStack {
            if flatSling { SlingPosts(pull: c.pull, size: size).allowsHitTesting(false) }
            if c.pull > 4 || c.loaded {
                PowerArc(power: c.power, loaded: c.loaded)
                    .frame(width: size.width * 0.62, height: size.width * 0.62)
                    .position(x: size.width / 2, y: size.height * 0.66 - size.width * 0.05 + c.pull * 0.4)
                    .allowsHitTesting(false)
                Text("\(Int((c.power * 100).rounded()))%").font(SSFont.display(46)).foregroundStyle(.white)
                    .shadow(color: SSColor.ink, radius: 0, x: 0, y: 3).shadow(color: SSColor.ink, radius: 2)
                    .position(x: size.width / 2, y: size.height * 0.47 + c.pull * 0.4)
                    .accessibilityIdentifier("launch.power")
            }
            VStack {
                HStack(spacing: 10) {
                    GlassIconButton(asset: "icon.back", label: A11y.back, action: back)
                    Text(c.levelTitle).font(SSFont.display(17)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, 16).frame(height: 44)
                        .background(Capsule().fill(SSColor.ink.opacity(0.86)).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
                    if !tutorial {
                        Spacer(minLength: 0)
                        CurrencyChip(asset: "icon.coin", value: c.hudCoins == 0 ? nil : c.hudCoins)
                    }
                }
                .padding(.horizontal, SSMetrics.screenMargin).padding(.top, 8)
                if tutorial {
                    GlassPanel(radius: 26) {
                        VStack(spacing: 6) {
                            Text("Drag down to pull").font(SSFont.display(30))
                            (Text("Let go in the ") + Text("green zone").foregroundColor(SSColor.mint) + Text(" for a Perfect start."))
                                .font(SSFont.body(17, weight: .heavy)).multilineTextAlignment(.center)
                        }.padding(.vertical, 18).padding(.horizontal, 16).frame(maxWidth: .infinity)
                    }
                    .padding(.horizontal, 24).padding(.top, 40)
                }
                Spacer()
                if tutorial && c.pull < 10 { HandHint(direction: .down).padding(.bottom, 60).allowsHitTesting(false) }
                else if !tutorial {
                    GlassPanel(radius: 22) {
                        VStack(spacing: 4) {
                            Text(c.loaded ? "LET GO!" : "PULL DOWN").font(SSFont.display(26)).foregroundStyle(c.loaded ? SSColor.mint : .white)
                            Text(c.loaded ? "RELEASE IN THE GREEN ZONE" : "DRAG ANYWHERE BELOW PIP").font(SSFont.caption).tracking(1)
                        }.padding(.vertical, 14).frame(maxWidth: .infinity)
                    }
                    .padding(.horizontal, 64).padding(.bottom, 28)
                    .allowsHitTesting(false)
                }
            }
        }
    }
}

private struct CurrencyChip: View {
    let asset: String
    let value: Int?
    @EnvironmentObject var store: GameStore
    var body: some View {
        HStack(spacing: 6) {
            Image(asset).resizable().frame(width: 26, height: 26)
            Text((value ?? store.save.coins).formatted()).font(SSFont.display(19)).monospacedDigit().foregroundStyle(.white)
        }
        .padding(.horizontal, 10).frame(height: 40)
        .background(Capsule().fill(SSColor.ink.opacity(0.86)).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
    }
}

/// The two wooden posts and the orange band, stretched by the pull.
private struct SlingPosts: View {
    let pull: CGFloat
    let size: CGSize
    var body: some View {
        let w = size.width, h = size.height
        let postW = w * 0.075
        let postTop = h * 0.43
        let pipY = h * 0.66 + pull * 0.4
        ZStack {
            Canvas { ctx, _ in
                let band = Path { p in
                    p.move(to: CGPoint(x: postW * 0.9, y: postTop + h * 0.07))
                    p.addQuadCurve(to: CGPoint(x: w / 2 - w * 0.17, y: pipY + h * 0.0), control: CGPoint(x: w * 0.17, y: pipY - h * 0.02))
                    p.move(to: CGPoint(x: w - postW * 0.9, y: postTop + h * 0.07))
                    p.addQuadCurve(to: CGPoint(x: w / 2 + w * 0.17, y: pipY + h * 0.0), control: CGPoint(x: w * 0.83, y: pipY - h * 0.02))
                }
                ctx.stroke(band, with: .color(SSColor.emberEdge), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                ctx.stroke(band, with: .color(SSColor.ember), style: StrokeStyle(lineWidth: 6, lineCap: .round))
            }
            ForEach([0, 1], id: \.self) { i in
                VStack(spacing: 0) {
                    Ellipse().fill(.white).frame(width: postW * 1.3, height: postW * 0.45)
                    ZStack(alignment: .top) {
                        Rectangle().fill(LinearGradient(colors: [Color(hex: 0x6B4022), Color(hex: 0xA8703F), Color(hex: 0x6B4022)], startPoint: .leading, endPoint: .trailing))
                        VStack(spacing: 2) { ForEach(0..<3, id: \.self) { _ in Rectangle().fill(Color(hex: 0xE9CF95)).frame(height: 3) } }
                            .padding(.top, h * 0.06)
                    }
                    .frame(width: postW)
                }
                .frame(width: postW * 1.3, height: h - postTop + 20)
                .position(x: i == 0 ? postW * 0.7 : w - postW * 0.7, y: postTop + (h - postTop) / 2)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Power arc: blue fill to 80 %, swinging needle in the loaded band, mint Perfect zone at 92–100 %.
private struct PowerArc: View {
    let power: Double
    let loaded: Bool
    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            let r = s / 2 - 12
            let c = CGPoint(x: g.size.width / 2, y: g.size.height / 2)
            // arc from 180° (left) over the top to 360° (right)
            let pt: (Double) -> CGPoint = { f in CGPoint(x: c.x + cos(Double.pi + Double.pi * f) * r, y: c.y + sin(Double.pi + Double.pi * f) * r) }
            ZStack {
                Path { p in p.addArc(center: c, radius: r, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false) }
                    .stroke(SSColor.ink.opacity(0.55), style: StrokeStyle(lineWidth: 22, lineCap: .round))
                Path { p in p.addArc(center: c, radius: r, startAngle: .degrees(180), endAngle: .degrees(180 + 180 * min(power, 1)), clockwise: false) }
                    .stroke(LinearGradient(colors: [Color(hex: 0x8FE3FF), SSColor.glacier], startPoint: .leading, endPoint: .trailing), style: StrokeStyle(lineWidth: 12, lineCap: .round))
                Path { p in p.addArc(center: c, radius: r, startAngle: .degrees(180 + 180 * 0.80), endAngle: .degrees(180 + 180 * 0.92), clockwise: false) }
                    .stroke(SSColor.gold.opacity(0.85), style: StrokeStyle(lineWidth: 12))
                Path { p in p.addArc(center: c, radius: r, startAngle: .degrees(180 + 180 * 0.92), endAngle: .degrees(360), clockwise: false) }
                    .stroke(SSColor.mint, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                Circle().fill(.white).frame(width: 30, height: 30).overlay(Circle().strokeBorder(SSColor.ink, lineWidth: 4))
                    .position(pt(min(power, 1)))
                Text("PERFECT").font(SSFont.display(15)).foregroundStyle(SSColor.mint)
                    .shadow(color: SSColor.ink, radius: 0, x: 0, y: 2)
                    .position(x: pt(0.97).x + 6, y: pt(0.97).y + 34)
            }
        }
        .accessibilityElement().accessibilityLabel("Power \(Int(power * 100)) percent\(power >= Launch.perfectMin ? ", perfect zone" : "")")
    }
}

private struct HandHint: View {
    enum Direction { case down, sideways }
    var direction: Direction
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var t = false
    var body: some View {
        VStack(spacing: 6) {
            if direction == .down {
                Image(systemName: "hand.point.up.left.fill").font(.system(size: 54)).foregroundStyle(Color(hex: 0xFFE2C6))
                    .shadow(color: SSColor.ink, radius: 0, x: 2, y: 2)
                    .offset(y: t ? 40 : 0)
                Image(systemName: "chevron.down").font(.system(size: 38, weight: .heavy)).foregroundStyle(.white)
            } else {
                HStack(spacing: 30) {
                    Image(systemName: "arrow.left").font(.system(size: 26, weight: .heavy))
                    Image(systemName: "hand.point.up.left.fill").font(.system(size: 50)).foregroundStyle(Color(hex: 0xFFE2C6))
                        .offset(x: t ? 26 : -26)
                    Image(systemName: "arrow.right").font(.system(size: 26, weight: .heavy))
                }.foregroundStyle(.white)
            }
        }
        .onAppear { guard !reduce else { return }; withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) { t = true } }
        .accessibilityHidden(true)
    }
}

private struct SteerTutorial: View {
    var body: some View {
        VStack {
            GlassPanel(radius: 22) {
                VStack(spacing: 4) {
                    Text("Hold and slide to steer").font(SSFont.display(24))
                    Text("Follow the coins. Let go to ride straight.").font(SSFont.body(15, weight: .heavy))
                }.padding(.vertical, 14).padding(.horizontal, 12).frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 30).padding(.top, 120)
            Spacer()
            HandHint(direction: .sideways).padding(.bottom, 120)
        }
    }
}

/// The flip feedback layer: the landing ring around Pip while he flips (10b) and, until 3 flips are
/// landed, the hint under him (10a) that turns into "Let go in the green" once he spins.
private struct FlipLayer: View {
    @ObservedObject var ring: FlipRing
    let hint: Bool
    let size: CGSize
    let inset: EdgeInsets
    let floor: CGFloat          // top of the speed gauge / rocket row
    var body: some View {
        // the renderer projects in full-screen points; this layer sits inside the safe area
        let pip = ring.centre.map { CGPoint(x: $0.x - inset.leading, y: $0.y - inset.top) }
            ?? CGPoint(x: size.width / 2, y: size.height * CameraRig.pipScreenY)
        ZStack {
            if ring.shown {
                FlipLandingRing(degrees: ring.degrees).position(pip).transition(.opacity)
                if hint {
                    Text("Let go in the green").font(SSFont.display(19)).foregroundStyle(.white).lineLimit(1)
                        .padding(.horizontal, 20).frame(height: 42)
                        .background(Capsule().fill(SSColor.ink.opacity(0.86)).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
                        .position(x: size.width / 2, y: min(pip.y + 136, floor - 29))
                }
            } else if hint {
                FlipHint().padding(.horizontal, 22)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, size.height - floor + 8)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }
}

/// 10a: under Pip on long jumps, until the player has landed 3 flips.
private struct FlipHint: View {
    var body: some View {
        HStack(spacing: 6) {
            side("icon.flip.front", "Drag up", "Front flip")
            Image("ui.flip.drag").resizable().scaledToFit().frame(height: 66)
            side("icon.flip.back", "Drag down", "Backflip")
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .frame(maxWidth: 360)
        .background(RoundedRectangle(cornerRadius: 26).fill(SSColor.ink.opacity(0.82)).overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Drag up for a front flip, drag down for a backflip. Let go to straighten up.")
    }

    private func side(_ icon: String, _ title: String, _ sub: String) -> some View {
        HStack(spacing: 8) {
            Image(icon).resizable().scaledToFit().frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: -5) {
                Text(title).font(SSFont.display(21)).foregroundStyle(.white)
                Text(sub).font(SSFont.body(15, weight: .heavy)).foregroundStyle(SSColor.skyLight)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

/// 10b: 200 pt ring centred on Pip's body. Green arc = the ±flipLandDeg landing zone, white dot = his flip angle.
private struct FlipLandingRing: View {
    let degrees: Double
    var body: some View {
        let zone = TrackV2.flipLandDeg
        ZStack {
            Circle().stroke(SSColor.ink.opacity(0.42), lineWidth: 13)
            Circle().trim(from: 0, to: 2 * zone / 360).stroke(SSColor.mint, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                .rotationEffect(.degrees(-90 - zone))
            Circle().fill(.white).frame(width: 26, height: 26)
                .overlay(Circle().fill(abs(degrees) <= zone ? SSColor.mint : SSColor.ember).frame(width: 10, height: 10))
                .overlay(Circle().strokeBorder(SSColor.ink, lineWidth: 4))
                .offset(y: -100).rotationEffect(.degrees(degrees))
        }
        .frame(width: 200, height: 200)
        .accessibilityHidden(true)
    }
}

// MARK: - HUD parts

/// Bottom-row sizes (09), shared with the touch layer so drags on the buttons never steer.
private enum HUDSize {
    static let gauge: CGFloat = 76
    static let rocket: CGFloat = 70
    static func bottomPad(_ g: GeometryProxy) -> CGFloat { g.safeAreaInsets.bottom > 0 ? 10 : 16 }
}

/// Pause left, coin pill right, distance centred under them; a long distance slides left (then shrinks)
/// instead of running into the pill.
private struct TopBarLayout: Layout {
    var gap: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let h = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: proposal.width ?? 402, height: h)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let l = subviews[0].sizeThatFits(.unspecified), r = subviews[2].sizeThatFits(.unspecified)
        let room = max(0, b.width - l.width - r.width - 2 * gap)
        let m = subviews[1].sizeThatFits(ProposedViewSize(width: room, height: nil))
        subviews[0].place(at: b.origin, proposal: .unspecified)
        subviews[2].place(at: CGPoint(x: b.maxX - r.width, y: b.minY + (l.height - r.height) / 2), proposal: .unspecified)
        let lo = b.minX + l.width + gap + m.width / 2, hi = b.maxX - r.width - gap - m.width / 2
        subviews[1].place(at: CGPoint(x: max(lo, min(hi, b.midX)), y: b.minY), anchor: .top,
                          proposal: ProposedViewSize(width: min(m.width, room), height: nil))
    }
}

private struct SpeedGauge: View {
    let kmh: Double
    var body: some View {
        ZStack {
            Circle().fill(SSColor.ink.opacity(0.86)).overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 1.5))
            Circle().trim(from: 0.1, to: 0.1 + 0.8 * min(1, kmh / 119))
                .stroke(LinearGradient(colors: [Color(hex: 0x8FE3FF), SSColor.glacier], startPoint: .top, endPoint: .bottom), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(90)).padding(7)
            VStack(spacing: -4) {
                Text("\(Int(kmh.rounded()))").font(SSFont.display(28)).monospacedDigit()
                Text("km/h").font(SSFont.body(11, weight: .black)).foregroundStyle(SSColor.textSecondary)
            }.foregroundStyle(.white)
        }
        .frame(width: HUDSize.gauge, height: HUDSize.gauge)
        .accessibilityElement().accessibilityLabel("Speed \(Int(kmh)) kilometres per hour")
    }
}

private struct RocketButton: View {
    let count: Int
    let enabled: Bool
    let active: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image("icon.rocket").resizable().scaledToFit().frame(width: 34, height: 34)
                .frame(width: HUDSize.rocket, height: HUDSize.rocket)
                .background(RoundedRectangle(cornerRadius: 22).fill(active ? AnyShapeStyle(GemStyle.blue.gradient) : AnyShapeStyle(SSColor.ink.opacity(0.86)))
                    .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
                .overlay(alignment: .topTrailing) {
                    Text("\(count)").font(SSFont.body(12, weight: .black)).foregroundStyle(.white)
                        .frame(minWidth: 22, minHeight: 22).background(Circle().fill(SSColor.alert).overlay(Circle().strokeBorder(.white, lineWidth: 2)))
                        .offset(x: 6, y: -6)
                }
                .opacity(enabled || active ? 1 : 0.55)
        }
        .buttonStyle(PressScale())
        .disabled(!enabled)
        .accessibilityLabel(A11y.rocket)
        .accessibilityValue("\(count) left")
        .accessibilityIdentifier("hud.rocket")
    }
}

private struct ProgressRail: View {
    let progress: Double
    let best: Double
    let checkpoints: [Double]
    var body: some View {
        GeometryReader { g in
            let h = g.size.height
            ZStack(alignment: .bottom) {
                Capsule().fill(SSColor.ink.opacity(0.55)).frame(width: 14)
                Capsule().fill(LinearGradient(colors: [SSColor.mint, Color(hex: 0x18C48F)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 14, height: max(14, h * progress))
                ForEach(checkpoints, id: \.self) { cp in
                    Capsule().fill(SSColor.mint).frame(width: 26, height: 4).offset(y: -h * cp)
                }
                if best > 0.01 {
                    HStack(spacing: 2) {
                        Text("BEST").font(SSFont.body(10, weight: .black)).foregroundStyle(SSColor.gold).fixedSize()
                        Capsule().fill(SSColor.gold).frame(width: 26, height: 4)
                    }.offset(x: -14, y: -h * min(1, best))
                }
                Image("pip.avatar").resizable().frame(width: 30, height: 30)
                    .overlay(Circle().strokeBorder(SSColor.mint, lineWidth: 2.5))
                    .offset(y: -h * progress + 15)
                Image("icon.flag").resizable().frame(width: 20, height: 20).offset(x: 2, y: -h - 6)
            }
            .frame(width: g.size.width, height: h)
        }
        .accessibilityElement().accessibilityLabel("Progress \(Int(progress * 100)) percent")
    }
}

/// Trick / flip / checkpoint banners. Sits in the top band under the distance, above the horizon,
/// so it never covers the track ahead or Pip.
private struct BannerView: View {
    let banner: RideController.Banner
    var body: some View {
        let big = banner.style == .trick || banner.style == .perfect
        VStack(spacing: -6) {
            // Baloo's line box is tall: pull the lines and the chips together as in 10c
            VStack(spacing: big ? -34 : -12) {
                ForEach(Array(banner.title.split(separator: "\n").enumerated()), id: \.offset) { _, line in
                    Text(String(line)).font(SSFont.display(big ? 52 : 34)).lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            .foregroundStyle(LinearGradient(colors: [Color(hex: 0xFFE58A), SSColor.gold, SSColor.goldDeep], startPoint: .top, endPoint: .bottom))
            .shadow(color: SSColor.ink, radius: 0, x: 0, y: 4).shadow(color: SSColor.ink.opacity(0.5), radius: 6)
            .rotationEffect(.degrees(banner.style == .trick ? -3 : 0))
            if banner.coins != nil || banner.speedKmh != nil {
                HStack(spacing: 10) {
                    if let coins = banner.coins {
                        chip { Image("icon.coin").resizable().frame(width: 24, height: 24); Text("+\(coins.formatted())").foregroundStyle(.white) }
                    }
                    if let kmh = banner.speedKmh { chip { Text("+\(kmh) km/h").foregroundStyle(SSColor.ice) } }
                }
            } else if let s = banner.subtitle {
                Text(s).font(SSFont.body(15, weight: .black)).foregroundStyle(SSColor.ink)
                    .padding(.horizontal, 14).padding(.vertical, 5).background(Capsule().fill(SSColor.mint))
            }
        }
        .padding(.horizontal, 24)
        .frame(maxHeight: .infinity, alignment: .top).padding(.top, 130)
        .transition(.scale(scale: 0.6).combined(with: .opacity))
        .accessibilityElement(children: .combine)
    }

    private func chip<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 6) { content() }
            .font(SSFont.display(20)).monospacedDigit().lineLimit(1)
            .padding(.horizontal, 14).frame(height: 38)
            .background(Capsule().fill(SSColor.ink.opacity(0.86)).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
    }
}

// MARK: - 11 Pause

private struct PauseCard: View {
    @ObservedObject var c: RideController
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    var body: some View {
        ZStack {
            SSColor.ink.opacity(0.45).ignoresSafeArea()
            GlassPanel(radius: 26) {
                VStack(spacing: 14) {
                    Ribbon(text: "PAUSED", style: .blue, size: 26).padding(.top, -34)
                    Text(c.levelTitle.uppercased() + " · \(Int(c.hudDistance)) M").font(SSFont.caption).tracking(0.8)
                        .foregroundStyle(SSColor.textSecondary).lineLimit(1).minimumScaleFactor(0.7)
                    HStack(spacing: 22) {
                        PauseToggle(icon: "icon.sound", title: "SOUND", on: $store.save.settings.sound)
                        PauseToggle(icon: "icon.haptic", title: "HAPTICS", on: $store.save.settings.haptics)
                    }
                    Button { c.resume() } label: { Label { Text("RESUME") } icon: { Image("icon.play").resizable().frame(width: 22, height: 22) } .frame(maxWidth: .infinity) }
                        .buttonStyle(GemButtonStyle(style: .primary, size: .large)).accessibilityIdentifier("pause.resume")
                    HStack(spacing: 10) {
                        Button { router.go(.loading(c.mode)) } label: { Label { Text("RESTART") } icon: { Image("icon.restart").resizable().frame(width: 18, height: 18) }.frame(maxWidth: .infinity) }
                            .buttonStyle(GemButtonStyle(style: .blue, size: .medium))
                        Button { router.go(.home) } label: { Label { Text("HOME") } icon: { Image("icon.home").resizable().frame(width: 18, height: 18) }.frame(maxWidth: .infinity) }
                            .buttonStyle(GemButtonStyle(style: .glass, size: .medium))
                    }
                    Text("Restart ends this run. Coins from it are kept.").font(SSFont.body(13, relativeTo: .footnote)).foregroundStyle(SSColor.textSecondary)
                }
                .padding(.horizontal, 18).padding(.vertical, 18)
            }
            .padding(.horizontal, 24)
        }
    }
}

private struct PauseToggle: View {
    let icon: String
    let title: String
    @Binding var on: Bool
    var body: some View {
        Button { on.toggle() } label: {
            VStack(spacing: 6) {
                Image(icon).resizable().scaledToFit().frame(width: 22, height: 22)
                    .frame(width: 46, height: 46)
                    .background(RoundedRectangle(cornerRadius: 14).fill(on ? SSColor.navy : SSColor.ink).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(on ? 0.5 : 0.2), lineWidth: 1.5)))
                    .opacity(on ? 1 : 0.5)
                Text("\(title) \(on ? "ON" : "OFF")").font(SSFont.body(11, weight: .black)).foregroundStyle(.white)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title.capitalized).accessibilityValue(on ? "On" : "Off")
    }
}

// MARK: - 12 Second Push

private struct SecondPushCard: View {
    @ObservedObject var c: RideController
    @State private var countdown = 5
    @State private var timer: Timer? = nil
    var body: some View {
        ZStack {
            SSColor.ink.opacity(0.45).ignoresSafeArea()
            GlassPanel(radius: 26) {
                VStack(spacing: 14) {
                    VStack(spacing: 2) {
                        Text("Out of steam!").font(SSFont.display(30))
                        Text("Only \(Int(max(0, c.course.length - c.sim.distance))) m to the finish.").font(SSFont.body(15, weight: .heavy))
                    }
                    ZStack {
                        Circle().stroke(SSColor.ink, lineWidth: 12)
                        Circle().trim(from: 0, to: c.sim.progress).stroke(SSColor.mint, style: StrokeStyle(lineWidth: 12, lineCap: .round)).rotationEffect(.degrees(-90))
                        VStack(spacing: 0) {
                            Text("\(Int(c.sim.progress * 100))%").font(SSFont.display(40))
                            Text("\(Int(c.sim.distance)) / \(Int(c.course.length)) m").font(SSFont.body(12, weight: .black)).foregroundStyle(SSColor.textSecondary)
                        }
                    }
                    .frame(width: 140, height: 140)
                    HStack(spacing: 12) {
                        Image("icon.rocket").resizable().frame(width: 26, height: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Second Push").font(SSFont.body(16, weight: .black))
                            Text("Get pushed at \(Int(Launch.speed(slingLevel: c.sim.sling, power: 1) * 3.6)) km/h from right here. Once per run.")
                                .font(SSFont.body(13, relativeTo: .footnote)).foregroundStyle(SSColor.textSecondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12).background(RoundedRectangle(cornerRadius: 16).fill(SSColor.glacier.opacity(0.15)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(SSColor.glacier.opacity(0.5), lineWidth: 1.2)))
                    Button { stop(); c.acceptSecondPush() } label: {
                        Label { Text(c.club ? "PUSH ME" : "PUSH ME") } icon: { Image("icon.ad").resizable().frame(width: 22, height: 22) }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GemButtonStyle(style: .primary, size: .large)).accessibilityIdentifier("push.accept")
                    Button { stop(); c.declineSecondPush() } label: {
                        HStack(spacing: 8) {
                            ZStack { Circle().stroke(.white.opacity(0.3), lineWidth: 3); Circle().trim(from: 0, to: Double(countdown) / 5).stroke(.white, lineWidth: 3).rotationEffect(.degrees(-90)); Text("\(countdown)").font(SSFont.body(11, weight: .black)) }
                                .frame(width: 24, height: 24)
                            Text("No thanks").underline().font(SSFont.body(15, weight: .black))
                        }.foregroundStyle(.white).frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("push.decline")
                }
                .padding(18)
            }
            .padding(.horizontal, 24)
        }
        .onAppear {
            guard !LaunchConfig.shared.uiTest else { countdown = 4; return }
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                Task { @MainActor in
                    countdown -= 1
                    if countdown <= 0 { stop(); c.declineSecondPush() }
                }
            }
        }
        .onDisappear(perform: stop)
    }
    private func stop() { timer?.invalidate(); timer = nil }
}

// MARK: - 13 Run results / 13b Wipeout (one card)

private struct ResultsCard: View {
    @ObservedObject var c: RideController
    var triple: () -> Void
    var done: () -> Void
    var retry: () -> Void
    var upgrade: (UpgradeKind) -> Void
    @EnvironmentObject var store: GameStore
    @State private var details = false
    var body: some View {
        let s = c.summary
        ZStack {
            // light dim: the run's last moment stays visible above the card
            LinearGradient(colors: [SSColor.ink.opacity(0.05), SSColor.ink.opacity(0.5)], startPoint: .center, endPoint: .bottom).ignoresSafeArea()
            CoinShower(count: min(24, 6 + s.earned / 60)).allowsHitTesting(false)
            VStack(spacing: 0) {
                Spacer(minLength: 40)       // room for the ribbon
                GlassPanel(radius: 28) {
                    VStack(spacing: 14) {
                        // the content shrinks into a scroll view, so the buttons never leave the screen
                        ViewThatFits(in: .vertical) {
                            info(s)
                            ScrollView(showsIndicators: false) { info(s) }
                        }
                        buttons(s).layoutPriority(1).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(16).padding(.top, 22)
                }
                .overlay(alignment: .top) {
                    Ribbon(text: s.crashed ? "WIPEOUT!" : (fraction(s.distance, s) > 0.85 ? "SO CLOSE!" : "OUT OF STEAM"),
                           style: s.crashed ? .violet : .blue, size: 28, icon: s.crashed ? "icon.wipeout" : nil)
                        .alignmentGuide(.top) { $0.height / 2 }
                }
                .layoutPriority(1)
            }
            .padding(.horizontal, SSMetrics.screenMargin).padding(.bottom, 8)
        }
        // all fonts scale with Dynamic Type; above this size the button labels would truncate
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func fraction(_ d: Double, _ s: RunSummary) -> Double { min(1, d / max(1, s.length)) }
    private func percent(_ d: Double, _ s: RunSummary) -> Int { Int(fraction(d, s) * 100) }
    private var riderName: String { Skin.byId(store.save.equipped["rider"] ?? "")?.name ?? "Pip" }

    private func info(_ s: RunSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("DISTANCE").font(SSFont.caption).tracking(1).foregroundStyle(SSColor.textSecondary)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(Int(s.distance).formatted()).font(SSFont.display(56))
                        Text("m").font(SSFont.display(30))
                    }
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).titleShadow()
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("results.distance")
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 8) {
                    if s.newBest {
                        Label { Text("NEW BEST") } icon: { Image("icon.trophy").resizable().frame(width: 20, height: 20) }
                            .font(SSFont.display(18)).foregroundStyle(SSColor.ink)
                            .padding(.horizontal, 14).padding(.vertical, 6).background(Capsule().fill(GemStyle.gold.gradient))
                    }
                    if s.flips > 0 {
                        HStack(spacing: 6) {
                            Image("icon.flip").resizable().scaledToFit().frame(width: 28, height: 28)
                            Text(s.flips == 1 ? "1 flip" : "\(s.flips) flips").font(SSFont.display(22))
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            ProgressBarView(value: fraction(s.distance, s), mark: s.oldBest > 0 ? fraction(s.oldBest, s) : nil, height: 14)
            HStack {
                Text("\(percent(s.distance, s))% of \(Int(s.length).formatted()) m")
                Spacer(minLength: 8)
                if s.oldBest > 0 {
                    Text("\(s.newBest ? "Old best" : "Best") \(percent(s.oldBest, s))%").foregroundStyle(SSColor.gold)
                }
            }
            .font(SSFont.body(15, weight: .black, relativeTo: .subheadline)).foregroundStyle(.white)
            tip(s)
            earned(s)
        }
    }

    /// One tip at most: the wipeout reason, else the level hint, else an upgrade.
    @ViewBuilder private func tip(_ s: RunSummary) -> some View {
        if s.crashed {
            TipBox(icon: "icon.flip", text: "Almost! Let go a little earlier so \(riderName) lands upright.")
        } else if let hint = c.hint {
            TipBox(icon: "icon.info", text: hint)
        } else if let k = c.suggestedUpgrade {
            HStack(spacing: 10) {
                Image(k.icon).resizable().scaledToFit().frame(width: 34, height: 34)
                Text(k == .sled ? "Flats and uphills stop you. One more **Sled** level should get you further." : "You need more launch speed. One more **Sling** level should help.")
                    .font(SSFont.body(13, relativeTo: .footnote)).foregroundStyle(.white)
                Spacer(minLength: 0)
                Button { upgrade(k) } label: { CoinAmount(value: store.cost(k), size: 18) }
                    .buttonStyle(GemButtonStyle(style: store.canBuy(k) ? .gold : .disabled, size: .small))
            }
            .padding(12).background(RoundedRectangle(cornerRadius: 16).fill(SSColor.mint.opacity(0.12)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(SSColor.mint.opacity(0.4), lineWidth: 1.2)))
        }
    }

    private func earned(_ s: RunSummary) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.tripled ? "You earned ×3" : "You earned").font(SSFont.body(18, weight: .black, relativeTo: .headline))
                    Button { withAnimation(.easeOut(duration: 0.2)) { details.toggle() } } label: {
                        HStack(spacing: 4) {
                            Text(details ? "Hide details" : "See details")
                            Image(systemName: "chevron.down").rotationEffect(.degrees(details ? 180 : 0))
                        }
                        .font(SSFont.body(15, weight: .black, relativeTo: .subheadline)).foregroundStyle(SSColor.ice)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("results.details")
                }
                Spacer(minLength: 8)
                Image("icon.coin").resizable().frame(width: 30, height: 30)
                Text((s.tripled ? s.earned * 3 : s.earned).formatted()).font(SSFont.display(34)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
            }
            if details {
                VStack(spacing: 0) {
                    Hairline().padding(.vertical, 6)
                    // coin rows add up to the total above (RunSummary.setCoins)
                    ResultRow(icon: "icon.coin", label: "\(s.coinsCollected.formatted()) coins × \(Rewards.coinValue)", text: s.coinValue.formatted())
                    ResultRow(icon: "icon.flag", label: "Distance bonus", text: s.distanceBonus.formatted())
                    ResultRow(icon: "icon.income", label: "Income ×\(String(format: "%.1f", 1 + 0.1 * Double(store.level(.income) - 1)))", text: "+\(s.incomeBonus.formatted())")
                    Hairline().padding(.vertical, 6)
                    ResultRow(icon: "icon.flake", label: "Golden flakes", text: "\(s.flakes) / \(c.flakeTotal)")
                    if s.flips > 0 { ResultRow(icon: "icon.flip", label: "Flips landed", text: "\(s.flips)") }
                }
                .transition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 18).fill(SSColor.ink.opacity(0.7))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.12), lineWidth: 1.2)))
    }

    /// TRIPLE IT, then a small Home next to a wide TRY AGAIN.
    private func buttons(_ s: RunSummary) -> some View {
        VStack(spacing: 14) {
            if !s.tripled {
                Button(action: triple) {
                    HStack(spacing: 8) { Image("icon.ad").resizable().frame(width: 24, height: 24); Text("TRIPLE IT"); CoinAmount(value: s.earned * 3, size: 22) }
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GemButtonStyle(style: .gold, size: .medium)).accessibilityIdentifier("results.triple")
            }
            HStack(spacing: 12) {
                Button(action: done) { Image("icon.home").resizable().scaledToFit().frame(width: 28, height: 28) }
                    .buttonStyle(GemButtonStyle(style: .glass, size: .large))
                    .accessibilityLabel(A11y.home).accessibilityIdentifier("results.continue")
                Button(action: retry) {
                    HStack(spacing: 10) { Image("icon.restart").resizable().frame(width: 26, height: 26); Text("TRY AGAIN") }.frame(maxWidth: .infinity)
                }
                .buttonStyle(GemButtonStyle(style: .primary, size: .large)).accessibilityIdentifier("results.retry")
            }
        }
    }
}

struct TipBox: View {
    let icon: String
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(icon).resizable().frame(width: 22, height: 22)
            Text(text).font(SSFont.body(14, relativeTo: .footnote)).foregroundStyle(.white)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(SSColor.mint.opacity(0.12)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(SSColor.mint.opacity(0.45), lineWidth: 1.2)))
    }
}

// MARK: - 14 Level complete

private struct LevelCompleteCard: View {
    @ObservedObject var c: RideController
    var triple: () -> Void
    var next: () -> Void
    var home: () -> Void
    @EnvironmentObject var store: GameStore
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var shown = 0
    var body: some View {
        let s = c.summary
        GeometryReader { g in
            let compact = g.size.height < SSMetrics.compactHeight
            ZStack {
                SSColor.ink.opacity(0.35).ignoresSafeArea()
                Sunburst().frame(width: g.size.width * 1.6, height: g.size.width * 1.6).position(x: g.size.width / 2, y: g.size.height * 0.25)
                Confetti().ignoresSafeArea()
                VStack(spacing: 10) {
                    HStack {
                        GlassIconButton(asset: "icon.home", label: A11y.home, action: home)
                        Spacer()
                    }
                    Ribbon(text: "LEVEL COMPLETE!", style: .gold, size: 26)
                    HStack(spacing: 4) {
                        ForEach(0..<3, id: \.self) { i in
                            Image(i < s.starsAfter ? "icon.star" : "icon.star.empty").resizable()
                                .frame(width: i == 1 ? 64 : 52, height: i == 1 ? 64 : 52)
                                .offset(y: i == 1 ? -10 : 0)
                                .scaleEffect(shown > i || reduce ? 1 : 0.2).opacity(shown > i || reduce ? 1 : 0)
                        }
                    }
                    .accessibilityElement().accessibilityLabel("\(s.starsAfter) of 3 stars")
                    // the equipped rider (3D render), not the 2D Pip; it gives up its room first
                    if !compact {
                        Image(store.save.riderKey.map { "rider.\($0)" } ?? "rider.pip").resizable().scaledToFit()
                            .frame(minHeight: 0, maxHeight: g.size.height * 0.2)
                            .layoutPriority(-1)
                            .accessibilityHidden(true)
                    }
                    // the rows scroll when they can't fit (small phones, large text); the buttons stay
                    ViewThatFits(in: .vertical) {
                        rows(s)
                        ScrollView(showsIndicators: false) { rows(s) }
                    }
                    Spacer(minLength: 0).layoutPriority(-2)
                    VStack(spacing: 10) {
                        if !s.tripled {
                            Button(action: triple) {
                                HStack(spacing: 8) { Image("icon.ad").resizable().frame(width: 22, height: 22); Text("TRIPLE IT"); CoinAmount(value: s.earned * 3, size: 20).font(SSFont.display(18)) }.frame(maxWidth: .infinity)
                            }.buttonStyle(GemButtonStyle(style: .gold, size: compact ? .medium : .large)).accessibilityIdentifier("complete.triple")
                        }
                        Button(action: next) { HStack { Text("NEXT LEVEL"); Image("icon.play").resizable().frame(width: 18, height: 18) }.frame(maxWidth: .infinity) }
                            .buttonStyle(GemButtonStyle(style: .primary, size: compact ? .medium : .large)).accessibilityIdentifier("complete.next")
                    }
                    .layoutPriority(1).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, SSMetrics.screenMargin).padding(.vertical, 8)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .onAppear {
            for i in 0..<3 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3 + SSMotion.starPopDelay * Double(i)) {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.5)) { shown = i + 1 }
                if i < s.starsAfter { Haptic.tap() }
            } }
        }
    }

    private func rows(_ s: RunSummary) -> some View {
        GlassPanel(radius: 24) {
            VStack(spacing: 0) {
                // coin rows add up to the total (RunSummary.setCoins)
                ResultRow(icon: "icon.flag", label: "Finish bonus", text: s.finishBonus.formatted())
                Hairline()
                ResultRow(icon: "icon.coin", label: "Coins and distance", text: (s.coinValue + s.distanceBonus).formatted())
                Hairline()
                ResultRow(icon: "icon.income", label: "Income ×\(String(format: "%.1f", 1 + 0.1 * Double(store.level(.income) - 1)))", text: "+\(s.incomeBonus.formatted())")
                Hairline()
                ResultRow(icon: "icon.flake", label: "Golden flakes \(s.flakes)/\(c.flakeTotal)") { Image(s.flakes >= Level.flakesPerLevel ? "icon.star" : "icon.star.empty").resizable().frame(width: 22, height: 22) }
                Hairline()
                ResultRow(icon: s.hits == 0 ? "icon.check.mint" : "icon.cleanrun", label: s.hits == 0 ? "Clean run · no hits" : "Clean run · hit \(s.hits)") { Image(s.hits == 0 ? "icon.star" : "icon.star.empty").resizable().frame(width: 22, height: 22) }
                if s.flips > 0 {
                    Hairline()
                    ResultRow(icon: "icon.flip", label: "Flips landed", text: "\(s.flips)")
                }
                TotalBox(label: s.tripled ? "Total ×3" : "Total", value: s.tripled ? s.earned * 3 : s.earned).padding(.top, 8)
            }.padding(14)
        }
    }
}

struct ErrorCard: View {
    let info: ErrorInfo
    var retry: () -> Void
    var other: () -> Void
    var body: some View {
        VStack {
            Spacer()
            GlassPanel(radius: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        Image("icon.ad").resizable().frame(width: 26, height: 26).frame(width: 52, height: 52)
                            .background(Circle().fill(SSColor.ink).overlay(Circle().strokeBorder(SSColor.alert.opacity(0.7), lineWidth: 1.5)))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(info.title).font(SSFont.display(22))
                            Text(info.message).font(SSFont.body(14, relativeTo: .footnote)).foregroundStyle(SSColor.textSecondary)
                        }
                    }
                    HStack(spacing: 10) {
                        Button(action: retry) { Label { Text(info.retryTitle.uppercased()) } icon: { Image("icon.restart").resizable().frame(width: 18, height: 18) }.frame(maxWidth: .infinity) }
                            .buttonStyle(GemButtonStyle(style: .glass, size: .medium))
                        Button(action: other) { Text(info.actionTitle.uppercased()).frame(maxWidth: .infinity) }
                            .buttonStyle(GemButtonStyle(style: .primary, size: .medium))
                    }
                }.padding(16)
            }
            .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(SSColor.alert.opacity(0.6), lineWidth: 1.5))
            .padding(.horizontal, SSMetrics.screenMargin).padding(.bottom, 24)
        }
        .transition(.move(edge: .bottom))
    }
}


// MARK: - Coin shower (results)

/// Coins burst up from the card and fly to the coin counter at the top left.
private struct CoinShower: View {
    let count: Int
    @State private var go = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(0..<(reduce ? 0 : count), id: \.self) { i in
                    let seed = Double((i * 7919) % 97) / 97
                    let start = CGPoint(x: g.size.width * (0.3 + 0.4 * seed), y: g.size.height * 0.6)
                    let mid = CGPoint(x: g.size.width * (0.15 + 0.7 * Double((i * 31) % 17) / 17), y: g.size.height * (0.3 + 0.15 * seed))
                    let end = CGPoint(x: 52, y: 40)
                    Image("icon.coin").resizable().frame(width: 26, height: 26)
                        .modifier(CoinPath(t: go ? 1 : 0, a: start, b: mid, c: end))
                        .opacity(go ? 0 : 1)
                        .animation(.easeIn(duration: 0.9).delay(0.04 * Double(i)), value: go)
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
        }
        .ignoresSafeArea()
        .onAppear { if !reduce { DispatchQueue.main.async { go = true } } }
    }
}

/// Quadratic path a → b → c, driven by t (animatable).
private struct CoinPath: GeometryEffect {
    var t: CGFloat
    let a: CGPoint, b: CGPoint, c: CGPoint
    var animatableData: CGFloat { get { t } set { t = newValue } }
    func effectValue(size: CGSize) -> ProjectionTransform {
        let u = 1 - t
        let x = u * u * a.x + 2 * u * t * b.x + t * t * c.x
        let y = u * u * a.y + 2 * u * t * b.y + t * t * c.y
        return ProjectionTransform(CGAffineTransform(translationX: x - size.width / 2, y: y - size.height / 2))
    }
}
