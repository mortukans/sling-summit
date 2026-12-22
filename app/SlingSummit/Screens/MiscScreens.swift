// MiscScreens.swift
// Sling Summit — 23 Daily rewards, 24 Chest open, 25 Settings, 28 Offline,
// 29 Error, and the test break that stands in for rewarded video ads.

import SwiftUI
import StoreKit

// MARK: - 23 Daily rewards

struct DailyRewardsView: View {
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    @State private var claimed: DailyRewards.Reward? = nil
    var body: some View {
        let idx = store.dailyIndex
        let available = store.dailyAvailable
        GlassPanel(radius: 26) {
            VStack(spacing: 10) {
                Ribbon(text: "DAILY REWARDS", style: .gold, size: 24).padding(.top, -30)
                Text(available ? "COME BACK EVERY DAY" : "NEXT REWARD TOMORROW").font(SSFont.caption).tracking(1).foregroundStyle(SSColor.textSecondary)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(0..<6, id: \.self) { i in day(i, idx: idx, available: available) }
                }
                day7(idx: idx)
                if let claimed {
                    Text("Claimed: \(claimed.title)").font(SSFont.body(15, weight: .black)).foregroundStyle(SSColor.mint)
                    Button { router.dismiss() } label: { Text("NICE!").frame(maxWidth: .infinity) }
                        .buttonStyle(GemButtonStyle(style: .primary, size: .medium))
                } else if available {
                    Button { claim(doubled: false) } label: {
                        HStack(spacing: 8) { Text("CLAIM"); rewardLabel(DailyRewards.ladder[idx]) }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GemButtonStyle(style: .gold, size: .large))
                    .accessibilityIdentifier("daily.claim")
                    if DailyRewards.ladder[idx] != .skin("sled.berry") {
                        Button {
                            AdService.shared.showRewarded(.dailyDouble, club: store.save.clubActive) { ok in if ok { claim(doubled: true) } }
                        } label: { HStack(spacing: 8) { Image("icon.ad").resizable().frame(width: 20, height: 20); Text("CLAIM ×2") }.frame(maxWidth: .infinity) }
                        .buttonStyle(GemButtonStyle(style: .glass, size: .medium))
                    }
                } else {
                    Button { router.dismiss() } label: { Text("OK").frame(maxWidth: .infinity) }.buttonStyle(GemButtonStyle(style: .primary, size: .medium))
                }
            }
            .padding(16)
        }
        .padding(.horizontal, SSMetrics.screenMargin)
    }

    private func claim(doubled: Bool) {
        claimed = store.claimDaily(doubled: doubled)
        Haptic.success()
    }

    @ViewBuilder private func rewardLabel(_ r: DailyRewards.Reward) -> some View {
        switch r {
        case .coins(let n): CoinAmount(value: n, size: 22)
        case .gems(let n): GemAmount(value: n, size: 22)
        default: Text(r.title)
        }
    }

    private func day(_ i: Int, idx: Int, available: Bool) -> some View {
        let r = DailyRewards.ladder[i]
        let done = i < idx || (i == idx && claimed != nil)
        let today = i == idx && available && claimed == nil
        return VStack(spacing: 4) {
            Text("DAY \(i + 1)").font(SSFont.body(12, weight: .black)).tracking(0.8).foregroundStyle(SSColor.textSecondary)
            ZStack {
                Image(r.icon).resizable().scaledToFit().frame(width: 34, height: 34).opacity(done ? 0.55 : 1)
                if done { Image("icon.check.mint").resizable().frame(width: 26, height: 26).offset(x: 10, y: 8) }
            }
            Text(short(r)).font(SSFont.display(17))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 16).fill(done ? SSColor.mint.opacity(0.12) : SSColor.ink.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(today ? SSColor.gold : (done ? SSColor.mint.opacity(0.5) : .white.opacity(0.15)), lineWidth: today ? 3 : 1.2))
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? "Claimed" : today ? "Today" : "Locked")
    }

    private func day7(idx: Int) -> some View {
        let owned = store.save.ownedSkins.contains("sled.berry")
        return HStack(spacing: 12) {
            Image("sled.berry").resizable().scaledToFit().frame(width: 76)
            VStack(alignment: .leading, spacing: 1) {
                Text("DAY 7 · RARE").font(SSFont.body(12, weight: .black)).tracking(0.8).foregroundStyle(SSColor.textSecondary)
                Text("Berry Tube sled").font(SSFont.display(20))
            }
            Spacer()
            Image(owned ? "icon.check.mint" : "icon.lock").resizable().frame(width: 20, height: 20)
        }
        .foregroundStyle(.white).padding(12)
        .background(RoundedRectangle(cornerRadius: 18).fill(SSColor.glacier.opacity(0.18)).overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(idx == 6 ? SSColor.gold : SSColor.glacier.opacity(0.6), lineWidth: 1.5)))
    }

    private func short(_ r: DailyRewards.Reward) -> String {
        switch r { case .coins(let n): "\(n)"; case .gems(let n): "\(n)"; case .rocket(let n): "×\(n)"; case .magnet(let n): "×\(n)"; case .skin: "Sled" }
    }
}

