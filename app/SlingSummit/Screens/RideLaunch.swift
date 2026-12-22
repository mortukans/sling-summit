// RideLaunch.swift
// Sling Summit — 08 Launch with the pull tutorial (02) and the steering tutorial (03).
// Owner: agent 3 (docs/OWNERS.md)

import SwiftUI

struct LaunchOverlay: View {
    @ObservedObject var c: RideController
    let size: CGSize
    let tutorial: Bool
    var back: () -> Void

    var body: some View {
        ZStack {
            if c.pull > 4 || c.loaded {
                PowerArc(power: c.power, loaded: c.loaded)
                    .frame(width: size.width * 0.62, height: size.width * 0.62)
                    .position(x: size.width / 2, y: size.height * 0.66 - size.width * 0.05 + c.pull * 0.4)
                    .allowsHitTesting(false)
                Text("\(Int((c.power * 100).rounded()))%").font(SSFont.display(46)).foregroundStyle(.white)
                    .shadow(color: SSColor.ink, radius: 0, x: 0, y: 3).shadow(color: SSColor.ink, radius: 2)
                    .position(x: size.width / 2, y: size.height * 0.47 + c.pull * 0.4)
                    .accessibilityIdentifier("launch.power")
            }
            VStack {
                HStack(spacing: 10) {
                    GlassIconButton(asset: "icon.back", label: A11y.back, action: back)
                    Text(c.levelTitle).font(SSFont.display(17)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, 16).frame(height: 44)
                        .background(Capsule().fill(SSColor.ink.opacity(0.86)).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
                    if !tutorial {
                        Spacer(minLength: 0)
                        MapCoinsChip(map: c.mapID)
                    }
                }
                .padding(.horizontal, SSMetrics.screenMargin).padding(.top, 8)
                if tutorial {
                    GlassPanel(radius: 26) {
                        VStack(spacing: 6) {
                            Text("Drag down to pull").font(SSFont.display(30))
                            (Text("Let go in the ") + Text("green zone").foregroundColor(SSColor.mint) + Text(" for a Perfect start."))
                                .font(SSFont.body(17, weight: .heavy)).multilineTextAlignment(.center)
                        }.padding(.vertical, 18).padding(.horizontal, 16).frame(maxWidth: .infinity)
                    }
                    .padding(.horizontal, 24).padding(.top, 40)
                }
                Spacer()
                if tutorial && c.pull < 10 { HandHint(direction: .down).padding(.bottom, 60).allowsHitTesting(false) }
                else if !tutorial {
                    GlassPanel(radius: 22) {
                        VStack(spacing: 4) {
                            Text(c.loaded ? "LET GO!" : "PULL DOWN").font(SSFont.display(26)).foregroundStyle(c.loaded ? SSColor.mint : .white)
                            Text(c.loaded ? "RELEASE IN THE GREEN ZONE" : "DRAG ANYWHERE BELOW PIP").font(SSFont.caption).tracking(1)
                        }.padding(.vertical, 14).frame(maxWidth: .infinity)
                    }
                    .padding(.horizontal, 64).padding(.bottom, 28)
                    .allowsHitTesting(false)
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)       // fixed layout around the sling: larger text would cover Pip
    }
}

/// The coins of the map this ride is on.
private struct MapCoinsChip: View {
    let map: String
    @EnvironmentObject var store: GameStore
    var body: some View {
        let coins = store.map(map).coins
        HStack(spacing: 6) {
            Image("icon.coin").resizable().frame(width: 26, height: 26)
            Text(CurrencyPill.short(coins)).font(SSFont.display(19)).monospacedDigit().foregroundStyle(.white).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, 10).frame(height: 40)
        .background(Capsule().fill(SSColor.ink.opacity(0.86)).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
        .accessibilityElement(children: .ignore).accessibilityLabel("\(coins) coins")
    }
}

/// Power arc: blue fill to 80 %, swinging needle in the loaded band, mint Perfect zone at 92–100 %.
private struct PowerArc: View {
    let power: Double
    let loaded: Bool
    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            let r = s / 2 - 12
            let c = CGPoint(x: g.size.width / 2, y: g.size.height / 2)
            // arc from 180° (left) over the top to 360° (right)
            let pt: (Double) -> CGPoint = { f in CGPoint(x: c.x + cos(Double.pi + Double.pi * f) * r, y: c.y + sin(Double.pi + Double.pi * f) * r) }
            ZStack {
                Path { p in p.addArc(center: c, radius: r, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false) }
                    .stroke(SSColor.ink.opacity(0.55), style: StrokeStyle(lineWidth: 22, lineCap: .round))
                Path { p in p.addArc(center: c, radius: r, startAngle: .degrees(180), endAngle: .degrees(180 + 180 * min(power, 1)), clockwise: false) }
                    .stroke(LinearGradient(colors: [Color(hex: 0x8FE3FF), SSColor.glacier], startPoint: .leading, endPoint: .trailing), style: StrokeStyle(lineWidth: 12, lineCap: .round))
                Path { p in p.addArc(center: c, radius: r, startAngle: .degrees(180 + 180 * 0.80), endAngle: .degrees(180 + 180 * 0.92), clockwise: false) }
                    .stroke(SSColor.gold.opacity(0.85), style: StrokeStyle(lineWidth: 12))
                Path { p in p.addArc(center: c, radius: r, startAngle: .degrees(180 + 180 * 0.92), endAngle: .degrees(360), clockwise: false) }
                    .stroke(SSColor.mint, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                Circle().fill(.white).frame(width: 30, height: 30).overlay(Circle().strokeBorder(SSColor.ink, lineWidth: 4))
                    .position(pt(min(power, 1)))
                Text("PERFECT").font(SSFont.display(15)).foregroundStyle(SSColor.mint)
                    .shadow(color: SSColor.ink, radius: 0, x: 0, y: 2)
                    .position(x: pt(0.97).x + 6, y: pt(0.97).y + 34)
            }
        }
        .accessibilityElement().accessibilityLabel("Power \(Int(power * 100)) percent\(power >= Launch.perfectMin ? ", perfect zone" : "")")
    }
}

private struct HandHint: View {
    enum Direction { case down, sideways }
    var direction: Direction
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var t = false
    var body: some View {
        VStack(spacing: 6) {
            if direction == .down {
                Image(systemName: "hand.point.up.left.fill").font(.system(size: 54)).foregroundStyle(Color(hex: 0xFFE2C6))
                    .shadow(color: SSColor.ink, radius: 0, x: 2, y: 2)
                    .offset(y: t ? 40 : 0)
                Image(systemName: "chevron.down").font(.system(size: 38, weight: .heavy)).foregroundStyle(.white)
            } else {
                HStack(spacing: 30) {
                    Image(systemName: "arrow.left").font(.system(size: 26, weight: .heavy))
                    Image(systemName: "hand.point.up.left.fill").font(.system(size: 50)).foregroundStyle(Color(hex: 0xFFE2C6))
                        .offset(x: t ? 26 : -26)
                    Image(systemName: "arrow.right").font(.system(size: 26, weight: .heavy))
                }.foregroundStyle(.white)
            }
        }
        .onAppear { guard !reduce else { return }; withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) { t = true } }
        .accessibilityHidden(true)
    }
}

struct SteerTutorial: View {
    var body: some View {
        VStack {
            GlassPanel(radius: 22) {
                VStack(spacing: 4) {
                    Text("Hold and slide to steer").font(SSFont.display(24))
                    Text("Follow the coins. Let go to ride straight.").font(SSFont.body(15, weight: .heavy))
                }.padding(.vertical, 14).padding(.horizontal, 12).frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 30).padding(.top, 120)
            Spacer()
            HandHint(direction: .sideways).padding(.bottom, 120)
        }
    }
}
