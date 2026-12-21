// ShopScreens.swift
// Sling Summit — 15 Free Ride setup, 18 Leaderboard, 19 Shop, 20 Wardrobe,
// 21 Summit Club paywall, 22 Purchase success.

import SwiftUI
import StoreKit

// MARK: - 15 Free Ride setup

struct FreeRideSetupView: View {
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    @State private var theme: WorldTheme = LaunchConfig.shared.theme ?? .frostfield
    @State private var time: TimeOfDay = .day
    var body: some View {
        GeometryReader { g in
            let compact = g.size.height < SSMetrics.compactHeight
            ZStack {
                SceneBackground(name: "bg.home", dim: 0.15, blur: 2)
                VStack(spacing: compact ? 8 : 12) {
                    ScreenHeader(title: "Free Ride", subtitle: "No finish line. Ride as far as you can.", back: { router.go(.home) }) {
                        GlassIconButton(asset: "icon.trophy", label: A11y.ranks) { router.go(.leaderboard) }
                    }
                    SectionLabel(text: "Mountain").padding(.horizontal, SSMetrics.screenMargin)
                    HStack(spacing: 8) {
                        ForEach(WorldTheme.allCases, id: \.self) { t in mountainCard(t) }
                    }
                    .padding(.horizontal, SSMetrics.screenMargin)
                    SectionLabel(text: "Time of day").padding(.horizontal, SSMetrics.screenMargin)
                    HStack(spacing: 0) {
                        ForEach(TimeOfDay.allCases, id: \.self) { d in
                            let ok = store.save.worldUnlocked(d.skyTheme.world)
                            Button { if ok { time = d } } label: {
                                HStack(spacing: 6) {
                                    Image(ok ? d.icon : "icon.lock").resizable().scaledToFit().frame(width: 18, height: 18)
                                    Text(d.title).font(SSFont.display(17))
                                }
                                .foregroundStyle(time == d ? SSColor.ink : (ok ? .white : SSColor.textSecondary))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Capsule().fill(time == d ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.clear)))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(time == d ? .isSelected : [])
                        }
                    }
                    .padding(5)
                    .background(Capsule().fill(SSColor.ink.opacity(0.86)).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
                    .padding(.horizontal, SSMetrics.screenMargin)
                    Spacer(minLength: 0)
                    Image(store.save.pipTubeAsset).resizable().scaledToFit().frame(height: compact ? 110 : 170)
                        .accessibilityHidden(true)
                    Spacer(minLength: 0)
                    GlassPanel(radius: 20) {
                        VStack(spacing: 0) {
                            ResultRow(icon: "icon.trophy", label: "Your best on \(theme.title.components(separatedBy: " ").first ?? "")") {
                                Text(best(theme) > 0 ? "\(Int(best(theme)).formatted()) m" : "—")
                            }
                            Hairline()
                            ResultRow(icon: "icon.coin", label: "Coins in Free Ride") {
                                HStack(spacing: 4) { Text(store.save.clubActive ? "×1" : "×0.5"); Text("CLUB ×1").font(SSFont.body(10, weight: .black)).foregroundStyle(SSColor.gold) }
                            }
                        }.padding(.horizontal, 14).padding(.vertical, 4)
                    }
                    .padding(.horizontal, SSMetrics.screenMargin)
                    Button { router.play(.freeRide(theme: theme, time: time, weekly: true)) } label: {
                        HStack { Text("RIDE"); Image("icon.play").resizable().frame(width: 20, height: 20) }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GemButtonStyle(style: .primary, size: compact ? .medium : .large))
                    .padding(.horizontal, SSMetrics.screenMargin)
                    .accessibilityIdentifier("freeride.ride")
                }
                .padding(.top, 6).padding(.bottom, 10)
            }
        }
        .onAppear { time = .default(for: theme) }
    }

    private func best(_ t: WorldTheme) -> Double { store.save.freeRideBest[t.rawValue] ?? 0 }

