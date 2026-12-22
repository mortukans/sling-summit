// Kit.swift
// Sling Summit — shared screen pieces on top of Theme / Components: scene
// backgrounds, headers, ribbons, sunburst, confetti, result rows, toggles.

import SwiftUI

extension View {
    /// The design's title shadow: 0 3pt 0 ink 55 % + 0 0 18pt ink 30 %.
    func titleShadow() -> some View {
        shadow(color: SSColor.ink.opacity(0.55), radius: 0, x: 0, y: 3)
            .shadow(color: SSColor.ink.opacity(0.3), radius: 9)
    }
    /// Screen size class for the iPhone SE rules (Theme.SSMetrics.compactHeight).
    func compact(_ h: CGFloat) -> Bool { h < SSMetrics.compactHeight }
}

/// Full-bleed scene image (designer art), optionally dimmed and blurred for menus.
struct SceneBackground: View {
    var name = "bg.home"
    var dim: Double = 0
    var blur: CGFloat = 0
    var alignment: Alignment = .top         // the edge that stays when a short screen crops the picture
    var body: some View {
        GeometryReader { g in
            Image(name).resizable().scaledToFill()
                .frame(width: g.size.width, height: g.size.height, alignment: alignment)
                .clipped()
                .blur(radius: blur)
                .overlay(SSColor.ink.opacity(dim))
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Square glass icon button (back, close, settings).
struct GlassIconButton: View {
    let asset: String
    let label: String
    var size: CGFloat = 48
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(asset).resizable().scaledToFit().frame(width: size * 0.5, height: size * 0.5)
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: 16).fill(SSColor.ink.opacity(0.86))
                    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.32), lineWidth: 1.5)))
                .shadow(color: SSColor.ink.opacity(0.3), radius: 8, y: 6)
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(label)
        .accessibilityIdentifier("btn.\(label.lowercased().replacingOccurrences(of: " ", with: "."))")
    }
}

struct PressScale: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduce
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduce ? SSMotion.tapScale : 1)
            .animation(configuration.isPressed ? SSMotion.tapDown : SSMotion.tapUp, value: configuration.isPressed)
    }
}

/// Back button + centred title + optional trailing view.
struct ScreenHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    var back: () -> Void
    @ViewBuilder var trailing: Trailing
    var body: some View {
        ZStack {
            VStack(spacing: 2) {
                Text(title).font(SSFont.title).foregroundStyle(.white).titleShadow()
                    .lineLimit(1).minimumScaleFactor(0.7)
                if let subtitle {
                    Text(subtitle).font(SSFont.caption).tracking(0.6).foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center).titleShadow()
                }
            }
            .padding(.horizontal, 60)
            HStack {
                GlassIconButton(asset: "icon.back", label: A11y.back, action: back)
                Spacer()
                trailing
            }
        }
        .padding(.horizontal, SSMetrics.screenMargin)
    }
}
extension ScreenHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, back: @escaping () -> Void) {
        self.init(title: title, subtitle: subtitle, back: back) { EmptyView() }
    }
}

/// Gold or blue banner label sitting on top of a card ("LEVEL COMPLETE!", "SO CLOSE!").
struct Ribbon: View {
    let text: String
    var style: GemStyle = .gold
    var size: CGFloat = 24
    var icon: String? = nil
    var body: some View {
        HStack(spacing: size * 0.4) {
            if let icon { Image(icon).resizable().scaledToFit().frame(width: size * 1.4, height: size * 1.4).accessibilityHidden(true) }
            Text(text).font(SSFont.display(size)).foregroundStyle(style.text)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
            .padding(.horizontal, 22).padding(.vertical, 8)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 16).fill(style.edge).offset(y: 5)
                    RoundedRectangle(cornerRadius: 16).fill(style.gradient)
                    RoundedRectangle(cornerRadius: 12).fill(LinearGradient(colors: [.white.opacity(0.4), .clear], startPoint: .top, endPoint: .center)).padding(4)
                }
            )
            .shadow(color: SSColor.ink.opacity(0.35), radius: 8, y: 6)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Slowly turning gold rays behind rewards (static with Reduce Motion).
