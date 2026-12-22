// ShopScreens.swift
// Sling Summit — 19 Shop, 20 Wardrobe, 21 Summit Club paywall, 22 Purchase success.
// Owner: agent 7 (docs/OWNERS.md)

import SwiftUI
import StoreKit
import RealityKit
import Combine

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
                    GlassIconButton(asset: "icon.back", label: A11y.back) { MenuPost.button(.back); router.go(.home) }
                    Spacer()
                    CurrencyPill(kind: .coins, value: store.map(store.currentMap).coins)
                    CurrencyPill(kind: .gems, value: store.save.gems)
                }
                .padding(.horizontal, SSMetrics.screenMargin)
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Shop").font(SSFont.hero).foregroundStyle(.white).titleShadow()
                        Button { MenuPost.button(); router.show(.paywall) } label: {
                            HStack(spacing: 14) {
                                Image("icon.crown").resizable().frame(width: 52, height: 52)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Summit Club").font(SSFont.display(24))
                                    Text("No ads between runs, bonuses without videos, 50 gems a week").font(SSFont.body(14, relativeTo: .subheadline)).multilineTextAlignment(.leading)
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
                        if mapNeedsCoins { coinBundle }
                        if !store.save.purchasedNoAds {
                            productCard(icon: "icon.ad", title: "No Ads", text: "Removes ads between runs. Bonus videos stay optional.", id: Products.noAds, tag: nil)
                        }
                        Button { MenuPost.button(); Task { await restore() } } label: { Text("Restore purchases").underline().font(SSFont.body(16, weight: .black)).frame(maxWidth: .infinity, minHeight: 44) }
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, SSMetrics.screenMargin).padding(.bottom, 24)
                }
            }
            .padding(.top, 6)
        }
        .postsScreen("shop")
        .task(id: net.online) { if net.online, shop.products.isEmpty { await shop.load() } }
    }

    private func price(_ id: String) -> String? { shop.products[id]?.displayPrice }

    private func buy(_ id: String) {
        MenuPost.button()
        guard busy == nil else { return }
        guard net.online else { router.show(.offline("Shop")); return }
        guard shop.products[id] != nil else {
            router.show(.error(ErrorInfo(title: "Shop not ready", message: "The App Store hasn't answered yet. Try again in a moment. You were not charged.", retryTitle: "Close", actionTitle: "OK")))
            return
        }
        busy = id
        Task {
            let r = await shop.buy(id)
            busy = nil
            switch r {
            case .success:
                // the items are already in the save (PurchaseService)
                GameEvents.shared.post(.purchase)
                router.show(.purchaseSuccess(id))
            case .failed(let m): router.show(.error(.purchaseFailed(m)))
            case .pending: router.show(.error(.purchasePending))
            case .cancelled: break
            }
        }
    }

    private func restore() async {
        guard net.online else { router.show(.offline("Restore")); return }
        _ = await shop.restore()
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
                    MenuPost.button()
                    if store.spendGems(price) { store.save.boosters[key, default: 0] += 1; GameEvents.shared.post(.purchase) }
                    else { router.show(.error(ErrorInfo(title: "Not enough gems", message: "You need \(price) gems. Gems come from daily rewards, chests and the shop.", retryTitle: "Close", actionTitle: "OK"))) }
                } label: { GemAmount(value: price, size: 16) }
                    .buttonStyle(GemButtonStyle(style: .violet, size: .small))
            }
            .padding(10)
        }
    }

    /// With all three upgrades at the top there is nothing left to buy with this map's coins, so none are sold.
    private var mapNeedsCoins: Bool { Gear.allCases.contains { store.price($0, on: store.currentMap) != nil } }

    /// Coins for the map the player is on, counted in its own rides.
    private var coinBundle: some View {
        let map = store.currentMap
        let coins = store.coins(forRides: Products.coinBundleRides, on: map)
        return GlassPanel(radius: 18) {
            HStack(spacing: 12) {
                Image("icon.coin").resizable().frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(coins.formatted()) coins").font(SSFont.display(20))
                    Text(RideWorth.text(Products.coinBundleRides, on: map)).font(SSFont.body(12, relativeTo: .caption)).foregroundStyle(SSColor.textSecondary)
                        .lineLimit(2).minimumScaleFactor(0.85)
                }
                Spacer(minLength: 0)
                Button {
                    MenuPost.button()
                    if store.spendGems(GemPrices.coinBundle) { store.change(map) { $0.coins += coins }; GameEvents.shared.post(.purchase) }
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
    @StateObject private var stage = WardrobeStage()
    @State private var slot: Skin.Slot = .rider
    @State private var picked: [Skin.Slot: String] = [:]   // previewed skin per tab; none = the one worn

    var body: some View {
        GeometryReader { g in
            let compact = g.size.height < SSMetrics.compactHeight
            let sel = previewed(slot)
            ZStack {
                sky
                VStack(spacing: 10) {
                    HStack(spacing: 12) {
                        GlassIconButton(asset: "icon.back", label: A11y.back) { MenuPost.button(.back); router.go(.home) }
                        Text("Wardrobe").font(SSFont.title).foregroundStyle(.white).titleShadow().lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 8)
                        CurrencyPill(kind: .gems, value: store.save.gems) { MenuPost.button(); router.go(.shop) }
                    }
                    .padding(.horizontal, SSMetrics.screenMargin)
                    preview(sel).frame(height: compact ? 160 : g.size.height * 0.29)
                    tabs
                    ScrollView(showsIndicators: false) {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 14) {
                            ForEach(Skin.all.filter { $0.slot == slot }) { s in card(s, selected: s.id == sel.id) }
                        }
                        .padding(.horizontal, SSMetrics.screenMargin).padding(.top, 8)
                        Text("SKINS ONLY CHANGE LOOKS, NEVER SPEED.").font(SSFont.caption).tracking(1).foregroundStyle(.white.opacity(0.8)).padding(.top, 12)
                        if slot == .hat || slot == .scarf { Text("More hats and scarves are on the way.").font(SSFont.body(13, relativeTo: .footnote)).foregroundStyle(.white.opacity(0.7)).padding(.top, 2) }
                        Color.clear.frame(height: 96)            // the last row scrolls clear of the button
                    }
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        action(sel)
                            .padding(.horizontal, SSMetrics.screenMargin).padding(.top, 10).padding(.bottom, 6)
                            .background(SSColor.ink.ignoresSafeArea(edges: .bottom))
                            // the cards fade out over 40 pt before they reach the button
                            .overlay(alignment: .top) {
                                LinearGradient(colors: [SSColor.ink.opacity(0), SSColor.ink], startPoint: .top, endPoint: .bottom)
                                    .frame(height: 40).offset(y: -40).allowsHitTesting(false)
                            }
                    }
                }
                .padding(.top, 6)
            }
        }
        .onChange(of: stageLook, initial: true) { stage.show(rider: previewed(.rider).riderKey, sled: previewed(.sled).sledKey ?? "classic") }
        .onAppear { stage.resume() }
        .onDisappear { stage.stop() }
        .postsScreen("wardrobe")
    }

    private func worn(_ slot: Skin.Slot) -> Skin { Skin.all.first { $0.slot == slot && store.isEquipped($0) } ?? Skin.all[0] }
    private func previewed(_ slot: Skin.Slot) -> Skin { picked[slot].flatMap(Skin.byId) ?? worn(slot) }
    private var stageLook: String { previewed(.rider).id + "/" + previewed(.sled).id }

    private func color(_ r: Rarity) -> Color { switch r { case .common: SSColor.Rarity.common; case .rare: SSColor.Rarity.rare; case .epic: SSColor.Rarity.epic; case .legendary: SSColor.Rarity.legendary } }

    /// Daylight sky behind the preview, night-blue behind the cards.
    private var sky: some View {
        ZStack {
            LinearGradient(stops: [.init(color: Color(hex: 0x2B64B8), location: 0), .init(color: Color(hex: 0x62A6EA), location: 0.24),
                                   .init(color: Color(hex: 0x3A73C2), location: 0.4), .init(color: SSColor.navy, location: 0.52),
                                   .init(color: SSColor.ink, location: 1)], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Color(hex: 0xFFF1C2).opacity(0.75), .clear], center: UnitPoint(x: 0.12, y: 0.21), startRadius: 0, endRadius: 150)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// Big preview of the previewed rider on the previewed sled (live 3D), or of the hat / scarf.
    private func preview(_ sel: Skin) -> some View {
        ZStack(alignment: .topLeading) {
            Group {
                if slot == .hat || slot == .scarf { Image(sel.asset).resizable().scaledToFit().padding(.vertical, 10) }
                else if stage.ready { WardrobeStageView(stage: stage) }
                else { Image(slot == .sled ? sel.asset : previewed(.rider).asset).resizable().scaledToFit() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement()
            .accessibilityLabel("\(previewed(.rider).name) on \(previewed(.sled).name)")
            Text(sel.rarity.title).font(SSFont.body(15, weight: .black)).tracking(1)
                .foregroundStyle(sel.rarity == .common || sel.rarity == .legendary ? SSColor.ink : .white)
                .padding(.horizontal, 14).padding(.vertical, 5)
                .background(Capsule().fill(color(sel.rarity)))
                .padding(.leading, SSMetrics.screenMargin).padding(.top, 8)
        }
    }

    /// Icon-only tabs; the active one also carries its label.
    private var tabs: some View {
        HStack(spacing: 0) {
            ForEach(Skin.Slot.allCases, id: \.self) { s in
                let on = slot == s
                Button { MenuPost.button(); withAnimation(.snappy(duration: 0.25)) { slot = s } } label: {
                    HStack(spacing: 8) {
                        Image(s == .rider ? "icon.riders" : s == .hat ? "icon.hat" : s == .scarf ? "icon.scarf" : "icon.sled").resizable().scaledToFit().frame(width: 28, height: 28)
                        if on { Text(s.title).font(SSFont.display(20)).foregroundStyle(SSColor.ink).lineLimit(1).fixedSize() }
                    }
                    .frame(minHeight: 46)
                    .frame(maxWidth: on ? .infinity : nil)
                    .frame(width: on ? nil : 70)
                    .background(RoundedRectangle(cornerRadius: 18).fill(on ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.clear))
                        .shadow(color: on ? SSColor.snowShade : .clear, radius: 0, y: 3))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(s.title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 23).fill(SSColor.ink.opacity(0.86)).overlay(RoundedRectangle(cornerRadius: 23).strokeBorder(.white.opacity(0.25), lineWidth: 1.5)))
        .padding(.horizontal, SSMetrics.screenMargin)
    }

    /// Tap = preview. Buying and wearing happen on the one button at the bottom.
    private func card(_ s: Skin, selected: Bool) -> some View {
        let owned = store.owns(s), on = store.isEquipped(s)
        return Button { picked[slot] = s.id; MenuPost.button() } label: {
            VStack(spacing: 2) {
                Image(s.asset).resizable().scaledToFit().frame(height: 76)
                Text(s.name).font(SSFont.display(19)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6).padding(.top, 4)
                Group {
                    if on {
                        Label { Text(s.slot == .rider ? "Riding" : "On") } icon: { Image(systemName: "checkmark").font(.system(size: 14, weight: .black)) }
                            .foregroundStyle(SSColor.mint)
                    } else if owned {
                        Text("Owned").foregroundStyle(SSColor.textSecondary)
                    } else {
                        switch s.source {
                        case .gems(let p): GemAmount(value: p, size: 16).foregroundStyle(.white)
                        case .daily(let d): lockLabel("Day \(d)")
                        case .starterPack: lockLabel("Starter Pack")
                        case .default: EmptyView()
                        }
                    }
                }
                .font(SSFont.display(17)).lineLimit(1).minimumScaleFactor(0.7).frame(height: 24)
            }
            .padding(.top, 12).padding(.bottom, 8).padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 20).fill(LinearGradient(colors: [Color(hex: 0x24498F), SSColor.navy], startPoint: .top, endPoint: .bottom)))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(selected ? .white : color(s.rarity).opacity(0.85), lineWidth: selected ? 4 : 2.5))
            .overlay { if selected { RoundedRectangle(cornerRadius: 24).strokeBorder(SSColor.glacier, lineWidth: 4).padding(-5) } }
        }
        .buttonStyle(PressScale())
        .accessibilityLabel("\(s.name), \(s.rarity.rawValue)\(on ? ", worn" : owned ? ", owned" : "")")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func lockLabel(_ t: String) -> some View {
        HStack(spacing: 4) { Image("icon.lock").resizable().frame(width: 14, height: 14); Text(t) }.foregroundStyle(.white)
    }

    /// The one action for the previewed skin: get it with gems, ride / wear it, or say where it comes from.
    @ViewBuilder private func action(_ s: Skin) -> some View {
        let name = s.name.uppercased()
        Group {
            if store.isEquipped(s) {
                Button {} label: {
                    Label { Text(s.slot == .rider ? "RIDING \(name)" : "\(name) IS ON") } icon: { Image(systemName: "checkmark").font(.system(size: 20, weight: .black)) }
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GemButtonStyle(style: .glass, size: .large)).disabled(true)
            } else if store.owns(s) {
                Button { store.equip(s); GameEvents.shared.post(.wear) } label: { Text("\(s.slot == .rider || s.slot == .sled ? "RIDE" : "WEAR") \(name)").frame(maxWidth: .infinity) }
                    .buttonStyle(GemButtonStyle(style: .primary, size: .large))
            } else {
                switch s.source {
                case .gems(let p):
                    Button {
                        if store.buySkin(s) { store.equip(s); GameEvents.shared.post(.purchase) }
                        else { router.show(.error(ErrorInfo(title: "Not enough gems", message: "You need \(p) gems for \(s.name).", retryTitle: "Close", actionTitle: "OK"))) }
                    } label: {
                        HStack(spacing: 14) { Text("GET \(name)"); GemAmount(value: p, size: 26) }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GemButtonStyle(style: .violet, size: .large))
                case .daily(let d):
                    Button {} label: { Text("DAILY REWARD, DAY \(d)").frame(maxWidth: .infinity) }
                        .buttonStyle(GemButtonStyle(style: .glass, size: .large)).disabled(true)
                case .starterPack:
                    Button { MenuPost.button(); router.go(.shop) } label: { Text("IN THE STARTER PACK").frame(maxWidth: .infinity) }
                        .buttonStyle(GemButtonStyle(style: .blue, size: .large))
                case .default:
                    EmptyView()
                }
            }
        }
        .accessibilityIdentifier("wardrobe.action")
    }
}

// MARK: - 21 Summit Club paywall

struct PaywallView: View {
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    @ObservedObject private var shop = PurchaseService.shared
    @ObservedObject private var net = NetworkMonitor.shared
    @State private var yearly = true
    @State private var trialEligible = true
    @State private var busy = false
    @Environment(\.openURL) private var openURL
    var body: some View {
        GeometryReader { g in
            let compact = g.size.height < SSMetrics.compactHeight
            ZStack(alignment: .topTrailing) {
                AuroraBackdrop(quietFrom: 0.22)
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 12) {
                        Image("rider.pip").resizable().scaledToFit()
                            .frame(height: compact ? 120 : min(190, g.size.height * 0.22))
                            .mask(LinearGradient(stops: [.init(color: .black, location: 0.65), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                            .padding(.bottom, -12)
                            .accessibilityHidden(true)
                        HStack(spacing: 14) {
                            Image("icon.crown").resizable().scaledToFit().frame(width: 42, height: 42)
                            Text("Summit Club").font(SSFont.display(40)).foregroundStyle(.white).titleShadow().lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
                            perk("icon.ad", "No ads between runs")
                            perk("icon.freebox", "DOUBLE IT, extra free boxes and other bonuses without videos")
                            perk("icon.gem", "50 gems every week")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Spacer(minLength: 4)
                        plan(true, "Yearly", detail: yearlyDetail,
                             price: price(Products.clubYearly), per: "a year", badge: saving.map { "SAVE \($0)%" })
                        plan(false, "Monthly", detail: "No trial", price: price(Products.clubMonthly), per: "a month", badge: nil)
                        Button { subscribe() } label: { Text(yearly && trial != nil ? "START FREE TRIAL" : "SUBSCRIBE").frame(maxWidth: .infinity) }
                            .buttonStyle(GemButtonStyle(style: .primary, size: .large))
                            .accessibilityIdentifier("paywall.subscribe")
                            .disabled(busy)
                        Text(terms).font(SSFont.body(13, relativeTo: .footnote)).foregroundStyle(SSColor.textSecondary).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 20) {
                            Button("Restore") { MenuPost.button(); Task { _ = await shop.restore() } }
                            Button("Terms of Use") { MenuPost.button(); openURL(LegalLinks.terms) }
                            Button("Privacy Policy") { MenuPost.button(); openURL(LegalLinks.privacy) }
                        }
                        .font(SSFont.body(14, weight: .black)).underline().foregroundStyle(.white)
                        .frame(minHeight: 44)
                    }
                    .padding(.horizontal, SSMetrics.screenMargin).padding(.bottom, 4)
                    .frame(minHeight: g.size.height)
                }
                GlassIconButton(asset: "icon.close", label: A11y.close) { MenuPost.button(.back); router.dismiss() }
                    .padding(.trailing, SSMetrics.screenMargin).padding(.top, 6)
            }
        }
        .background(SSColor.ink.ignoresSafeArea())
        .postsCard()
        .task(id: net.online) { if net.online, shop.products.isEmpty { await shop.load() } }
        .task(id: shop.products[Products.clubYearly]?.id) {
            if let s = shop.products[Products.clubYearly]?.subscription { trialEligible = await s.isEligibleForIntroOffer }
        }
    }

    private func price(_ id: String) -> String? { shop.products[id]?.displayPrice }

    /// The yearly price spread over 12 months: shown small, next to the billed price.
    private var perMonth: String? {
        guard let p = shop.products[Products.clubYearly] else { return nil }
        return (p.price / 12).formatted(p.priceFormatStyle)
    }

    /// "3 days free · works out at $1.92 a month"
    private var yearlyDetail: String {
        [trial.map { "\($0) free" }, perMonth.map { "works out at \($0) a month" }].compactMap { $0 }.joined(separator: " · ")
    }

    /// Yearly against 12 monthly payments, from the StoreKit prices (one storefront, one currency).
    private var saving: Int? {
        guard let y = shop.products[Products.clubYearly]?.price, let m = shop.products[Products.clubMonthly]?.price, m > 0 else { return nil }
        let pct = NSDecimalNumber(decimal: (1 - y / (m * 12)) * 100).doubleValue.rounded()
        return pct >= 1 ? Int(pct) : nil
    }

    /// The yearly free trial as StoreKit offers it to this account ("3 days"), nil if there is none.
    private var trial: String? {
        guard trialEligible, let o = shop.products[Products.clubYearly]?.subscription?.introductoryOffer, o.paymentMode == .freeTrial else { return nil }
        let n = o.period.value
        let unit = switch o.period.unit { case .day: "day"; case .week: "week"; case .month: "month"; case .year: "year"; @unknown default: "day" }
        return "\(n) \(unit)\(n == 1 ? "" : "s")"
    }

    private var terms: String {
        let renew = "Renews automatically unless cancelled at least 24 hours before the period ends."
        if !yearly { return "\(price(Products.clubMonthly) ?? "The monthly price") per month. \(renew)" }
        let year = "\(price(Products.clubYearly) ?? "the yearly price") per year"
        return trial.map { "Free for \($0), then \(year). \(renew)" } ?? "\(year.prefix(1).uppercased() + year.dropFirst()). \(renew)"
    }

    private func perk(_ icon: String, _ t: String) -> some View {
        HStack(spacing: 16) {
            Image(icon).resizable().scaledToFit().frame(width: 28, height: 28)
            Text(t).font(SSFont.body(17, weight: .black)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The billed price is the largest number on each plan; the monthly equivalent stays in the small line.
    private func plan(_ isYearly: Bool, _ title: String, detail: String, price: String?, per: String, badge: String?) -> some View {
        let sel = yearly == isYearly
        return Button { MenuPost.button(); yearly = isYearly } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(SSFont.display(22))
                    if !detail.isEmpty { Text(detail).font(SSFont.body(13, relativeTo: .footnote)).foregroundStyle(SSColor.textSecondary).lineLimit(2).minimumScaleFactor(0.85) }
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(price ?? "—").font(SSFont.display(isYearly ? 30 : 22)).lineLimit(1).minimumScaleFactor(0.6)
                    Text(per).font(SSFont.body(14, weight: .black)).foregroundStyle(SSColor.textSecondary)
                }
            }
            .foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 22)
                .fill(sel ? AnyShapeStyle(LinearGradient(colors: [Color(hex: 0x1E4384), SSColor.navy], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(SSColor.ink.opacity(0.85)))
                .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(sel ? SSColor.gold : .white.opacity(0.22), lineWidth: sel ? 3 : 1.2)))
            .overlay(alignment: .topTrailing) {
                if let badge { Text(badge).font(SSFont.body(14, weight: .black)).foregroundStyle(SSColor.ink).padding(.horizontal, 12).padding(.vertical, 4).background(Capsule().fill(SSColor.gold)).offset(x: -14, y: -14) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(sel ? .isSelected : [])
    }

    private func subscribe() {
        MenuPost.button()
        guard !busy else { return }
        guard net.online else { router.show(.offline("Summit Club")); return }
        let id = yearly ? Products.clubYearly : Products.clubMonthly
        guard shop.products[id] != nil else {
            router.show(.error(ErrorInfo(title: "Shop not ready", message: "The App Store hasn't answered yet. Try again in a moment. You were not charged.", retryTitle: "Close", actionTitle: "OK")))
            return
        }
        busy = true
        Task {
            let r = await shop.buy(id)
            busy = false
            switch r {
            case .success:
                GameEvents.shared.post(.purchase)
                router.show(.purchaseSuccess(id))
            case .failed(let m): router.show(.error(.purchaseFailed(m)))
            case .pending: router.show(.error(.purchasePending))
            case .cancelled: break
            }
        }
    }
}

extension ErrorInfo {
    static func purchaseFailed(_ message: String) -> ErrorInfo {
        ErrorInfo(title: "Purchase didn't go through", message: message, retryTitle: "Close", actionTitle: "OK")
    }
    /// Ask to Buy, or the bank wants another step: the items arrive through `Transaction.updates`.
    static let purchasePending = ErrorInfo(title: "Waiting for approval", message: "Your items arrive by themselves once the purchase is approved.", retryTitle: "Close", actionTitle: "OK")
}

/// The aurora art (1179 × 2556) ends in a hard edge at half its height. Its last 80 pt fade into the background colour, and
/// from `quietFrom` (share of the screen height) down it drops to 35 % so the text in front stays readable.
struct AuroraBackdrop: View {
    var quietFrom: Double? = nil
    var body: some View {
        GeometryReader { g in
            let h = max(1, g.size.height)
            let edge = min(1, max(g.size.width * 2556 / 1179, h) / 2 / h)
            let fade = edge - 80 / h
            let quiet: [Gradient.Stop] = quietFrom.map { from in
                [.init(color: .black, location: from), .init(color: .black.opacity(0.35), location: min(fade, from + 0.08))]
            } ?? []
            let end: [Gradient.Stop] = [.init(color: .black.opacity(quietFrom == nil ? 1 : 0.35), location: fade),
                                        .init(color: .black.opacity(0), location: edge)]
            SceneBackground(name: "bg.aurora")
                .mask(LinearGradient(stops: quiet + end, startPoint: .top, endPoint: .bottom))
        }
        .background(SSColor.ink)
        .ignoresSafeArea()
        .accessibilityHidden(true)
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
                AuroraBackdrop()
                Sunburst().frame(width: g.size.width * 1.6, height: g.size.width * 1.6).position(x: g.size.width / 2, y: g.size.height * 0.3)
                Confetti().ignoresSafeArea()
                VStack(spacing: 14) {
                    Ribbon(text: club ? "WELCOME TO THE CLUB!" : "THANK YOU!", style: .gold, size: 24).padding(.top, 50)
                    Image("pip.beanie").resizable().scaledToFit().frame(height: g.size.height * 0.2)
                    GlassPanel(radius: 22) {
                        VStack(spacing: 0) {
                            if club {
                                ResultRow(icon: "icon.crown", label: "Summit Club", text: "Active"); Hairline()
                                ResultRow(icon: "icon.gem", label: "Gems every week", text: "50"); Hairline()
                                ResultRow(icon: "icon.ad", label: "Ads between runs", text: "Off"); Hairline()
                                ResultRow(icon: "icon.freebox", label: "Bonuses", text: "No videos")
                            } else {
                                ResultRow(icon: "icon.check.mint", label: productTitle, text: "Added")
                            }
                        }.padding(14)
                    }
                    if club { Text("You can cancel any time in your Apple Account settings.").font(SSFont.body(14, relativeTo: .footnote)).foregroundStyle(.white).multilineTextAlignment(.center) }
                    Spacer()
                    Button { MenuPost.button(); router.dismiss() } label: { Text("LET'S RIDE").frame(maxWidth: .infinity) }
                        .buttonStyle(GemButtonStyle(style: .primary, size: .large))
                }
                .padding(.horizontal, SSMetrics.screenMargin).padding(.bottom, 16)
            }
        }
        .background(SSColor.ink.ignoresSafeArea())
        .postsCard()
    }
    private var productTitle: String {
        if productId == Products.starterPack { return "Starter Pack" }
        if productId == Products.noAds { return "No Ads" }
        if let p = Products.gemPacks.first(where: { $0.id == productId }) { return "\(p.gems.formatted()) gems" }
        return "Purchase"
    }
}
