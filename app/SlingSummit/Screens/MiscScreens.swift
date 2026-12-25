// MiscScreens.swift
// Sling Summit — 23 Daily rewards, 24 Chest open, 25 Settings, 28 Offline,
// 29 Error.
// Owner: agent 7 (docs/OWNERS.md)

import SwiftUI
import UserNotifications

// MARK: - 23 Daily rewards

struct DailyRewardsView: View {
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    @State private var claimed: DailyRewards.Reward? = nil
    @State private var doubled = false
    @State private var watching = false
    var body: some View {
        // after claiming, the store already points at tomorrow's reward; the card keeps showing today's
        let idx = claimed == nil ? store.dailyIndex : (store.dailyIndex + 6) % 7
        let available = store.dailyAvailable
        GlassPanel(radius: 26) {
            VStack(spacing: 10) {
                Ribbon(text: "DAILY REWARDS", style: .gold, size: 24).padding(.top, -30)
                Text(available ? "COME BACK EVERY DAY" : "NEXT REWARD TOMORROW").font(SSFont.caption).tracking(1).foregroundStyle(SSColor.textSecondary)
                if case .coins(let n) = store.dailyLadder[idx], available || claimed != nil {
                    Text("Today's coins are \(store.worth(coins: n))")
                        .font(SSFont.body(14, relativeTo: .footnote)).multilineTextAlignment(.center)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(0..<6, id: \.self) { i in day(i, idx: idx, available: available) }
                }
                day7(idx: idx)
                if let claimed {
                    Text("Claimed: \(claimed.title)\(doubled ? " ×2" : "")").font(SSFont.body(15, weight: .black)).foregroundStyle(SSColor.mint)
                    Button { MenuPost.button(); router.dismiss() } label: { Text("NICE!").frame(maxWidth: .infinity) }
                        .buttonStyle(GemButtonStyle(style: .primary, size: .medium))
                } else if available {
                    Button { MenuPost.button(); claim(doubled: false) } label: {
                        HStack(spacing: 8) { Text("CLAIM"); rewardLabel(store.dailyLadder[idx]) }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GemButtonStyle(style: .gold, size: .large))
                    .accessibilityIdentifier("daily.claim")
                    .disabled(watching)
                    if case .skin = store.dailyLadder[idx] {} else {
                        // a video can finish loading while the card is open
                        TimelineView(.periodic(from: .now, by: 1)) { _ in
                            if watching || AppParts.videos.isReady(.dailyDouble) { doubleButton }
                        }
                    }
                } else {
                    Button { MenuPost.button(); router.dismiss() } label: { Text("OK").frame(maxWidth: .infinity) }.buttonStyle(GemButtonStyle(style: .primary, size: .medium))
                }
            }
            .padding(16)
        }
        .padding(.horizontal, SSMetrics.screenMargin)
        .postsCard()
    }

