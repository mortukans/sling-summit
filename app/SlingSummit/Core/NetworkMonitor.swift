// NetworkMonitor.swift
// Sling Summit — is the phone online?
// Owner: agent 9 (docs/OWNERS.md)

import Foundation
import SwiftUI
import Network

// MARK: - Network

@MainActor
final class NetworkMonitor: ObservableObject {
    static let shared = NetworkMonitor()
    @Published private(set) var online = true
    private let monitor = NWPathMonitor()
    private init() {
        monitor.pathUpdateHandler = { path in
            let ok = path.status == .satisfied
            Task { @MainActor in NetworkMonitor.shared.online = ok }
        }
        monitor.start(queue: DispatchQueue(label: "net"))
    }
}
