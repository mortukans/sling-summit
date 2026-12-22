// SecondPushCard.swift
// Sling Summit — 12 Second Push. Not part of the new design: the ride no longer opens it, the code stays.
// Owner: agent 3 (docs/OWNERS.md)

import SwiftUI

struct SecondPushCard: View {
    @ObservedObject var c: RideController
    @State private var countdown = 5
    @State private var timer: Timer? = nil
    var body: some View {
        ZStack {
            SSColor.ink.opacity(0.45).ignoresSafeArea()
            GlassPanel(radius: 26) {
                VStack(spacing: 14) {
                    VStack(spacing: 2) {
                        Text("Out of steam!").font(SSFont.display(30))
                        Text("Only \(Int(max(0, c.course.length - c.sim.distance))) m to the finish.").font(SSFont.body(15, weight: .heavy))
                    }
                    ZStack {
                        Circle().stroke(SSColor.ink, lineWidth: 12)
                        Circle().trim(from: 0, to: c.sim.progress).stroke(SSColor.mint, style: StrokeStyle(lineWidth: 12, lineCap: .round)).rotationEffect(.degrees(-90))
                        VStack(spacing: 0) {
                            Text("\(Int(c.sim.progress * 100))%").font(SSFont.display(40))
                            Text("\(Int(c.sim.distance)) / \(Int(c.course.length)) m").font(SSFont.body(12, weight: .black)).foregroundStyle(SSColor.textSecondary)
                        }
                    }
                    .frame(width: 140, height: 140)
                    HStack(spacing: 12) {
                        Image("icon.rocket").resizable().frame(width: 26, height: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Second Push").font(SSFont.body(16, weight: .black))
                            Text("Get pushed at \(Int(Launch.speed(slingLevel: c.sim.sling, power: 1) * 3.6)) km/h from right here. Once per run.")
                                .font(SSFont.body(13, relativeTo: .footnote)).foregroundStyle(SSColor.textSecondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12).background(RoundedRectangle(cornerRadius: 16).fill(SSColor.glacier.opacity(0.15)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(SSColor.glacier.opacity(0.5), lineWidth: 1.2)))
                    Button { stop(); c.acceptSecondPush() } label: {
                        Label { Text("PUSH ME") } icon: { Image("icon.ad").resizable().frame(width: 22, height: 22) }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GemButtonStyle(style: .primary, size: .large)).accessibilityIdentifier("push.accept")
                    Button { stop(); c.declineSecondPush() } label: {
                        HStack(spacing: 8) {
                            ZStack { Circle().stroke(.white.opacity(0.3), lineWidth: 3); Circle().trim(from: 0, to: Double(countdown) / 5).stroke(.white, lineWidth: 3).rotationEffect(.degrees(-90)); Text("\(countdown)").font(SSFont.body(11, weight: .black)) }
                                .frame(width: 24, height: 24)
                            Text("No thanks").underline().font(SSFont.body(15, weight: .black))
                        }.foregroundStyle(.white).frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("push.decline")
                }
                .padding(18)
            }
            .padding(.horizontal, 24)
        }
        .onAppear {
            guard !LaunchConfig.shared.uiTest else { countdown = 4; return }
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                Task { @MainActor in
                    countdown -= 1
                    if countdown <= 0 { stop(); c.declineSecondPush() }
                }
            }
        }
        .onDisappear(perform: stop)
    }
    private func stop() { timer?.invalidate(); timer = nil }
}