    /// Summit Club gets the double without a video.
    private var doubleButton: some View {
        Button {
            MenuPost.button()
            watching = true
            Task {
                let ok = await AppParts.videos.play(.dailyDouble)
                watching = false
                if ok { claim(doubled: true) }
            }
        } label: {
            HStack(spacing: 8) {
                if !store.save.clubActive { Image("icon.ad").resizable().frame(width: 20, height: 20) }
                Text("CLAIM ×2")
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(GemButtonStyle(style: .glass, size: .medium))
        .disabled(watching)
    }

    private func claim(doubled: Bool) {
        guard claimed == nil, store.dailyAvailable else { return }
        self.doubled = doubled
        claimed = store.claimDaily(doubled: doubled)
        GameEvents.shared.post(.chestOpened)
    }

    @ViewBuilder private func rewardLabel(_ r: DailyRewards.Reward) -> some View {
        switch r {
        case .coins(let n): CoinAmount(value: n, size: 22)
        case .gems(let n): GemAmount(value: n, size: 22)
        default: Text(r.title)
        }
    }

    private func day(_ i: Int, idx: Int, available: Bool) -> some View {
        let r = store.dailyLadder[i]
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
        // the ladder pays gems once the sled is owned, so right after winning the sled the card must keep showing the sled
        let won = idx == 6 ? claimed : nil
        let r = won ?? store.dailyLadder[6]
        let isSled = if case .skin = r { true } else { false }
        return HStack(spacing: 12) {
            Image(r.icon).resizable().scaledToFit().frame(width: isSled ? 76 : 44)
            VStack(alignment: .leading, spacing: 1) {
                Text(isSled ? "DAY 7 · RARE" : "DAY 7").font(SSFont.body(12, weight: .black)).tracking(0.8).foregroundStyle(SSColor.textSecondary)
                Text(isSled ? "Berry Tube sled" : r.title).font(SSFont.display(20))
            }
            Spacer()
            Image(won != nil ? "icon.check.mint" : "icon.lock").resizable().frame(width: 20, height: 20)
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
        let items = store.chest(forLevel: levelId)
        GeometryReader { g in
            let chest = g.size.height < SSMetrics.compactHeight ? 150 : min(g.size.width * 0.62, 260)
            ZStack {
                Sunburst().frame(width: g.size.width * 1.5, height: g.size.width * 1.5).position(x: g.size.width / 2, y: g.size.height * 0.4)
                VStack(spacing: 14) {
                    Ribbon(text: "LEVEL \(MapMenu().number(of: level?.mapID ?? "")) CHEST", style: .gold, size: 30).padding(.top, 40)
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
                        .frame(width: chest, height: chest * 560 / 616)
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
                    ForEach(Array(items.enumerated()), id: \.offset) { _, r in
                        if case .coins(let n) = r {
                            Text("Coins \(store.worth(coins: n))")
                                .font(SSFont.body(15, weight: .black)).foregroundStyle(.white).titleShadow().multilineTextAlignment(.center)
                                .opacity(open ? 1 : 0)
                        }
                    }
                    Spacer(minLength: 0)
                    Button {
                        MenuPost.button()
                        if !open { fillThenOpen(quick: true); return }
                        router.dismiss()
                    } label: { Text(open ? "COLLECT" : "OPEN").frame(maxWidth: .infinity) }
                    .buttonStyle(GemButtonStyle(style: .primary, size: .large))
                    .accessibilityIdentifier("chest.collect")
                }
                .padding(.horizontal, SSMetrics.screenMargin).padding(.bottom, 20)
            }
        }
        .onAppear {
            // in the save before the animation starts: nothing is lost if the app closes now
            store.openChest(level: levelId)
            if LaunchConfig.shared.uiTest || UIAccessibility.isReduceMotionEnabled { openNow() }
            else { fillThenOpen(quick: false) }
        }
        .postsCard()
    }

    private func openNow() {
        guard !open else { return }
        flakes = Level.flakesPerLevel; open = true
        GameEvents.shared.post(.chestOpened)
    }

    /// The four golden flakes fill one by one, then the lid opens on the reward.
    private func fillThenOpen(quick: Bool) {
        guard !open else { return }
        let step = quick ? 0.0 : 0.22
        for i in flakes..<Level.flakesPerLevel {
            DispatchQueue.main.asyncAfter(deadline: .now() + step * Double(i + 1)) {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.5)) { flakes = max(flakes, i + 1) }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + step * Double(Level.flakesPerLevel + 1)) {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.5)) { openNow() }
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
    /// iOS doesn't let the game send messages (the player said no to Apple's question).
    @State private var messagesBlocked = false
    #if TESTER_MAX
    @AppStorage("tester.fastBox") private var fastBox = false
    @State private var askReset = false
    #endif
    var body: some View {
        ZStack {
            SceneBackground(name: "bg.home", dim: 0.3, blur: 3)
            VStack(spacing: 8) {
                ScreenHeader(title: "Settings", back: { MenuPost.button(.back); router.go(.home) })
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 10) {
                        SectionLabel(text: "Game")
                        gamePanel
                        SectionLabel(text: "Purchases")
                        GlassPanel(radius: 20) {
                            VStack(spacing: 0) {
                                LinkRow(icon: "icon.restore", title: restoring ? "Restoring…" : "Restore purchases") {
                                    MenuPost.button()
                                    guard !restoring else { return }
                                    restoring = true
                                    Task { _ = await PurchaseService.shared.restore(); restoring = false }
                                }
                                Hairline()
                                LinkRow(icon: "icon.crown", title: "Manage Summit Club") {
                                    MenuPost.button()
                                    if let url = URL(string: "https://apps.apple.com/account/subscriptions") { openURL(url) }
                                }
                                AdPrivacyChoicesRow()
                            }.padding(.horizontal, 14).padding(.vertical, 4)
                        }
                        SectionLabel(text: "Help")
                        GlassPanel(radius: 20) {
                            VStack(spacing: 0) {
                                LinkRow(icon: "icon.mail", title: "Contact support") { MenuPost.button(); openURL(LegalLinks.support) }; Hairline()
                                LinkRow(icon: "icon.doc", title: "Privacy Policy") { MenuPost.button(); openURL(LegalLinks.privacy) }; Hairline()
                                LinkRow(icon: "icon.doc", title: "Terms of Use") { MenuPost.button(); openURL(LegalLinks.terms) }; Hairline()
                                LinkRow(icon: "icon.restart", title: "Replay the tutorial") {
                                    MenuPost.button(.play)
                                    store.save.tutorialDone = false
                                    if let l = store.catalog.levels.first { router.play(.level(l)) }
                                }
                            }.padding(.horizontal, 14).padding(.vertical, 4)
                        }
                        #if TESTER_MAX || DEBUG
                        testerSection
                        #endif
                        Text("VERSION \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))")
                            .font(SSFont.caption).tracking(0.8).foregroundStyle(.white.opacity(0.75)).padding(.top, 14)
                    }
                    .padding(.horizontal, SSMetrics.screenMargin).padding(.bottom, 24)
                }
            }
            .padding(.top, 6)
        }
        .postsScreen("settings")
        .task { messagesBlocked = await Self.blocked() }
        #if TESTER_MAX
        .confirmationDialog("Reset progress?", isPresented: $askReset, titleVisibility: .visible) {
            Button("Reset everything", role: .destructive) { MenuPost.button(); store.testerReset(); Tracking.reset(); router.go(.splash) }
        } message: {
            Text("Levels, stars, coins, gems, upgrades and the numbers page start from zero. Purchases and settings stay. This can't be undone.")
        }
        #endif
    }