    private func mountainCard(_ t: WorldTheme) -> some View {
        let ok = store.save.worldUnlocked(t.world)
        let sel = theme == t
        return Button {
            if ok { theme = t; time = .default(for: t) } else { router.show(.lockedWorld(t.world)) }
        } label: {
            ZStack(alignment: .bottomLeading) {
                Color.clear.frame(maxWidth: .infinity).frame(height: 128)
                    .overlay(Image("thumb.\(t.rawValue)").resizable().scaledToFill())
                    .clipped()
                    .overlay(ok ? Color.clear : SSColor.ink.opacity(0.55))
                LinearGradient(colors: [.clear, SSColor.ink.opacity(0.85)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 0) {
                    if !ok { Image("icon.lock").resizable().frame(width: 22, height: 22).frame(maxWidth: .infinity).padding(.bottom, 8) }
                    Text(t.title.components(separatedBy: " ").first ?? "").font(SSFont.display(16))
                    Text(ok ? (best(t) > 0 ? "BEST \(Int(best(t)).formatted()) M" : "BEST —") : "FINISH \(t.world == 2 ? "1-10" : "2-10")")
                        .font(SSFont.body(10, weight: .black)).foregroundStyle(ok ? SSColor.gold : SSColor.textSecondary)
                }
                .foregroundStyle(.white).padding(8)
            }
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(sel ? SSColor.gold : .white.opacity(0.3), lineWidth: sel ? 3 : 1.5))
        }
        .buttonStyle(PressScale())
        .accessibilityLabel("\(t.title)\(ok ? "" : ", locked")")
        .accessibilityAddTraits(sel ? .isSelected : [])
    }
}

// MARK: - 18 Leaderboard

struct LeaderboardView: View {
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    @ObservedObject private var net = NetworkMonitor.shared
    @ObservedObject private var gc = GameCenterService.shared
    @State private var theme: WorldTheme = .frostfield
    var body: some View {
        ZStack {
            SceneBackground(name: "bg.aurora")
            VStack(spacing: 12) {
                ScreenHeader(title: "This week", subtitle: "LONGEST FREE RIDE · ENDS \(endsIn.uppercased()) · SAME MOUNTAIN FOR EVERYONE", back: { router.go(.home) })
                HStack(spacing: 0) {
                    ForEach(WorldTheme.allCases, id: \.self) { t in
                        Button { theme = t } label: {
                            Text(t.title.components(separatedBy: " ").first ?? "").font(SSFont.display(16))
                                .foregroundStyle(theme == t ? SSColor.ink : .white)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Capsule().fill(theme == t ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.clear)))
                        }.buttonStyle(.plain)
                    }
                }
                .padding(5)
                .background(Capsule().fill(SSColor.ink.opacity(0.86)).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
                .padding(.horizontal, SSMetrics.screenMargin)
                board
                    .padding(.horizontal, SSMetrics.screenMargin)
                Spacer()
                HStack(spacing: 12) {
                    Image("pip.avatar").resizable().frame(width: 40, height: 40)
                    Text("You").font(SSFont.body(17, weight: .black))
                    Spacer()
                    Text((store.save.freeRideBest[theme.rawValue] ?? 0) > 0 ? "\(Int(store.save.freeRideBest[theme.rawValue] ?? 0).formatted()) m" : "No ride yet").font(SSFont.display(20))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 18).fill(Color(hex: 0x5A2E2A).opacity(0.85)).overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(SSColor.ember.opacity(0.7), lineWidth: 1.5)))
                .padding(.horizontal, SSMetrics.screenMargin)
                Button { router.go(.freeRideSetup) } label: { Text("RIDE THIS MOUNTAIN").frame(maxWidth: .infinity) }
                    .buttonStyle(GemButtonStyle(style: .primary, size: .medium))
                    .padding(.horizontal, SSMetrics.screenMargin).padding(.bottom, 10)
                    .disabled(!store.save.freeRideUnlocked)
            }
            .padding(.top, 6)
        }
        .task(id: theme) { await gc.load(theme) }
    }
    @ViewBuilder private var board: some View {
        let list = gc.rows[theme] ?? []
        if gc.signedIn && !list.isEmpty {
            GlassPanel(radius: 22) {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(list) { r in
                            HStack(spacing: 12) {
                                Text("\(r.rank)").font(SSFont.display(18)).monospacedDigit()
                                    .foregroundStyle(r.rank <= 3 ? SSColor.gold : .white).frame(width: 34, alignment: .leading)
                                Text(r.isMe ? "You" : r.name).font(SSFont.body(16, weight: .black)).lineLimit(1)
                                Spacer()
                                Text("\(r.meters.formatted()) m").font(SSFont.display(18)).monospacedDigit()
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 14).fill(r.isMe ? SSColor.ember.opacity(0.35) : Color.white.opacity(0.06)))
                            .accessibilityElement(children: .combine)
                        }
                    }.padding(12)
                }
            }
            .frame(maxHeight: 420)
        } else {
            GlassPanel(radius: 22) {
                VStack(spacing: 14) {
                    Image("icon.trophy").resizable().frame(width: 56, height: 56)
                    Text(gc.signedIn ? "No rides on this board yet" : "Sign in to Game Center").font(SSFont.display(22)).multilineTextAlignment(.center)
                    Text(gc.signedIn
                         ? "Everyone rides the same \(theme.title) mountain this week. Ride it to put the first score on the board."
                         : "Everyone rides the same \(theme.title) mountain this week. Sign in to Game Center in the iPhone Settings app to see the board and send your rides.")
                        .font(SSFont.body(15, relativeTo: .body)).foregroundStyle(SSColor.textSecondary).multilineTextAlignment(.center)
                    if !net.online { Text("You're offline: the board needs a connection.").font(SSFont.body(13, weight: .black)).foregroundStyle(SSColor.alert) }
                }
                .padding(20).frame(maxWidth: .infinity)
            }
        }
    }

    private var endsIn: String {
        var cal = Calendar(identifier: .iso8601); cal.timeZone = TimeZone(identifier: "UTC")!
        let start = cal.dateInterval(of: .weekOfYear, for: .now)?.end ?? .now
        let s = Int(start.timeIntervalSinceNow)
        return "in \(s / 86400) d \((s % 86400) / 3600) h"
    }
}

