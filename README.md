# Sling Summit

Portrait iPhone game for one thumb: Pip the polar bear cub is launched from a giant
slingshot and steers a snow tube down the mountain. 30 hand-built levels in 3 worlds
plus an endless Free Ride. Native SwiftUI + SpriteKit, iOS 17+.

- `handoff/` — the designer's package (not in git): design doc, 29 screens, levels, starter code.
- `app/` — XcodeGen project (`project.yml`), generated on the GitHub macOS runner.
  - `Core/` — level model, `RideSim` (60 Hz fixed step, port of the designer's `levelkit.py`),
    validator bot, Free Ride generator, economy, save (local JSON + iCloud key-value).
  - `Game/` — `RideScene` (2.5D chase-camera renderer using the designer's art as sprites),
    `RideController` (launch, steering, HUD, results).
  - `Screens/` — every screen from the hand-off, numbered 01–29.
- `tools/art/build-art.mjs` — renders all images from the designer's SVGs into the asset catalog.
- `tools/asc/` — App Store Connect API helpers (bundle id, testers, iCloud).
- CI: `.github/workflows/ios-ci.yml` (unit tests = the 12 level rules + sim vs reference,
  UI tests save a screenshot of every screen), `testflight.yml` (manual upload).

Launch arguments for screenshots: see `app/SlingSummit/Core/LaunchConfig.swift`.
