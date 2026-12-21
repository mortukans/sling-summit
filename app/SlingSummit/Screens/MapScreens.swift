// MapScreens.swift
// Sling Summit — 06 Levels, 07 Level card.

import SwiftUI

// MARK: - 06 Levels

/// The four mountains, one card each. Finish a level to open the next.
struct LevelsView: View {
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router

    var body: some View {
        let levels = store.catalog.levels
        ZStack {
            SceneBackground(name: "bg.map")
            VStack(spacing: 8) {
                ScreenHeader(title: "Levels", subtitle: "FINISH A LEVEL TO OPEN THE NEXT", back: { router.go(.home) }) {
                    HStack(spacing: 4) { Image("icon.star").resizable().frame(width: 22, height: 22); Text("\(store.save.totalStars)/\(levels.count * 3)").font(SSFont.display(17)) }
                        .foregroundStyle(.white).padding(.horizontal, 12).frame(height: 40)
                        .background(Capsule().fill(SSColor.ink.opacity(0.86)).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
                }
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 14) {
                            ForEach(levels) { l in card(l).id(l.id) }
                        }
                        .padding(.horizontal, SSMetrics.screenMargin)
                        .padding(.vertical, 8)
                    }
                    .onAppear { proxy.scrollTo(store.currentLevel.id, anchor: .center) }
                }
            }
            .padding(.top, 6)
        }
    }

    @ViewBuilder private func card(_ l: Level) -> some View {
        let p = store.progress(l.id)
        let unlocked = store.unlocked(l.id)
        let current = l.id == store.currentLevel.id
        Button {
            if unlocked { router.show(.levelCard(l.id)) }
            else if let prev = store.catalog.previous(of: l.id) {
                router.show(.error(ErrorInfo(title: "Level \(l.index) is locked", message: "Finish Level \(prev.index) \(prev.name) to open it.", retryTitle: "Close", actionTitle: "OK")))
            }
        } label: {
            ZStack(alignment: .bottomLeading) {
                Image("thumb.level.\(l.id)").resizable().scaledToFill()
                    .frame(maxWidth: .infinity).frame(height: 168).clipped()
                    .saturation(unlocked ? 1 : 0.2)
                LinearGradient(colors: [.clear, SSColor.ink.opacity(0.92)], startPoint: .center, endPoint: .bottom)
                HStack(alignment: .bottom, spacing: 12) {
                    ZStack {
                        Circle().fill(unlocked ? (p.finished ? AnyShapeStyle(GemStyle.mint.gradient) : AnyShapeStyle(GemStyle.primary.gradient)) : AnyShapeStyle(GemStyle.disabled.gradient))
                            .overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 3))
                        if unlocked { Text("\(l.index)").font(SSFont.display(26)).foregroundStyle(p.finished ? SSColor.ink : .white) }
                        else { Image("icon.lock").resizable().frame(width: 22, height: 22) }
                    }
                    .frame(width: 54, height: 54)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(l.name).font(SSFont.display(24)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                        if unlocked {
                            HStack(spacing: 8) {
                                HStack(spacing: 2) { ForEach(0..<3, id: \.self) { s in Image(s < p.stars ? "icon.star" : "icon.star.empty").resizable().frame(width: 16, height: 16) } }
                                ProgressBarView(value: min(1, p.bestDistance / l.length), height: 8)
                                Text(p.finished ? "DONE" : "\(Int(min(1, p.bestDistance / l.length) * 100))%").font(SSFont.body(13, weight: .black)).foregroundStyle(.white).monospacedDigit()
                            }
                        } else if let prev = store.catalog.previous(of: l.id) {
                            Text("FINISH LEVEL \(prev.index) TO OPEN").font(SSFont.caption).tracking(0.8).foregroundStyle(SSColor.textSecondary)
                        }
                    }
                }
                .padding(14)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(current ? SSColor.gold : .white.opacity(0.35), lineWidth: current ? 3 : 1.5))
            .shadow(color: SSColor.ink.opacity(0.35), radius: 8, y: 6)
        }
        .buttonStyle(PressScale())
        .accessibilityLabel("Level \(l.index), \(l.name), \(unlocked ? "\(p.stars) of 3 stars" : "locked")")
        .accessibilityIdentifier("map.\(l.id)")
    }
}

// MARK: - 07 Level card

struct LevelCardView: View {
    let levelId: String
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    var body: some View {
        if let l = store.catalog.level(levelId) {
            let p = store.progress(l.id)
            GlassPanel(radius: 26) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("LEVEL \(l.index) OF \(store.catalog.levels.count)").font(SSFont.body(13, weight: .black)).tracking(0.8).foregroundStyle(SSColor.ice)
                            Text(l.name).font(SSFont.title)
                            Text(l.teaches).font(SSFont.body(14, relativeTo: .subheadline)).foregroundStyle(SSColor.textSecondary)
                        }
                        Spacer()
                        GlassIconButton(asset: "icon.close", label: A11y.close, size: 44) { router.dismiss() }
                    }
                    Image("thumb.level.\(l.id)").resizable().scaledToFill().frame(height: 120).clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.3), lineWidth: 1.5))
                        .accessibilityHidden(true)
                    objective(done: p.starFinish, title: "Reach the finish", sub: p.finished ? "Done · best \(Int(p.bestDistance)) m" : "Best \(Int(min(1, p.bestDistance / l.length) * 100)) % · \(Int(p.bestDistance)) of \(Int(l.length)) m", icon: "icon.flag")
                    Hairline()
                    objective(done: p.starFlakes, title: "Collect all \(Level.flakesPerLevel) golden flakes in one run", sub: p.starFlakes ? "Done" : "Finish with all \(Level.flakesPerLevel) flakes", icon: "icon.flake")
                    Hairline()
                    objective(done: p.starClean, title: "Finish without hitting anything", sub: p.starClean ? "Done" : "Trees, rocks, snowmen and logs count", icon: "icon.check")
                    HStack(spacing: 8) {
                        chip("icon.par", "Par \(l.parSeconds) s")
                        chip("icon.flag", String(format: "%.1f km", l.length / 1000))
                    }
                    Button { router.play(.level(l)) } label: {
                        HStack(spacing: 10) { Image("icon.play").resizable().frame(width: 22, height: 22); Text("PLAY") }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GemButtonStyle(style: .primary, size: .large))
                    .accessibilityIdentifier("card.play")
                }
                .padding(16)
            }
            .padding(.horizontal, SSMetrics.screenMargin)
        }
    }

    private func objective(done: Bool, title: String, sub: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(done ? "icon.star" : "icon.star.empty").resizable().frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(SSFont.body(15, weight: .black))
                Text(sub).font(SSFont.body(13, relativeTo: .footnote)).foregroundStyle(SSColor.textSecondary)
            }
            Spacer()
            Image(icon).resizable().scaledToFit().frame(width: 20, height: 20)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? "Earned" : "Not yet")
    }

    private func chip(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 6) { Image(icon).resizable().scaledToFit().frame(width: 16, height: 16); Text(text).font(SSFont.body(13, weight: .black)).lineLimit(1).minimumScaleFactor(0.8) }
            .padding(.horizontal, 10).frame(height: 32)
            .background(Capsule().fill(.white.opacity(0.1)))
    }
}