// MARK: - 19 Shop

struct ShopView: View {
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    @ObservedObject private var shop = PurchaseService.shared
    @ObservedObject private var net = NetworkMonitor.shared
    @State private var busy: String? = nil
    var body: some View {
        ZStack {
            SceneBackground(name: "bg.home", dim: 0.35, blur: 3)
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    GlassIconButton(asset: "icon.back", label: A11y.back) { router.go(.home) }
                    Spacer()
                    CurrencyPill(kind: .coins, value: store.save.coins)
                    CurrencyPill(kind: .gems, value: store.save.gems)
                }
                .padding(.horizontal, SSMetrics.screenMargin)
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Shop").font(SSFont.hero).foregroundStyle(.white).titleShadow()
                        Button { router.show(.paywall) } label: {
                            HStack(spacing: 14) {
                                Image("icon.crown").resizable().frame(width: 52, height: 52)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Summit Club").font(SSFont.display(24))
                                    Text("No ads, 2× Free Ride coins, 50 gems a week").font(SSFont.body(14, relativeTo: .subheadline)).multilineTextAlignment(.leading)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 18, weight: .black))
                            }
                            .foregroundStyle(.white).padding(16)
                            .background(RoundedRectangle(cornerRadius: 22).fill(LinearGradient(colors: [Color(hex: 0x6E5B2E), Color(hex: 0x2A2A3A)], startPoint: .top, endPoint: .bottom))
                                .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(SSColor.gold, lineWidth: 2)))
                        }
                        .buttonStyle(PressScale())
                        if !store.save.purchasedStarter {
                            productCard(icon: "icon.chest", title: "Starter Pack", text: "300 gems · Rare sled “Mint Racer” · 3 Rockets", id: Products.starterPack, tag: "ONE TIME")
                        }
                        SectionLabel(text: "Gems")
                        HStack(spacing: 8) {
                            ForEach(Products.gemPacks, id: \.id) { p in gemPack(p.id, p.gems, p.tag) }
                        }
                        SectionLabel(text: "Boosters")
                        boosterCard("icon.rocket", "Rocket", "+6 m/s once per run", key: "rocket", price: GemPrices.rocket)
                        boosterCard("icon.magnet", "Magnet", "Pulls coins in for one run", key: "magnet", price: GemPrices.magnet)
                        coinBundle
                        if !store.save.purchasedNoAds {
                            productCard(icon: "icon.ad", title: "No Ads", text: "Removes ads between runs. Bonus videos stay optional.", id: Products.noAds, tag: nil)
                        }
                        Button { Task { await restore() } } label: { Text("Restore purchases").underline().font(SSFont.body(16, weight: .black)).frame(maxWidth: .infinity, minHeight: 44) }
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, SSMetrics.screenMargin).padding(.bottom, 24)
                }
            }
            .padding(.top, 6)
        }
    }

    private func price(_ id: String) -> String? { shop.products[id]?.displayPrice }

    private func buy(_ id: String) {
        guard net.online else { router.show(.offline("Shop")); return }
        guard shop.products[id] != nil else {
            router.show(.error(ErrorInfo(title: "Not on sale yet", message: "In-app purchases open when Sling Summit is on the App Store. You were not charged.", retryTitle: "Close", actionTitle: "OK")))
            return
        }
        busy = id
        Task {
            let r = await shop.buy(id)
            busy = nil
            switch r {
            case .success:
                grant(id)
                router.show(.purchaseSuccess(id))
            case .failed(let m):
                router.show(.error(ErrorInfo(title: "Purchase didn't go through", message: "\(m) You were not charged.", retryTitle: "Close", actionTitle: "OK")))
            default: break
            }
        }
    }

    private func grant(_ id: String) {
        if let p = Products.gemPacks.first(where: { $0.id == id }) { store.save.gems += p.gems }
        if id == Products.starterPack { store.save.purchasedStarter = true; store.save.gems += 300; store.save.ownedSkins.insert("sled.mint"); store.save.boosters["rocket", default: 0] += 3 }
        if id == Products.noAds { store.save.purchasedNoAds = true }
    }

    private func restore() async {
        guard net.online else { router.show(.offline("Restore")); return }
        _ = await shop.restore()
        if shop.entitlements.contains(Products.starterPack) { store.save.purchasedStarter = true; store.save.ownedSkins.insert("sled.mint") }
        if shop.entitlements.contains(Products.noAds) { store.save.purchasedNoAds = true }
        store.save.clubActive = shop.clubActive
    }

    private func productCard(icon: String, title: String, text: String, id: String, tag: String?) -> some View {
        GlassPanel(radius: 22) {
            HStack(spacing: 14) {
                Image(icon).resizable().scaledToFit().frame(width: 58, height: 58)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(SSFont.display(22))
                    Text(text).font(SSFont.body(14, relativeTo: .subheadline)).foregroundStyle(SSColor.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Button { buy(id) } label: { Text(price(id) ?? "—").frame(minWidth: 70) }
                    .buttonStyle(GemButtonStyle(style: .blue, size: .medium))
                    .accessibilityLabel("Buy \(title)\(price(id).map { " for \($0)" } ?? "")")
            }
            .padding(14)
        }
        .overlay(alignment: .topTrailing) {
            if let tag { Text(tag).font(SSFont.body(13, weight: .black)).foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 5).background(Capsule().fill(SSColor.alert)).offset(x: -10, y: -12) }
        }
    }

    private func gemPack(_ id: String, _ gems: Int, _ tag: String?) -> some View {
        GlassPanel(radius: 18) {
            VStack(spacing: 6) {
                HStack(spacing: -6) { ForEach(0..<min(3, max(1, gems / 400 + 1)), id: \.self) { _ in Image("icon.gem").resizable().frame(width: 26, height: 26) } }
                    .frame(height: 30)
                Text(gems.formatted()).font(SSFont.display(20)).lineLimit(1).minimumScaleFactor(0.7)
                Button { buy(id) } label: { Text(price(id) ?? "—").lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity) }
                    .buttonStyle(GemButtonStyle(style: .blue, size: .small))
            }
            .padding(.horizontal, 6).padding(.vertical, 10)
        }
        .overlay(alignment: .top) {
            if let tag { Text(tag).font(SSFont.body(9, weight: .black)).foregroundStyle(.white).lineLimit(1).fixedSize().padding(.horizontal, 6).padding(.vertical, 3).background(Capsule().fill(SSColor.alert)).offset(y: -10) }
        }
        .accessibilityElement(children: .combine).accessibilityLabel("\(gems) gems\(price(id).map { ", \($0)" } ?? "")")
    }

    private func boosterCard(_ icon: String, _ title: String, _ sub: String, key: String, price: Int) -> some View {
        GlassPanel(radius: 18) {
            HStack(spacing: 8) {
                Image(icon).resizable().scaledToFit().frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(SSFont.display(18)).lineLimit(1)
                    Text(sub).font(SSFont.body(12, relativeTo: .caption)).foregroundStyle(SSColor.textSecondary).lineLimit(1).minimumScaleFactor(0.8)
                    Text("Owned \(store.save.boosters[key] ?? 0)").font(SSFont.body(11, weight: .black)).foregroundStyle(SSColor.ice)
                }
                Spacer(minLength: 0)
                Button {
                    if store.spendGems(price) { store.save.boosters[key, default: 0] += 1; Haptic.success() }
                    else { router.show(.error(ErrorInfo(title: "Not enough gems", message: "You need \(price) gems. Gems come from daily rewards, chests and the shop.", retryTitle: "Close", actionTitle: "OK"))) }
                } label: { GemAmount(value: price, size: 16) }
                    .buttonStyle(GemButtonStyle(style: .violet, size: .small))
            }
            .padding(10)
        }
    }

    private var coinBundle: some View {
        let world = store.save.worldsUnlocked
        let coins = 1500 * world
        return GlassPanel(radius: 18) {
            HStack(spacing: 12) {
                Image("icon.coin").resizable().frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(coins.formatted()) coins").font(SSFont.display(20))
                    Text("Scales with the worlds you have opened").font(SSFont.body(12, relativeTo: .caption)).foregroundStyle(SSColor.textSecondary)
                }
                Spacer(minLength: 0)
                Button {
                    if store.spendGems(GemPrices.coinBundle) { store.save.coins += coins; Haptic.success() }
                    else { router.show(.error(ErrorInfo(title: "Not enough gems", message: "You need \(GemPrices.coinBundle) gems.", retryTitle: "Close", actionTitle: "OK"))) }
                } label: { GemAmount(value: GemPrices.coinBundle, size: 16) }
                    .buttonStyle(GemButtonStyle(style: .violet, size: .small))
            }
            .padding(12)
        }
    }
}