// MARK: - 24 Chest open

struct ChestOpenView: View {
    let levelId: String
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    @State private var open = false
    @State private var flakes = 0      // golden flakes filled so far; the chest opens after the last one
    var body: some View {
        let level = store.catalog.level(levelId)
        let items = ChestRewards.contents(forLevel: levelId)
        GeometryReader { g in
            ZStack {
                Sunburst().frame(width: g.size.width * 1.5, height: g.size.width * 1.5).position(x: g.size.width / 2, y: g.size.height * 0.4)
                VStack(spacing: 14) {
                    Ribbon(text: "LEVEL \(level?.index ?? 1) CHEST", style: .gold, size: 30).padding(.top, 40)
                    Text("First finish of \(level?.name ?? "the level")").font(SSFont.body(17, weight: .black)).foregroundStyle(.white).titleShadow()
                        .multilineTextAlignment(.center)
                    HStack(spacing: 10) {
                        ForEach(0..<Level.flakesPerLevel, id: \.self) { i in
                            Image("icon.flake").resizable().frame(width: 30, height: 30)
                                .saturation(i < flakes ? 1 : 0).opacity(i < flakes ? 1 : 0.4)
                                .scaleEffect(i < flakes ? 1 : 0.8)
                        }
                    }
                    .accessibilityHidden(true)
                    // icon.chest.open is 616 × 560 with the lid in frame
                    Image(open ? "icon.chest.open" : "icon.chest").resizable().scaledToFit()
                        .frame(width: min(g.size.width * 0.62, 260), height: min(g.size.width * 0.62, 260) * 560 / 616)
                        .scaleEffect(open ? 1.04 : 0.92)
                        .onTapGesture { fillThenOpen(quick: true) }
                        .accessibilityLabel(open ? "Open chest" : "Chest").accessibilityAddTraits(.isButton)
                    HStack(spacing: 10) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, r in
                            VStack(spacing: 6) {
                                Image(r.icon).resizable().scaledToFit().frame(width: 46, height: 46)
                                Text(amount(r)).font(SSFont.display(30))
                                Text(kind(r)).font(SSFont.body(13, weight: .black)).tracking(1).foregroundStyle(SSColor.textSecondary)
                            }
                            .foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 16)
                            .background(RoundedRectangle(cornerRadius: 22).fill(LinearGradient(colors: [Color(hex: 0x1C3A78), SSColor.ink], startPoint: .top, endPoint: .bottom))
                                .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.25), lineWidth: 1.2)))
                            .opacity(open ? 1 : 0).scaleEffect(open ? 1 : 0.6)
                        }
                    }
                    Spacer(minLength: 0)
                    Button {
                        if !open { fillThenOpen(quick: true); return }
                        if !store.save.chestsOpened.contains(levelId) { for r in items { store.grant(r) }; store.save.chestsOpened.insert(levelId) }
                        Haptic.success()
                        router.dismiss()
                    } label: { Text(open ? "COLLECT" : "OPEN").frame(maxWidth: .infinity) }
                    .buttonStyle(GemButtonStyle(style: .primary, size: .large))
                    .accessibilityIdentifier("chest.collect")
                }
                .padding(.horizontal, SSMetrics.screenMargin).padding(.bottom, 20)
            }
        }
        .onAppear {
            if LaunchConfig.shared.uiTest || UIAccessibility.isReduceMotionEnabled { flakes = Level.flakesPerLevel; open = true }
            else { fillThenOpen(quick: false) }
        }
    }

    /// The four golden flakes fill one by one, then the lid opens on the reward.
    private func fillThenOpen(quick: Bool) {
        guard !open else { return }
        let step = quick ? 0.0 : 0.22
        for i in flakes..<Level.flakesPerLevel {
            DispatchQueue.main.asyncAfter(deadline: .now() + step * Double(i + 1)) {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.5)) { flakes = max(flakes, i + 1) }
                if !quick { Haptic.tap() }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + step * Double(Level.flakesPerLevel + 1)) {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.5)) { flakes = Level.flakesPerLevel; open = true }
        }
    }
    private func amount(_ r: DailyRewards.Reward) -> String { switch r { case .coins(let n), .gems(let n): n.formatted(); case .rocket(let n), .magnet(let n): "×\(n)"; case .skin: "1" } }
    private func kind(_ r: DailyRewards.Reward) -> String { switch r { case .coins: "COINS"; case .gems: "GEMS"; case .rocket: "ROCKET"; case .magnet: "MAGNET"; case .skin: "SLED" } }
}

