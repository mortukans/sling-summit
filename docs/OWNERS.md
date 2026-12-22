# Who owns what (build A and build B)

Every Swift file has exactly one owner. Only the owner edits it. Need a change in someone else's file? Write it in your
report as "Change request" with the exact text; the lead passes it on. New files: yours, in the folder named here.
Paths are under `app/SlingSummit/` unless they start with `app/`.

| Agent | Files |
|---|---|
| **Lead** | `App/SlingSummitApp.swift`, `App/AppParts.swift`, `Core/LaunchConfig.swift`, `Core/LevelCatalog.swift`, `Core/MapList.swift`, `Core/LevelModel.swift`, `Core/GameConstants.swift`, `Maps/MapExtras.swift`, `Game/Ride3D.swift`, `Screens/SplashView.swift`, `UI/Components.swift`, `UI/Kit.swift`, `UI/Theme.swift`, `UI/SharedCards.swift`, `app/SummitRules/…/GameEvents.swift`, this file |
| **Build keeper** | `app/project.yml`, `Info.plist`, `Resources/` (asset folders), `.github/workflows/`, `app/fastlane/` |
| **1 Save** | `Core/SaveData.swift`, `Core/GameStore.swift`, `Core/GameStore+Maps.swift`, `Core/SeedSaves.swift`, `Core/Rewards.swift`, `app/SummitRules/` `MapEconomy.swift`, `SaveFile.swift`, `SaveModel.swift`, `SaveWallet.swift`, `Core/EconomyDownloads.swift`, `Package.swift` and `Tests/`; `app/SlingSummitTests/` and `app/SlingSummitUITests/` (others add their own NEW test files) |
| **2 Ride** | `Core/TrackV2.swift`, `Core/RideState.swift`, `Core/BotPlanner.swift`, `Core/CourseV2.swift` (build A), `Game/RideController.swift`, `app/SummitRules/…/RunningRide.swift` |
| **3 Ride screen** | `Screens/RideView.swift`, `Screens/RideMechanicsOverlay.swift`, `Game/RideController+HUD.swift`, `Game/RunSummary.swift`, `Screens/` `RideHUD`, `RideLaunch`, `RideFlipLayer`, `ResultsCard`, `ResultParts`, `LevelCompleteCard`, `SecondPushCard`, `WaitingChest` |
| **4 Home** | `Screens/HomeScreens.swift` (Home + upgrade sheet), `Game/HomeDiorama.swift`, `UI/UpgradeCard.swift`, `Core/GearText.swift`, `app/SummitRules/…/FreeBox.swift`, `Core/FreeBoxNotifications.swift`, `Core/FreeBoxGift.swift`, `Screens/FreeBox….swift` |
| **5 Gear** | `Game/Art3D.swift`, `Game/HomeDiorama+Gear.swift`, `Game/Ride3D+Rider.swift`, `Game/Ride3D+Sling.swift`, `Game/Ride3D+Bursts.swift`, `Game/GearMotion.swift`, `Game/GearEffects.swift` (build B), `Game/GearTestScene.swift`, `Screens/WardrobeStage.swift`, `app/SummitRules/…/GearLooks.swift` |
| **6 Picture** | `Game/RideAtmosphere.swift`, `Game/Ride3D+Effects.swift`, `Game/Ride3D+Camera.swift`, `Game/TrailRibbon.swift`, `Game/SnowLook.swift`, `Game/Ride3D+Objects.swift` (build A) |
| **7 Menus** | `Screens/MapScreens.swift`, `Screens/ShopScreens.swift`, `Screens/MiscScreens.swift`, `Screens/PauseCard.swift`, `Screens/LoadingView.swift`, `Core/Skins.swift`, `Core/Products.swift`, `Core/PurchaseService.swift`, `Core/PurchaseLedger.swift`, `Screens/MenuParts.swift` |
| **8 Sound** | `Core/GameSound.swift`, `Core/SoundRules.swift`, `Core/SoundEngine.swift`, `Core/HapticPlayer.swift` |
| **9 Ads and tracking** | `Core/Ads.swift`, `Core/AdsParts.swift`, `Core/Tracking.swift`, `Core/NetworkMonitor.swift`, `Screens/TestAdView.swift`, `app/SummitRules/…/PlayNumbers.swift`, `Screens/NumbersPage.swift`, `PrivacyInfo.xcprivacy`, `docs/privacy.html` |
| **10 Hard rules** | `Core/RideSimV2+Hard.swift`, `Game/Ride3DMechanics.swift`, `Screens/RescueOverlay.swift`, `app/SummitRules/…/HardMapRules.swift`, `HardRide.swift`; on **build-b** also `Core/TrackV2.swift`, `Core/CourseV2.swift`, `Game/Ride3D+Objects.swift` |
| **11 Map loading** | `Game/MapStreamer.swift`, `Game/RideLook.swift`, new `Core/MapDownloads.swift` |
| **12 / 13 / 14** | `Maps/Clockwork/` / `Maps/Boiling/` / `Maps/Storm/` (one line each in `Maps/MapExtras.swift` is added by the lead) |

## Where the parts meet

- **Map id** = `summit harbor timber aurora express` (build B: `clockwork boiling stormridge`). It is `CourseV2.MapInfo.dir`,
  `Level.mapID`, `RideController.mapID`, and the name used in `economy/`, `gear/`, `Sounds/`. The old **level ids**
  (`1-11`, `1-12`, `2-11`, `3-11`, `4-11`) stay for stars, best distance, card art and test arguments.
- **Save:** views use `GameStore` (`store.map(id)`, `store.change(id) {…}`, `store.buy(_:on:)`, `store.price(_:on:)`,
  `store.currentMap`, `store.freeBox`, `store.coins(forRides:on:)`); code without a store uses `AppParts.saves`.
- **Videos the player chooses:** only `AppParts.videos` (`isReady`, `play(_:)`). Club members get `true` at once.
- **Events:** `GameEvents.shared.post(…)`; listeners use `listen { … }` once at app start. Whoever makes something happen posts it, once. Nobody calls `Sound` or `Haptic`
  directly any more: agent 8 plays everything from events. Remove such calls from your own files when you post the event.
- **Every frame:** `GameEvents.shared.listenFrames { … }` gets a `RideFrame`; `RideController.lastFrame` is the last one.
- **End of a ride:** only `RideController.finishRide()` (and `quitRide()` from Pause), once per ride.
- **Home gear:** agent 4 calls `HomeDiorama.showGear(map:slingLevel:sledLevel:)` and `playNewLook(_:)`; agent 5 fills them.
- **Maps 6–8:** `mapExtras(for:)` returns an object with `load(in:)`, `update(_:in:)`, `unload()`.
- **Levels 6–8 rules:** `RideSimV2.hardRide`, called by `hardBefore` / `hardAfter` around each step.
- **Rescue:** `RideController.Phase.rescue` and the empty `RescueOverlay` (agent 10).
- The UI-test screens (`-screen NN`, `-seed`, `-ride`, `-at`) must keep working: they are how we see the app without a Mac.
