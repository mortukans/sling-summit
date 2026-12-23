// RideFlipLayer.swift
// Sling Summit — 10 Flip: the landing ring around Pip and the first flips' hint.
// Owner: agent 3 (docs/OWNERS.md)

import SwiftUI

/// The flip feedback layer: the landing ring around Pip while he flips (10b) and, until 3 flips are
/// landed, the hint under him (10a) that turns into "Let go in the green" once he spins.
struct FlipLayer: View {
    @ObservedObject var ring: FlipRing
    let hint: Bool
    let size: CGSize
    let inset: EdgeInsets
    let floor: CGFloat          // top of the speed gauge / rocket row
    var body: some View {
        // the renderer projects in full-screen points; this layer sits inside the safe area
        let pip = ring.centre.map { CGPoint(x: $0.x - inset.leading, y: $0.y - inset.top) }
            ?? CGPoint(x: size.width / 2, y: size.height * CameraRig.pipScreenY)
        ZStack {
            if ring.shown {
                FlipLandingRing(degrees: ring.degrees).position(pip).transition(.opacity)
                if hint {
                    Text("Let go in the green").font(SSFont.display(19)).foregroundStyle(.white).lineLimit(1)
                        .padding(.horizontal, 20).frame(height: 42)
                        .background(Capsule().fill(SSColor.ink.opacity(0.86)).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
                        .position(x: size.width / 2, y: min(pip.y + 136, floor - 29))
                }
            } else if hint {
                FlipHint().padding(.horizontal, 22)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, size.height - floor + 8)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }
}

/// 10a: under Pip on long jumps, until the player has landed 3 flips.
private struct FlipHint: View {
    var body: some View {
        HStack(spacing: 6) {
            side("icon.flip.front", "Swipe up", "Front flip")
            Image("ui.flip.drag").resizable().scaledToFit().frame(height: 66)
            side("icon.flip.back", "Swipe down", "Backflip")
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .frame(maxWidth: 360)
        .background(RoundedRectangle(cornerRadius: 26).fill(SSColor.ink.opacity(0.82)).overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Swipe up and hold for a front flip, down for a backflip. Let go to straighten up.")
    }

    private func side(_ icon: String, _ title: String, _ sub: String) -> some View {
        HStack(spacing: 8) {
            Image(icon).resizable().scaledToFit().frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: -5) {
                Text(title).font(SSFont.display(21)).foregroundStyle(.white)
                Text(sub).font(SSFont.body(15, weight: .heavy)).foregroundStyle(SSColor.skyLight)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

/// 10b: 200 pt ring centred on Pip's body. Green arc = the ±flipLandDeg landing zone, white dot = his flip angle.
private struct FlipLandingRing: View {
    let degrees: Double
    var body: some View {
        let zone = TrackV2.flipLandDeg
        ZStack {
            Circle().stroke(SSColor.ink.opacity(0.42), lineWidth: 13)
            Circle().trim(from: 0, to: 2 * zone / 360).stroke(SSColor.mint, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                .rotationEffect(.degrees(-90 - zone))
            Circle().fill(.white).frame(width: 26, height: 26)
                .overlay(Circle().fill(abs(degrees) <= zone ? SSColor.mint : SSColor.ember).frame(width: 10, height: 10))
                .overlay(Circle().strokeBorder(SSColor.ink, lineWidth: 4))
                .offset(y: -100).rotationEffect(.degrees(degrees))
        }
        .frame(width: 200, height: 200)
        .accessibilityHidden(true)
    }
}