    /// A switch works at once; it is saved by its binding.
    private var gamePanel: some View {
        GlassPanel(radius: 20) {
            VStack(spacing: 0) {
                ToggleRow(icon: "icon.sound", title: "Sound", isOn: $store.save.settings.sound)
                    .postsToggle(store.save.settings.sound); Hairline()
                ToggleRow(icon: "icon.music", title: "Music", isOn: $store.save.settings.music)
                    .postsToggle(store.save.settings.music); Hairline()
                ToggleRow(icon: "icon.haptic", title: "Haptics", isOn: $store.save.settings.haptics)
                    .postsToggle(store.save.settings.haptics); Hairline()
                ToggleRow(icon: "icon.sled", title: "Steer assist", subtitle: "Faster steering, coins pulled closer", isOn: $store.save.settings.steerAssist)
                    .postsToggle(store.save.settings.steerAssist); Hairline()
                ToggleRow(icon: "icon.freebox", title: "Free box messages",
                          subtitle: messagesBlocked ? "Allow notifications in iOS Settings to get them" : "One message when your box is ready, never at night",
                          isOn: $store.freeBox.messagesOn)
                    .postsToggle(store.freeBox.messagesOn)
                    .onChange(of: store.freeBox.messagesOn) { _, on in messages(on) }; Hairline()
                LinkRow(icon: "icon.globe", title: "Language", value: "English") {}
            }.padding(.horizontal, 14).padding(.vertical, 4)
        }
    }

    private static func blocked() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    /// iOS asks its own question only once: after a "no" there, only the Settings app can allow the messages.
    private func messages(_ on: Bool) {
        GameEvents.shared.post(.notifications(on: on))
        guard on else { return }
        Task {
            // the player turned messages on here before the box ever asked: the switch is the yes
            if await FreeBoxNotifications.permission() == .notAsked { _ = await FreeBoxNotifications.askSystem() }
            messagesBlocked = await Self.blocked()
            if messagesBlocked, let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
        }
    }

    #if TESTER_MAX || DEBUG
    /// Never in the App Store build. Debug builds only show the numbers.
    @ViewBuilder private var testerSection: some View {
        SectionLabel(text: "Tester")
        GlassPanel(radius: 20) {
            VStack(spacing: 0) {
                #if TESTER_MAX
                LinkRow(icon: "icon.star", title: "Max out everything") { MenuPost.button(); store.testerMaxEverything() }; Hairline()
                LinkRow(icon: "icon.lock", title: "Open all levels") { MenuPost.button(); store.testerOpenAll() }; Hairline()
                LinkRow(icon: "icon.sling", title: "Max gear on this map", value: MapMenu.name(of: store.currentMap)) {
                    MenuPost.button()
                    store.testerMaxGear(map: store.currentMap)
                }
                Hairline()
                ToggleRow(icon: "icon.freebox", title: "Free box ready in 20 s", isOn: $fastBox).postsToggle(fastBox); Hairline()
                LinkRow(icon: "icon.restart", title: "Reset progress") { MenuPost.button(); askReset = true }; Hairline()
                #endif
                NumbersRow()
            }.padding(.horizontal, 14).padding(.vertical, 4)
        }
    }
    #endif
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
                    HStack(spacing: 10) { Image("icon.check.mint").resizable().frame(width: 20, height: 20); Text("Levels, upgrades, free box, Wardrobe").font(SSFont.body(15, weight: .black)) }
                    HStack(spacing: 10) { Image("icon.x.red").resizable().frame(width: 20, height: 20); Text("Shop and bonus videos").font(SSFont.body(15, weight: .black)) }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(14)
                .background(RoundedRectangle(cornerRadius: 16).fill(SSColor.ink.opacity(0.6)))
                Button { MenuPost.button(); router.dismiss() } label: { Text("KEEP PLAYING").frame(maxWidth: .infinity) }.buttonStyle(GemButtonStyle(style: .primary, size: .large))
                Button { MenuPost.button(); if net.online { router.dismiss() } } label: { Label { Text("TRY AGAIN") } icon: { Image("icon.restart").resizable().frame(width: 18, height: 18) }.frame(maxWidth: .infinity) }
                    .buttonStyle(GemButtonStyle(style: .glass, size: .medium))
            }
            .padding(18)
        }
        .padding(.horizontal, SSMetrics.screenMargin)
        .accessibilityIdentifier("offline.card")
        .postsCard()
    }
}

// MARK: - 29 Error (overlay version)

struct ErrorCardView: View {
    let info: ErrorInfo
    @EnvironmentObject var router: Router
    var body: some View {
        ErrorCard(info: info, retry: close, other: close)
            .postsCard()
    }
    private func close() { MenuPost.button(); router.dismiss() }
}
