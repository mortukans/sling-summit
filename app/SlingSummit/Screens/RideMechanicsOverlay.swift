// RideMechanicsOverlay.swift
// Sling Summit — ride hints for the build 12 map mechanics: "Let go!" on Timber's Great Wheel (green between
// 45° and 60°, perfect at 52°) and "TRAIN! GO RIGHT / GO LEFT" before an oncoming train meets Pip on Express.
// Reads the sim directly on a 30 Hz timeline, so the HUD's published values stay untouched.

import SwiftUI

struct RideMechanicsOverlay: View {
    @ObservedObject var c: RideController      // re-evaluated on phase changes; the timeline does the rest

    var body: some View {
        if c.phase == .riding, let v2 = c.courseV2, !v2.wheels.isEmpty || v2.trainMeets != nil {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
                hint.frame(maxHeight: .infinity, alignment: .top).padding(.top, 140)
            }
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder private var hint: some View {
        if let sim = c.simV2 {
            if let ride = sim.wheel {
                WheelLetGoHint(angle: ride.a, perfect: ride.w.aBot)
            } else if let i = sim.trainWarningIndex {
                TrainWarning(trainOnLeft: sim.trains[i].x < 0)
            }
        }
    }
}

/// The wheel's lift as a quarter dial (from level to straight up): the dot is Pip, the green band is the best
/// moment to let go, the tick is the perfect angle.
private struct WheelLetGoHint: View {
    let angle: Double
    let perfect: Double
    private var green: Bool { TrackV2.wheelGreen.contains(angle) }
    private var tint: Color { green ? SSColor.mint : Color.white }
    /// The dial covers 0…90°.
    private static func lift(_ a: Double) -> Double { min(max(a, 0), Double.pi / 2) }
    private static func turn(_ a: Double) -> CGFloat {
        let t: Double = 0.5 + lift(a) / (2 * Double.pi)
        return CGFloat(t)
    }

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                QuarterArc(from: 0.5, to: 0.75).stroke(.white.opacity(0.3), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                QuarterArc(from: Self.turn(TrackV2.wheelGreen.lowerBound), to: Self.turn(TrackV2.wheelGreen.upperBound))
                    .stroke(SSColor.mint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                QuarterArc(from: Self.turn(perfect) - 0.002, to: Self.turn(perfect) + 0.002).stroke(.white, lineWidth: 14)
                GeometryReader { g in
                    let r: CGFloat = min(g.size.width, g.size.height) - 4
                    let a: CGFloat = CGFloat(Self.lift(angle))
                    Circle().fill(tint).overlay(Circle().strokeBorder(SSColor.ink, lineWidth: 2))
                        .frame(width: 18, height: 18)
                        .position(x: g.size.width - r * cos(a), y: g.size.height - r * sin(a))
                }
            }
            .frame(width: 58, height: 58)
            VStack(alignment: .leading, spacing: 0) {
                Text("Let go!").font(SSFont.display(34)).foregroundStyle(tint)
                Text("Lift your finger in the green").font(SSFont.body(13, weight: .heavy)).foregroundStyle(SSColor.ice)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 22).fill(SSColor.ink.opacity(0.82))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(green ? SSColor.mint : Color.white.opacity(0.35), lineWidth: green ? 3 : 1.5)))
        .scaleEffect(green ? 1.06 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: green)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(green ? "Let go now" : "On the wheel. Lift your finger to let go.")
        .accessibilityIdentifier("ride.wheelHint")
    }
}

/// An arc around the bottom-right corner of its frame, in `Circle().trim` turns (0.5 = left, 0.75 = top).
private struct QuarterArc: Shape {
    let from: CGFloat, to: CGFloat
    func path(in rect: CGRect) -> Path {
        let r = min(rect.width, rect.height) - 4
        var p = Path()
        p.addArc(center: CGPoint(x: rect.maxX, y: rect.maxY), radius: r,
                 startAngle: .degrees(Double(from) * 360), endAngle: .degrees(Double(to) * 360), clockwise: false)
        return p
    }
}

private struct TrainWarning: View {
    let trainOnLeft: Bool
    var body: some View {
        VStack(spacing: 4) {
            Text("TRAIN!").font(SSFont.display(46)).foregroundStyle(.white)
                .shadow(color: SSColor.ink, radius: 0, x: 0, y: 3)
            HStack(spacing: 8) {
                if !trainOnLeft { Image(systemName: "arrow.left").font(.system(size: 20, weight: .black)) }
                Text(trainOnLeft ? "GO RIGHT" : "GO LEFT").font(SSFont.body(18, weight: .black)).tracking(1)
                if trainOnLeft { Image(systemName: "arrow.right").font(.system(size: 20, weight: .black)) }
            }
            .foregroundStyle(SSColor.ink)
            .padding(.horizontal, 16).padding(.vertical, 6)
            .background(Capsule().fill(SSColor.gold))
        }
        .padding(.horizontal, 26).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 22).fill(SSColor.alert.opacity(0.92))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.8), lineWidth: 2.5)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(trainOnLeft ? "Train on the left. Go right." : "Train on the right. Go left.")
        .accessibilityIdentifier("ride.trainWarning")
    }
}
