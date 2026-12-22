// HomeScreens.swift
// Sling Summit — 01 Splash, 04 Home, 05 Upgrade sheet, 27 Loading.

import SwiftUI

// MARK: - 01 Splash

struct SplashView: View {
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    @State private var progress = 0.0
    var body: some View {
        GeometryReader { g in
            ZStack {
                SceneBackground(name: "bg.home")
                Image("logo").resizable().scaledToFit().frame(width: g.size.width * 0.72)
                    .position(x: g.size.width / 2, y: g.size.height * 0.27)
                    .accessibilityLabel("Sling Summit")
                Image(store.save.pipTubeAsset).resizable().scaledToFit().frame(width: g.size.width * 0.52)
                    .position(x: g.size.width / 2, y: g.size.height * 0.56)
                    .accessibilityHidden(true)
                VStack {
                    Spacer()
                    GlassPanel(radius: 24) {
                        VStack(spacing: 10) {
                            ProgressBarView(value: progress, color: SSColor.glacier, height: 14)
                            Text("LOADING THE MOUNTAIN…").font(SSFont.caption).tracking(1.2)
                        }.padding(18)
                    }
                    .frame(width: g.size.width * 0.56)
                    .padding(.bottom, 40)
                }
            }
        }
        .onAppear {
            let quick = LaunchConfig.shared.uiTest
            withAnimation(.easeInOut(duration: quick ? 0.3 : 1.2)) { progress = 1 }
            guard LaunchConfig.shared.screen == nil else { return }       // UI tests open their screen directly
            DispatchQueue.main.asyncAfter(deadline: .now() + (quick ? 0.4 : 1.5)) {
                guard router.route == .splash else { return }              // something else already navigated
                if !store.save.tutorialDone, let first = store.catalog.levels.first {
                    router.go(.ride(.level(first)))
                } else {
                    router.go(.home)
                    if store.dailyAvailable { router.show(.daily) }
                }
            }
        }
    }
}

// MARK: - 04 Home

struct HomeView: View {
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    @ObservedObject private var net = NetworkMonitor.shared
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var breathe = false
    @StateObject private var dio = HomeDiorama(sledKey: "classic")
    @State private var toast: String? = nil

