// UpgradeCard.swift
// Sling Summit — the upgrade cards on Home.
// Owner: agent 4 (docs/OWNERS.md)

import SwiftUI

// MARK: - Upgrade card

struct UpgradeCard: View {
    enum State { case canBuy, notEnough, max }
    let title: String          // "SLING"
    let iconName: String       // asset name
    let level: Int
    let stat: String           // "Launch 10.4"
    let cost: Int
    let state: State
    var action: () -> Void

    var body: some View {
        // "Launch 10.4" reads as two lines beside the icon
        let words = stat.split(separator: " ", maxSplits: 1).map(String.init)
        GlassPanel(radius: 20) {
            VStack(spacing: 4) {
                HStack {
                    Text(title).font(SSFont.display(17)).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 2)
                    Text("\(level)").font(SSFont.display(13)).foregroundStyle(SSColor.ink)
                        .padding(.horizontal, 6).frame(minWidth: 24, minHeight: 22).background(Capsule().fill(.white))
                }
                HStack(spacing: 6) {
                    Image(iconName).resizable().scaledToFit().frame(width: 32, height: 32)
                    VStack(alignment: .leading, spacing: -2) {
                        ForEach(words, id: \.self) { Text($0) }
                    }
                    .font(SSFont.body(13, weight: .black)).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                }
                Button(action: action) {
                    switch state {
                    case .max: Text("MAX")
                    default: Label { Text(cost.formatted()) } icon: { Image("icon.coin").resizable().frame(width: 20, height: 20) }
                    }
                }
                .buttonStyle(GemButtonStyle(style: state == .canBuy ? .gold : state == .max ? .mint : .disabled, size: .small))
                .disabled(state != .canBuy)
            }
            .padding(8)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title.capitalized) level \(level), \(stat)")
        .accessibilityHint(state == .canBuy ? "Upgrade for \(cost) coins" : state == .max ? "Maximum level" : "Not enough coins")
    }
}
