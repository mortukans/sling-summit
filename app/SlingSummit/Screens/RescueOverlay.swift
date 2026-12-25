// RescueOverlay.swift
// Sling Summit — the question after a fall into a snow trap (levels 6–8): rescue for gems or a video. Sits above the
// ride screen's cards. Looks and counts down like the Second Push card.
// Owner: agent 10 (docs/OWNERS.md)

import SwiftUI

struct RescueOverlay: View {
    @ObservedObject var c: RideController
    var body: some View {
        if c.asksForRescue { RescueCard(c: c).transition(.scale(scale: 0.9).combined(with: .opacity)) }
    }
}

private struct RescueCard: View {
    @ObservedObject var c: RideController
    @State private var countdown = 5
    @State private var timer: Timer? = nil
    @State private var waiting = false
    var body: some View {
        ZStack {
            SSColor.ink.opacity(0.45).ignoresSafeArea()
            GlassPanel(radius: 26) {
                VStack(spacing: 14) {
                    VStack(spacing: 2) {
                        Text("Stuck in deep snow!").font(SSFont.display(30)).lineLimit(1).minimumScaleFactor(0.7)
                        Text("\(Int(max(0, c.course.length - c.sim.distance))) m to the finish.").font(SSFont.body(15, weight: .heavy))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Rescue").font(SSFont.body(16, weight: .black))
                        Text("A rope pulls you out and you ride on behind the trap. Once per run.")
                            .font(SSFont.body(13, relativeTo: .footnote)).foregroundStyle(SSColor.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12).background(RoundedRectangle(cornerRadius: 16).fill(SSColor.glacier.opacity(0.15)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(SSColor.glacier.opacity(0.5), lineWidth: 1.2)))
                    if c.canPayRescueWithVideo {
                        Button { stop(); waiting = true; c.rescueForVideo() } label: {
                            Label { Text("PULL ME OUT") } icon: { Image("icon.ad").resizable().frame(width: 22, height: 22) }.frame(maxWidth: .infinity)
                        }
                        .buttonStyle(GemButtonStyle(style: .primary, size: .large)).accessibilityIdentifier("rescue.video")
                    }
                    if c.canPayRescueWithGems {
                        Button { stop(); c.rescueForGems() } label: {
                            HStack(spacing: 14) { Text("PULL ME OUT"); GemAmount(value: RescueRules.gems, size: 22) }.frame(maxWidth: .infinity)
                        }
                        .buttonStyle(GemButtonStyle(style: .violet, size: .large)).accessibilityIdentifier("rescue.gems")
                    }
                    Button { stop(); c.declineRescue() } label: {
                        HStack(spacing: 8) {
                            ZStack { Circle().stroke(.white.opacity(0.3), lineWidth: 3); Circle().trim(from: 0, to: Double(countdown) / 5).stroke(.white, lineWidth: 3).rotationEffect(.degrees(-90)); Text("\(countdown)").font(SSFont.body(11, weight: .black)) }
                                .frame(width: 24, height: 24)
                            Text("No thanks").underline().font(SSFont.body(15, weight: .black))
                        }.foregroundStyle(.white).frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("rescue.decline")
                }
                .padding(18)
                .disabled(waiting)
            }
            .padding(.horizontal, 24)
        }
        .onAppear {
            guard !LaunchConfig.shared.uiTest || ProcessInfo.processInfo.arguments.contains("-countdown") else { countdown = 4; return }
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                Task { @MainActor in
                    guard timer != nil else { return }       // a button was tapped in the meantime
                    // a call or the Control Centre covers the question: wait for the player
                    guard UIApplication.shared.applicationState == .active else { return }
                    countdown -= 1
                    if countdown <= 0 { stop(); c.declineRescue() }
                }
            }
        }
        .onDisappear(perform: stop)
    }
    private func stop() { timer?.invalidate(); timer = nil }
}