    var body: some View {
        GeometryReader { g in
            let compact = g.size.height < SSMetrics.compactHeight
            let level = store.currentLevel
            ZStack {
                if dio.ready {
                    // Phase 2: the 3D Base Camp; tap Pip for a cheer
                    HomeDioramaView(diorama: dio)
                        .ignoresSafeArea()
                        .onTapGesture { dio.poke(); Sound.shared.play(.tap) }
                        .accessibilityHidden(true)
                } else {
                    SceneBackground(name: "bg.home")
                    // Pip in the sling
                    ZStack {
                        HomeSling(width: g.size.width)
                        Image(store.save.pipTubeAsset).resizable().scaledToFit().frame(width: g.size.width * 0.52)
                            .scaleEffect(breathe ? 1.02 : 1, anchor: .bottom)
                            .offset(y: g.size.width * 0.02)
                    }
                    .position(x: g.size.width / 2, y: g.size.height * (compact ? 0.53 : 0.535))
                    .accessibilityHidden(true)
                }
                if let t = toast {
                    Text(t).font(SSFont.display(30))
                        .foregroundStyle(LinearGradient(colors: [Color(hex: 0xFFE58A), SSColor.gold, SSColor.goldDeep], startPoint: .top, endPoint: .bottom))
                        .shadow(color: SSColor.ink, radius: 0, x: 0, y: 3).shadow(color: SSColor.ink.opacity(0.5), radius: 6)
                        .position(x: g.size.width / 2, y: g.size.height * 0.3)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                        .allowsHitTesting(false)
                }

                // the status bar stays readable over the lodge smoke
                LinearGradient(colors: [SSColor.ink.opacity(0.42), SSColor.ink.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: g.safeAreaInsets.top + 24)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .ignoresSafeArea(edges: .top)
                    .allowsHitTesting(false)

                // Two clear bands (31–60 % of the height) show the Base Camp: only the side buttons reach into them.
                VStack(spacing: 0) {
                    // currencies + settings
                    HStack(spacing: 8) {
                        CurrencyPill(kind: .coins, value: store.save.coins) { router.go(.shop) }
                        CurrencyPill(kind: .gems, value: store.save.gems) { router.go(.shop) }
                        Spacer()
                        GlassIconButton(asset: "icon.gear", label: A11y.settings) { router.go(.settings) }
                    }
                    sideButtons(compact: compact)
                        .padding(.top, compact ? 8 : 12)
                    Spacer(minLength: 8)
                    bottomPanel(level: level, compact: compact)
                }
                .padding(.horizontal, SSMetrics.screenMargin)
                .padding(.top, 6).padding(.bottom, 2)
            }
        }
        .onAppear {
            dio.resume()
            dio.setSled(store.save.equippedSled().sledKey ?? "classic")
            dio.setRider(store.save.riderKey)
            dio.setSlingLevel(store.level(.sling))
            guard !reduce else { return }
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { breathe = true }
        }
        .onDisappear { dio.stop() }
        .onChange(of: store.save.upgrades) { old, new in
            // any upgrade (card or sheet): celebrate it on the Base Camp
            guard let k = UpgradeKind.allCases.first(where: { (new[$0.rawValue] ?? 1) > (old[$0.rawValue] ?? 1) }) else { return }
            if k == .sling { dio.setSlingLevel(new[k.rawValue] ?? 1) }
            dio.celebrate()
            Sound.shared.play(.upgrade)
            let lv = new[k.rawValue] ?? 1
            withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { toast = "\(k.title.uppercased()) LEVEL \(lv)!" }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { withAnimation(.easeOut(duration: 0.3)) { toast = nil } }
        }
    }

    private func sideButtons(compact: Bool) -> some View {
        HStack(alignment: .top) {
            VStack(spacing: 10) {
                SideButton(asset: "icon.calendar", label: "Daily", badge: store.dailyAvailable ? "1" : nil, compact: compact) { router.show(.daily) }
                SideButton(asset: "icon.crown", label: "Club", compact: compact) { router.show(.paywall) }
            }
            Spacer()
            VStack(spacing: 10) {
                SideButton(asset: "icon.hanger", label: "Wardrobe", compact: compact) { router.go(.wardrobe) }
                SideButton(asset: "icon.shop", label: "Shop", compact: compact) { router.go(.shop) }
            }
        }
    }

    /// Boosters, the level strip, PLAY and the upgrade cards, all below 60 % of the height.
    private func bottomPanel(level: Level, compact: Bool) -> some View {
        let rockets = store.save.boosters["rocket"] ?? 0
        let magnets = store.save.boosters["magnet"] ?? 0
        let free: (() -> Void)? = store.freeRocketsLeft > 0 ? freeRocket : nil
        return VStack(spacing: 8) {
            HStack(spacing: 10) {
                BoosterChip(asset: "icon.rocket", name: "Rocket", count: rockets, on: store.save.armedRocket && rockets > 0, free: free) {
                    if rockets > 0 { store.save.armedRocket.toggle() } else { router.go(.shop) }
                }
                BoosterChip(asset: "icon.magnet", name: "Magnet", count: magnets, on: store.save.armedMagnet && magnets > 0) {
                    if magnets > 0 { store.save.armedMagnet.toggle() } else { router.go(.shop) }
                }
            }
            LevelStrip(level: level, progress: store.progress(level.id), total: store.catalog.levels.count) { router.go(.levels) }
            Button { router.play(.level(level)) } label: {
                HStack(spacing: 14) { Image("icon.play").resizable().frame(width: 26, height: 26); Text("PLAY").font(SSFont.display(compact ? 30 : 36)) }
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(GemButtonStyle(style: .primary, size: compact ? .medium : .large))
            .accessibilityIdentifier("home.play")
            HStack(spacing: 10) {
                ForEach(UpgradeKind.allCases) { k in
                    let lv = store.level(k)
                    UpgradeCard(title: k.title, iconName: k.icon, level: lv, stat: k.statText(level: lv), cost: store.cost(k),
                                state: lv >= UpgradeKind.maxLevel ? .max : store.canBuy(k) ? .canBuy : .notEnough) { buy(k) }
                        .onTapGesture { router.show(.upgrade(k)) }
                        .accessibilityIdentifier("upgrade.\(k.rawValue)")
                }
            }
        }
    }

    private func buy(_ k: UpgradeKind) {
        if store.buy(k) { Haptic.success() }
    }

    private func freeRocket() {
        guard store.freeRocketsLeft > 0 else { return }
        guard net.online || LaunchConfig.shared.uiTest else { router.show(.offline("Bonus videos")); return }
        AdService.shared.showRewarded(.freeRocket, club: store.save.clubActive) { ok in
            if ok { store.useFreeRocket(); store.save.armedRocket = true; Haptic.success() }
            else { router.show(.error(ErrorInfo(title: "Video not ready", message: "We couldn't load a bonus video. Try again in a moment.", retryTitle: "Close", actionTitle: "OK"))) }
        }
    }
}

private struct HomeSling: View {
    let width: CGFloat
    var body: some View {
        let w = width * 0.78
        ZStack {
            Canvas { ctx, size in
                var p = Path()
                p.move(to: CGPoint(x: size.width * 0.07, y: size.height * 0.22))
                p.addQuadCurve(to: CGPoint(x: size.width * 0.5, y: size.height * 0.5), control: CGPoint(x: size.width * 0.25, y: size.height * 0.45))
                p.addQuadCurve(to: CGPoint(x: size.width * 0.93, y: size.height * 0.22), control: CGPoint(x: size.width * 0.75, y: size.height * 0.45))
                ctx.stroke(p, with: .color(SSColor.emberEdge), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                ctx.stroke(p, with: .color(SSColor.ember), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            }
            HStack {
                post; Spacer(); post
            }
        }
        .frame(width: w, height: w * 0.62)
    }
    private var post: some View {
        VStack(spacing: 0) {
            Ellipse().fill(.white).frame(width: 30, height: 12)
            ZStack(alignment: .top) {
                Rectangle().fill(LinearGradient(colors: [Color(hex: 0x6B4022), Color(hex: 0xA8703F), Color(hex: 0x6B4022)], startPoint: .leading, endPoint: .trailing))
                VStack(spacing: 2) { ForEach(0..<3, id: \.self) { _ in Rectangle().fill(Color(hex: 0xE9CF95)).frame(height: 3) } }.padding(.top, 14)
            }.frame(width: 18)
            Ellipse().fill(.white).frame(width: 34, height: 12)
        }
    }
}

/// Square side button with its label inside, readable over the 3D scene.
private struct SideButton: View {
    let asset: String
    let label: String
    var badge: String? = nil
    var compact = false
    var action: () -> Void
    var body: some View {
        let side: CGFloat = compact ? 56 : 64
        Button(action: action) {
            VStack(spacing: 3) {
                Image(asset).resizable().scaledToFit().frame(width: compact ? 24 : 28, height: compact ? 24 : 28)
                Text(label).font(SSFont.body(compact ? 11 : 12, weight: .black)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 3)
            .frame(width: side, height: side)
            .background(RoundedRectangle(cornerRadius: 18).fill(SSColor.ink.opacity(0.86)).overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.32), lineWidth: 1.5)))
            .overlay(alignment: .topTrailing) {
                if let badge {
                    Text(badge).font(SSFont.body(11, weight: .black)).foregroundStyle(.white)
                        .frame(minWidth: 20, minHeight: 20).background(Circle().fill(SSColor.alert).overlay(Circle().strokeBorder(.white, lineWidth: 2))).offset(x: 6, y: -6)
                }
            }
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(badge == nil ? label : "\(label), \(badge!) new")
        .accessibilityIdentifier("side.\(asset)")
    }
}

/// The slim level strip above PLAY; a tap opens Levels.
private struct LevelStrip: View {
    let level: Level
    let progress: SaveData.LevelProgress
    let total: Int
    var action: () -> Void
    var body: some View {
        let pct = Int(min(1, progress.bestDistance / level.length) * 100)
        Button(action: action) {
            GlassPanel(radius: 20) {
                HStack(spacing: 12) {
                    Image("thumb.level.\(level.id)").resizable().scaledToFill().frame(width: 72, height: 42)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.35), lineWidth: 1))
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(level.name).font(SSFont.display(20)).lineLimit(1).minimumScaleFactor(0.7)
                            Spacer(minLength: 0)
                            Text("LEVEL \(level.index) OF \(total)").font(SSFont.body(12, weight: .black)).tracking(0.8).foregroundStyle(SSColor.ice).lineLimit(1).fixedSize()
                        }
                        HStack(spacing: 8) {
                            ProgressBarView(value: Double(pct) / 100, height: 9)
                            Text("\(pct)%").font(SSFont.display(15)).monospacedDigit()
                        }
                    }
                    Image(systemName: "chevron.right").font(.system(size: 15, weight: .black)).foregroundStyle(.white.opacity(0.85))
                }
                .padding(.leading, 6).padding(.trailing, 12).padding(.vertical, 6)
            }
        }
        .buttonStyle(PressScale())
        .accessibilityLabel("Level \(level.index) of \(total), \(level.name), best \(pct) percent. Opens Levels.")
        .accessibilityIdentifier("home.levelchip")
    }
}

