// MapScreens.swift
// Sling Summit — 06 World map, 07 Level card, 26 Locked world.

import SwiftUI

// MARK: - 06 World map

struct WorldMapView: View {
    @State var world: Int
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router

    var body: some View {
        GeometryReader { g in
            let levels = store.catalog.levels(inWorld: world)
            ZStack {
                SceneBackground(name: world == 1 ? "bg.map" : world == 2 ? "bg.pinewood" : "bg.aurora", dim: world == 1 ? 0 : 0.15)
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        ZStack(alignment: .topLeading) {
                            path(levels.count, g.size.width)
                            ForEach(Array(levels.enumerated()), id: \.1.id) { i, l in
                                node(l, i: i, width: g.size.width).id(l.id)
                            }
                        }
                        .frame(width: g.size.width, height: CGFloat(levels.count) * 92 + 260)
                    }
                    .onAppear { proxy.scrollTo(store.currentLevel.id, anchor: .center) }
                }
                VStack(spacing: 8) {
                    ScreenHeader(title: "World \(world)", subtitle: "\(WorldTheme.of(world: world).title.uppercased()) · \(store.save.stars(inWorld: world)) OF 30 STARS", back: { router.go(.home) }) {
                        HStack(spacing: 4) { Image("icon.star").resizable().frame(width: 22, height: 22); Text("\(store.save.totalStars)/90").font(SSFont.display(17)) }
                            .foregroundStyle(.white).padding(.horizontal, 12).frame(height: 40)
                            .background(Capsule().fill(SSColor.ink.opacity(0.86)).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
                    }
                    HStack(spacing: 8) {
                        ForEach(1...3, id: \.self) { w in
                            Button { if store.save.worldUnlocked(w) { world = w } else { router.show(.lockedWorld(w)) } } label: {
                                HStack(spacing: 4) {
                                    if !store.save.worldUnlocked(w) { Image("icon.lock").resizable().frame(width: 12, height: 12) }
                                    Text("World \(w)").font(SSFont.body(14, weight: .black))
                                }
                                .foregroundStyle(world == w ? SSColor.ink : .white)
                                .padding(.horizontal, 14).frame(height: 34)
                                .background(Capsule().fill(world == w ? AnyShapeStyle(Color.white) : AnyShapeStyle(SSColor.ink.opacity(0.75))))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(world == w ? .isSelected : [])
                        }
                    }
                    Spacer()
                }
                .padding(.top, 6)
            }
        }
    }

    /// Node centres zig-zag up the map; level 1 at the bottom.
    private func centre(_ i: Int, _ count: Int, _ w: CGFloat) -> CGPoint {
        let xs: [CGFloat] = [0.5, 0.68, 0.74, 0.58, 0.36, 0.26, 0.38, 0.6, 0.72, 0.52]
        let h = CGFloat(count) * 92 + 260
        return CGPoint(x: w * xs[i % xs.count], y: h - 90 - CGFloat(i) * 92)
    }

