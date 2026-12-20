# Sling Summit — 3D art package

Answer to `TASK-3D.md`. Gameplay, level files and numbers are untouched: this package is art only.
Start with `previews/` to see the result, then `manifest.json` for the exact size, triangle count, textures and clips of every file.

## What is done

| Part | Status | Where |
|---|---|---|
| A — Pip, rigged, 14 clips, 4 blend shapes, far LOD, 6 sleds | Done | `pip/` |
| B — 14 track objects | Done | `objects/` |
| C — 3 worlds: surfaces, sky, mountain cards, 11 props each incl. landmark, aurora | Done | `worlds/` |
| D — 20 effect textures | Done | `effects/` |
| E — RealityKit renderer (optional) | **Not done** — integration notes below instead | — |
| Previews | Done | `previews/` |

Everything is original work made for this project with the scripts in the `source/` folders. **No third-party assets, models, textures or fonts are included.**

## Conventions (same for every model)

- USDZ, metres, up **+Y**, downhill **−Z**, origin at the ground contact point, centred. Checked on every file by `source/make_manifest.py`.
- One material per model: base colour + roughness. Pip has only those two. A metallic map is added only where a model has metal parts (coin, golden flake, golden sled, oak sled hoops, pad and arch trim, sling and checkpoint fittings, landmark details); an emissive map only where something glows (coin, gem, flake, pads, lamps, landmark windows, crystals).
- Ambient occlusion and the blue fur/snow shading are baked into the base colour, so models look right with one sun and flat ambient light. No outlines.
- Textures are PNG, power of two, packed inside each USDZ and also loose in each `textures/` folder.

## Part A — Pip

- `pip.usdz` — 9,000 triangles, one 1024 texture set, 16 joints, blend shapes `blink`, `smile`, `surprise`, `strain`.
- `pip_lod.usdz` — 1,496 triangles, 256 texture, same skeleton, for the far LOD.
- `pip_<clip>.usdz` — one file per clip, 24 fps, same skeleton, exact names from the brief. Looping: `idle_home`, `loaded_wobble`, `ride_center`, `ride_lean_left`, `ride_lean_right`, `boost`, `wobble`, `wardrobe_pose`. The rest play once.
- Steering: blend `ride_lean_left` ↔ `ride_center` ↔ `ride_lean_right` by steer −1…+1. All three have the same length and phase.
- `sled_<variant>.usdz` — separate mesh, 1.2 m wide. **Attach the sled to Pip's joint `sled`** so it follows launches, spins and wobbles.
- Scarf is its own part with three joints (`scarf_1…3`) already animated in every clip; drive them in code if you want extra flutter with speed.
- Blend shapes are not keyed in the clips. Suggested: `blink` every 3–5 s, `strain` during `pull`, `surprise` on `air_spin` and `wobble`, `smile` on `boost`, `land_clean`, `finish_cheer`.

## Part B — objects

All inside budget (see manifest). Things to know when placing:

- `obj_boostPad`, `obj_crystalPad`, `obj_ramp` have the origin at the **centre of the footprint**. For a level object at distance `d`, place pads at `d + 1.5` and the ramp at `d + 2.0`.
- `obj_log` lies across the track. Scale X between 0.6 and 1.4 for other widths.
- `obj_sling` is skinned: joints `anchor_L`, `anchor_R`, `pouch`. Move `pouch` back up to 2 m and the band stretches.
- `obj_flake` includes its glow card. `obj_coin` and `obj_gem` are meant to spin in code (about +Y).
- `obj_roller`: roll it in code (rotate about X).

## Part C — worlds

Each `worlds/world<N>/` holds: `treeTall`, `treeSmall`, a third tree type (world 1 round tree, world 2 bare tree, world 3 crystal cluster), `rockLarge`, `rockSmall`, a landmark (lodge with string lights / log cabins / observatory dome), `fence`, `trackMarker`, `lamp`, `sign`, `snowbank`, and `textures/`:

- `tex_<world>_snow|packed|deep|ice|snowbank.png` — 512, tileable, about 6 m per tile.
- `tex_<world>_sky.png` — 2048×1024 equirect sky.
- `tex_<world>_mountains_far|mid|near.png` — 2048×512 with alpha, for three card layers.
- `tex_world3_aurora_1|2.png` — scroll U at two different speeds on a card high in the sky (additive).