// MARK: - 20 Wardrobe

struct WardrobeView: View {
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    @State private var slot: Skin.Slot = .rider
    var body: some View {
        GeometryReader { g in
            let compact = g.size.height < SSMetrics.compactHeight
            ZStack {
                SceneBackground(name: "bg.pinewood")
                VStack(spacing: 10) {
                    HStack {
                        GlassIconButton(asset: "icon.back", label: A11y.back) { router.go(.home) }
                        Spacer()
                        Text("Wardrobe").font(SSFont.title).foregroundStyle(.white).titleShadow()
                        Spacer()
                        CurrencyPill(kind: .gems, value: store.save.gems) { router.go(.shop) }
                    }
                    .padding(.horizontal, SSMetrics.screenMargin)
                    Image(store.save.riderKey.map { "rider.\($0)" } ?? (store.save.pipFrontAsset == "pip.beanie" ? "pip.beanie" : store.save.pipTubeAsset)).resizable().scaledToFit()
                        .frame(height: compact ? 150 : g.size.height * 0.27)
                        .accessibilityLabel(store.save.riderKey == nil ? "Pip wearing \(store.save.equippedSled().name)" : "\(Skin.byId(store.save.equipped["rider"] ?? "")?.name ?? "Rider") on \(store.save.equippedSled().name)")
                    HStack(spacing: 0) {
                        ForEach(Skin.Slot.allCases, id: \.self) { s in
                            Button { slot = s } label: {
                                HStack(spacing: 6) {
                                    Image(s == .rider ? "pip.front" : s == .hat ? "icon.hat" : s == .scarf ? "icon.scarf" : "icon.sled").resizable().scaledToFit().frame(width: 22, height: 22)
                                    Text(s.title).font(SSFont.display(17)).lineLimit(1).minimumScaleFactor(0.7)
                                }
                                .foregroundStyle(slot == s ? SSColor.ink : .white)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Capsule().fill(slot == s ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.clear)))
                            }.buttonStyle(.plain).accessibilityAddTraits(slot == s ? .isSelected : [])
                        }
                    }
                    .padding(5)
                    .background(Capsule().fill(SSColor.ink.opacity(0.86)).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
                    .padding(.horizontal, SSMetrics.screenMargin)
                    ScrollView(showsIndicators: false) {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(Skin.all.filter { $0.slot == slot }) { s in card(s) }
                        }
                        .padding(.horizontal, SSMetrics.screenMargin)
                        Text("SKINS ONLY CHANGE LOOKS, NEVER SPEED.").font(SSFont.caption).tracking(1).foregroundStyle(.white.opacity(0.8)).padding(.top, 10)
                        if slot == .hat || slot == .scarf { Text("More hats and scarves are on the way.").font(SSFont.body(13, relativeTo: .footnote)).foregroundStyle(.white.opacity(0.7)).padding(.top, 2) }
                    }
                }
                .padding(.top, 6)
            }
        }
    }

    private func color(_ r: Rarity) -> Color { switch r { case .common: SSColor.Rarity.common; case .rare: SSColor.Rarity.rare; case .epic: SSColor.Rarity.epic; case .legendary: SSColor.Rarity.legendary } }

    private func card(_ s: Skin) -> some View {
        let owned = store.owns(s), on = store.isEquipped(s)
        return VStack(spacing: 6) {
            Text(s.rarity.title).font(SSFont.body(12, weight: .black)).tracking(1).foregroundStyle(color(s.rarity))
            Image(s.asset).resizable().scaledToFit().frame(height: 56)
            Text(s.name).font(SSFont.body(14, weight: .black)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
            Group {
                if on {
                    Label { Text("ON") } icon: { Image(systemName: "checkmark").font(.system(size: 12, weight: .black)) }
                        .font(SSFont.display(15)).foregroundStyle(SSColor.ink).frame(maxWidth: .infinity, minHeight: 34).background(Capsule().fill(SSColor.mint))
                } else if owned {
                    Button("WEAR") { store.equip(s); Haptic.tap() }.buttonStyle(GemButtonStyle(style: .blue, size: .small))
                } else {
                    switch s.source {
                    case .gems(let p):
                        Button { if store.buySkin(s) { store.equip(s); Haptic.success() } else { router.show(.error(ErrorInfo(title: "Not enough gems", message: "You need \(p) gems for \(s.name).", retryTitle: "Close", actionTitle: "OK"))) } } label: { GemAmount(value: p, size: 14) }
                            .buttonStyle(GemButtonStyle(style: .violet, size: .small))
                    case .daily(let d): lockLabel("DAILY DAY \(d)")
                    case .starterPack: lockLabel("STARTER PACK")
                    case .default: EmptyView()
                    }
                }
            }
        }
        .padding(.vertical, 12).padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 20).fill(SSColor.ink.opacity(0.88)))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(on ? SSColor.mint : color(s.rarity).opacity(0.8), lineWidth: on ? 3 : 2))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(s.name), \(s.rarity.rawValue)\(on ? ", worn" : owned ? ", owned" : "")")
    }

    private func lockLabel(_ t: String) -> some View {
        HStack(spacing: 4) { Image("icon.lock").resizable().frame(width: 12, height: 12); Text(t).font(SSFont.body(11, weight: .black)).lineLimit(1).minimumScaleFactor(0.7) }
            .foregroundStyle(.white).frame(minHeight: 34)
    }
}

