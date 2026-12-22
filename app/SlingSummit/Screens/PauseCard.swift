// PauseCard.swift
// Sling Summit — 11 Pause.
// Owner: agent 7 (docs/OWNERS.md)

import SwiftUI

struct PauseCard: View {
    @ObservedObject var c: RideController
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    var body: some View {
        ZStack {
            SSColor.ink.opacity(0.45).ignoresSafeArea()
            GlassPanel(radius: 26) {
                VStack(spacing: 14) {
                    Ribbon(text: "PAUSED", style: .blue, size: 26).padding(.top, -34)
                    Text(c.levelTitle.uppercased() + " · \(Int(c.hudDistance)) M").font(SSFont.caption).tracking(0.8)
                        .foregroundStyle(SSColor.textSecondary).lineLimit(1).minimumScaleFactor(0.7)
                    HStack(spacing: 18) {
                        PauseToggle(icon: "icon.sound", title: "SOUND", on: $store.save.settings.sound)
                        PauseToggle(icon: "icon.music", title: "MUSIC", on: $store.save.settings.music)
                        PauseToggle(icon: "icon.haptic", title: "HAPTICS", on: $store.save.settings.haptics)
                    }
                    Button { MenuPost.button(.play); c.resume() } label: { Label { Text("RESUME") } icon: { Image("icon.play").resizable().frame(width: 22, height: 22) } .frame(maxWidth: .infinity) }
                        .buttonStyle(GemButtonStyle(style: .primary, size: .large)).accessibilityIdentifier("pause.resume")
                    HStack(spacing: 10) {
                        Button { MenuPost.button(.play); c.quitRide(); router.go(.loading(c.mode)) } label: { Label { Text("RESTART") } icon: { Image("icon.restart").resizable().frame(width: 18, height: 18) }.frame(maxWidth: .infinity) }
                            .buttonStyle(GemButtonStyle(style: .blue, size: .medium))
                        Button { MenuPost.button(.back); c.quitRide(); router.go(.home) } label: { Label { Text("HOME") } icon: { Image("icon.home").resizable().frame(width: 18, height: 18) }.frame(maxWidth: .infinity) }
                            .buttonStyle(GemButtonStyle(style: .glass, size: .medium))
                    }
                    Text("Restart and Home end this run. Its coins are kept.").font(SSFont.body(13, relativeTo: .footnote)).foregroundStyle(SSColor.textSecondary)
                }
                .padding(.horizontal, 18).padding(.vertical, 18)
            }
            .padding(.horizontal, 24)
        }
    }
}

struct PauseToggle: View {
    let icon: String
    let title: String
    @Binding var on: Bool
    var body: some View {
        Button { on.toggle(); MenuPost.button(.toggle(on: on)) } label: {
            VStack(spacing: 6) {
                Image(icon).resizable().scaledToFit().frame(width: 22, height: 22)
                    .frame(width: 46, height: 46)
                    .background(RoundedRectangle(cornerRadius: 14).fill(on ? SSColor.navy : SSColor.ink).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(on ? 0.5 : 0.2), lineWidth: 1.5)))
                    .opacity(on ? 1 : 0.5)
                Text("\(title) \(on ? "ON" : "OFF")").font(SSFont.body(11, weight: .black)).foregroundStyle(.white)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title.capitalized).accessibilityValue(on ? "On" : "Off")
    }
}
