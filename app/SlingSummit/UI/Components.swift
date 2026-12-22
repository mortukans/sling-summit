// Components.swift
// Sling Summit — reusable SwiftUI components matching design/html/style.css.
// Written without compiling. Icons are SF Symbols placeholders until the icon
// set in assets-needed.md arrives; keep the accessibility labels.

import SwiftUI

// MARK: - Gem button

struct GemButtonStyle: ButtonStyle {
    enum Size { case large, medium, small }
    var style: GemStyle = .primary
    var size: Size = .large
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let m = switch size { case .large: SSMetrics.buttonL; case .medium: SSMetrics.buttonM; case .small: SSMetrics.buttonS }
        let pressed = configuration.isPressed
        return configuration.label
            .font(size == .large ? SSFont.button : size == .medium ? SSFont.buttonM : SSFont.display(16))
            .foregroundStyle(style.text)
            .lineLimit(1)
            .minimumScaleFactor(0.8)                              // never truncate; shrink up to 20 %
            .padding(.horizontal, size == .small ? 14 : 20)
            .frame(minHeight: max(m.height, SSMetrics.touchMin))
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: m.radius).fill(style.edge).offset(y: pressed ? 2 : m.edge)
                    RoundedRectangle(cornerRadius: m.radius).fill(style.gradient)
                    RoundedRectangle(cornerRadius: m.radius - 4)        // gloss
                        .fill(LinearGradient(colors: [.white.opacity(0.38), .white.opacity(0)], startPoint: .top, endPoint: .center))
                        .padding(.horizontal, 10).padding(.top, 4).padding(.bottom, m.height * 0.55)
                    RoundedRectangle(cornerRadius: m.radius).strokeBorder(.white.opacity(0.55), lineWidth: 0)
                }
            )
            .shadow(color: SSColor.ink.opacity(0.3), radius: 9, y: 8)
            .scaleEffect(pressed && !reduceMotion ? SSMotion.tapScale : 1)
            .offset(y: pressed ? m.edge - 2 : 0)
            .animation(pressed ? SSMotion.tapDown : SSMotion.tapUp, value: pressed)
            .sensoryFeedback(.impact(weight: .light), trigger: pressed)
    }
}

// MARK: - Glass panel

struct GlassPanel<Content: View>: View {
    var radius: CGFloat = SSMetrics.radiusL
    @ViewBuilder var content: Content
    var body: some View {
        content
            .background(
                RoundedRectangle(cornerRadius: radius)
                    .fill(LinearGradient(colors: [Color(hex: 0x16346E, opacity: 0.82), SSColor.ink.opacity(0.86)], startPoint: .top, endPoint: .bottom))
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius))
                    .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(.white.opacity(0.35), lineWidth: 1.5))
            )
            .shadow(color: SSColor.ink.opacity(0.35), radius: 12, y: 10)
            .foregroundStyle(.white)
    }
}

// MARK: - Currency pill

struct CurrencyPill: View {
    /// 999 999 stays exact; from a million on it reads 1.04M (the pill never truncates).
    static func short(_ v: Int) -> String {
        if v >= 1_000_000 { return String(format: v >= 10_000_000 ? "%.1fM" : "%.2fM", Double(v) / 1_000_000) }
        return v.formatted()
    }
    enum Kind { case coins, gems }
    let kind: Kind
    let value: Int
    var onAdd: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 6) {
            Image(kind == .coins ? "icon.coin" : "icon.gem").resizable().frame(width: 26, height: 26)
            Text(Self.short(value)).font(SSFont.display(19)).monospacedDigit()
                .lineLimit(1).fixedSize()
                .contentTransition(.numericText())
            if let onAdd {
                Button(action: onAdd) {
                    Image(systemName: "plus").font(.system(size: 13, weight: .black))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(GemStyle.blue.gradient))
                }
                .frame(width: 44, height: 44).contentShape(Rectangle())   // touch target stays 44 pt
                .padding(.vertical, -4)
                .accessibilityLabel(kind == .coins ? "Get more coins" : "Get more gems")
            }
        }
        .padding(.leading, 4).padding(.trailing, onAdd == nil ? 10 : 0)
        .frame(height: 36)
        .background(Capsule().fill(SSColor.ink.opacity(0.86)).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(value) \(kind == .coins ? "coins" : "gems")")
    }
}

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

// MARK: - Stars

struct StarsView: View {
    let earned: Int
    var size: CGFloat = 28
    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { i in
                Image(i < earned ? "icon.star" : "icon.star.empty").resizable().frame(width: size, height: size)
            }
        }
        .accessibilityElement().accessibilityLabel("\(earned) of 3 stars")
    }
}

// MARK: - Icon button

struct IconButton: View {
    let asset: String
    let label: String          // VoiceOver label, also shown under the button on Home (hidden on compact screens)
    var badge: String? = nil
    var showLabel = false
    var action: () -> Void
    @Environment(\.verticalSizeClass) private var vClass

    var body: some View {
        Button(action: action) {
            Image(asset).resizable().frame(width: 28, height: 28)
                .frame(width: SSMetrics.iconButton, height: SSMetrics.iconButton)
                .background(RoundedRectangle(cornerRadius: 16).fill(SSColor.ink.opacity(0.86))
                    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.32), lineWidth: 1.5)))
                .overlay(alignment: .topTrailing) {
                    if let badge { Text(badge).font(SSFont.body(10, weight: .black)).padding(.horizontal, 4).frame(minWidth: 18, minHeight: 18)
                        .background(Capsule().fill(SSColor.alert).overlay(Capsule().strokeBorder(.white, lineWidth: 2))).offset(x: 4, y: -4) }
                }
        }
        .accessibilityLabel(badge == nil ? label : "\(label), \(badge!) new")
    }
}

// MARK: - VoiceOver labels for icon-only buttons (use these exact strings)

enum A11y {
    static let pause = "Pause"
    static let back = "Back"
    static let close = "Close"
    static let settings = "Settings"
    static let daily = "Daily rewards"
    static let wardrobe = "Wardrobe"
    static let shop = "Shop"
    static let club = "Summit Club"
    static let ranks = "Leaderboard"
    static let freeRocket = "Free rocket, watch a video"
    static let rocket = "Rocket booster"
    static let worldMap = "World map"
    static let home = "Home"
    static let share = "Share"
}