// MARK: - 25 Settings

struct SettingsView: View {
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    @Environment(\.openURL) private var openURL
    @State private var restoring = false
    var body: some View {
        ZStack {
            SceneBackground(name: "bg.home", dim: 0.3, blur: 3)
            VStack(spacing: 8) {
                ScreenHeader(title: "Settings", back: { router.go(.home) })
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 10) {
                        SectionLabel(text: "Game")
                        GlassPanel(radius: 20) {
                            VStack(spacing: 0) {
                                ToggleRow(icon: "icon.sound", title: "Sound effects", isOn: $store.save.settings.sound); Hairline()
                                ToggleRow(icon: "icon.music", title: "Music", isOn: $store.save.settings.music); Hairline()
                                ToggleRow(icon: "icon.haptic", title: "Haptics", isOn: $store.save.settings.haptics); Hairline()
                                ToggleRow(icon: "icon.sled", title: "Steer assist", subtitle: "Faster steering, coins pulled closer", isOn: $store.save.settings.steerAssist); Hairline()
                                LinkRow(icon: "icon.globe", title: "Language", value: "English") {}
                            }.padding(.horizontal, 14).padding(.vertical, 4)
                        }
                        Text("Music arrives in a later build. Sound effects are placeholders for now.").font(SSFont.body(12, relativeTo: .caption)).foregroundStyle(.white.opacity(0.7)).frame(maxWidth: .infinity, alignment: .leading)
                        SectionLabel(text: "Purchases")
                        GlassPanel(radius: 20) {
                            VStack(spacing: 0) {
                                LinkRow(icon: "icon.restore", title: restoring ? "Restoring…" : "Restore purchases") {
                                    restoring = true
                                    Task { _ = await PurchaseService.shared.restore(); store.save.clubActive = PurchaseService.shared.clubActive; restoring = false }
                                }
                                Hairline()
                                LinkRow(icon: "icon.crown", title: "Manage Summit Club") {
                                    if let url = URL(string: "https://apps.apple.com/account/subscriptions") { openURL(url) }
                                }
                                AdPrivacyChoicesRow()
                            }.padding(.horizontal, 14).padding(.vertical, 4)
                        }
                        SectionLabel(text: "Help")
                        GlassPanel(radius: 20) {
                            VStack(spacing: 0) {
                                LinkRow(icon: "icon.mail", title: "Contact support") { openURL(LegalLinks.support) }; Hairline()
                                LinkRow(icon: "icon.doc", title: "Privacy Policy") { openURL(LegalLinks.privacy) }; Hairline()
                                LinkRow(icon: "icon.doc", title: "Terms of Use") { openURL(LegalLinks.terms) }; Hairline()
                                LinkRow(icon: "icon.restart", title: "Replay the tutorial") {
                                    store.save.tutorialDone = false
                                    if let l = store.catalog.levels.first { router.play(.level(l)) }
                                }
                            }.padding(.horizontal, 14).padding(.vertical, 4)
                        }
                        Text("VERSION \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))")
                            .font(SSFont.caption).tracking(0.8).foregroundStyle(.white.opacity(0.75)).padding(.top, 14)
                    }
                    .padding(.horizontal, SSMetrics.screenMargin).padding(.bottom, 24)
                }
            }
            .padding(.top, 6)
        }
    }
}

