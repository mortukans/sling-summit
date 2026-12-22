// FreeBoxOpenView.swift
// Sling Summit — screen 30: the free box opens, one more box for a video, DONE.
// The coins of the first box are saved before this view appears (GameStore.takeFreeBox). `gift.again`: the app was closed
// here before; the box stands closed and only the extra one is offered. The save decides whether it is still there.
// Owner: agent 4 (docs/OWNERS.md)

import SwiftUI

struct FreeBoxOpenView: View {
    let gift: FreeBoxGift
    var done: () -> Void

    @EnvironmentObject var store: GameStore
    @Environment(\.accessibilityReduceMotion) private var reduce
    @StateObject private var stage = FreeBoxStage()
    @State private var second = false           // the extra box is open
    @State private var busy = false             // a video is running
    @State private var videoReady = false
    @State private var shown = false            // the amount
    @State private var counter: Int?            // the coin counter while coins fly to it

    var body: some View {
        GeometryReader { g in
            let compact = g.size.height < SSMetrics.compactHeight
            ZStack {
                Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
                SSColor.ink.opacity(0.35).ignoresSafeArea()
                Sunburst().offset(y: -g.size.height * 0.05).ignoresSafeArea()
                VStack(spacing: 0) {
                    Spacer(minLength: compact ? 4 : 44)
                    Ribbon(text: gift.again && !second ? "ONE MORE BOX?" : "FREE BOX!", size: compact ? 28 : gift.again && !second ? 32 : 36)
                    box.frame(height: g.size.height * (compact ? 0.36 : 0.42)).frame(maxWidth: .infinity)
                    amount(compact: compact)
                    Spacer(minLength: 8)
                    buttons(compact: compact)
                    Spacer(minLength: 8)
                }
                .padding(.horizontal, SSMetrics.screenMargin)
                if let counter, gift.map != nil {
                    CurrencyPill(kind: .coins, value: counter)
                        .padding(.leading, SSMetrics.screenMargin).padding(.top, 6)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .transition(.opacity)
                    CoinFlight(from: CGPoint(x: g.size.width / 2, y: g.size.height * 0.45), to: CGPoint(x: 34, y: 24))
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .contentShape(Rectangle())
        .accessibilityAddTraits(.isModal)
        .task { if !gift.again { await reveal(drop: false) } }
        .task {
            // no video loaded: the gold button is hidden, and it comes when one is ready
            while !Task.isCancelled {
                videoReady = AppParts.videos.isReady(.secondBox)
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .onDisappear { stage.stop() }
    }

    @ViewBuilder private var box: some View {
        if stage.ready {
            FreeBoxStageView(stage: stage).allowsHitTesting(false).accessibilityHidden(true)
        } else {
            Image(gift.again && !second ? "icon.freebox" : "icon.freebox.open").resizable().scaledToFit().accessibilityHidden(true)
        }
    }

    private func amount(compact: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(gift.map == nil ? "icon.magnet" : "icon.coin").resizable().scaledToFit()
                    .frame(width: compact ? 38 : 46, height: compact ? 38 : 46)
                BigGold(text: gift.map == nil ? "+1 Magnet" : "+\(gift.coins.formatted())", size: compact ? 44 : gift.map == nil ? 46 : 58)
            }
            Text(note).font(SSFont.body(16, weight: .black)).foregroundStyle(.white).titleShadow()
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
        }
        .scaleEffect(shown || reduce ? 1 : 0.6).opacity(shown ? 1 : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(gift.map == nil ? "One Magnet. \(note)" : "\(gift.coins) coins. \(note)")
        .accessibilityIdentifier("box.amount")
    }

    /// "As much as 3 rides", or where the coins went when this map needs none any more.
    private var note: String {
        guard let map = gift.map else { return "All your mountains are fully upgraded" }
        guard gift.elsewhere else { return "As much as \(FreeBox.rides) rides" }
        let name = Level.of(map: map)?.name ?? "your newest mountain"
        return gift.again ? "For \(name)" : "For \(name): this one is fully upgraded"
    }

    private func buttons(compact: Bool) -> some View {
        let size: GemButtonStyle.Size = compact ? .medium : .large
        return VStack(spacing: compact ? 12 : 16) {
            if !second && videoReady && store.extraBoxWaiting {
                Button(action: oneMore) {
                    HStack(spacing: 12) {
                        if !store.save.clubActive {
                            Image("icon.ad").renderingMode(.template).resizable().scaledToFit().frame(width: 26, height: 26)
                        }
                        Text("ONE MORE BOX")
                        if gift.map == nil { Image("icon.magnet").resizable().scaledToFit().frame(width: 22, height: 22) }
                        else { CoinAmount(value: gift.coins).font(SSFont.display(20)) }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(GemButtonStyle(style: .gold, size: size))
                .disabled(busy)
                .accessibilityLabel("One more box, watch a video")
                .accessibilityIdentifier("box.oneMore")
                .transition(.opacity)
            }
            Button {
                GameEvents.shared.post(.button(.normal))
                store.closeFreeBox()
                done()
            } label: { Text("DONE").frame(maxWidth: .infinity) }
                .buttonStyle(GemButtonStyle(style: .primary, size: size))
                .disabled(busy)
                .accessibilityIdentifier("box.done")
            TimelineView(.periodic(from: .now, by: 1)) { t in
                let left = FreeBox.remaining(store.freeBox, ridesEver: store.ridesEver, now: t.date) ?? 0
                HStack(spacing: 7) {
                    Image(systemName: "clock").font(.system(size: 13, weight: .black))
                    Text(left > 0 ? "Next free box in \(FreeBoxText.wait(left))" : "The next free box is ready")
                        .font(SSFont.body(14, weight: .black))
                }
                .foregroundStyle(SSColor.textSecondary)
            }
        }
    }

    /// The opening, then the amount, then the coins fly to the counter. Nothing here changes the save.
    private func reveal(drop: Bool) async {
        shown = false
        stage.play(drop: drop)
        let wait = FreeBoxStage.squashTime + FreeBoxStage.lidTime * 0.6 + (drop ? FreeBoxStage.dropTime : 0)
        if !reduce { try? await Task.sleep(for: .seconds(wait)) }
        withAnimation(reduce ? nil : .spring(response: 0.4, dampingFraction: 0.6)) { shown = true }
        guard let map = gift.map, !reduce else { return }
        let total = store.map(map).coins
        withAnimation(.easeOut(duration: 0.2)) { counter = max(0, total - gift.coins) }
        try? await Task.sleep(for: .seconds(0.7))
        withAnimation(.easeOut(duration: 0.4)) { counter = total }
        try? await Task.sleep(for: .seconds(1.1))
        withAnimation(.easeOut(duration: 0.3)) { counter = nil }
    }

    private func oneMore() {
        guard !busy else { return }
        busy = true
        Task {
            let watched = await AppParts.videos.play(.secondBox)
            busy = false
            guard watched, store.takeExtraBox() else { return }       // closed early: no coins, the button stays
            withAnimation(.easeOut(duration: 0.2)) { second = true }
            GameEvents.shared.post(.boxSecond(coins: gift.coins))
            await reveal(drop: !gift.again)                               // the closed box is standing there already
        }
    }
}

/// Gold number with a dark rim.
private struct BigGold: View {
    let text: String
    let size: CGFloat
    var body: some View {
        Text(text).font(SSFont.display(size)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            .foregroundStyle(LinearGradient(colors: [Color(hex: 0xFFE58A), SSColor.gold, SSColor.goldDeep], startPoint: .top, endPoint: .bottom))
            .shadow(color: SSColor.ink, radius: 0, x: 2, y: 0).shadow(color: SSColor.ink, radius: 0, x: -2, y: 0)
            .shadow(color: SSColor.ink, radius: 0, x: 0, y: -1).shadow(color: SSColor.ink, radius: 0, x: 0, y: 4)
    }
}

/// Coins out of the box to the coin counter.
private struct CoinFlight: View {
    let from: CGPoint
    let to: CGPoint
    @State private var go = false
    var body: some View {
        ZStack {
            ForEach(0..<SSMotion.maxFlyingCoins, id: \.self) { i in
                let delay = Double(i) * SSMotion.coinStagger
                let angle = Double(i) * 2.4                     // spread around the box
                let start = CGPoint(x: from.x + CGFloat(cos(angle)) * 60, y: from.y + CGFloat(sin(angle)) * 26)
                Image("icon.coin").resizable().frame(width: 26, height: 26)
                    .opacity(go ? 0 : 1)
                    .animation(.linear(duration: 0.1).delay(delay + 0.52), value: go)
                    .position(go ? to : start)
                    .animation(SSMotion.coinFly.delay(delay), value: go)
            }
        }
        .onAppear { go = true }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