    private func path(_ n: Int, _ w: CGFloat) -> some View {
        Path { p in
            for i in 0..<n {
                let c = centre(i, n, w)
                if i == 0 { p.move(to: c) } else {
                    let prev = centre(i - 1, n, w)
                    p.addQuadCurve(to: c, control: CGPoint(x: (prev.x + c.x) / 2 + (i % 2 == 0 ? 30 : -30), y: (prev.y + c.y) / 2))
                }
            }
        }
        .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 18, lineCap: .round))
        .overlay(
            Path { p in
                for i in 0..<n {
                    let c = centre(i, n, w)
                    if i == 0 { p.move(to: c) } else {
                        let prev = centre(i - 1, n, w)
                        p.addQuadCurve(to: c, control: CGPoint(x: (prev.x + c.x) / 2 + (i % 2 == 0 ? 30 : -30), y: (prev.y + c.y) / 2))
                    }
                }
            }.stroke(SSColor.snowShade, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [6, 8]))
        )
        .accessibilityHidden(true)
    }

    @ViewBuilder private func node(_ l: Level, i: Int, width: CGFloat) -> some View {
        let c = centre(i, 10, width)
        let p = store.progress(l.id)
        let unlocked = store.unlocked(l.id)
        let current = l.id == store.currentLevel.id
        Button { if unlocked { router.show(.levelCard(l.id)) } else if !store.save.worldUnlocked(l.world) { router.show(.lockedWorld(l.world)) } } label: {
            VStack(spacing: 2) {
                if p.finished {
                    HStack(spacing: 1) { ForEach(0..<3, id: \.self) { s in Image(s < p.stars ? "icon.star" : "icon.star.empty").resizable().frame(width: 14, height: 14) } }
                }
                ZStack {
                    Circle().fill(unlocked ? (p.finished ? AnyShapeStyle(GemStyle.mint.gradient) : AnyShapeStyle(GemStyle.primary.gradient)) : AnyShapeStyle(GemStyle.disabled.gradient))
                        .overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 3))
                        .shadow(color: SSColor.ink.opacity(0.35), radius: 6, y: 5)
                    if unlocked { Text(String(format: "%02d", l.index)).font(SSFont.display(22)).foregroundStyle(p.finished ? SSColor.ink : .white) }
                    else { Image("icon.lock").resizable().frame(width: 20, height: 20) }
                }
                .frame(width: current ? 64 : 56, height: current ? 64 : 56)
            }
        }
        .buttonStyle(PressScale())
        .overlay(alignment: .topTrailing) {
            if current { Image(store.save.pipFrontAsset).resizable().scaledToFit().frame(width: 54).offset(x: 54, y: -20).allowsHitTesting(false) }
        }
        .position(c)
        .accessibilityLabel("Level \(l.id), \(l.name), \(unlocked ? "\(p.stars) of 3 stars" : "locked")")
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
                            Text("WORLD \(l.world) · LEVEL \(l.index)").font(SSFont.body(13, weight: .black)).tracking(0.8).foregroundStyle(SSColor.ice)
                            Text(l.name).font(SSFont.title)
                            Text(l.teaches).font(SSFont.body(14, relativeTo: .subheadline)).foregroundStyle(SSColor.textSecondary)
                        }
                        Spacer()
                        GlassIconButton(asset: "icon.close", label: A11y.close, size: 44) { router.dismiss() }
                    }
                    Image("thumb.\(l.theme.rawValue)").resizable().scaledToFill().frame(height: 120).clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.3), lineWidth: 1.5))
                        .accessibilityHidden(true)
                    objective(done: p.starFinish, title: "Reach the finish", sub: p.finished ? "Done · best \(Int(p.bestDistance)) m" : "Best \(Int(min(1, p.bestDistance / l.length) * 100)) % · \(Int(p.bestDistance)) of \(Int(l.length)) m", icon: "icon.flag")
                    Hairline()
                    objective(done: p.starFlakes, title: "Collect 3 golden flakes in one run", sub: p.starFlakes ? "Done" : "Finish with all 3 flakes", icon: "icon.flake")
                    Hairline()
                    objective(done: p.starClean, title: "Finish without hitting anything", sub: p.starClean ? "Done" : "Trees, rocks, snowmen and logs count", icon: "icon.check")
                    HStack(spacing: 8) {
                        chip("icon.par", "Par \(l.parSeconds) s")
                        chip("icon.sling", "Made for Sling + Sled \(l.targetTier)")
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

// MARK: - 26 Locked world

struct LockedWorldView: View {
    let world: Int
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    var body: some View {
        let gate = SaveData.worldGate[world] ?? ("1-10", 15)
        let prev = store.catalog.level(gate.prev)
        let prevDone = store.save.levels[gate.prev]?.finished == true
        let stars = store.save.totalStars
        let theme = WorldTheme.of(world: world)
        GlassPanel(radius: 26) {
            VStack(alignment: .leading, spacing: 12) {
                ZStack(alignment: .topTrailing) {
                    Image("thumb.\(theme.rawValue)").resizable().scaledToFill().frame(height: 130).clipped()
                        .overlay(Image("icon.lock").resizable().frame(width: 34, height: 34))
                    GlassIconButton(asset: "icon.close", label: A11y.close, size: 40) { router.dismiss() }.padding(8)
                }
                .clipShape(RoundedRectangle(cornerRadius: 18))
                VStack(alignment: .leading, spacing: 2) {
                    Text("WORLD \(world)").font(SSFont.body(13, weight: .black)).tracking(0.8).foregroundStyle(SSColor.ice)
                    Text(theme.title).font(SSFont.title)
                    Text(world == 2 ? "Deep snow, big ramps and fallen logs in a golden pine forest." : "A night ridge under the aurora: crystal pads, rolling snowballs and frozen lakes.")
                        .font(SSFont.body(14, relativeTo: .subheadline)).foregroundStyle(SSColor.textSecondary)
                }
                requirement(done: prevDone, title: "Finish \(gate.prev) \(prev?.name ?? "")", sub: prevDone ? "Done" : "Not yet")
                Hairline()
                VStack(alignment: .leading, spacing: 6) {
                    requirement(done: stars >= gate.stars, title: "Collect \(gate.stars) stars", sub: "\(min(stars, gate.stars)) of \(gate.stars) stars")
                    ProgressBarView(value: Double(stars) / Double(gate.stars), color: SSColor.gold, height: 8).padding(.leading, 34)
                }
                if let easy = easiestStars { TipBox(icon: "icon.star", text: "Easiest stars: \(easy).") }
                if let target = targetLevel {
                    Button { router.play(.level(target)) } label: {
                        HStack { Text("PLAY \(target.id)"); Image("icon.play").resizable().frame(width: 18, height: 18) }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GemButtonStyle(style: .primary, size: .large))
                }
            }
            .padding(14)
        }
        .padding(.horizontal, SSMetrics.screenMargin)
    }

    private func requirement(done: Bool, title: String, sub: String) -> some View {
        HStack(spacing: 12) {
            Image(done ? "icon.check.mint" : "icon.lock").resizable().frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(SSFont.body(15, weight: .black))
                Text(sub).font(SSFont.body(13, relativeTo: .footnote)).foregroundStyle(SSColor.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Finished levels with the fewest stars.
    private var easiestStars: String? {
        let cands = store.catalog.levels.filter { store.progress($0.id).finished && store.progress($0.id).stars < 3 }
            .sorted { store.progress($0.id).stars < store.progress($1.id).stars }.prefix(2)
        guard !cands.isEmpty else { return nil }
        return cands.map { "\($0.id) \($0.name) (\(store.progress($0.id).stars)/3)" }.joined(separator: " and ")
    }
    private var targetLevel: Level? {
        let gate = SaveData.worldGate[world] ?? ("1-10", 15)
        if store.save.levels[gate.prev]?.finished != true { return store.currentLevel }
        return store.catalog.levels.first { store.progress($0.id).finished && store.progress($0.id).stars < 3 }
    }
}
