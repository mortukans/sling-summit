// TestAdView.swift
// Sling Summit — stands in for a rewarded video in UI tests.
// Owner: agent 9 (docs/OWNERS.md)

import SwiftUI

// MARK: - Test break (stands in for a rewarded video until AdMob is added)

struct TestAdView: View {
    let placement: AdService.Placement
    @State private var left = 3
    @State private var timer: Timer? = nil
    var body: some View {
        ZStack {
            LinearGradient(colors: [SSColor.navy, SSColor.ink], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 16) {
                Text("TEST BREAK").font(SSFont.caption).tracking(2).foregroundStyle(SSColor.textSecondary)
                Image("pip.cheer").resizable().scaledToFit().frame(height: 180)
                Text("A video ad would play here").font(SSFont.title).foregroundStyle(.white).multilineTextAlignment(.center)
                Text("TestFlight build: no real ads yet. Your reward (\(placement.rawValue)) arrives when this ends.")
                    .font(SSFont.body(15, relativeTo: .body)).foregroundStyle(SSColor.textSecondary).multilineTextAlignment(.center).padding(.horizontal, 30)
                ZStack { Circle().stroke(.white.opacity(0.2), lineWidth: 6); Circle().trim(from: 0, to: Double(left) / 3).stroke(SSColor.mint, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90)); Text("\(left)").font(SSFont.display(26)).foregroundStyle(.white) }
                    .frame(width: 64, height: 64)
                Button("Skip (no reward)") { stop(); AdService.shared.finish(rewarded: false) }
                    .font(SSFont.body(14, weight: .black)).foregroundStyle(.white.opacity(0.7)).frame(minHeight: 44)
            }
        }
        .onAppear {
            let total = LaunchConfig.shared.uiTest ? 1 : 3
            left = total
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                Task { @MainActor in
                    left -= 1
                    if left <= 0 { stop(); AdService.shared.finish(rewarded: true) }
                }
            }
        }
        .onDisappear(perform: stop)
        .accessibilityIdentifier("testad")
    }
    private func stop() { timer?.invalidate(); timer = nil }
}
