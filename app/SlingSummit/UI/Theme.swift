// Theme.swift
// Sling Summit — colours, gradients, fonts and spacing from brand/tokens.json.
// Written without compiling.
//
// Fonts: add Baloo2-ExtraBold.ttf, Nunito-Bold.ttf, Nunito-ExtraBold.ttf and
// Nunito-Black.ttf (Google Fonts, SIL Open Font License) to the app target and
// list them under "Fonts provided by application" (UIAppFonts) in Info.plist.
// Both families cover Latvian (ā č ē ģ ī ķ ļ ņ š ū ž). Missing glyphs (for
// example player names in other scripts) fall back to SF Pro Rounded.

import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

enum SSColor {
    static let ink = Color(hex: 0x0B1B3A)
    static let navy = Color(hex: 0x102A5C)
    static let sky = Color(hex: 0x2F7BE0)
    static let skyLight = Color(hex: 0xA9DCFF)
    static let snow = Color(hex: 0xF6FAFF)
    static let snowShade = Color(hex: 0xC7DCF2)
    static let ice = Color(hex: 0x8FE3FF)
    static let ember = Color(hex: 0xFF7A2F)
    static let emberDeep = Color(hex: 0xE2461F)
    static let emberEdge = Color(hex: 0xB8360F)
    static let glacier = Color(hex: 0x2E9BFF)
    static let glacierEdge = Color(hex: 0x0E4FA8)
    static let mint = Color(hex: 0x2EE6A8)
    static let mintEdge = Color(hex: 0x0E8F68)
    static let gold = Color(hex: 0xFFC83D)
    static let goldDeep = Color(hex: 0xF08A00)
    static let goldEdge = Color(hex: 0xB85E00)
    static let gem = Color(hex: 0xA866FF)
    static let gemEdge = Color(hex: 0x4E1FA6)
    static let alert = Color(hex: 0xFF4D5E)
    static let textSecondary = Color(hex: 0xC9D8F0)

    enum Rarity {
        static let common = Color(hex: 0x9FB3CC)
        static let rare = Color(hex: 0x2E9BFF)
        static let epic = Color(hex: 0xA866FF)
        static let legendary = Color(hex: 0xFFC83D)
    }
}

/// Gem-button styles. Gold is only for reward actions (Claim, Double it, Upgrade).
enum GemStyle {
    case primary, blue, gold, mint, violet, glass, disabled

    var gradient: LinearGradient {
        let stops: [Gradient.Stop]
        switch self {
        case .primary: stops = [.init(color: Color(hex: 0xFFB06B), location: 0), .init(color: SSColor.ember, location: 0.5), .init(color: SSColor.emberDeep, location: 1)]
        case .blue: stops = [.init(color: Color(hex: 0x7CCBFF), location: 0), .init(color: SSColor.glacier, location: 0.55), .init(color: Color(hex: 0x1663C7), location: 1)]
        case .gold: stops = [.init(color: Color(hex: 0xFFE58A), location: 0), .init(color: SSColor.gold, location: 0.5), .init(color: SSColor.goldDeep, location: 1)]
        case .mint: stops = [.init(color: Color(hex: 0x8CFFD8), location: 0), .init(color: SSColor.mint, location: 0.5), .init(color: Color(hex: 0x18C48F), location: 1)]
        case .violet: stops = [.init(color: Color(hex: 0xD2B0FF), location: 0), .init(color: SSColor.gem, location: 0.5), .init(color: Color(hex: 0x6A2FD6), location: 1)]
        case .glass: stops = [.init(color: Color(hex: 0x284E96, opacity: 0.9), location: 0), .init(color: SSColor.navy.opacity(0.92), location: 1)]
        case .disabled: stops = [.init(color: Color(hex: 0x5E6E8C), location: 0), .init(color: Color(hex: 0x46546F), location: 1)]
        }
        return LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
    }

    var edge: Color {
        switch self {
        case .primary: SSColor.emberEdge
        case .blue: SSColor.glacierEdge
        case .gold: SSColor.goldEdge
        case .mint: SSColor.mintEdge
        case .violet: SSColor.gemEdge
        case .glass: Color(hex: 0x071230)
        case .disabled: Color(hex: 0x2B3550)
        }
    }

    /// Ink text on gold and mint (contrast), white on the rest.
    var text: Color { (self == .gold || self == .mint) ? SSColor.ink : .white }
}

enum SSFont {
    static func display(_ size: CGFloat) -> Font { .custom("Baloo2-ExtraBold", size: size) }
    static func body(_ size: CGFloat, weight: Font.Weight = .bold, relativeTo style: Font.TextStyle = .body) -> Font {
        let name = switch weight {
        case .black: "Nunito-Black"
        case .heavy: "Nunito-ExtraBold"
        default: "Nunito-Bold"
        }
        return .custom(name, size: size, relativeTo: style)   // Dynamic Type in menus
    }
    static let hero = display(44)
    static let title = display(30)
    static let button = display(24)
    static let buttonM = display(19)
    static let number = display(22)
    static let headline = body(17, weight: .black, relativeTo: .headline)
    static let bodyText = body(15, relativeTo: .body)
    static let caption = body(12, weight: .heavy, relativeTo: .caption)
}

enum SSMetrics {
    static let screenMargin: CGFloat = 16
    static let radiusS: CGFloat = 12, radiusM: CGFloat = 16, radiusL: CGFloat = 22, radiusXL: CGFloat = 28
    static let buttonL: (height: CGFloat, edge: CGFloat, radius: CGFloat) = (64, 6, 22)
    static let buttonM: (height: CGFloat, edge: CGFloat, radius: CGFloat) = (52, 5, 18)
    static let buttonS: (height: CGFloat, edge: CGFloat, radius: CGFloat) = (44, 4, 14)
    static let iconButton: CGFloat = 48
    static let touchMin: CGFloat = 44
    /// Screens shorter than this (iPhone SE) use the compact rules: M-size buttons,
    /// no labels under side icon buttons, Pip hidden on the Level complete card.
    static let compactHeight: CGFloat = 700
}

enum SSMotion {
    static let tapScale: CGFloat = 0.94
    static let tapDown = Animation.easeOut(duration: 0.08)
    static let tapUp = Animation.spring(response: 0.3, dampingFraction: 0.55)
    static let sheet = Animation.spring(response: 0.4, dampingFraction: 0.8)
    static let coinFly = Animation.easeIn(duration: 0.6)
    static let coinStagger = 0.03, maxFlyingCoins = 12
    static let starPopDelay = 0.25
    static let sunburstDegreesPerSecond = 12.0
}