// MARK: - 21 Summit Club paywall

struct PaywallView: View {
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    @ObservedObject private var shop = PurchaseService.shared
    @ObservedObject private var net = NetworkMonitor.shared
    @State private var yearly = true
    @Environment(\.openURL) private var openURL
    var body: some View {
        GeometryReader { g in
            ZStack {
                SceneBackground(name: "bg.aurora")
                Sunburst().frame(width: g.size.width * 1.5, height: g.size.width * 1.5).position(x: g.size.width / 2, y: g.size.height * 0.16)
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        HStack { Spacer(); GlassIconButton(asset: "icon.close", label: A11y.close) { router.dismiss() } }
                        Image("icon.crown").resizable().frame(width: 56, height: 56)
                        Text("Summit Club").font(SSFont.display(40)).foregroundStyle(LinearGradient(colors: [Color(hex: 0xFFE58A), SSColor.gold, SSColor.goldDeep], startPoint: .top, endPoint: .bottom)).titleShadow()
                        VStack(alignment: .leading, spacing: 10) {
                            perk("icon.ad", "No ads between runs")
                            perk("icon.rocket", "Bonus rewards without watching a video")
                            perk("icon.coin", "Free Ride pays full coins (2×)")
                            perk("icon.gem", "50 gems every week")
                            perk("icon.sled", "An exclusive sled every season")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Spacer(minLength: 20)
                        plan(true, "Yearly", trial: "3 days free, then \(price(Products.clubYearly) ?? "—") / year", perMonth: monthly(Products.clubYearly), badge: "SAVE 48%")
                        plan(false, "Monthly", trial: "No trial", perMonth: price(Products.clubMonthly).map { "\($0) / MO" }, badge: nil)
                        Button { subscribe() } label: { Text(yearly ? "START FREE TRIAL" : "SUBSCRIBE").frame(maxWidth: .infinity) }
                            .buttonStyle(GemButtonStyle(style: .primary, size: .large))
                            .accessibilityIdentifier("paywall.subscribe")
                        Text(yearly ? "Free for 3 days, then \(price(Products.clubYearly) ?? "the yearly price") per year. Renews automatically unless cancelled at least 24 hours before the end of the period. Manage or cancel in your Apple Account settings."
                                    : "\(price(Products.clubMonthly) ?? "The monthly price") per month. Renews automatically unless cancelled at least 24 hours before the end of the period. Manage or cancel in your Apple Account settings.")
                            .font(SSFont.body(12, relativeTo: .footnote)).foregroundStyle(SSColor.textSecondary).multilineTextAlignment(.center)
                        HStack(spacing: 20) {
                            Button("Restore") { Task { _ = await shop.restore(); store.save.clubActive = shop.clubActive } }
                            Button("Terms of Use") { openURL(LegalLinks.terms) }
                            Button("Privacy Policy") { openURL(LegalLinks.privacy) }
                        }
                        .font(SSFont.body(13, weight: .black)).underline().foregroundStyle(.white)
                        .frame(minHeight: 44)
                    }
                    .padding(.horizontal, SSMetrics.screenMargin).padding(.vertical, 10)
                    .frame(minHeight: g.size.height)
                }
            }
        }
        .background(SSColor.ink.ignoresSafeArea())
    }

    private func price(_ id: String) -> String? { shop.products[id]?.displayPrice }
    private func monthly(_ id: String) -> String? {
        guard let p = shop.products[id] else { return nil }
        let m = p.price / 12
        return (m.formatted(p.priceFormatStyle)) + " / MO"
    }

    private func perk(_ icon: String, _ t: String) -> some View {
        HStack(spacing: 12) { Image(icon).resizable().scaledToFit().frame(width: 24, height: 24); Text(t).font(SSFont.body(16, weight: .black)).foregroundStyle(.white) }
    }

    private func plan(_ isYearly: Bool, _ title: String, trial: String, perMonth: String?, badge: String?) -> some View {
        let sel = yearly == isYearly
        return Button { yearly = isYearly } label: {
            HStack(spacing: 12) {
                Circle().strokeBorder(.white, lineWidth: 2).frame(width: 24, height: 24).overlay(Circle().fill(sel ? SSColor.gold : .clear).padding(5))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(SSFont.display(20))
                    Text(trial).font(SSFont.body(13, relativeTo: .footnote)).foregroundStyle(SSColor.textSecondary)
                }
                Spacer()
                Text(perMonth ?? "—").font(SSFont.display(18))
            }
            .foregroundStyle(.white).padding(14)
            .background(RoundedRectangle(cornerRadius: 18).fill(SSColor.ink.opacity(0.85)).overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(sel ? SSColor.gold : .white.opacity(0.25), lineWidth: sel ? 2.5 : 1.2)))
            .overlay(alignment: .topTrailing) {
                if let badge { Text(badge).font(SSFont.body(11, weight: .black)).foregroundStyle(SSColor.ink).padding(.horizontal, 10).padding(.vertical, 4).background(Capsule().fill(SSColor.gold)).offset(x: -12, y: -11) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(sel ? .isSelected : [])
    }

    private func subscribe() {
        guard net.online else { router.show(.offline("Summit Club")); return }
        let id = yearly ? Products.clubYearly : Products.clubMonthly
        guard shop.products[id] != nil else {
            router.show(.error(ErrorInfo(title: "Not on sale yet", message: "Summit Club opens when Sling Summit is on the App Store. You were not charged.", retryTitle: "Close", actionTitle: "OK")))
            return
        }
        Task {
            if case .success = await shop.buy(id) { store.save.clubActive = true; router.show(.purchaseSuccess(id)) }
        }
    }
}