/// Booster toggle; the Rocket chip also carries the free rocket video.
private struct BoosterChip: View {
    let asset: String
    let name: String
    let count: Int
    let on: Bool
    var free: (() -> Void)? = nil
    var action: () -> Void
    var body: some View {
        HStack(spacing: 6) {
            Button(action: action) {
                HStack(spacing: 8) {
                    Image(asset).resizable().scaledToFit().frame(width: 22, height: 22)
                    // with the FREE button there is no room for the name; the icon says which booster it is
                    Text(free == nil ? "\(name) ×\(count)" : "×\(count)").font(SSFont.display(16)).lineLimit(1).minimumScaleFactor(0.7)
                    if on { Text("ON").font(SSFont.display(16)).foregroundStyle(SSColor.mint) }
                    else if count == 0 && free == nil { Image(systemName: "plus").font(.system(size: 13, weight: .black)) }
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(PressScale())
            .accessibilityLabel("\(name), \(count) left")
            .accessibilityValue(on ? "On for the next run" : "Off")
            if let free {
                Button(action: free) {
                    HStack(spacing: 4) {
                        Image("icon.ad").resizable().scaledToFit().frame(width: 18, height: 18)
                        Text("FREE").font(SSFont.display(15))
                    }
                    .foregroundStyle(SSColor.ink)
                    .padding(.horizontal, 10).frame(height: 30)
                    .background(Capsule().fill(GemStyle.mint.gradient))
                    .frame(minHeight: SSMetrics.touchMin).contentShape(Rectangle())
                }
                .buttonStyle(PressScale())
                .accessibilityLabel(A11y.freeRocket)
                .accessibilityIdentifier("home.freeRocket")
            }
        }
        .foregroundStyle(.white)
        .padding(.leading, 14).padding(.trailing, free == nil ? 14 : 4)
        .frame(height: 40).frame(maxWidth: .infinity)
        .background(Capsule().fill(SSColor.ink.opacity(0.86)).overlay(Capsule().strokeBorder(on ? SSColor.mint.opacity(0.8) : .white.opacity(0.3), lineWidth: 1.5)))
    }
}

// MARK: - 05 Upgrade sheet

struct UpgradeSheet: View {
    let kind: UpgradeKind
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    var body: some View {
        let lv = store.level(kind)
        let maxed = lv >= UpgradeKind.maxLevel
        let d = kind.detail(level: lv)
        VStack {
            Spacer()
            VStack(alignment: .leading, spacing: 16) {
                Capsule().fill(.white.opacity(0.35)).frame(width: 40, height: 5).frame(maxWidth: .infinity)
                HStack(alignment: .top, spacing: 14) {
                    Image(kind.icon).resizable().scaledToFit().frame(width: 52, height: 52).frame(width: 76, height: 76)
                        .background(RoundedRectangle(cornerRadius: 20).fill(SSColor.navy).overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(kind.title).font(SSFont.title)
                        Text(kind.blurb).font(SSFont.body(15, relativeTo: .body)).foregroundStyle(SSColor.textSecondary)
                    }
                    Spacer(minLength: 0)
                    GlassIconButton(asset: "icon.close", label: A11y.close, size: 44) { router.dismiss() }
                }
                HStack {
                    Text("LEVEL").font(SSFont.caption).tracking(1)
                    Spacer()
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(lv)").font(SSFont.display(26))
                        if !maxed { Image(systemName: "arrow.right").font(.system(size: 18, weight: .black)).foregroundStyle(SSColor.ice); Text("\(lv + 1)").font(SSFont.display(26)).foregroundStyle(SSColor.ice) }
                        Text("/ \(UpgradeKind.maxLevel)").font(SSFont.display(15)).foregroundStyle(SSColor.textSecondary)
                    }
                }
                ProgressBarView(value: Double(lv) / Double(UpgradeKind.maxLevel), color: SSColor.glacier, height: 10)
                VStack(spacing: 0) {
                    statRow(d.label, d.before + d.unit, maxed ? nil : d.after + d.unit)
                    extraRows(lv: lv, maxed: maxed)
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 18).fill(SSColor.ink.opacity(0.7)).overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.15), lineWidth: 1)))
                if let next = targetNote { TipBox(icon: "icon.info", text: next) }
                if maxed {
                    Button {} label: { Text("MAX LEVEL").frame(maxWidth: .infinity) }.buttonStyle(GemButtonStyle(style: .mint, size: .large)).disabled(true)
                } else {
                    Button { if store.buy(kind) { Haptic.success() } } label: {
                        HStack(spacing: 10) { Text("UPGRADE"); CoinAmount(value: store.cost(kind), size: 26) }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GemButtonStyle(style: store.canBuy(kind) ? .gold : .disabled, size: .large))
                    .disabled(!store.canBuy(kind))
                    .accessibilityIdentifier("sheet.upgrade")
                    Text(store.canBuy(kind) ? "YOU HAVE \(store.save.coins.formatted()) COINS" : "YOU NEED \((store.cost(kind) - store.save.coins).formatted()) MORE COINS")
                        .font(SSFont.caption).tracking(1).foregroundStyle(SSColor.textSecondary).frame(maxWidth: .infinity)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 30)
            .background(
                UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30)
                    .fill(LinearGradient(colors: [Color(hex: 0x1C3A78), SSColor.ink], startPoint: .top, endPoint: .bottom))
                    .overlay(UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30).stroke(.white.opacity(0.3), lineWidth: 1.5))
                    .ignoresSafeArea(edges: .bottom)
            )
        }
        .gesture(DragGesture().onEnded { v in if v.translation.height > 80 { router.dismiss() } })
    }

    private func statRow(_ label: String, _ a: String, _ b: String?) -> some View {
        HStack {
            Text(label).font(SSFont.body(17, weight: .black))
            Spacer()
            Text(a).font(SSFont.display(22))
            if let b { Image(systemName: "arrow.right").font(.system(size: 15, weight: .black)).foregroundStyle(SSColor.mint); Text(b).font(SSFont.display(22)).foregroundStyle(SSColor.mint) }
        }
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func extraRows(lv: Int, maxed: Bool) -> some View {
        switch kind {
        case .sling:
            let v0 = Launch.speed(slingLevel: lv, power: 1), v1 = Launch.speed(slingLevel: lv + 1, power: 1)
            statRow("Perfect launch", "\(Int(v0 * 3.6))", maxed ? nil : "\(Int(v1 * 3.6)) km/h")
        case .sled:
            let m0 = Physics.Friction.snow * Sled.frictionFactor(level: lv), m1 = Physics.Friction.snow * Sled.frictionFactor(level: lv + 1)
            statRow("Snow friction", String(format: "%.3f", m0), maxed ? nil : String(format: "%.3f", m1))
            statRow("Flat glide from 50 km/h", "\(Int(Self.flatGlide(mu: m0)))", maxed ? nil : "\(Int(Self.flatGlide(mu: m1))) m")
        case .income:
            statRow("Finish 1-10 pays", "\(Int(Double(175) * (1 + 0.1 * Double(lv - 1))))", maxed ? nil : "\(Int(Double(175) * (1 + 0.1 * Double(lv)))) coins")
        }
    }

    /// Metres a sled glides on flat snow from 50 km/h (same physics as RideSim).
    static func flatGlide(mu: Double) -> Double {
        var v = 50 / 3.6, d = 0.0
        while v > Physics.stopSpeed && d < 5000 {
            v += (-mu * Physics.gravity - Physics.drag * v * v) * Physics.fixedStep
            d += max(0, v) * Physics.fixedStep
        }
        return d
    }

    private var targetNote: String? {
        guard kind != .income else { return nil }
        let l = store.currentLevel
        let best = Int(min(1, store.progress(l.id).bestDistance / max(1, l.length)) * 100)
        return "Level \(l.index) \(l.name): your best run reached \(best)% of the way down."
    }
}

