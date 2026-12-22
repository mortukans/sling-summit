// UpgradeCard.swift
// Sling Summit — the upgrade cards on Home.
// Owner: agent 4 (docs/OWNERS.md)

import SwiftUI

// MARK: - Upgrade card

struct UpgradeCard: View {
    enum State { case canBuy, notEnough, max }
    let gear: Gear
    let map: String
    let level: Int
    let cost: Int              // 0 at the top level
    let state: State
    var action: () -> Void     // also called when there are not enough coins

    var body: some View {
        let lines = gear.cardLines(level: level)
        GlassPanel(radius: 20) {
            VStack(spacing: 4) {
                HStack(spacing: 2) {
                    Text(gear.title).font(SSFont.display(17)).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    Text("\(level)/\(Gear.topLevel)").font(SSFont.display(13)).foregroundStyle(SSColor.ink).lineLimit(1).fixedSize()
                        .padding(.horizontal, 7).frame(minHeight: 22).background(Capsule().fill(.white))
                }
                HStack(spacing: 6) {
                    GearIcon(gear: gear, map: map, level: level).frame(width: 36, height: 36)
                    VStack(alignment: .leading, spacing: -2) {
                        ForEach(lines, id: \.self) { Text($0) }
                    }
                    .font(SSFont.body(13, weight: .black)).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                }
                Button(action: action) {
                    switch state {
                    case .max: Text("MAX").frame(maxWidth: .infinity)
                    default: Label { Text(cost.formatted()) } icon: { Image("icon.coin").resizable().frame(width: 20, height: 20) }.frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(GemButtonStyle(style: state == .canBuy ? .gold : state == .max ? .mint : .disabled, size: .small))
                .disabled(state == .max)
            }
            .padding(8)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(gear.title) level \(level) of \(Gear.topLevel), \(lines.joined(separator: " "))")
        .accessibilityHint(hint)
    }

    private var hint: String {
        let look = gear.nextLookLevel(after: level).map { ". New look at level \($0)" } ?? ""
        switch state {
        case .canBuy: return "Upgrade for \(cost) coins" + look
        case .notEnough: return "Costs \(cost) coins. Not enough coins" + look
        case .max: return "Maximum level"
        }
    }
}
