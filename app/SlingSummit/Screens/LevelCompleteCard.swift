// LevelCompleteCard.swift
// Sling Summit — 14 Level complete.
// Owner: agent 3 (docs/OWNERS.md)

import SwiftUI

struct LevelCompleteCard: View {
    @ObservedObject var c: RideController
    var next: () -> Void
    var home: () -> Void
    @EnvironmentObject var store: GameStore
    @Environment(\.accessibilityReduceMotion) private var reduce
    @StateObject private var counter = CoinCounter()
    @StateObject private var offer = DoubleItOffer()
    @State private var details = false
    @State private var shown = 0

    /// The rider's picture is 512 px high with free space above the head: this frame makes the rider itself 190 pt high.
    private static let riderHeight: CGFloat = 190, pictureHeight: CGFloat = 225

    var body: some View {
        let s = c.summary
        GeometryReader { g in
            let compact = g.size.height < SSMetrics.compactHeight
            ZStack {
                SSColor.ink.opacity(0.35).ignoresSafeArea()
                Sunburst().frame(width: g.size.width * 1.6, height: g.size.width * 1.6).position(x: g.size.width / 2, y: g.size.height * 0.25)
                Confetti().ignoresSafeArea()
                VStack(spacing: 8) {
                    topRow
                    Ribbon(text: "LEVEL COMPLETE!", style: .gold, size: 26)
                    stars(s).zIndex(1)
                    VStack(spacing: 0) {
                        // the equipped rider (3D render) stands on the upper edge of the card
                        if !compact {
                            Image(store.save.riderKey.map { "rider.\($0)" } ?? "rider.pip").resizable().scaledToFit()
                                .frame(height: Self.pictureHeight)
                                .frame(height: Self.riderHeight, alignment: .bottom)
                                .accessibilityHidden(true)
                        }
                        // the rows scroll when they can't fit (small phones, large text); the buttons stay
                        ViewThatFits(in: .vertical) {
                            rows(s)
                            ScrollView(showsIndicators: false) { rows(s) }
                        }
                    }
                    Spacer(minLength: 0).layoutPriority(-2)
                    buttons(compact: compact).layoutPriority(1).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, SSMetrics.screenMargin).padding(.vertical, 8)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .task(id: s.total) {
            await popStars(earned: s.starsAfter)
            await counter.run(to: s.total)
        }
        .task { await offer.watch() }
    }

    /// Home, "LEVEL n OF 8" and all stars, both counted from `allMaps`.
    private var topRow: some View {
        HStack(spacing: 8) {
            GlassIconButton(asset: "icon.home", label: A11y.home) { GameEvents.shared.post(.button(.back)); home() }
            Spacer(minLength: 0)
            Text("LEVEL \(c.levelNumber) OF \(c.levelCount)").font(SSFont.body(15, weight: .black)).tracking(1.2)
                .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7).titleShadow()
                .accessibilityIdentifier("complete.level")
            Spacer(minLength: 0)
            HStack(spacing: 5) {
                Image("icon.star").resizable().frame(width: 20, height: 20)
                Text("\(store.save.totalStars)/\(c.levelCount * 3)").font(SSFont.display(16)).monospacedDigit().lineLimit(1).fixedSize()
            }
            .foregroundStyle(.white).padding(.horizontal, 10).frame(height: 36)
            .background(Capsule().fill(SSColor.ink.opacity(0.86)).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1.5)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(store.save.totalStars) of \(c.levelCount * 3) stars in all levels")
        }
    }

    private func stars(_ s: RunSummary) -> some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { i in
                Image(i < s.starsAfter ? "icon.star" : "icon.star.empty").resizable()
                    .frame(width: i == 1 ? 64 : 52, height: i == 1 ? 64 : 52)
                    .offset(y: i == 1 ? -4 : 0)
                    .scaleEffect(shown > i || reduce ? 1 : 0.2).opacity(shown > i || reduce ? 1 : 0)
            }
        }
        .accessibilityElement().accessibilityLabel("\(s.starsAfter) of 3 stars")
    }

    /// One star after the other; each earned one posts `star(1…3)`.
    private func popStars(earned: Int) async {
        while shown < 3 {
            let wait = shown == 0 ? 0.3 : SSMotion.starPopDelay
            do { try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) } catch { return }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.5)) { shown += 1 }
            if shown <= earned { GameEvents.shared.post(.star(shown)) }
        }
    }

    private func rows(_ s: RunSummary) -> some View {
        GlassPanel(radius: 24) {
            VStack(spacing: 0) {
                EarnedBox(summary: s, shown: counter.shown, details: $details).padding(.bottom, 4)
                ResultRow(icon: "icon.flake", label: "Golden flakes \(s.flakes)/\(c.flakeTotal)") { goal(s.flakes >= c.flakeTotal) }
                Hairline()
                ResultRow(icon: s.hits == 0 ? "icon.check.mint" : "icon.cleanrun", label: s.hits == 0 ? "Clean run · no hits" : "Clean run · hit \(s.hits)") { goal(s.hits == 0) }
                if details, s.flips > 0 {
                    Hairline()
                    ResultRow(icon: "icon.flip", label: "Flips landed", text: "\(s.flips)")
                }
            }.padding(12)
        }
    }

    private func goal(_ done: Bool) -> some View {
        Image(done ? "icon.star" : "icon.star.empty").resizable().frame(width: 22, height: 22)
            .accessibilityLabel(done ? "star earned" : "no star")
    }

    private func buttons(compact: Bool) -> some View {
        VStack(spacing: 10) {
            if offer.visible(c) {
                DoubleItButton(c: c, offer: offer).accessibilityIdentifier("complete.double")
            }
            if isLast {
                HStack(spacing: 10) {
                    ComingSoonCard()
                    Button(action: go) { Image("icon.play").resizable().frame(width: 20, height: 20) }
                        .buttonStyle(GemButtonStyle(style: .primary, size: compact ? .medium : .large))
                        .accessibilityLabel("Continue").accessibilityIdentifier("complete.next")
                }
            } else {
                Button(action: go) { HStack { Text("NEXT LEVEL"); Image("icon.play").resizable().frame(width: 18, height: 18) }.frame(maxWidth: .infinity) }
                    .buttonStyle(GemButtonStyle(style: .primary, size: compact ? .medium : .large)).accessibilityIdentifier("complete.next")
            }
        }
    }

    /// The last level in this build.
    private var isLast: Bool { c.mode.level.map { store.catalog.next(of: $0.id) == nil } ?? false }

    private func go() {
        GameEvents.shared.post(.button(.play))
        next()
    }
}

/// "New mountain coming soon", with the dashed edge it has at the end of the Levels screen.
private struct ComingSoonCard: View {
    var body: some View {
        Text("New mountain coming soon").font(SSFont.display(18)).foregroundStyle(.white)
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity).frame(height: 52)
            .background(RoundedRectangle(cornerRadius: 20).fill(SSColor.ink.opacity(0.7))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.55), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))))
            .accessibilityIdentifier("complete.comingSoon")
    }
}
