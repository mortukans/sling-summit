// MapScreens.swift
// Sling Summit — 06 Levels, 07 Level card.

import SwiftUI

// MARK: - 06 Levels

/// Every level in the catalog, one key-art card each; the next level to play is the large card.
/// Finish a level to open the next.
struct LevelsView: View {
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router

    /// Short teasers on the locked cards.
    private static let taglines: [String: String] = [
        "1-11": "Ice gorge · halfpipe · ski jump",
        "1-12": "Containers · crane · lighthouse",
        "2-11": "Hollow tree · log flume · Great Wheel",
        "3-11": "Crystal cave · telescope · Aurora Road",
        "4-11": "Tunnels · viaduct · train roofs",
    ]

    var body: some View {
        let levels = store.catalog.levels
        ZStack {
            SceneBackground(name: "bg.map")
            VStack(spacing: 8) {
                ScreenHeader(title: "Levels", back: { router.go(.home) }) {
                    HStack(spacing: 6) { Image("icon.star").resizable().frame(width: 22, height: 22); Text("\(store.save.totalStars)/\(levels.count * 3)").font(SSFont.display(17)) }
                        .foregroundStyle(.white).padding(.horizontal, 14).frame(height: 40)
                        .background(Capsule().fill(SSColor.ink.opacity(0.86)).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
                        .accessibilityElement(children: .combine).accessibilityLabel("\(store.save.totalStars) of \(levels.count * 3) stars")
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
        let current = unlocked && l.id == store.currentLevel.id
        let prev = store.catalog.previous(of: l.id)
        ZStack(alignment: .bottomTrailing) {
            Button {
                if unlocked { router.show(.levelCard(l.id)) }
                else if let prev {
                    router.show(.error(ErrorInfo(title: "Level \(l.index) is locked", message: "Finish Level \(prev.index) \(prev.name) to open it.", retryTitle: "Close", actionTitle: "OK")))
                }
            } label: {
                face(l, p: p, unlocked: unlocked, current: current, prev: prev)
                    .clipShape(RoundedRectangle(cornerRadius: 24))
                    .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(current ? SSColor.gold : .white.opacity(0.35), lineWidth: current ? 4 : 1.5))
                    .shadow(color: current ? SSColor.gold.opacity(0.45) : SSColor.ink.opacity(0.35), radius: current ? 12 : 8, y: current ? 0 : 6)
            }
            .buttonStyle(PressScale())
            .accessibilityLabel("Level \(l.index), \(l.name), \(unlocked ? "\(p.stars) of 3 stars" : "locked")")
            .accessibilityIdentifier("map.\(l.id)")

            if current {
                Button { router.play(.level(l)) } label: {
                    HStack(spacing: 8) { Image("icon.play").resizable().frame(width: 18, height: 18); Text("PLAY") }
                }
                .buttonStyle(GemButtonStyle(style: .primary, size: .medium))
                .padding(14)
                .accessibilityLabel("Play \(l.name)")
                .accessibilityIdentifier("map.play")
            } else if unlocked && p.finished {
                GlassIconButton(asset: "icon.restart", label: "Play \(l.name) again", size: 50) { router.play(.level(l)) }
                    .padding(14)
            }
        }
    }

    /// Key art, name and progress of one level card.
    private func face(_ l: Level, p: SaveData.LevelProgress, unlocked: Bool, current: Bool, prev: Level?) -> some View {
        let pct = min(1, p.bestDistance / l.length)
        let reserve: CGFloat = current ? 118 : unlocked && p.finished ? 62 : 0
        return ZStack(alignment: .bottomLeading) {
            // locked levels keep their colour, a little darker, so they're worth reaching
            Image("thumb.level.\(l.id)").resizable().scaledToFill()
                .frame(maxWidth: .infinity).frame(height: current ? 184 : 158).clipped()
                .brightness(unlocked ? 0 : -0.12)
            LinearGradient(colors: [.clear, SSColor.ink.opacity(0.88)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 0) {
                if current {
                    Text("YOU ARE HERE").font(SSFont.body(14, weight: .black)).tracking(1).foregroundStyle(SSColor.ink)
                        .padding(.horizontal, 12).frame(height: 28).background(Capsule().fill(SSColor.gold))
                } else if !unlocked, let tag = Self.taglines[l.id] {
                    Text(tag).font(SSFont.body(14, weight: .black)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
                        .padding(.horizontal, 12).frame(height: 28).background(Capsule().fill(SSColor.ink.opacity(0.7)))
                }
                Spacer(minLength: 0)
                HStack(spacing: 12) {
                    badge(l, unlocked: unlocked, current: current)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(l.name).font(SSFont.display(26)).foregroundStyle(.white).titleShadow().lineLimit(1).minimumScaleFactor(0.6)
                        if !unlocked, let prev {
                            Text("Finish level \(prev.index) to open").font(SSFont.body(16, weight: .heavy)).foregroundStyle(.white)
                        } else if p.finished && !current {
                            HStack(spacing: 10) {
                                StarsView(earned: p.stars, size: 22)
                                if p.starFlakes {
                                    HStack(spacing: 3) {
                                        Image("icon.flake").resizable().frame(width: 18, height: 18)
                                        Text("\(Level.flakesPerLevel)/\(Level.flakesPerLevel)").font(SSFont.body(15, weight: .black)).foregroundStyle(.white)
                                    }
                                }
                            }
                        } else {
                            HStack(spacing: 8) {
                                ProgressBarView(value: pct, height: 10)
                                Text("\(Int(pct * 100))%").font(SSFont.display(17)).foregroundStyle(.white).monospacedDigit()
                            }
                        }
                    }
                    // room for the PLAY / replay button
                    .padding(.trailing, reserve)
                }
            }
            .padding(14)
        }
    }

    private func badge(_ l: Level, unlocked: Bool, current: Bool) -> some View {
        ZStack {
            Circle().fill(!unlocked ? AnyShapeStyle(SSColor.ink.opacity(0.55)) : current ? AnyShapeStyle(Color(hex: 0x16A89A)) : AnyShapeStyle(GemStyle.blue.gradient))
                .overlay(Circle().strokeBorder(.white, lineWidth: 3.5))
            if unlocked { Text("\(l.index)").font(SSFont.display(26)).foregroundStyle(.white) }
            else { Image("icon.lock").resizable().scaledToFit().frame(width: 22, height: 22) }
        }
        .frame(width: 54, height: 54)
    }
}

// MARK: - 07 Level card

struct LevelCardView: View {
    let levelId: String
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    var body: some View {
        if let l = store.catalog.level(levelId) {
            GeometryReader { g in
                VStack(alignment: .leading, spacing: 0) {
                    hero(l, height: min(236, g.size.height * 0.27))
                    VStack(alignment: .leading, spacing: 10) {
                        Text(l.teaches).font(SSFont.body(15, relativeTo: .subheadline)).foregroundStyle(SSColor.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        goals(l, p: store.progress(l.id))
                        HStack(spacing: 8) {
                            chip("icon.par", "Par \(l.parSeconds) s")
                            chip("icon.flag", String(format: "%.1f km", l.length / 1000))
                            if !store.save.chestsOpened.contains(l.id) { chip("icon.chest", "First finish") }
                        }
                        Button { router.play(.level(l)) } label: {
                            HStack(spacing: 10) { Image("icon.play").resizable().frame(width: 22, height: 22); Text("PLAY").font(SSFont.display(30)) }.frame(maxWidth: .infinity)
                        }
                        .buttonStyle(GemButtonStyle(style: .primary, size: .large))
                        .padding(.top, 6)
                        .accessibilityIdentifier("card.play")
                    }
                    .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 18)
                }
                .foregroundStyle(.white)
                .background(LinearGradient(colors: [Self.top, SSColor.ink], startPoint: .top, endPoint: .bottom))
                .clipShape(RoundedRectangle(cornerRadius: 28))
                .overlay(RoundedRectangle(cornerRadius: 28).strokeBorder(.white.opacity(0.3), lineWidth: 1.5))
                .shadow(color: SSColor.ink.opacity(0.4), radius: 16, y: 10)
                .padding(.horizontal, SSMetrics.screenMargin)
                .frame(maxHeight: .infinity)
            }
        }
    }

    /// Key art fading into the card, with "LEVEL n OF N", the name and the close button.
    private func hero(_ l: Level, height: CGFloat) -> some View {
        ZStack(alignment: .bottomLeading) {
            Image("thumb.level.\(l.id)").resizable().scaledToFill()
                .frame(maxWidth: .infinity).frame(height: height).clipped()
                .accessibilityHidden(true)
            LinearGradient(colors: [Self.top.opacity(0), Self.top.opacity(0.75), Self.top], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 0) {
                Text("LEVEL \(l.index) OF \(store.catalog.levels.count)").font(SSFont.body(15, weight: .black)).tracking(1.2).foregroundStyle(SSColor.ice)
                Text(l.name).font(SSFont.display(34)).foregroundStyle(.white).titleShadow().lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 18)
        }
        .frame(height: height)   // the gradient is flexible; without this the hero takes the whole screen
        .clipped()
        .overlay(alignment: .topTrailing) {
            GlassIconButton(asset: "icon.close", label: A11y.close, size: 48) { router.dismiss() }.padding(12)
        }
    }

    /// The three stars: finish, all golden flakes, no hits.
    private func goals(_ l: Level, p: SaveData.LevelProgress) -> some View {
        let pct = Int(min(1, p.bestDistance / l.length) * 100)
        let best = Int(p.bestDistance).formatted()
        return VStack(spacing: 0) {
            goal(done: p.starFinish, title: "Reach the finish",
                 sub: p.finished ? "Done · best \(best) m" : "Best \(pct)% · \(best) of \(Int(l.length).formatted()) m") {
                Image("icon.flag").resizable().scaledToFit().frame(width: 24, height: 24)
            }
            Hairline()
            goal(done: p.starFlakes, title: "Collect all \(Level.flakesPerLevel) golden flakes", sub: "In one finished run") {
                HStack(spacing: 2) {
                    ForEach(0..<Level.flakesPerLevel, id: \.self) { _ in
                        Image("icon.flake").resizable().frame(width: 20, height: 20)
                            .saturation(p.starFlakes ? 1 : 0).opacity(p.starFlakes ? 1 : 0.45)
                    }
                }
            }
            Hairline()
            goal(done: p.starClean, title: "Finish without a hit", sub: "Trees, rocks, logs and snowmen count") {
                Image(p.starClean ? "icon.check.mint" : "icon.check").resizable().scaledToFit().frame(width: 24, height: 24)
            }
        }
    }

    /// The card's top colour; the key art fades into it.
    private static let top = Color(hex: 0x16346E)

    private func goal<Accessory: View>(done: Bool, title: String, sub: String, @ViewBuilder accessory: () -> Accessory) -> some View {
        HStack(spacing: 12) {
            Image(done ? "icon.star" : "icon.star.empty").resizable().frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(SSFont.body(17, weight: .black)).lineLimit(1).minimumScaleFactor(0.75)
                Text(sub).font(SSFont.body(14, relativeTo: .footnote)).foregroundStyle(SSColor.textSecondary).lineLimit(1).minimumScaleFactor(0.75)
            }
            Spacer(minLength: 4)
            accessory()
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? "Earned" : "Not yet")
    }

    private func chip(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 6) { Image(icon).resizable().scaledToFit().frame(width: 18, height: 18); Text(text).font(SSFont.body(14, weight: .black)).lineLimit(1).minimumScaleFactor(0.75) }
            .padding(.horizontal, 12).frame(height: 36)
            .background(Capsule().fill(SSColor.ink.opacity(0.6)).overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 1)))
    }
}
