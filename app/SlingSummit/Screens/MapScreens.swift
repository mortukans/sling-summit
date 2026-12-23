// MapScreens.swift
// Sling Summit — 06 Levels, 07 Level card.
// Owner: agent 7 (docs/OWNERS.md)

import SwiftUI

// MARK: - 06 Levels

/// Every map of `allMaps` that is in this build, one key-art card each, in chapters of five; opens at the current map.
/// Finish a level to open the next.
struct LevelsView: View {
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router

    var body: some View {
        let menu = MapMenu()
        let chapters = menu.chapters
        ZStack {
            SceneBackground(name: "bg.map")
            VStack(spacing: 8) {
                ScreenHeader(title: "Levels", back: { MenuPost.button(.back); router.go(.home) }) {
                    HStack(spacing: 6) { Image("icon.star").resizable().frame(width: 22, height: 22); Text("\(store.save.totalStars)/\(menu.maxStars)").font(SSFont.display(17)) }
                        .foregroundStyle(.white).padding(.horizontal, 14).frame(height: 40)
                        .background(Capsule().fill(SSColor.ink.opacity(0.86)).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
                        .accessibilityElement(children: .combine).accessibilityLabel("\(store.save.totalStars) of \(menu.maxStars) stars")
                }
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 14) {
                            ForEach(chapters) { ch in
                                if chapters.count > 1 {
                                    // on a dark pill: the clouds behind it are nearly white
                                    Text(ch.title.uppercased()).font(SSFont.body(13, weight: .black)).tracking(1.2).foregroundStyle(.white)
                                        .padding(.horizontal, 14).frame(height: 30).background(Capsule().fill(SSColor.ink.opacity(0.7)))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .accessibilityAddTraits(.isHeader)
                                }
                                ForEach(ch.rows) { row in
                                    if let l = Level.of(map: row.map.id) { card(row, l).id(row.id) }
                                }
                            }
                            comingSoon
                        }
                        .padding(.horizontal, SSMetrics.screenMargin)
                        .padding(.top, 8).padding(.bottom, 24)
                    }
                    .onAppear { proxy.scrollTo(store.currentMap, anchor: .center) }
                }
            }
            .padding(.top, 6)
        }
        .postsScreen("levels")
    }

    /// The end of the list, also after the last map.
    private var comingSoon: some View {
        Text("New mountain coming soon").font(SSFont.display(18)).foregroundStyle(.white)
            .frame(maxWidth: .infinity).frame(height: 46)
            .background(RoundedRectangle(cornerRadius: 22).fill(SSColor.ink.opacity(0.45))
                .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.55), style: StrokeStyle(lineWidth: 2, dash: [9, 5]))))
            .accessibilityIdentifier("map.comingSoon")
    }

    private func play(_ l: Level) {
        store.select(level: l.id)
        MenuPost.button(.play)
        router.play(.level(l))
    }

    @ViewBuilder private func card(_ row: MapMenu.Row, _ l: Level) -> some View {
        let p = store.progress(l.id)
        let unlocked = store.unlocked(l.id)
        let current = unlocked && row.id == store.currentMap
        ZStack(alignment: .bottomTrailing) {
            Button {
                MenuPost.button()
                if unlocked {
                    store.select(level: l.id)        // finished or not, this is the map the player is on now
                    router.show(.levelCard(l.id))
                }
                else if let prev = store.catalog.previous(of: l.id) {
                    router.show(.error(ErrorInfo(title: "Level \(row.number) is locked", message: "Finish Level \(row.number - 1) \(prev.name) to open it.", retryTitle: "Close", actionTitle: "OK")))
                }
            } label: {
                face(row, l, p: p, unlocked: unlocked, current: current)
                    .clipShape(RoundedRectangle(cornerRadius: 24))
                    .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(current ? SSColor.gold : .white.opacity(0.35), lineWidth: current ? 4 : 1.5))
                    .shadow(color: current ? SSColor.gold.opacity(0.45) : SSColor.ink.opacity(0.35), radius: current ? 12 : 8, y: current ? 0 : 6)
            }
            .buttonStyle(PressScale())
            .accessibilityLabel("Level \(row.number), \(l.name), \(unlocked ? "\(p.stars) of 3 stars" : "locked. \(row.map.teaser)")")
            .accessibilityIdentifier("map.\(l.id)")

            if current {
                Button { play(l) } label: {
                    HStack(spacing: 8) { Image("icon.play").resizable().frame(width: 18, height: 18); Text("PLAY") }
                }
                .buttonStyle(GemButtonStyle(style: .primary, size: .medium))
                .padding(14)
                .accessibilityLabel("Play \(l.name)")
                .accessibilityIdentifier("map.play")
            } else if unlocked && p.finished {
                GlassIconButton(asset: "icon.restart", label: "Play \(l.name) again", size: 50) { play(l) }
                    .padding(14)
            }
        }
    }

    /// Key art, name and progress of one level card.
    private func face(_ row: MapMenu.Row, _ l: Level, p: SaveData.LevelProgress, unlocked: Bool, current: Bool) -> some View {
        let pct = min(1, p.bestDistance / l.length)
        let reserve: CGFloat = current ? 118 : unlocked && p.finished ? 62 : 0
        return ZStack(alignment: .bottomLeading) {
            Image("thumb.level.\(l.id)").resizable().scaledToFill()
                .frame(maxWidth: .infinity).frame(height: 162).clipped()
                .saturation(unlocked ? 1 : 0.35).brightness(unlocked ? 0 : -0.08)
            LinearGradient(colors: [.clear, SSColor.ink.opacity(0.88)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 0) {
                if current {
                    Text("YOU ARE HERE").font(SSFont.body(14, weight: .black)).tracking(1).foregroundStyle(SSColor.ink)
                        .padding(.horizontal, 12).frame(height: 28).background(Capsule().fill(SSColor.gold))
                } else if !unlocked, !row.map.teaser.isEmpty {
                    Text(row.map.teaser).font(SSFont.body(14, weight: .black)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
                        .padding(.horizontal, 12).frame(height: 28).background(Capsule().fill(SSColor.ink.opacity(0.7)))
                }
                Spacer(minLength: 0)
                HStack(spacing: 12) {
                    badge(row.number, unlocked: unlocked, current: current)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(l.name).font(SSFont.display(26)).foregroundStyle(.white).titleShadow().lineLimit(1).minimumScaleFactor(0.6)
                        if !unlocked {
                            Text("Finish level \(row.number - 1) to open").font(SSFont.body(16, weight: .heavy)).foregroundStyle(.white)
                                .lineLimit(1).minimumScaleFactor(0.7)
                        } else if p.finished {
                            HStack(spacing: 10) {
                                StarsView(earned: p.stars, size: 22)
                                HStack(spacing: 3) {
                                    Image("icon.flake").resizable().frame(width: 18, height: 18)
                                    Text("\(store.flakes(on: l).filter { $0 }.count)/\(Level.flakesPerLevel)").font(SSFont.body(15, weight: .black)).foregroundStyle(.white)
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
        .frame(height: 162)
    }

    private func badge(_ number: Int, unlocked: Bool, current: Bool) -> some View {
        ZStack {
            Circle().fill(!unlocked ? AnyShapeStyle(Color(hex: 0x46546F)) : current ? AnyShapeStyle(Color(hex: 0x16A89A)) : AnyShapeStyle(GemStyle.blue.gradient))
                .overlay(Circle().strokeBorder(.white, lineWidth: 3.5))
            if unlocked { Text("\(number)").font(SSFont.display(26)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 5) }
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
                            if !store.save.chestsOpened.contains(l.id) { chip("icon.chest", "Chest") }
                        }
                        Button { MenuPost.button(.play); router.play(.level(l)) } label: {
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
            .postsCard()
        }
    }

    /// Key art fading into the card, with "LEVEL n OF m", the name and the close button.
    private func hero(_ l: Level, height: CGFloat) -> some View {
        ZStack(alignment: .bottomLeading) {
            Image("thumb.level.\(l.id)").resizable().scaledToFill()
                .frame(maxWidth: .infinity).frame(height: height).clipped()
                .accessibilityHidden(true)
            LinearGradient(colors: [Self.top.opacity(0), Self.top.opacity(0.75), Self.top], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 0) {
                Text(MapMenu().title(of: l.mapID)).font(SSFont.body(15, weight: .black)).tracking(1.2).foregroundStyle(SSColor.ice)
                Text(l.name).font(SSFont.display(34)).foregroundStyle(.white).titleShadow().lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 18)
        }
        .frame(height: height)   // the gradient is flexible; without this the hero takes the whole screen
        .clipped()
        .overlay(alignment: .topTrailing) {
            GlassIconButton(asset: "icon.close", label: A11y.close, size: 48) { MenuPost.button(.back); router.dismiss() }.padding(12)
        }
    }

    /// The three stars: finish, all golden flakes, no hits.
    private func goals(_ l: Level, p: SaveData.LevelProgress) -> some View {
        let pct = Int(min(1, p.bestDistance / l.length) * 100)
        let best = Int(p.bestDistance).formatted()
        let flakes = store.flakes(on: l)
        let found = flakes.filter { $0 }.count
        return VStack(spacing: 0) {
            goal(done: p.starFinish, title: "Reach the finish",
                 sub: p.finished ? "Done · best \(best) m" : "Best \(pct)% · \(best) of \(Int(l.length).formatted()) m") {
                Image("icon.flag").resizable().scaledToFit().frame(width: 24, height: 24)
            }
            Hairline()
            goal(done: p.starFlakes, title: "All \(Level.flakesPerLevel) golden flakes", sub: found == 0 || p.starFlakes ? "In one finished run" : "In one finished run · best \(found) of \(flakes.count)") {
                HStack(spacing: 2) {
                    ForEach(flakes.indices, id: \.self) { i in
                        Image("icon.flake").resizable().frame(width: 20, height: 20)
                            .saturation(flakes[i] ? 1 : 0).opacity(flakes[i] ? 1 : 0.45)
                    }
                }
                .accessibilityElement().accessibilityLabel("\(found) of \(flakes.count) flakes")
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