// MARK: - 28 Offline

struct OfflineView: View {
    let what: String
    @EnvironmentObject var router: Router
    @ObservedObject private var net = NetworkMonitor.shared
    var body: some View {
        GlassPanel(radius: 26) {
            VStack(spacing: 14) {
                Image("icon.wifi.off").resizable().frame(width: 44, height: 44).frame(width: 72, height: 72).background(Circle().fill(.white.opacity(0.1)))
                Text("You're offline").font(SSFont.title)
                Text("Levels still work, and your progress is saved on this phone.").font(SSFont.body(15, relativeTo: .body)).multilineTextAlignment(.center).foregroundStyle(SSColor.textSecondary)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) { Image("icon.check.mint").resizable().frame(width: 20, height: 20); Text("Levels, upgrades, Wardrobe").font(SSFont.body(15, weight: .black)) }
                    HStack(spacing: 10) { Image("icon.x.red").resizable().frame(width: 20, height: 20); Text("Shop and bonus videos").font(SSFont.body(15, weight: .black)) }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(14)
                .background(RoundedRectangle(cornerRadius: 16).fill(SSColor.ink.opacity(0.6)))
                Button { router.dismiss() } label: { Text("KEEP PLAYING").frame(maxWidth: .infinity) }.buttonStyle(GemButtonStyle(style: .primary, size: .large))
                Button { if net.online { router.dismiss() } } label: { Label { Text("TRY AGAIN") } icon: { Image("icon.restart").resizable().frame(width: 18, height: 18) }.frame(maxWidth: .infinity) }
                    .buttonStyle(GemButtonStyle(style: .glass, size: .medium))
            }
            .padding(18)
        }
        .padding(.horizontal, SSMetrics.screenMargin)
        .accessibilityIdentifier("offline.card")
    }
}

// MARK: - 29 Error (overlay version)

struct ErrorCardView: View {
    let info: ErrorInfo
    @EnvironmentObject var router: Router
    var body: some View {
        ErrorCard(info: info, retry: { router.dismiss() }, other: { router.dismiss() })
    }
}

// MARK: - Test break (stands in for a rewarded video until AdMob is added)

struct TestAdView: View {
    let placement: AdService.Placement
    @State private var left = 3
    @State private var timer: Timer? = nil
    var body: some View {
        ZStack {
            LinearGradient(colors: [SSColor.navy, SSColor.ink], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 16) {
                Text("TEST BREAK").font(SSFont.caption).tracking(2).foregroundStyle(SSColor.textSecondary)
                Image("pip.cheer").resizable().scaledToFit().frame(height: 180)
                Text("A video ad would play here").font(SSFont.title).foregroundStyle(.white).multilineTextAlignment(.center)
                Text("TestFlight build: no real ads yet. Your reward (\(placement.rawValue)) arrives when this ends.")
                    .font(SSFont.body(15, relativeTo: .body)).foregroundStyle(SSColor.textSecondary).multilineTextAlignment(.center).padding(.horizontal, 30)
                ZStack { Circle().stroke(.white.opacity(0.2), lineWidth: 6); Circle().trim(from: 0, to: Double(left) / 3).stroke(SSColor.mint, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90)); Text("\(left)").font(SSFont.display(26)).foregroundStyle(.white) }
                    .frame(width: 64, height: 64)
                Button("Skip (no reward)") { stop(); AdService.shared.finish(rewarded: false) }
                    .font(SSFont.body(14, weight: .black)).foregroundStyle(.white.opacity(0.7)).frame(minHeight: 44)
            }
        }
        .onAppear {
            let total = LaunchConfig.shared.uiTest ? 1 : 3
            left = total
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                Task { @MainActor in
                    left -= 1
                    if left <= 0 { stop(); AdService.shared.finish(rewarded: true) }
                }
            }
        }
        .onDisappear(perform: stop)
        .accessibilityIdentifier("testad")
    }
    private func stop() { timer?.invalidate(); timer = nil }
}
