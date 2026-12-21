# Sling Summit roadmap

## Next
- **Five levels per world, all on the new mountains.** Levels 1-01…3-10 (the old flat tracks) are too boring (owner, 21 Dec). Each world becomes 5 designer-made formatVersion 2 maps in the style of Frostfield Summit, Frozen Harbor, Timber Mill Run and Crystal Observatory. The owner will ask the map designer for the missing maps; the four delivered maps are already in the game (1-11, 1-12, 2-11, 3-11). When the set is complete: remove the v1 levels from the catalogue, renumber to x-01…x-05, and move the world gates and star counts to 5 levels.
- **Boosters you collect on the track.** Pick-ups placed on the course (and in Free Ride): rocket boosts, magnets, and more (ideas: shield that ignores one hit, coin doubler for 10 s, slow-motion air for tricks, mega-kicker). Needs: new object types in the v2 format and the designer's map kit, models and effects, sim rules (with parity tests), HUD timers.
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
