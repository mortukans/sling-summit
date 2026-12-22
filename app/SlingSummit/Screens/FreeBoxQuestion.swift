// FreeBoxQuestion.swift
// Sling Summit — screen 31: our own question about messages, after DONE. Only "yes" opens the iOS question, because
// iOS shows its own only once, ever. Refused there: the button opens the Settings app instead.
// When to ask: FreeBox.shouldAsk. Owner: agent 4 (docs/OWNERS.md)

import SwiftUI

struct FreeBoxQuestion: View {
    /// Refused in the iOS question before.
    let refused: Bool
    /// Which box this is (1, 3, 8, 13 …), for the numbers we track.
    let box: Int
    var close: () -> Void

    @EnvironmentObject var store: GameStore
    @State private var asking = false

    var body: some View {
        GeometryReader { g in
            let compact = g.size.height < SSMetrics.compactHeight
            ZStack {
                Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
                SSColor.ink.opacity(0.35).ignoresSafeArea()
                card(compact: compact)
                    .padding(.horizontal, SSMetrics.screenMargin)
                    .offset(y: compact ? 24 : 0)
            }
        }
        .environment(\.colorScheme, .dark)
        .accessibilityAddTraits(.isModal)
        .onAppear { GameEvents.shared.post(.card(open: true)) }
    }

    private func card(compact: Bool) -> some View {
        let side: CGFloat = compact ? 140 : 180
        return VStack(spacing: 0) {
            Text("Never miss a free box").font(SSFont.title).lineLimit(1).minimumScaleFactor(0.7).titleShadow()
                .accessibilityAddTraits(.isHeader)
            Text(text).font(SSFont.body(16, weight: .black)).foregroundStyle(SSColor.textSecondary)
                .multilineTextAlignment(.center).padding(.top, 4)
            sample.padding(.top, 18)
            Button(action: yes) {
                HStack(spacing: 12) {
                    Image(systemName: refused ? "gearshape.fill" : "bell.fill").font(.system(size: 19, weight: .black))
                    Text(refused ? "OPEN SETTINGS" : "YES, TELL ME")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(GemButtonStyle(style: .primary, size: .large))
            .disabled(asking)
            .accessibilityIdentifier("box.tellMe")
            .padding(.top, 20)
            Button(action: no) { Text("NOT NOW").frame(maxWidth: .infinity) }
                .buttonStyle(GemButtonStyle(style: .glass, size: .medium))
                .disabled(asking)
                .accessibilityIdentifier("box.notNow")
                .padding(.top, 14)
            Text("One message per box. Quiet from 21:00 to 9:00.")
                .font(SSFont.body(13, weight: .heavy, relativeTo: .caption)).foregroundStyle(SSColor.textSecondary.opacity(0.85))
                .multilineTextAlignment(.center).padding(.top, 16)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20).padding(.top, side * 0.62).padding(.bottom, 20)
        .background(
            RoundedRectangle(cornerRadius: SSMetrics.radiusXL)
                .fill(LinearGradient(colors: [Color(hex: 0x1F4080), SSColor.ink], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: SSMetrics.radiusXL).strokeBorder(.white.opacity(0.3), lineWidth: 1.5))
                .shadow(color: SSColor.ink.opacity(0.5), radius: 18, y: 12)
        )
        .overlay(alignment: .top) {
            Image("icon.freebox").resizable().scaledToFit().frame(width: side, height: side)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "bell.fill").font(.system(size: 25, weight: .black)).foregroundStyle(.white)
                        .rotationEffect(.degrees(12))
                        .frame(width: 58, height: 58)
                        .background(Circle().fill(GemStyle.primary.gradient).overlay(Circle().strokeBorder(.white, lineWidth: 3)))
                        .offset(x: 14, y: -4)
                }
                .offset(y: -side * 0.42)
                .accessibilityHidden(true)
        }
    }

    private var text: String {
        let left = FreeBox.remaining(store.freeBox, ridesEver: store.ridesEver) ?? 0
        let first = left > 0 ? "Your next box is ready in \(FreeBoxText.wait(left))." : "Your next box is ready."
        return first + (refused ? "\nMessages are off. Turn them on in Settings?" : "\nShould we tell you?")
    }

    /// What the message will look like.
    private var sample: some View {
        HStack(alignment: .top, spacing: 11) {
            Image("pip.avatar").resizable().scaledToFill().frame(width: 42, height: 42)
                .background(SSColor.skyLight)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 1) {
                HStack {
                    Text("Sling Summit").font(.system(size: 15, weight: .semibold))
                    Spacer(minLength: 4)
                    Text("now").font(.system(size: 13)).foregroundStyle(SSColor.ink.opacity(0.55))
                }
                Text("Your free box is ready. Pip is guarding it.").font(.system(size: 15)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(SSColor.ink)
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(hex: 0xE4EAF6)))
        .accessibilityElement(children: .combine)
    }

    private func yes() {
        GameEvents.shared.post(.button(.normal))
        GameEvents.shared.post(.notificationQuestion(box: box, yes: true))
        if refused {
            FreeBoxNotifications.openSettings()                 // back in the app, the message is planned by itself
            leave()
            return
        }
        asking = true
        Task {
            let allowed = await FreeBoxNotifications.askSystem()
            GameEvents.shared.post(.notifications(on: allowed))
            leave()
        }
    }

    private func no() {
        GameEvents.shared.post(.button(.normal))
        GameEvents.shared.post(.notificationQuestion(box: box, yes: false))
        leave()
    }

    private func leave() {
        GameEvents.shared.post(.card(open: false))
        close()
    }
}
