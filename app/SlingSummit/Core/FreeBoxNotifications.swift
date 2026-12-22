// FreeBoxNotifications.swift
// Sling Summit — one local message per taken box: "Your free box is ready." Quiet from 21:00 to 9:00 (FreeBox.fireDate).
// The sound notify.caf is in the main folder of the app. Owner: agent 4 (docs/OWNERS.md)
//
// App start: FreeBoxNotifications.start(store:). From then on it follows the save by itself: a taken box, the switch in
// Settings (`freeBox.messagesOn`), a reset. Nothing else has to call it.

import Combine
import UIKit
import UserNotifications

@MainActor
enum FreeBoxNotifications {
    enum Permission: Equatable { case notAsked, allowed, refused }

    /// The player tapped the message: open Home. Set by RootView, which owns the router.
    static var onOpen: (() -> Void)?

    private static let delegate = FreeBoxNotificationDelegate()
    private static weak var store: GameStore?
    private static var planning: Task<Void, Never>?
    private static var following: AnyCancellable?

    /// Once at app start.
    static func start(store: GameStore) {
        self.store = store
        guard following == nil else { return }
        #if TESTER_MAX
        _ = FreeBoxTester.apply()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { if FreeBoxTester.apply() { plan() } }
        }
        #endif
        // @Published tells before the change; one step later on the main queue the store has the new value
        following = store.$save.map(\.freeBox).removeDuplicates().dropFirst().receive(on: DispatchQueue.main).sink { _ in
            MainActor.assumeIsolated { wake() }
        }
        UNUserNotificationCenter.current().delegate = delegate
        for name in [UIApplication.didBecomeActiveNotification, .NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { wake() }
            }
        }
        wake()
    }

    /// Launch, every return to the app, a changed clock or box: setting the clock neither locks nor opens the box, and the
    /// message follows the box (the player may just have allowed messages in the Settings app).
    private static func wake() {
        guard let store else { return }
        var box = store.freeBox
        FreeBox.repairClock(&box, clock: DeviceClock.read())
        if box != store.freeBox { store.freeBox = box }
        plan()
    }

    /// Plans the one message for the last taken box, or removes it. Safe to call as often as you like.
    private static func plan() {
        guard let box = store?.freeBox, !LaunchConfig.shared.uiTest else { return }
        planning?.cancel()
        planning = Task { await schedule(box) }
    }

    private static func schedule(_ s: FreeBoxSave) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [FreeBox.notificationID])
        center.removeDeliveredNotifications(withIdentifiers: [FreeBox.notificationID])
        guard s.messagesOn, let last = s.lastTaken else { return }
        let date = FreeBox.fireDate(taken: last)
        guard date > .now else { return }                       // ready already: silent until the next box is taken
        let allowed = await permission() == .allowed
        guard allowed, !Task.isCancelled else { return }        // a newer plan() replaced this one
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Sling Summit")
        content.body = String(localized: "Your free box is ready. Pip is guarding it.")
        content.sound = UNNotificationSound(named: UNNotificationSoundName("notify.caf"))
        // moved out of the quiet hours: 9:00 on the phone's own clock, also after a flight. By day: exactly when it is ready.
        let trigger: UNNotificationTrigger
        if let nine = FreeBox.morning(taken: last) {
            trigger = UNCalendarNotificationTrigger(dateMatching: nine, repeats: false)
        } else {
            trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
        }
        try? await center.add(UNNotificationRequest(identifier: FreeBox.notificationID, content: content, trigger: trigger))
    }

    // MARK: Permission

    static func permission() async -> Permission {
        if LaunchConfig.shared.uiTest { return .notAsked }
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .notDetermined: return .notAsked
        case .denied: return .refused
        default: return .allowed
        }
    }

    /// The iOS question. iOS shows it only once, ever: call it only after our own card said yes.
    static func askSystem() async -> Bool {
        if LaunchConfig.shared.uiTest { return true }           // no system window in screenshot runs
        let ok = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        if ok { plan() }
        return ok
    }

    static func openSettings() {
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

/// iOS shows no banner while the app is open unless you ask for it here: for the free box we don't.
final class FreeBoxNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler(notification.request.identifier == FreeBox.notificationID ? [] : [.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.notification.request.identifier == FreeBox.notificationID {
            Task { @MainActor in FreeBoxNotifications.onOpen?() }
        }
        completionHandler()
    }
}
