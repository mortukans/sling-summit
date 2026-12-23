// ResultsCard.swift
// Sling Summit — 13 Run results and 13b Wipeout: one card.
// Owner: agent 3 (docs/OWNERS.md)

import SwiftUI

struct ResultsCard: View {
    @ObservedObject var c: RideController
    var done: () -> Void
    var retry: () -> Void
    var upgrade: (Gear) -> Void
    @EnvironmentObject var store: GameStore
    @StateObject var counter = CoinCounter()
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
                        buttons.layoutPriority(1).fixedSize(horizontal: false, vertical: true)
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
        .task(id: s.total) { await counter.run(to: s.total) }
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
            EarnedBox(summary: s, shown: counter.shown, details: $details)
            if details {
                VStack(spacing: 0) {
                    ResultRow(icon: "icon.flake", label: "Golden flakes", text: "\(s.flakes) / \(c.flakeTotal)")
                    if s.flips > 0 { ResultRow(icon: "icon.flip", label: "Flips landed", text: "\(s.flips)") }
                }
                .padding(.horizontal, 16)
                .transition(.opacity)
            }
        }
    }

    /// One tip at most: the wipeout reason, else an upgrade the player can pay, else the level hint, else the next upgrade.
    @ViewBuilder private func tip(_ s: RunSummary) -> some View {
        if s.crashed {
            TipBox(icon: "icon.flip", text: s.wentOver ? "Too wide! Steer into the bend sooner, or \(riderName) flies off the track."
                   : "Almost! Let go a little earlier so \(riderName) lands upright.")
        } else if let hint = c.hint, !(c.suggestedUpgrade.map { store.canBuy($0, on: c.mapID) } ?? false) {
            TipBox(icon: "icon.info", text: hint)
        } else if let k = c.suggestedUpgrade {
            HStack(spacing: 10) {
                Image(k.icon).resizable().scaledToFit().frame(width: 34, height: 34)
                Text("Your glide ran out. One more **\(k.title)** level takes you further.")
                    .font(SSFont.body(13, relativeTo: .footnote)).foregroundStyle(.white)
                Spacer(minLength: 0)
                if let price = store.price(k, on: c.mapID) {
                    Button { GameEvents.shared.post(.button(.normal)); upgrade(k) } label: { CoinAmount(value: price, size: 18) }
                        .buttonStyle(GemButtonStyle(style: store.canBuy(k, on: c.mapID) ? .gold : .disabled, size: .small))
                        .accessibilityLabel("Upgrade \(k.title), \(price) coins")
                }
            }
            .padding(12).background(RoundedRectangle(cornerRadius: 16).fill(SSColor.mint.opacity(0.12)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(SSColor.mint.opacity(0.4), lineWidth: 1.2)))
        }
    }

    /// DOUBLE IT when it is available, then a small Home next to a wide TRY AGAIN.
    private var buttons: some View {
        VStack(spacing: 14) {
            if c.offersDouble {
                DoubleItButton(c: c).accessibilityIdentifier("results.double")
            }
            HStack(spacing: 12) {
                Button { GameEvents.shared.post(.button(.back)); done() } label: { Image("icon.home").resizable().scaledToFit().frame(width: 28, height: 28) }
                    .buttonStyle(GemButtonStyle(style: .glass, size: .large))
                    .accessibilityLabel(A11y.home).accessibilityIdentifier("results.continue")
                Button { GameEvents.shared.post(.button(.play)); retry() } label: {
                    HStack(spacing: 10) { Image("icon.restart").resizable().frame(width: 26, height: 26); Text("TRY AGAIN") }.frame(maxWidth: .infinity)
                }
                .buttonStyle(GemButtonStyle(style: .primary, size: .large)).accessibilityIdentifier("results.retry")
            }
        }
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