struct Sunburst: View {
    var color: Color = SSColor.gold
    var rays = 16
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduce)) { t in
            let angle = reduce ? 0 : t.date.timeIntervalSinceReferenceDate * SSMotion.sunburstDegreesPerSecond
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let r = max(size.width, size.height)
                for i in 0..<rays {
                    let a0 = (Double(i) / Double(rays)) * 2 * .pi + angle * .pi / 180
                    let a1 = a0 + .pi / Double(rays)
                    var p = Path(); p.move(to: c)
                    p.addLine(to: CGPoint(x: c.x + cos(a0) * r, y: c.y + sin(a0) * r))
                    p.addLine(to: CGPoint(x: c.x + cos(a1) * r, y: c.y + sin(a1) * r))
                    p.closeSubpath()
                    ctx.fill(p, with: .radialGradient(Gradient(colors: [color.opacity(0.42), color.opacity(0)]), center: c, startRadius: 0, endRadius: r * 0.6))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Falling confetti in the six brand colours (static with Reduce Motion).
struct Confetti: View {
    var count = 46
    @Environment(\.accessibilityReduceMotion) private var reduce
    private let colors: [Color] = [SSColor.ember, SSColor.gold, SSColor.mint, SSColor.glacier, SSColor.gem, SSColor.alert]
    @State private var start = Date.now
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduce)) { t in
            Canvas { ctx, size in
                let time = reduce ? 1.2 : t.date.timeIntervalSince(start)
                for i in 0..<count {
                    let seed = Double(i * 9301 + 49297).truncatingRemainder(dividingBy: 233280) / 233280
                    let x = (seed * 1.7 + Double(i) * 0.137).truncatingRemainder(dividingBy: 1) * size.width
                    let speed = 70 + seed * 90
                    let y = (Double(i) * 37).truncatingRemainder(dividingBy: size.height * 0.6) - 80 + time * speed
                    let yy = y.truncatingRemainder(dividingBy: size.height + 80) - 40
                    let rot = Angle.degrees(time * (90 + seed * 200) + Double(i) * 40)
                    var r = ctx
                    r.translateBy(x: x + sin(time * 2 + Double(i)) * 12, y: yy)
                    r.rotate(by: rot)
                    r.fill(Path(roundedRect: CGRect(x: -4, y: -7, width: 8, height: 14), cornerRadius: 2), with: .color(colors[i % colors.count]))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Icon · label · value row used on result cards.
struct ResultRow<Value: View>: View {
    let icon: String
    let label: String
    @ViewBuilder var value: Value
    var body: some View {
        HStack(spacing: 10) {
            Image(icon).resizable().scaledToFit().frame(width: 22, height: 22)
            Text(label).font(SSFont.body(15, weight: .black)).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 6)
            value.font(SSFont.display(19)).foregroundStyle(.white).monospacedDigit()
        }
        .padding(.vertical, 7)
        .accessibilityElement(children: .combine)
    }
}
extension ResultRow where Value == Text {
    init(icon: String, label: String, text: String) { self.init(icon: icon, label: label) { Text(text) } }
}

struct Hairline: View { var body: some View { Rectangle().fill(.white.opacity(0.12)).frame(height: 1) } }

/// Gold "total" box (You earned / Total).
struct TotalBox: View {
    let label: String
    let value: Int
    var body: some View {
        HStack {
            Text(label).font(SSFont.body(16, weight: .black))
            Spacer()
            Image("icon.coin").resizable().frame(width: 26, height: 26)
            Text(value.formatted()).font(SSFont.display(26)).monospacedDigit().contentTransition(.numericText())
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.08))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(SSColor.gold.opacity(0.35), lineWidth: 1.2)))
        .accessibilityElement(children: .combine)
    }
}

/// Mint/ember progress bar with an optional "old best" tick.
struct ProgressBarView: View {
    var value: Double
    var mark: Double? = nil
    var color: Color = SSColor.mint
    var height: CGFloat = 12
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(SSColor.ink.opacity(0.75))
                Capsule().fill(LinearGradient(colors: [color.opacity(0.85), color], startPoint: .top, endPoint: .bottom))
                    .frame(width: max(height, g.size.width * min(1, max(0, value))))
                if let mark {
                    Rectangle().fill(SSColor.gold).frame(width: 3, height: height + 8)
                        .offset(x: g.size.width * min(1, max(0, mark)) - 1.5)
                }
            }
        }
        .frame(height: height)
        .accessibilityElement().accessibilityValue("\(Int(value * 100)) percent")
    }
}

/// Toggle row on navy glass (Settings, Pause).
struct ToggleRow: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool
    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 12) {
                Image(icon).resizable().scaledToFit().frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(SSFont.body(16, weight: .black))
                    if let subtitle { Text(subtitle).font(SSFont.body(12, relativeTo: .caption)).foregroundStyle(SSColor.textSecondary) }
                }
            }
        }
        .tint(SSColor.mint)
        .foregroundStyle(.white)
        .padding(.vertical, 6)
    }
}

/// Chevron row on navy glass (Settings links).
struct LinkRow: View {
    let icon: String
    let title: String
    var value: String? = nil
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(icon).resizable().scaledToFit().frame(width: 22, height: 22)
                Text(title).font(SSFont.body(16, weight: .black))
                Spacer()
                if let value { Text(value).font(SSFont.body(15, weight: .heavy)) }
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .heavy)).foregroundStyle(.white.opacity(0.6))
            }
            .foregroundStyle(.white)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Coin amount label used inside buttons.
struct CoinAmount: View {
    let value: Int
    var size: CGFloat = 22
    var body: some View {
        HStack(spacing: 6) {
            Image("icon.coin").resizable().frame(width: size, height: size)
            Text(value.formatted()).monospacedDigit()
        }
    }
}

struct GemAmount: View {
    let value: Int
    var size: CGFloat = 20
    var body: some View {
        HStack(spacing: 6) {
            Image("icon.gem").resizable().frame(width: size, height: size)
            Text(value.formatted()).monospacedDigit()
        }
    }
}

/// Section label ("GEMS", "BOOSTERS", "GAME").
struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased()).font(SSFont.caption).tracking(1.2).foregroundStyle(.white.opacity(0.85))
            .frame(maxWidth: .infinity, alignment: .leading).titleShadow()
            .accessibilityAddTraits(.isHeader)
    }
}
