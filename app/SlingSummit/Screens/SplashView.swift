// SplashView.swift
// Sling Summit — 01 Splash and the first-launch route.
// Owner: lead (docs/OWNERS.md)

import SwiftUI

// MARK: - 01 Splash

struct SplashView: View {
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    @State private var progress = 0.0
    var body: some View {
        GeometryReader { g in
            ZStack {
                SceneBackground(name: "bg.home")
                Image("logo").resizable().scaledToFit().frame(width: g.size.width * 0.72)
                    .position(x: g.size.width / 2, y: g.size.height * 0.27)
                    .accessibilityLabel("Sling Summit")
                Image(store.save.pipTubeAsset).resizable().scaledToFit().frame(width: g.size.width * 0.52)
                    .position(x: g.size.width / 2, y: g.size.height * 0.56)
                    .accessibilityHidden(true)
                VStack {
                    Spacer()
                    GlassPanel(radius: 24) {
                        VStack(spacing: 10) {
                            ProgressBarView(value: progress, color: SSColor.glacier, height: 14)
                            Text("LOADING THE MOUNTAIN…").font(SSFont.caption).tracking(1.2)
                        }.padding(18)
                    }
                    .frame(width: g.size.width * 0.56)
                    .padding(.bottom, 40)
                }
            }
        }
        .onAppear {
            let quick = LaunchConfig.shared.uiTest
            withAnimation(.easeInOut(duration: quick ? 0.3 : 1.2)) { progress = 1 }
            guard LaunchConfig.shared.screen == nil else { return }       // UI tests open their screen directly
            DispatchQueue.main.asyncAfter(deadline: .now() + (quick ? 0.4 : 1.5)) {
                guard router.route == .splash else { return }              // something else already navigated
                if !store.save.tutorialDone, let first = store.catalog.levels.first {
                    router.go(.ride(.level(first)))
                } else {
                    router.go(.home)
                    if store.dailyAvailable { router.show(.daily) }
                }
            }
        }
    }
}
