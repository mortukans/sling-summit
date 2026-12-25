// SlingSummitApp.swift
// Sling Summit — app entry, navigation and the root view.

import SwiftUI

@main
struct SlingSummitApp: App {
    @StateObject private var store: GameStore
    @StateObject private var router = Router()

    init() {
        let cfg = LaunchConfig.shared
        if cfg.uiTest {
            _store = StateObject(wrappedValue: GameStore(inMemory: true, seed: SeedSaves.make(cfg.seed, catalog: .shared)))
        } else {
            _store = StateObject(wrappedValue: GameStore())
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(router)
                .preferredColorScheme(.dark)
                .statusBarHidden(router.hideStatusBar)
        }
    }
}

enum Route: Equatable {
    case splash, home, levels, loading(RideMode), ride(RideMode), shop, wardrobe, settings
}

enum Overlay: Equatable, Identifiable {
    case upgrade(UpgradeKind), levelCard(String), paywall, purchaseSuccess(String), daily, chest(String), offline(String), error(ErrorInfo)
    var id: String {
        switch self {
        case .upgrade(let k): "upgrade.\(k.rawValue)"
        case .levelCard(let id): "card.\(id)"
        case .paywall: "paywall"
        case .purchaseSuccess(let p): "success.\(p)"
        case .daily: "daily"
        case .chest(let id): "chest.\(id)"
        case .offline(let w): "offline.\(w)"
        case .error(let e): "error.\(e.title)"
        }
    }
}

struct ErrorInfo: Equatable {
    var title: String
    var message: String
    var retryTitle = "Retry"
    var actionTitle = "OK"
}

@MainActor
final class Router: ObservableObject {
    @Published var route: Route = .splash {
        didSet {
            // Leaving a running ride pays it at once. Under a full-screen ad (free box message) RideView never hears of the change.
            if case .ride = oldValue, route != oldValue { RideController.running?.quitRide() }
        }
    }
    @Published var overlay: Overlay? = nil
    var hideStatusBar: Bool { if case .ride = route { true } else { false } }

    func go(_ r: Route) {
        withAnimation(.easeInOut(duration: 0.25)) { overlay = nil; route = r }
    }
    func show(_ o: Overlay) { withAnimation(SSMotion.sheet) { overlay = o } }
    func dismiss() { withAnimation(.easeOut(duration: 0.2)) { overlay = nil } }

    /// Start a level through the loading card (screen 27).
    func play(_ mode: RideMode) { go(.loading(mode)) }
}

struct RootView: View {
    @EnvironmentObject var store: GameStore
    @EnvironmentObject var router: Router
    @ObservedObject var ads = AdService.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var started = false

    var body: some View {
        ZStack {
            Color(hex: 0x0B1B3A).ignoresSafeArea()
            content
                .transition(.opacity)
            if let o = router.overlay {
                OverlayHost(overlay: o)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .move(edge: .bottom)), removal: .opacity))
                    .zIndex(10)
            }
            if let p = ads.showing {
                TestAdView(placement: p).zIndex(20).transition(.opacity)
            }
        }
        .onAppear {
            guard !started else { return }          // again after every full-screen ad: that is no new start of the app
            started = true
            AppParts.start(store: store)
            PurchaseService.shared.start()          // after AppParts: purchases go into its store
            // a tap on the free box message; a paused ride is paid by RideView when it closes
            FreeBoxNotifications.onOpen = { if router.route != .splash { router.go(.home) } }
            store.startSession()
            RideController.payLeftover(into: store)        // a ride the app was closed in
            ScreenJump.apply(store: store, router: router)
        }
        .onChange(of: scenePhase) { _, p in if p != .active { RideController.running?.appWentAway() } }
        .task { if store.save.tutorialDone { await AdService.shared.prepare() } }
        .onChange(of: store.save.tutorialDone) { _, done in if done { Task { await AdService.shared.prepare() } } }
    }

    @ViewBuilder private var content: some View {
        switch router.route {
        case .splash: SplashView()
        case .home: HomeView().opensWaitingChest()
        case .levels: LevelsView()
        case .loading(let m): LoadingView(mode: m)
        case .ride(let m): RideView(mode: m).id(rideKey(m))
        case .shop: ShopView()
        case .wardrobe: WardrobeView()
        case .settings: SettingsView()
        }
    }

    private func rideKey(_ m: RideMode) -> String {
        switch m { case .level(let l): "lvl.\(l.id)" }
    }
}

/// Dimmed backdrop + the overlay card.
struct OverlayHost: View {
    let overlay: Overlay
    @EnvironmentObject var router: Router
    var body: some View {
        ZStack {
            SSColor.ink.opacity(0.55).ignoresSafeArea()
                .onTapGesture { if dismissable { router.dismiss() } }
                .accessibilityHidden(true)
            switch overlay {
            case .upgrade(let k): UpgradeSheet(kind: k)
            case .levelCard(let id): LevelCardView(levelId: id)
            case .paywall: PaywallView()
            case .purchaseSuccess(let p): PurchaseSuccessView(productId: p)
            case .daily: DailyRewardsView()
            case .chest(let id): ChestOpenView(levelId: id)
            case .offline(let what): OfflineView(what: what)
            case .error(let e): ErrorCardView(info: e)
            }
        }
    }
    private var dismissable: Bool {
        switch overlay { case .upgrade, .levelCard, .offline, .error: true; default: false }
    }
}

/// UI tests and screenshot runs open a screen directly (-screen NN).
enum ScreenJump {
    @MainActor static func apply(store: GameStore, router: Router) {
        let cfg = LaunchConfig.shared
        // no -screen: the splash decides (first launch goes straight into the Level 1 tutorial)
        guard let code = cfg.screen else { return }
        let lvl = store.catalog.level(cfg.rideLevel ?? "") ?? store.catalog.levels[0]
        router.route = .home
        switch code {
        case "01": router.route = .splash
        case "02", "03", "08", "09", "10", "10a", "10c", "11", "12", "13", "13b", "14", "15": router.route = .ride(.level(lvl))
        case "04": break
        case "05": router.overlay = .upgrade(.sled)
        case "06": router.route = .levels
        case "07": router.route = .levels; router.overlay = .levelCard(lvl.id)
        case "19": router.route = .shop
        case "20": router.route = .wardrobe
        case "21": router.overlay = .paywall
        case "22": router.overlay = .purchaseSuccess(Products.clubYearly)
        case "23": router.overlay = .daily
        case "24": router.overlay = .chest(lvl.id)
        case "25": router.route = .settings
        case "27": router.route = .loading(.level(lvl))
        case "28": router.overlay = .offline("Shop")
        case "90", "91": router.route = .settings; GearTestScene.open(code)
        case "29": router.overlay = .error(ErrorInfo(title: "Video not ready", message: "We couldn't load a bonus video. Your coins are safe.", retryTitle: "Retry", actionTitle: "Collect"))
        default: break
        }
    }
}