enum LegalLinks {
    static let privacy = URL(string: "https://mortukans.github.io/sling-summit/privacy.html")!
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let support = URL(string: "mailto:mortukans@gmail.com?subject=Sling%20Summit")!
}

// MARK: - 22 Purchase success

struct PurchaseSuccessView: View {
    let productId: String
    @EnvironmentObject var router: Router
    var body: some View {
        let club = productId.contains("club")
        GeometryReader { g in
            ZStack {
                SceneBackground(name: "bg.aurora")
                Sunburst().frame(width: g.size.width * 1.6, height: g.size.width * 1.6).position(x: g.size.width / 2, y: g.size.height * 0.3)
                Confetti().ignoresSafeArea()
                VStack(spacing: 14) {
                    Ribbon(text: club ? "WELCOME TO THE CLUB!" : "THANK YOU!", style: .gold, size: 24).padding(.top, 50)
                    Image("pip.beanie").resizable().scaledToFit().frame(height: g.size.height * 0.2)
                    GlassPanel(radius: 22) {
                        VStack(spacing: 0) {
                            if club {
                                ResultRow(icon: "icon.crown", label: "Summit Club", text: "Active"); Hairline()
                                ResultRow(icon: "icon.gem", label: "Weekly gems", text: "+50"); Hairline()
                                ResultRow(icon: "icon.ad", label: "Ads between runs", text: "Off"); Hairline()
                                ResultRow(icon: "icon.sled", label: "Season sled", text: "Unlocked")
                            } else {
                                ResultRow(icon: "icon.check.mint", label: productTitle, text: "Added")
                            }
                        }.padding(14)
                    }
                    if club { Text("You can cancel any time in your Apple Account settings.").font(SSFont.body(14, relativeTo: .footnote)).foregroundStyle(.white).multilineTextAlignment(.center) }
                    Spacer()
                    Button { router.dismiss() } label: { Text("LET'S RIDE").frame(maxWidth: .infinity) }
                        .buttonStyle(GemButtonStyle(style: .primary, size: .large))
                }
                .padding(.horizontal, SSMetrics.screenMargin).padding(.bottom, 16)
            }
        }
        .background(SSColor.ink.ignoresSafeArea())
    }
    private var productTitle: String {
        if productId == Products.starterPack { return "Starter Pack" }
        if productId == Products.noAds { return "No Ads" }
        if let p = Products.gemPacks.first(where: { $0.id == productId }) { return "\(p.gems) gems" }
        return "Purchase"
    }
}
