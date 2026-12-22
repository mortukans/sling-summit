// ResultParts.swift
// Sling Summit — parts shared by the result cards (13, 13b, 14): DOUBLE IT, the counting coins, the "You earned" box.
// Owner: agent 3 (docs/OWNERS.md)

import SwiftUI

/// DOUBLE IT. The cards show it only while `c.offersDouble`: with no loaded video there is no button.
struct DoubleItButton: View {
    @ObservedObject var c: RideController
    var body: some View {
        let coins = c.summary.earned * 2
        Button {
            GameEvents.shared.post(.button(.normal))
            // the task belongs to the ride, not to the card: closing the card never loses the coins
            Task { await c.doubleIt() }
        } label: {
            HStack(spacing: 8) {
                if !c.club { Image("icon.ad").resizable().frame(width: 24, height: 24) }
                Text("DOUBLE IT")
                CoinAmount(value: coins, size: 22)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(GemButtonStyle(style: .gold, size: .medium))
        .disabled(c.summary.double != .open)
        .accessibilityLabel(c.club ? "Double it: \(coins) coins" : "Double it: \(coins) coins, watch a video")
    }
}

/// Counts the coins up on a result card and posts `countTick` / `countEnd`. Lives in the card, above ViewThatFits, so a
/// layout change never starts it again.
@MainActor
final class CoinCounter: ObservableObject {
    @Published private(set) var shown = 0

    func run(to value: Int) async {
        guard value != shown else { return }
        if UIAccessibility.isReduceMotionEnabled || LaunchConfig.shared.uiTest {
            shown = value
        } else {
            let from = shown
            let steps = min(14, abs(value - from))
            for i in 1...steps {
                do { try await Task.sleep(nanoseconds: 70_000_000) } catch { return }      // at most 15 ticks a second
                withAnimation(.linear(duration: 0.06)) { shown = from + (value - from) * i / steps }
                GameEvents.shared.post(.countTick)
            }
        }
        GameEvents.shared.post(.countEnd)
    }
}

/// "You earned 345" with the rows behind it. The rows add up to the ride's reward (RunSummary.setReward).
struct EarnedBox: View {
    let summary: RunSummary
    let shown: Int
    @Binding var details: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.double == .done ? "You earned ×2" : "You earned").font(SSFont.body(18, weight: .black, relativeTo: .headline))
                    Button {
                        GameEvents.shared.post(.button(.normal))
                        withAnimation(.easeOut(duration: 0.2)) { details.toggle() }
                    } label: {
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
                Text(shown.formatted()).font(SSFont.display(34)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
                    .accessibilityLabel("\(summary.total) coins")
            }
            if details {
                VStack(spacing: 0) {
                    Hairline().padding(.vertical, 6)
                    ResultRow(icon: "icon.coin", label: "Coins picked up · \(summary.coinsCollected.formatted())", text: summary.coinValue.formatted())
                    if summary.targetCoins > 0 {
                        ResultRow(icon: "icon.check.mint", label: "Landing targets", text: summary.targetValue.formatted())
                    }
                    ResultRow(icon: "icon.flag", label: "Distance · \(Int(summary.progress * 100))%", text: summary.progressValue.formatted())
                    if summary.incomeLevel > 1 {
                        ResultRow(icon: "icon.income", label: "Income · level \(summary.incomeLevel)", text: "+\(summary.incomeBonus.formatted())")
                    }
                    if summary.double == .done {
                        ResultRow(icon: "icon.ad", label: "Doubled", text: "+\(summary.earned.formatted())")
                    }
                }
                .transition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 18).fill(SSColor.ink.opacity(0.7))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.12), lineWidth: 1.2)))
    }
}
