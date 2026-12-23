// NumbersPage.swift
// Sling Summit — tester builds only: the numbers from Core/Tracking.swift, to read and to share as a JSON file.
// Owner: agent 9 (docs/OWNERS.md)

#if TESTER_MAX || DEBUG
import SwiftUI

/// One row for the "Tester" section in Settings.
struct NumbersRow: View {
    @State private var open = false
    var body: some View {
        LinkRow(icon: "icon.doc", title: "Numbers") { open = true }
            .accessibilityIdentifier("tester.numbers")
            .sheet(isPresented: $open) { NumbersPage() }
    }
}

struct NumbersPage: View {
    @Environment(\.dismiss) private var dismiss
    private var plan: [String: Double] {
        Dictionary(uniqueKeysWithValues: Tracking.numbers.maps.keys.map { ($0, EconomyFiles.economy($0).targetMinutes) })
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                Text(verbatim: MemoryMeter.text() + Tracking.numbers.text(plan: plan))
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("Numbers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    if FileManager.default.fileExists(atPath: NumbersFile.url.path) { ShareLink(item: NumbersFile.url) }
                }
            }
        }
    }
}
#endif
