// HomeScreens.swift
// Sling Summit — 04 Home (with the free box, screens 30 and 31) and 05 Upgrade sheet.
// Owner: agent 4 (docs/OWNERS.md)

import SwiftUI

// MARK: - 04 Home

/// Home shows the map the player is on: its name, coins, gear, prices and looks.
struct HomeView: View {
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var breathe = false
    @StateObject private var dio = HomeDiorama(sledKey: "classic")
    @State private var toast: Toast? = nil
    @State private var freeRocketReady = false
    /// The opened free box (screen 30), then our question about messages (screen 31).
    @State private var gift: FreeBoxGift? = nil
    @State private var question: Question? = nil

    private struct Toast: Equatable { let text: String; let newLook: Bool }
    private struct Question: Equatable { let refused: Bool; let box: Int }
    /// Everything the 3D scene shows of the player's gear.
    private struct Look: Equatable { let map: String; let gear: [Gear: Int]; let sled: String }

    var body: some View {
        GeometryReader { g in
            let compact = g.size.height < SSMetrics.compactHeight
            let level = store.currentLevel
            ZStack {
                scene(g.size, compact: compact)
                // the free box on its pedestal; the panels below lie over its tap area
                FreeBoxSpot(dio: dio, screen: CGSize(width: g.size.width, height: g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom),
                            topInset: g.safeAreaInsets.top, tap: tapBox)
                if let t = toast {
                    toastView(t)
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
                        CurrencyPill(kind: .coins, value: store.map(level.mapID).coins) { tapTo(.shop) }
                        CurrencyPill(kind: .gems, value: store.save.gems) { tapTo(.shop) }
                        Spacer()
                        GlassIconButton(asset: "icon.gear", label: A11y.settings) { tapTo(.settings) }
                    }
                    sideButtons(compact: compact)
                        .padding(.top, compact ? 8 : 12)
                    Spacer(minLength: 8)
                    bottomPanel(level: level, compact: compact)
                }
                .padding(.horizontal, SSMetrics.screenMargin)
                .padding(.top, 6).padding(.bottom, 2)

                if let gift { FreeBoxOpenView(gift: gift, done: boxDone).zIndex(5).transition(.opacity) }
                if let q = question {
                    FreeBoxQuestion(refused: q.refused, box: q.box) { withAnimation(.easeOut(duration: 0.2)) { question = nil } }
                        .zIndex(6).transition(.opacity)
                }
            }
        }
        .onAppear {
            #if DEBUG
            poseForScreenshot()
            #endif
            dio.resume()
            dio.setRider(store.save.riderKey)
            showGear(look)
            GameEvents.shared.post(.screen("home"))
            guard !reduce else { return }
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { breathe = true }
        }
        .onDisappear { dio.stop() }
        .onChange(of: look) { old, new in gearChanged(old, new) }
        .task {
            // no video loaded: no FREE button on the Rocket
            while !Task.isCancelled {
                freeRocketReady = AppParts.videos.isReady(.freeRocket)
                offerLeftBox()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    // MARK: scene

    @ViewBuilder private func scene(_ size: CGSize, compact: Bool) -> some View {
        if dio.ready {
            // Phase 2: the 3D Base Camp; tap Pip for a cheer
            HomeDioramaView(diorama: dio)
                .ignoresSafeArea()
                .onTapGesture { dio.poke(); GameEvents.shared.post(.button(.normal)) }
                .accessibilityHidden(true)
        } else {
            SceneBackground(name: "bg.home")
            // Pip in the sling
            ZStack {
                HomeSling(width: size.width)
                Image(store.save.pipTubeAsset).resizable().scaledToFit().frame(width: size.width * 0.52)
                    .scaleEffect(breathe ? 1.02 : 1, anchor: .bottom)
                    .offset(y: size.width * 0.02)
            }
            .position(x: size.width / 2, y: size.height * (compact ? 0.53 : 0.535))
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder private func toastView(_ t: Toast) -> some View {
        Group {
            if t.newLook {
                Ribbon(text: t.text, size: 30)
            } else {
                Text(t.text).font(SSFont.display(30))
                    .foregroundStyle(LinearGradient(colors: [Color(hex: 0xFFE58A), SSColor.gold, SSColor.goldDeep], startPoint: .top, endPoint: .bottom))
                    .shadow(color: SSColor.ink, radius: 0, x: 0, y: 3).shadow(color: SSColor.ink.opacity(0.5), radius: 6)
            }
        }
    }

    // MARK: gear

    private var look: Look {
        let map = store.currentMap
        return Look(map: map, gear: store.map(map).gear, sled: store.save.equippedSled().sledKey ?? "classic")
    }

    private func showGear(_ l: Look) {
        dio.setSled(l.sled)
        dio.showGear(map: l.map, slingLevel: l.gear[.sling] ?? 1, sledLevel: l.gear[.sled] ?? 1)
    }

    /// Another map, another Wardrobe sled, or an upgrade (card or sheet): the upgrade is celebrated on the Base Camp.
    private func gearChanged(_ old: Look, _ new: Look) {
        showGear(new)
        guard old.map == new.map, let g = Gear.allCases.first(where: { (new.gear[$0] ?? 1) > (old.gear[$0] ?? 1) }) else { return }
        let level = new.gear[g] ?? 1
        if g != .income && GearLook.look(level: level) > GearLook.look(level: level - 1) {
            router.dismiss()                    // the sheet would hide the moment
            dio.playNewLook(g)
            GameEvents.shared.post(.newLook(g, look: GearLook.look(level: level), map: new.map))
            say(Toast(text: "NEW \(g.title.uppercased())!", newLook: true), for: 2.2)
        } else {
            dio.celebrate()
            say(Toast(text: "\(g.title.uppercased()) LEVEL \(level)!", newLook: false), for: 1.6)
        }
    }

    private func say(_ t: Toast, for seconds: Double) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { toast = t }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            if toast == t { withAnimation(.easeOut(duration: 0.3)) { toast = nil } }
        }
    }

    // MARK: free box

    private func tapBox(ready: Bool) {
        guard gift == nil else { return }
        // the coins are on disk before anything moves
        guard ready, let g = store.takeFreeBox() else {
            dio.wiggleBox()
            GameEvents.shared.post(.boxWiggle)
            return
        }
        GameEvents.shared.post(.boxOpened(number: g.number, coins: g.coins))
        withAnimation(.easeOut(duration: 0.2)) { gift = g }
    }

    /// The app was closed on the open box: offer the extra box again, as soon as there is a video for it.
    private func offerLeftBox() {
        guard gift == nil, question == nil, router.overlay == nil, AppParts.videos.isReady(.secondBox),
              let left = store.offerExtraAgain() else { return }
        withAnimation(.easeOut(duration: 0.2)) { gift = left }
    }

    /// DONE: close the box, then our own question at the 1st, 3rd, 8th, 13th … box.
    private func boxDone() {
        let number = gift?.number ?? store.freeBox.taken
        withAnimation(.easeOut(duration: 0.2)) { gift = nil }
        Task {
            let p = await FreeBoxNotifications.permission()
            // switched off in our Settings: that is an answer too
            let settled = p == .allowed || !store.freeBox.messagesOn
            guard FreeBox.shouldAsk(taken: number, alreadyAllowed: settled) else { return }
            withAnimation(.easeOut(duration: 0.25)) { question = Question(refused: p == .refused, box: number) }
        }
    }

    #if DEBUG
    private static var posed = false
    /// Screenshot runs: -screen 30 box ready, 04b box waiting, 30b box open, 30c question.
    private func poseForScreenshot() {
        guard LaunchConfig.shared.uiTest, !Self.posed, let code = LaunchConfig.shared.screen, ["04b", "30", "30b", "30c"].contains(code) else { return }
        Self.posed = true
        store.ridesEver = max(3, store.ridesEver)
        store.freeBox = FreeBoxSave()
        store.change(store.currentMap) { $0.lastRewards = [780, 780, 780] }
        switch code {
        case "04b": store.freeBox.lastTaken = Date.now.addingTimeInterval(754 - FreeBox.interval)      // 12:34 left
        case "30b": tapBox(ready: true)
        case "30c":
            _ = store.takeFreeBox()
            store.closeFreeBox()
            question = Question(refused: false, box: 1)
        default: break
        }
    }
    #endif

    // MARK: buttons

    private func tapTo(_ r: Route) { GameEvents.shared.post(.button(.normal)); router.go(r) }
    private func tapTo(_ o: Overlay) { GameEvents.shared.post(.button(.normal)); router.show(o) }

    private func sideButtons(compact: Bool) -> some View {
        HStack(alignment: .top) {
            VStack(spacing: 10) {
                SideButton(asset: "icon.calendar", label: "Daily", badge: store.dailyAvailable ? "1" : nil, compact: compact) { tapTo(.daily) }
                SideButton(asset: "icon.crown", label: "Club", compact: compact) { tapTo(.paywall) }
            }
            Spacer()
            VStack(spacing: 10) {
                SideButton(asset: "icon.hanger", label: "Wardrobe", compact: compact) { tapTo(.wardrobe) }
                SideButton(asset: "icon.shop", label: "Shop", compact: compact) { tapTo(.shop) }
            }
        }
    }

    /// Boosters, the level strip, PLAY and the upgrade cards, all below 60 % of the height.
    private func bottomPanel(level: Level, compact: Bool) -> some View {
        let rockets = store.save.boosters["rocket"] ?? 0
        let magnets = store.save.boosters["magnet"] ?? 0
        let free: (() -> Void)? = store.freeRocketsLeft > 0 && freeRocketReady ? freeRocket : nil
        return VStack(spacing: 8) {
            HStack(spacing: 10) {
                BoosterChip(asset: "icon.rocket", name: "Rocket", count: rockets, on: store.save.armedRocket && rockets > 0, free: free) {
                    if rockets > 0 { toggle(\.armedRocket) } else { tapTo(.shop) }
                }
                BoosterChip(asset: "icon.magnet", name: "Magnet", count: magnets, on: store.save.armedMagnet && magnets > 0) {
                    if magnets > 0 { toggle(\.armedMagnet) } else { tapTo(.shop) }
                }
            }
            LevelStrip(level: level, progress: store.progress(level.id), total: allMaps.count) { tapTo(.levels) }
            Button { GameEvents.shared.post(.button(.play)); router.play(.level(level)) } label: {
                HStack(spacing: 14) { Image("icon.play").resizable().frame(width: 26, height: 26); Text("PLAY").font(SSFont.display(compact ? 30 : 36)) }
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(GemButtonStyle(style: .primary, size: compact ? .medium : .large))
            .accessibilityIdentifier("home.play")
            HStack(spacing: 10) {
                ForEach(Gear.allCases) { g in upgradeCard(g, map: level.mapID) }
            }
        }
    }

    private func upgradeCard(_ g: Gear, map: String) -> some View {
        let price = store.price(g, on: map)
        return UpgradeCard(gear: g, map: map, level: store.gear(g, on: map), cost: price ?? 0,
                           state: price == nil ? .max : store.canBuy(g, on: map) ? .canBuy : .notEnough) { store.upgrade(g, on: map) }
            .onTapGesture { tapTo(.upgrade(g)) }
            .accessibilityIdentifier("upgrade.\(g.rawValue)")
    }

    private func toggle(_ booster: WritableKeyPath<SaveData, Bool>) {
        store.save[keyPath: booster].toggle()
        GameEvents.shared.post(.button(.toggle(on: store.save[keyPath: booster])))
    }

    private func freeRocket() {
        GameEvents.shared.post(.button(.normal))
        Task {
            // closed early: nothing, the button stays
            guard store.freeRocketsLeft > 0, await AppParts.videos.play(.freeRocket) else { return }
            store.useFreeRocket()
            store.save.armedRocket = true
        }
    }
}

extension GameStore {
    /// Buys the next level and tells everyone, or says "not enough coins".
    func upgrade(_ g: Gear, on map: String) {
        guard buy(g, on: map) else { GameEvents.shared.post(.notEnoughCoins); return }
        GameEvents.shared.post(.upgraded(g, level: gear(g, on: map), map: map))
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
        let pct = progress.finished ? 100 : Int(min(1, progress.bestDistance / level.length) * 100)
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
                    // (and no room for ON on an iPhone SE: the count and the frame turn mint instead)
                    Text(free == nil ? "\(name) ×\(count)" : "×\(count)").font(SSFont.display(16)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(on && free != nil ? SSColor.mint : .white)
                    if on && free == nil { Text("ON").font(SSFont.display(16)).foregroundStyle(SSColor.mint) }
                    else if !on && count == 0 && free == nil { Image(systemName: "plus").font(.system(size: 13, weight: .black)) }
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
                        Image("icon.ad").renderingMode(.template).resizable().scaledToFit().frame(width: 18, height: 18)
                        Text("FREE").font(SSFont.display(15)).lineLimit(1).fixedSize()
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
        let map = store.currentMap
        let lv = store.gear(kind, on: map)
        let price = store.price(kind, on: map)
        let d = kind.detail(gear: store.map(map).gear)
        VStack {
            Spacer()
            VStack(alignment: .leading, spacing: 16) {
                Capsule().fill(.white.opacity(0.35)).frame(width: 40, height: 5).frame(maxWidth: .infinity)
                HStack(alignment: .top, spacing: 14) {
                    GearIcon(gear: kind, map: map, level: lv).frame(width: 58, height: 58).frame(width: 76, height: 76)
                        .background(RoundedRectangle(cornerRadius: 20).fill(SSColor.navy).overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(kind.title).font(SSFont.title)
                        Text(kind.blurb).font(SSFont.body(15, relativeTo: .body)).foregroundStyle(SSColor.textSecondary)
                    }
                    Spacer(minLength: 0)
                    GlassIconButton(asset: "icon.close", label: A11y.close, size: 44) { GameEvents.shared.post(.button(.back)); router.dismiss() }
                }
                HStack {
                    Text("LEVEL").font(SSFont.caption).tracking(1)
                    Spacer()
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(lv)").font(SSFont.display(26))
                        if price != nil { Image(systemName: "arrow.right").font(.system(size: 18, weight: .black)).foregroundStyle(SSColor.ice); Text("\(lv + 1)").font(SSFont.display(26)).foregroundStyle(SSColor.ice) }
                        Text("/ \(Gear.topLevel)").font(SSFont.display(15)).foregroundStyle(SSColor.textSecondary)
                    }
                }
                ProgressBarView(value: Double(lv) / Double(Gear.topLevel), color: SSColor.glacier, height: 10)
                VStack(spacing: 0) {
                    statRow(d.label, d.before, d.after, unit: kind == .income ? nil : "of the mountain")
                    if let next = kind.nextLookLevel(after: lv) { newLookRow(map: map, level: next) }
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 18).fill(SSColor.ink.opacity(0.7)).overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.15), lineWidth: 1)))
                if let note = targetNote { TipBox(icon: "icon.info", text: note) }
                if let price { buyButton(price, map: map) } else {
                    Button {} label: { Text("MAX LEVEL").frame(maxWidth: .infinity) }.buttonStyle(GemButtonStyle(style: .mint, size: .large)).disabled(true)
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

    @ViewBuilder private func buyButton(_ price: Int, map: String) -> some View {
        let coins = store.map(map).coins
        Button { store.upgrade(kind, on: map) } label: {
            HStack(spacing: 10) { Text("UPGRADE"); CoinAmount(value: price, size: 26) }.frame(maxWidth: .infinity)
        }
        .buttonStyle(GemButtonStyle(style: coins >= price ? .gold : .disabled, size: .large))
        .accessibilityIdentifier("sheet.upgrade")
        Text(coins >= price ? "YOU HAVE \(coins.formatted()) COINS" : "YOU NEED \((price - coins).formatted()) MORE COINS")
            .font(SSFont.caption).tracking(1).foregroundStyle(SSColor.textSecondary).frame(maxWidth: .infinity)
    }

    /// "Reach 41% → 47% of the mountain"
    private func statRow(_ label: String, _ before: String, _ after: String?, unit: String?) -> some View {
        HStack(spacing: 8) {
            Text(label).font(SSFont.body(17, weight: .black)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            Text(before).font(SSFont.display(22)).fixedSize()
            if let after, after != before {
                Image(systemName: "arrow.right").font(.system(size: 15, weight: .black)).foregroundStyle(SSColor.mint)
                Text(after).font(SSFont.display(22)).foregroundStyle(SSColor.mint).fixedSize()
            }
            if let unit { Text(unit).font(SSFont.body(14, weight: .black)).foregroundStyle(SSColor.textSecondary).lineLimit(1).minimumScaleFactor(0.7) }
        }
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }

    private func newLookRow(map: String, level: Int) -> some View {
        HStack(spacing: 8) {
            Text("New look at level \(level)").font(SSFont.body(17, weight: .black))
            Spacer(minLength: 4)
            GearIcon(gear: kind, map: map, level: level).frame(width: 40, height: 40)
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }

    private var targetNote: String? {
        guard kind != .income else { return nil }
        let l = store.currentLevel
        if store.progress(l.id).finished { return "Level \(l.index) \(l.name): you have reached the finish." }
        let best = Int(min(1, store.progress(l.id).bestDistance / max(1, l.length)) * 100)
        return "Level \(l.index) \(l.name): your best run reached \(best)% of the way down."
    }
}
