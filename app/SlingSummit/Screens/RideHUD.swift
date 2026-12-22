// RideHUD.swift
// Sling Summit — 09 / 16 HUD parts: speed dial with the glide ring, rocket, progress rail, banners.
// Owner: agent 3 (docs/OWNERS.md)

import SwiftUI

/// Bottom-row sizes (09), shared with the touch layer so drags on the buttons never steer.
enum HUDSize {
    static let gauge: CGFloat = 76
    static let rocket: CGFloat = 70
    /// The glide ring: a thin line just outside the dial.
    static let glideLine: CGFloat = 4, glideGap: CGFloat = 4
    static func bottomPad(_ g: GeometryProxy) -> CGFloat { g.safeAreaInsets.bottom > 0 ? 10 : 16 }
}

/// Pause left, coin pill right, distance centred under them; a long distance slides left (then shrinks)
/// instead of running into the pill.
struct TopBarLayout: Layout {
    var gap: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let h = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: proposal.width ?? 402, height: h)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let l = subviews[0].sizeThatFits(.unspecified), r = subviews[2].sizeThatFits(.unspecified)
        let room = max(0, b.width - l.width - r.width - 2 * gap)
        let m = subviews[1].sizeThatFits(ProposedViewSize(width: room, height: nil))
        subviews[0].place(at: b.origin, proposal: .unspecified)
        subviews[2].place(at: CGPoint(x: b.maxX - r.width, y: b.minY + (l.height - r.height) / 2), proposal: .unspecified)
        let lo = b.minX + l.width + gap + m.width / 2, hi = b.maxX - r.width - gap - m.width / 2
        subviews[1].place(at: CGPoint(x: max(lo, min(hi, b.midX)), y: b.minY), anchor: .top,
                          proposal: ProposedViewSize(width: min(m.width, room), height: nil))
    }
}

/// The speed dial with the glide ring around it: ice blue, orange below 20 %. A refill flashes and shows a small "+".
struct SpeedGauge: View {
    let kmh: Double
    @ObservedObject var glide = GlideHUD.shared
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var flash = 0.0

    var body: some View {
        let tint = glide.low ? SSColor.ember : SSColor.ice
        ZStack {
            Circle().fill(SSColor.ink.opacity(0.86)).overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 1.5))
            Circle().trim(from: 0.1, to: 0.1 + 0.8 * min(1, kmh / 119))
                .stroke(LinearGradient(colors: [Color(hex: 0x8FE3FF), SSColor.glacier], startPoint: .top, endPoint: .bottom), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(90)).padding(7)
            VStack(spacing: -4) {
                Text("\(Int(kmh.rounded()))").font(SSFont.display(28)).monospacedDigit()
                Text("km/h").font(SSFont.body(11, weight: .black)).foregroundStyle(SSColor.textSecondary)
            }.foregroundStyle(.white)
        }
        .frame(width: HUDSize.gauge, height: HUDSize.gauge)
        .overlay {
            ZStack {
                Circle().stroke(SSColor.ink.opacity(0.5), lineWidth: HUDSize.glideLine)
                Circle().trim(from: 0, to: CGFloat(glide.glide))
                    .stroke(tint, style: StrokeStyle(lineWidth: HUDSize.glideLine, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.1), value: glide.glide)
                    .animation(.easeOut(duration: 0.3), value: glide.low)
                Circle().stroke(.white, lineWidth: HUDSize.glideLine + 2).opacity(flash)
                    .shadow(color: SSColor.ice, radius: 8)
            }
            .padding(-HUDSize.glideGap)
        }
        .overlay(alignment: .topTrailing) {
            Image(systemName: "plus").font(.system(size: 13, weight: .black)).foregroundStyle(SSColor.ink)
                .frame(width: 22, height: 22).background(Circle().fill(SSColor.ice))
                .offset(x: 6, y: reduce ? CGFloat(-6) : CGFloat(-2 - 8 * flash))
                .opacity(flash)
        }
        .onChange(of: glide.refills) { _, _ in
            withAnimation(.easeOut(duration: 0.1)) { flash = 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { withAnimation(.easeOut(duration: 0.55)) { flash = 0 } }
        }
        .accessibilityElement()
        .accessibilityLabel("Speed \(Int(kmh)) kilometres per hour")
        .accessibilityValue(glide.low ? "Glide is low" : "")
    }
}