## Part D — effects

`fx_spray_small/large`, `fx_speedline`, `fx_trail_boost` (blue), `fx_trail_crystal` (violet), `fx_hit_puff_2x2` (4 frames), `fx_trick_sparkle`, `fx_coin_sparkle`, `fx_flake_burst`, `fx_confetti_4x2` (8 pieces), `fx_sunburst`, `fx_snow_near/mid/far`. Extras: `fx_glow_gold/blue/violet/warm` (additive glow cards), `fx_blob_shadow`, `fx_chevron_scroll` (scroll V on pads).

## Integration notes (in place of Part E)

1. Load `pip.usdz` once, load each clip file and take its `AnimationResource`; all share the skeleton.
2. Track point → world: `(x, elevation(d), −d)` as in the brief. Tile the surface textures along the track.
3. Fog: preview frames use light haze from 12 m (max 22 %) and full fog 80 → 140 m, in the fog colours below. Mountain cards and sky are unfogged.
   World 1 `#DDEEFB`, world 2 `#F6D3C2`, world 3 `#27508F`.
4. Light: one sun plus soft ambient. World 3 needs brighter ambient (models are light-coloured so they read at night).
5. Put `fx_blob_shadow` under Pip and obstacles if real-time shadows are too costly.

## Simplified or different from the brief

- **Log end caps are orange/white, not red/white.** The brief asks for red-white caps but also says obstacles are never red; the rule won. The snowman's scarf stays the only red. *Owner decision if you prefer red caps.*
- **Oak sled is a wooden ring with iron hoops**, not a long toboggan, so Pip's seated pose, the 1.2 m hitbox and all clips work unchanged across sleds.
- **Oak sled is 1.24 m wide** over its iron hoops (the others are 1.20 m). The hitbox stays 1.2 m in code.
- **Sizes in `manifest.json` are the full visual bounds**, decoration included, so some are larger than the gameplay size in the brief: ramp 4.2 m wide with side rails, flags and snow (ride surface 3.0 × 4.0 × 1.1), snowman 2.0 m with stick arms (body 1.4), flake 2.4 m with its glow card (flake 1.4), finish arch 13.8 m with snow at the feet (opening 13 m), crystal pad 3.1 m with crystals (pad 2.4). Collision sizes stay as in the game code.
- **World 2 landmark (three cabins) is 3,828 triangles.** The brief sets no budget for landmarks; one is on screen at a time.
- **Scarf tail** sits on Pip's left and streams back when riding, so it is visible from the chase camera.
- **One USDZ per clip** rather than all clips in one file (allowed by the brief).
- The finish arch pillars are coral/white; the arch is not an obstacle.

## Not done / not verified

- Part E (Swift renderer) is not included.
- **Nothing was loaded on a device or in RealityKit / Xcode.** Models were built and rendered in Blender on a CPU-only machine and the USDZ files were read back with Pixar's USD library (structure, axes, units, skeleton, clips, blend shapes, textures). First step for the developer: open `pip.usdz` and one clip in Reality Composer Pro or Quick Look and confirm skinning and clips play.
- Game-camera previews are offline renders. Real-time lighting will be flatter; the baked shading is there to compensate.
- Spray, trails and falling snow are textures only; particle behaviour is for the developer.
- Tested in previews at 1179×2556 only (not SE or Pro Max aspect).

## Previews

- `pip_turnaround.png` — front, ¾, back, ¾ back; `pip_clips.png` — all 14 clips (start / middle / end); `pip_faces_and_sleds.png`.
- `objects_distance_1.png`, `objects_distance_2.png` — every object close up, and at 20 m and 60 m from the game camera in fog. The brief asks for 1 m: the game camera cannot see the ground 1 m ahead, so that column is a close-up instead.
- `game_world1_1-04.png`, `game_world2_2-02.png`, `game_world3_3-02.png` — game-camera frames, Pip at 66 % of frame height.
- `compare_world1.png` — design reference, current build, new 3D side by side; `compare_all_worlds.png`.

## Rebuilding

`source/` folders contain the `.blend` files; `source/scripts/` at the package root has the Python that generated everything (Blender 5.x as a Python module: `pip install bpy`). Run `build_textures.py`, `build_pip.py`, `build_objects.py`, `build_worlds.py`, then the preview scripts and `make_manifest.py <package>`.