// MARK: - 27 Loading

struct LoadingView: View {
    let mode: RideMode
    @EnvironmentObject var router: Router
    @State private var progress = 0.0
    var body: some View {
        GeometryReader { g in
            ZStack {
                SceneBackground(name: keyArt)
                // a dark fade behind the text so it reads over bright snow
                LinearGradient(stops: [.init(color: SSColor.ink.opacity(0), location: 0.5),
                                       .init(color: SSColor.ink.opacity(0.78), location: 0.7),
                                       .init(color: SSColor.ink.opacity(0.96), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                VStack(spacing: 8) {
                    Image("logo").resizable().scaledToFit().frame(width: g.size.width * 0.36).padding(.top, g.size.height * 0.03)
                    Spacer()
                    Text(kicker).font(SSFont.body(15, weight: .black)).tracking(1.2).foregroundStyle(SSColor.ice)
                    Text(title).font(SSFont.hero).foregroundStyle(.white).titleShadow().multilineTextAlignment(.center).lineLimit(1).minimumScaleFactor(0.5)
                    Text(subtitle).font(SSFont.body(17, weight: .heavy)).foregroundStyle(.white).multilineTextAlignment(.center)
                    HStack(spacing: 14) {
                        Image(tip.icon).resizable().scaledToFit().frame(width: 30, height: 30)
                        Text(tip.text).font(SSFont.body(15, weight: .heavy, relativeTo: .footnote)).foregroundStyle(.white)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 18).fill(SSColor.ink.opacity(0.85)).overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.12), lineWidth: 1)))
                    .padding(.top, 12)
                    ProgressBarView(value: progress, color: SSColor.glacier, height: 12).padding(.top, 14)
                        .accessibilityLabel("Loading")
                }
                .padding(.horizontal, 24).padding(.bottom, 30)
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9)) { progress = 1 }
            guard LaunchConfig.shared.screen != "27" else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + (LaunchConfig.shared.uiTest ? 0.3 : 1.0)) { router.go(.ride(mode)) }
        }
    }
    private var level: Level { switch mode { case .level(let l): l } }
    /// Key art of the level's map folder (summit, harbor, timber, aurora, express).
    private var keyArt: String { "key.port.\(CourseV2.maps.first { $0.levelId == level.id }?.dir ?? "summit")" }
    private var kicker: String { "LEVEL \(level.index) OF \(LevelCatalog.shared.levels.count)" }
    private var title: String { level.name }
    private var subtitle: String { level.teaches }
    private var tip: (icon: String, text: String) {
        let tips = [("icon.info.blue", "Release in the green zone for a Perfect launch: +8 % speed."),
                    ("icon.flip", "On long jumps, drag up or down to flip. Let go in the green to land."),
                    ("icon.flip", "Each landed flip pays coins and adds speed."),
                    ("icon.info.blue", "Blue pads add speed. Hitting a tree keeps only 55 % of it."),
                    ("icon.info.blue", "Steer onto the blue kickers: they always land you safely.")]
        return tips[(level.index - 1) % tips.count]
    }
}
