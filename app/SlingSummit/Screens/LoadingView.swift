// LoadingView.swift
// Sling Summit — 27 Loading.
// Owner: agent 7 (docs/OWNERS.md)

import SwiftUI

// MARK: - 27 Loading

struct LoadingView: View {
    let mode: RideMode
    @EnvironmentObject var router: Router
    @State private var progress = 0.0
    var body: some View {
        GeometryReader { g in
            ZStack {
                SceneBackground(name: keyArt, alignment: .bottom)          // on an iPhone SE Pip's face moves up, clear of the title
                // a dark fade behind the text so it reads over bright snow
                LinearGradient(stops: [.init(color: SSColor.ink.opacity(0), location: 0.5),
                                       .init(color: SSColor.ink.opacity(0.78), location: 0.7),
                                       .init(color: SSColor.ink.opacity(0.96), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                VStack(spacing: 8) {
                    Image("logo").resizable().scaledToFit().frame(width: g.size.width * 0.36).padding(.top, g.size.height * 0.03)
                    Spacer()
                    Text(MapMenu().title(of: level.mapID)).font(SSFont.body(15, weight: .black)).tracking(1.2).foregroundStyle(SSColor.ice)
                    Text(title).font(SSFont.hero).foregroundStyle(.white).titleShadow().multilineTextAlignment(.center).lineLimit(1).minimumScaleFactor(0.5)
                    Text(subtitle).font(SSFont.body(17, weight: .heavy)).foregroundStyle(.white).multilineTextAlignment(.center)
                    HStack(spacing: 14) {
                        Image(tip.icon).resizable().scaledToFit().frame(width: 30, height: 30)
                        Text(tip.text).font(SSFont.body(15, weight: .heavy, relativeTo: .footnote)).foregroundStyle(.white)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 18).fill(SSColor.ink.opacity(0.85)).overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.12), lineWidth: 1)))
                    .padding(.top, 12)
                    ProgressBarView(value: progress, color: SSColor.glacier, height: 12).padding(.top, 14)
                        .accessibilityLabel("Loading")
                }
                .padding(.horizontal, 24).padding(.bottom, 30)
            }
        }
        .postsScreen("loading")
        .onAppear {
            GameSound.prepare(map: level.mapID)
            if let dir = CourseV2.maps.first(where: { $0.levelId == level.id })?.dir { RideAtmosphere.prepare(map: dir) }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9)) { progress = 1 }
            guard LaunchConfig.shared.screen != "27" else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + (LaunchConfig.shared.uiTest ? 0.3 : 1.0)) { router.go(.ride(mode)) }
        }
    }
    private var level: Level { switch mode { case .level(let l): l } }
    private var keyArt: String { "key.port.\(level.mapID)" }
    private var title: String { level.name }
    private var subtitle: String { level.teaches }
    private var tip: (icon: String, text: String) {
        let tips = [("icon.info.blue", "Release in the green zone for a Perfect launch: +8 % speed."),
                    ("icon.flip", "On long jumps, swipe up or down and hold to flip. Let go in the green to land."),
                    ("icon.info.blue", "Bends push you outwards. Steer into them early, more when you are fast."),
                    ("icon.flip", "Each landed flip adds speed and carries you further."),
                    ("icon.info.blue", "Blue pads add speed. Hitting a tree keeps only 55 % of it."),
                    ("icon.info.blue", "Steer onto the blue kickers: they always land you safely.")]
        return tips[(level.index - 1) % tips.count]
    }
}
