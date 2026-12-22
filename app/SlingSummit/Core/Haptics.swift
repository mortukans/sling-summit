// Haptics.swift
// Sling Summit — haptic patterns (design § 4.4). Only GameSound listeners should call this.
// Owner: agent 8 (docs/OWNERS.md)

import Foundation
import SwiftUI
import UIKit

// MARK: - Haptics (design § 4.4)

@MainActor
enum Haptic {
    static var enabled = true
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let select = UISelectionFeedbackGenerator()
    private static let note = UINotificationFeedbackGenerator()
    private static var lastCoin = Date.distantPast

    static func pullTick() { guard enabled else { return }; select.selectionChanged() }
    static func loaded() { guard enabled else { return }; medium.impactOccurred() }
    static func release() { guard enabled else { return }; heavy.impactOccurred() }
    static func success() { guard enabled else { return }; note.notificationOccurred(.success) }
    static func tap() { guard enabled else { return }; light.impactOccurred() }
    static func coin() {
        guard enabled, Date.now.timeIntervalSince(lastCoin) >= HapticPattern.coinMinInterval else { return }
        lastCoin = .now; light.impactOccurred(intensity: 0.7)
    }
    static func pad() {
        guard enabled else { return }
        medium.impactOccurred(intensity: 0.5)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { medium.impactOccurred(intensity: 0.9) }
    }
    static func hit() {
        guard enabled else { return }
        heavy.impactOccurred()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { rigid.impactOccurred() }
    }
    static func fanfare() {
        guard enabled else { return }
        for i in 0..<3 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.12 * Double(i)) { medium.impactOccurred() } }
    }
}
