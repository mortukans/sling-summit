// FreeBoxSpot.swift
// Sling Summit — the free box on Home (screens 04 and 04b): the FREE! bubble or the countdown over the box on its
// pedestal, and the tap area around box, pedestal and bubble. The 3D box itself is in HomeDiorama.
// Owner: agent 4 (docs/OWNERS.md)

import SwiftUI

struct FreeBoxSpot: View {
    @ObservedObject var dio: HomeDiorama
    /// The whole screen (the 3D view fills it) and how far this view's top is below the screen's top.
    let screen: CGSize
    let topInset: CGFloat
    /// true: the box is ready, open it. false: still waiting (the box wiggles).
    var tap: (_ ready: Bool) -> Void

    @EnvironmentObject var store: GameStore
    @State private var now = Date.now
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    /// The box that already rang: one `boxReady` per box, also when Home is opened again.
    private static var announced: Int?

    var body: some View {
        let left = FreeBox.remaining(store.freeBox, ridesEver: store.ridesEver, now: now)
        let state: HomeDiorama.BoxState = left == nil ? .hidden : left == 0 ? .ready : .waiting
        let top = point(dio.boxTop), foot = point(dio.boxFoot)
        let height = max(184, foot.y - top.y + 72)
        ZStack {
            Color.clear.allowsHitTesting(false)
            if let left {
                Button { tap(state == .ready) } label: {
                    ZStack(alignment: .top) {
                        Color.clear
                        if !dio.hasBox {
                            Image("icon.freebox").resizable().scaledToFit().frame(width: 96, height: 96)
                                .padding(.top, 58)
                        }
                        if state == .ready {
                            Sparkles().padding(.top, 58)
                            FreeBubble(magnet: store.freeBoxPrize == .magnet).padding(.top, 6)
                        } else {
                            WaitPill(seconds: left).padding(.top, 20)
                        }
                    }
                    .frame(width: 124, height: height)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressScale())
                .accessibilityLabel(state == .ready ? "Free box, ready" : "Free box, ready in \(FreeBoxText.wait(left))")
                .accessibilityIdentifier("home.freeBox")
                .position(x: top.x, y: top.y - 58 + height / 2)
            }
        }
        .onReceive(tick) { now = $0 }
        .onChange(of: state, initial: true) { _, s in
            dio.setBox(s)
            guard s == .ready, Self.announced != store.freeBox.taken else { return }
            Self.announced = store.freeBox.taken
            GameEvents.shared.post(.boxReady)
        }
    }

    private func point(_ p: SIMD3<Float>) -> CGPoint {
        let q = dio.screenPoint(p, in: screen)
        return CGPoint(x: q.x, y: q.y - topInset)
    }
}

enum FreeBoxText {
    /// "15 minutes", "1 minute"; seconds only in the testers' 20-second mode.
    static func wait(_ seconds: TimeInterval) -> String {
        if FreeBox.interval < 60 { return "\(Int(seconds.rounded(.up))) seconds" }
        let m = max(1, Int((seconds / 60).rounded(.up)))
        return m == 1 ? "1 minute" : "\(m) minutes"
    }
    /// "12:34"
    static func clock(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Green speech bubble with a white rim: coin (or Magnet) and FREE!
private struct FreeBubble: View {
    let magnet: Bool
    var body: some View {
        HStack(spacing: 6) {
            Image(magnet ? "icon.magnet" : "icon.coin").resizable().scaledToFit().frame(width: 21, height: 21)
            Text("FREE!").font(SSFont.display(20)).foregroundStyle(SSColor.ink).fixedSize()
        }
        .padding(.horizontal, 11).frame(height: 36)
        .background(Capsule().fill(GemStyle.mint.gradient).overlay(Capsule().strokeBorder(.white, lineWidth: 2.5)))
        .background(alignment: .bottom) {
            BubbleTail().fill(.white).frame(width: 16, height: 9).offset(y: 7)
        }
        .shadow(color: SSColor.ink.opacity(0.45), radius: 0, y: 3)
    }
}

private struct BubbleTail: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// Dark pill with a clock and the time left.
private struct WaitPill: View {
    let seconds: TimeInterval
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "clock").font(.system(size: 14, weight: .black))
            Text(FreeBoxText.clock(seconds)).font(SSFont.display(17)).monospacedDigit().fixedSize()
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10).frame(height: 30)
        .background(Capsule().fill(SSColor.ink.opacity(0.86)).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
    }
}

/// Four small stars around the ready box (still with Reduce Motion).
private struct Sparkles: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var on = false
    private let stars: [(x: CGFloat, y: CGFloat, size: CGFloat, delay: Double)] = [(-40, 14, 17, 0), (46, 2, 19, 0.5), (48, 48, 13, 1.0), (-36, 66, 10, 0.8)]
    var body: some View {
        ZStack {
            ForEach(0..<stars.count, id: \.self) { i in
                let s = stars[i]
                Image(systemName: "sparkle").font(.system(size: s.size, weight: .bold))
                    .foregroundStyle(Color(hex: 0xFFF3C4))
                    .scaleEffect(on || reduce ? 1 : 0.3).opacity(on || reduce ? 1 : 0.1)
                    .animation(reduce ? nil : Animation.easeInOut(duration: 1.0).repeatForever(autoreverses: true).delay(s.delay), value: on)
                    .offset(x: s.x, y: s.y)
            }
        }
        .frame(width: 124, height: 40, alignment: .top)
        .onAppear { on = true }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