struct RocketButton: View {
    let count: Int
    let enabled: Bool
    let active: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image("icon.rocket").resizable().scaledToFit().frame(width: 50, height: 50)      // the picture has a wide empty edge
                .frame(width: HUDSize.rocket, height: HUDSize.rocket)
                .background(RoundedRectangle(cornerRadius: 22).fill(active ? AnyShapeStyle(GemStyle.blue.gradient) : AnyShapeStyle(SSColor.ink.opacity(0.86)))
                    .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
                .overlay(alignment: .topTrailing) {
                    Text("\(count)").font(SSFont.body(12, weight: .black)).foregroundStyle(.white)
                        .frame(minWidth: 22, minHeight: 22).background(Circle().fill(SSColor.alert).overlay(Circle().strokeBorder(.white, lineWidth: 2)))
                        .offset(x: 6, y: -6)
                }
                .opacity(enabled || active ? 1 : 0.55)
        }
        .buttonStyle(PressScale())
        .disabled(!enabled)
        .accessibilityLabel(A11y.rocket)
        .accessibilityValue("\(count) left")
        .accessibilityIdentifier("hud.rocket")
    }
}

struct ProgressRail: View {
    let progress: Double
    let best: Double
    let checkpoints: [Double]
    var body: some View {
        GeometryReader { g in
            let h = g.size.height
            ZStack(alignment: .bottom) {
                Capsule().fill(SSColor.ink.opacity(0.55)).frame(width: 14)
                Capsule().fill(LinearGradient(colors: [SSColor.mint, Color(hex: 0x18C48F)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 14, height: max(14, h * progress))
                ForEach(checkpoints, id: \.self) { cp in
                    Capsule().fill(SSColor.mint).frame(width: 26, height: 4).offset(y: -h * cp)
                }
                if best > 0.01 {
                    HStack(spacing: 2) {
                        Text("BEST").font(SSFont.body(10, weight: .black)).foregroundStyle(SSColor.gold).fixedSize()
                        Capsule().fill(SSColor.gold).frame(width: 26, height: 4)
                    }.offset(x: -14, y: -h * min(1, best))
                }
                Image("pip.avatar").resizable().frame(width: 30, height: 30)
                    .overlay(Circle().strokeBorder(SSColor.mint, lineWidth: 2.5))
                    .offset(y: -h * progress + 15)
                Image("icon.flag").resizable().frame(width: 20, height: 20).offset(x: 2, y: -h - 6)
            }
            .frame(width: g.size.width, height: h)
        }
        .accessibilityElement().accessibilityLabel("Progress \(Int(progress * 100)) percent")
    }
}

/// Trick / flip / checkpoint banners. Sits in the top band under the distance, above the horizon,
/// so it never covers the track ahead or Pip.
struct RideBannerView: View {
    let banner: RideController.Banner
    var body: some View {
        let big = banner.style == .trick || banner.style == .perfect
        VStack(spacing: -6) {
            // Baloo's line box is tall: pull the lines and the chips together as in 10c
            VStack(spacing: big ? -34 : -12) {
                ForEach(Array(banner.title.split(separator: "\n").enumerated()), id: \.offset) { _, line in
                    Text(String(line)).font(SSFont.display(big ? 52 : 34)).lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            .foregroundStyle(LinearGradient(colors: [Color(hex: 0xFFE58A), SSColor.gold, SSColor.goldDeep], startPoint: .top, endPoint: .bottom))
            .shadow(color: SSColor.ink, radius: 0, x: 0, y: 4).shadow(color: SSColor.ink.opacity(0.5), radius: 6)
            .rotationEffect(.degrees(banner.style == .trick ? -3 : 0))
            if banner.coins != nil || banner.speedKmh != nil {
                HStack(spacing: 10) {
                    if let coins = banner.coins {
                        chip { Image("icon.coin").resizable().frame(width: 24, height: 24); Text("+\(coins.formatted())").foregroundStyle(.white) }
                    }
                    if let kmh = banner.speedKmh { chip { Text("+\(kmh) km/h").foregroundStyle(SSColor.ice) } }
                }
            } else if let s = banner.subtitle {
                Text(s).font(SSFont.body(15, weight: .black)).foregroundStyle(SSColor.ink)
                    .padding(.horizontal, 14).padding(.vertical, 5).background(Capsule().fill(SSColor.mint))
            }
        }
        .padding(.horizontal, 24)
        .frame(maxHeight: .infinity, alignment: .top).padding(.top, 130)
        .transition(.scale(scale: 0.6).combined(with: .opacity))
        .accessibilityElement(children: .combine)
    }

    private func chip<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 6) { content() }
            .font(SSFont.display(20)).monospacedDigit().lineLimit(1)
            .padding(.horizontal, 14).frame(height: 38)
            .background(Capsule().fill(SSColor.ink.opacity(0.86)).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
    }
}
