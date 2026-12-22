// SharedCards.swift
// Sling Summit — cards used by more than one screen.
// Owner: lead (docs/OWNERS.md)

import SwiftUI

struct TipBox: View {
    let icon: String
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(icon).resizable().frame(width: 22, height: 22)
            Text(text).font(SSFont.body(14, relativeTo: .footnote)).foregroundStyle(.white)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(SSColor.mint.opacity(0.12)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(SSColor.mint.opacity(0.45), lineWidth: 1.2)))
    }
}

struct ErrorCard: View {
    let info: ErrorInfo
    var retry: () -> Void
    var other: () -> Void
    var body: some View {
        VStack {
            Spacer()
            GlassPanel(radius: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        Image("icon.ad").resizable().frame(width: 26, height: 26).frame(width: 52, height: 52)
                            .background(Circle().fill(SSColor.ink).overlay(Circle().strokeBorder(SSColor.alert.opacity(0.7), lineWidth: 1.5)))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(info.title).font(SSFont.display(22))
                            Text(info.message).font(SSFont.body(14, relativeTo: .footnote)).foregroundStyle(SSColor.textSecondary)
                        }
                    }
                    HStack(spacing: 10) {
                        Button(action: retry) { Label { Text(info.retryTitle.uppercased()) } icon: { Image("icon.restart").resizable().frame(width: 18, height: 18) }.frame(maxWidth: .infinity) }
                            .buttonStyle(GemButtonStyle(style: .glass, size: .medium))
                        Button(action: other) { Text(info.actionTitle.uppercased()).frame(maxWidth: .infinity) }
                            .buttonStyle(GemButtonStyle(style: .primary, size: .medium))
                    }
                }.padding(16)
            }
            .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(SSColor.alert.opacity(0.6), lineWidth: 1.5))
            .padding(.horizontal, SSMetrics.screenMargin).padding(.bottom, 24)
        }
        .transition(.move(edge: .bottom))
    }
}

/// The ride's art or course file is missing: a message instead of an empty screen.
struct MapMissingCard: View {
    var home: () -> Void
    var body: some View {
        ZStack {
            SSColor.ink.ignoresSafeArea()
            ErrorCard(info: ErrorInfo(title: "Mountain not found", message: "This mountain could not be loaded.", retryTitle: "Home", actionTitle: "OK"), retry: home, other: home)
        }
    }
}
