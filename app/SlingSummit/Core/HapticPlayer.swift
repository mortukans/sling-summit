// HapticPlayer.swift
// Sling Summit — the haptic patterns (design § 4.4). SoundDirector fires them in the same frame as the sound.
// Owner: agent 8 (docs/OWNERS.md)

import UIKit

@MainActor final class HapticPlayer {
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private let select = UISelectionFeedbackGenerator()
    private let note = UINotificationFeedbackGenerator()
    private var lastCoin = -1.0

    func play(_ kind: HapticKind) {
        switch kind {
        case .tick: select.selectionChanged()
        case .light: light.impactOccurred()
        case .medium: medium.impactOccurred()
        case .heavy: heavy.impactOccurred()
        case .perfect:
            heavy.impactOccurred()
            after(0.12) { $0.note.notificationOccurred(.success) }
        case .success: note.notificationOccurred(.success)
        case .coin:                                              // a coin line should patter, not buzz
            let now = ProcessInfo.processInfo.systemUptime
            guard now - lastCoin >= HapticPattern.coinMinInterval else { return }
            lastCoin = now
            light.impactOccurred(intensity: 0.7)
        case .pad:
            medium.impactOccurred(intensity: 0.5)
            after(0.12) { $0.medium.impactOccurred(intensity: 0.9) }
        case .hit:
            heavy.impactOccurred()
            after(0.06) { $0.rigid.impactOccurred() }
        case .fanfare:
            medium.impactOccurred()
            after(0.12) { $0.medium.impactOccurred() }
            after(0.24) { $0.medium.impactOccurred() }
        }
    }

    private func after(_ seconds: Double, _ act: @escaping @MainActor (HapticPlayer) -> Void) {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if let self { act(self) }
        }
    }
}
