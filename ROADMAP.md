# Sling Summit roadmap

## Next
- **Endless summit-style Free Ride.** Free Ride becomes an endless mountain in the Frostfield Summit style, built on the fly while you ride: snow waves, kicker jumps over gorges, halfpipes, banked turns and landing targets. It keeps the "how far can you go" goal and the weekly Game Center distance boards (same mountain for everyone each week).
  - Port the course pieces of the Winter Map generator (`handoff/wintermap-v1/.../tools/build_course.py`, `terrain.py`) to Swift as a chunked v2 generator (seeded, deterministic).
  - Build terrain and track meshes at runtime (the summit uses baked USDZ chunks), reusing the World 1/2/3 textures and props.
  - Every generated jump must land: solve kicker exit speeds from the flight path the way `build_course.py` does, and keep a validator test that rides generated chunks with RideSimV2.
- Decide how World 1 uses the summit: keep it as level 1-11, or split World 1 into the designer's seven stretches.

## Later
- Sound and music, haptics on every moment (design § 5).
- 3D Pip on Home and the Wardrobe.
- Real ads (AdMob) in place of the labelled test breaks, before public review.
- Winter-map style mountains for Pinewood Pass and Aurora Ridge.
