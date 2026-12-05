# Vector (Godot 4)

A fast, physics-based first-person rooftop parkour and portal-traversal game built in **Godot 4.7** (Forward Plus + Jolt Physics). Inspired by *Mirror's Edge* and *Portal*, **Vector** pairs grounded momentum-driven movement (flow, auto-vaults, skill rolls, wallruns, and wall-kicks) with directional portal placement across a 9-stage rooftop campaign.

---

## Parkour & Portal Controls

| Action | Key / Input | Description |
|---|---|---|
| **Move** | <kbd>W</kbd> <kbd>A</kbd> <kbd>S</kbd> <kbd>D</kbd> / Arrow Keys | Ground movement and air steering. Moving continuously forward builds **Momentum (Flow)** up to 100%. |
| **Look** | Mouse | First-person camera with dynamic FOV, head-bob, and a center Runner Dot crosshair. |
| **Sprint (Toggle)** | <kbd>Shift</kbd> | Toggles sprint mode, raising top ground speed from `6.2 m/s` (jog) to `10.2 m/s` (sprint). |
| **Jump** | <kbd>Space</kbd> | Ground jump with `0.15s` coyote time and `0.16s` jump buffer. |
| **Slide / Crawl** | <kbd>Ctrl</kbd> or <kbd>C</kbd> | While moving forward with >30% flow, slides at `11.5 m/s` under low ducts. Automatically stays crouched and lets you crawl out (`2.5 m/s`) if speed drops under an obstacle. |
| **Auto-Vault / Mantle** | Move toward a ledge | Automatically vaults over reachable obstacles (`0.30–1.30 m` on ground, up to `1.75 m` in air or during a wall jump) while carrying your horizontal speed. |
| **Skill Roll** | <kbd>Ctrl</kbd> or <kbd>C</kbd> before impact | Absorbs high-drop landings (`> 9.0 m/s` vertical speed, `0.32s` buffer) into a forward roll that preserves `85%` flow. |
| **Hard Landing** | Fail to roll a high drop | Stumbles on impact for `0.65s`, resetting momentum to `0%`. |
| **Wall Jump & Turn-Kick** | <kbd>Space</kbd> facing a wall | Climbs up a vertical wall once per surface contact. Press <kbd>Space</kbd> again while on the wall to **Wall Turn & Kick** away with a smooth camera turn. |
| **Wallrun** | Jump alongside a vertical wall | Runs horizontally along a wall (at ≥30% flow) with `±14°` camera tilt and `±110°` free-look. |
| **Wall-Boost** | <kbd>Space</kbd> on or into a side wall | Launches in the direction you are aiming with a brief speed boost (`+2.5 m/s`) and outward clearance. |
| **Place Cyan Portal** | <kbd>Left Click</kbd> or <kbd>Q</kbd> | Fires the **Cyan** portal onto valid surfaces (up to `60 m`). |
| **Place Purple Portal** | <kbd>Right Click</kbd> | Fires the **Purple (Magenta)** portal onto valid surfaces (up to `60 m`). |
| **Swap / Recolor Portals** | Shoot an open portal with the opposite color | Aiming directly at an existing portal opening with the opposite color swaps the two ends in place (or recolors a single unlinked portal). |
| **Respawn at Checkpoint** | <kbd>R</kbd> | Instantly respawns at the last activated rooftop checkpoint (falling below `y = -15` also respawns). |
| **Pause Menu** | <kbd>Esc</kbd> | Releases mouse capture and opens Pause / Resume / Restart controls. |

---

## Core Mechanics

### Momentum (Flow) & Vector HUD
- Running forward builds **Flow** (`0% → 100%`), scaling ground speed from `4.8 m/s` (walk) to `6.2 m/s` (jog) or `10.2 m/s` (sprint) and widening camera FOV (`75°` → `88°` sprint → `93°` slide/roll).
- The **Vector Flow Meter** (`art/vector_hud.gd`) renders live horizontal speed (`m/s`) and a 20-notch Flow bar in the bottom-left corner, alongside contextual mid-air action prompts (`[CTRL] TIMED PARKOUR ROLL!`, `[SPACE] WALL-BOOST`, `[SPACE] WALL TURN & KICK`), run timer, checkpoint progress, and Runner Bag count (`scripts/hud.gd`).

### Portal Traversal & Directional Portal Walls
- **Surface Validation (`scripts/portal_gun.gd`)**: Portals anchor only on `portal_surface` geometry (`|normal.y| ≤ 0.4`) where a full `1.8 m × 2.73 m` frame fits flat against the wall (`0.45s` cast cooldown). Invalid shots trigger a feedback sound.
- **Velocity & Orientation Conservation (`scripts/portal.gd`)**: Stepping through a linked portal rotates both your velocity vector and facing yaw from the entry normal to the exit normal (with a minimum `1.5 m/s` outward push, `1.1 m` exit clearance, and `250 ms` anti-ping-pong cooldown), preserving airborne speed (`preserve_air_speed`).
- **Directional Portal Walls (`scenes/directional_portal_wall.tscn`)**: Amber-framed walls with **one fixed opening** labeled `PORTAL SIDE`. Shoot *any* face—front, back, sides, or frame—and the portal opens on the marked `PORTAL SIDE` face. Arrow cues and the rear `BackStatus` readout (`SHOOT FRAME` / `CYAN PLACED` / `PURPLE PLACED`) show the active portal color for blind and sideways transfers.
- **Rooftop Bulkheads (`scenes/rooftop_bulkhead.tscn`)**: Pre-configured portal-ready rooftop structures in the `portal_surface` group.

### Route Gates & Environmental Obstacles
- **Route Gates (`scripts/route_gate.gd`)**: Locked sliding barriers linked to specific checkpoints. Activating all required scanner/sector checkpoints slides the gate open (`OPEN`) to unlock the final route or extraction door.
- **Springboard AC Units (`scenes/ac_unit.tscn`)**: Industrial HVAC units that can be vaulted or stepped onto to launch across large gaps (`12.5 m/s` horizontal boost, `7.0 m/s` vertical lift, `100%` flow).
- **Falling / Crumbling Platforms (`scenes/falling_platform.tscn`)**: Shake on contact for `0.8s` before dropping out and respawning `3.2s` later.
- **Slide Vent Ducts (`scenes/vent_duct.tscn`)**: Low overhead ducts requiring a sprint slide (or crouch-crawl) underneath.
- **Balance Pipes (`scenes/balance_pipe.tscn`)**: Narrow steel conduits spanning rooftop chasms.
- **Wallrun Panels (`scenes/wallrun_panel.tscn`)**: Vertical running surfaces placed across alleyway gaps.
- **Checkpoints (`scenes/checkpoint.tscn`)**: Rotating beacons that shift from red to cyan when reached, saving spawn position/orientation and acting as sector scanners for Route Gates.
- **Runner Bags (`scenes/collectible.tscn`)**: Hidden courier bags tracked per level in the HUD and Run Completed screen.
- **Extraction Door (`scenes/finish_goal.tscn`)**: Completes the stage, displays Time / Runner Bags / Falls, and reveals **NEXT LEVEL** when more campaign stages remain.
- *(Additional Prefabs)*: `scenes/moving_platform.tscn` (oscillating ferry platform with dock pauses), `scenes/boost_pad.tscn`, and `scenes/jump_pad.tscn` are also included in `scenes/`.

---

## Campaign Progression (`scripts/game_manager.gd`)

The game starts in `scenes/tutorial.tscn` and advances sequentially through **9 campaign stages** via the **NEXT LEVEL** button on the victory screen:

1. **Parkour Tutorial (`scenes/tutorial.tscn`)**: Introduces ground movement, jumping, high-drop rolls, vent slides, AC springboards, wallruns, balance pipes, checkpoints, and Runner Bags.
2. **Antenna Ascent (`scenes/antenna_ascent.tscn`)**: Multi-tier climb practicing double auto-vaults, vertical wall jumps, and springboard rooftop leaps.
3. **Portal Tutorial (`scenes/portal_tutorial.tscn`)**: Introduces `DirectionalPortalWall` placement, linked traversal, tic-tac parapet climbs, wallrun panels, and balance pipes.
4. **Bearing Run (`scenes/bearing_run.tscn`)**: Teaches "round the wall" back-face portal shots and sideways rooftop transfers.
5. **Skyline Relay (`scenes/skyline_relay.tscn`)**: Combines elevated climbs, long-range directional portal links, antenna overpasses, and a summit springboard lift.
6. **Glass Run (`scenes/glass_run.tscn`)**: Fast-flowing course linking slide-into-drop rolls, wallrun panels, multi-turn rooftop gaps, and directional portals.
7. **Signal Exchange (`scenes/signal_exchange.tscn`)**: Chained directional portal transfers across upper/lower antenna spans and service roofs.
8. **Loop Station (`scenes/loop_station.tscn`)**: Four-sector (`N`, `E`, `S`, `W`) perimeter run featuring crumbling platforms, wallruns, and portals to unlock a `RouteGate`.
9. **Phase Lock (`scenes/phase_lock.tscn`)**: Hub-and-annex puzzle course requiring portal trips to scan both the West and East Archives (plus aiming through a central optical window) to open the final `RouteGate`.

*Additional standalone / prototype scenes in `scenes/`*: `main.tscn` (classic rooftop course with `RooftopBulkhead` portal surfaces), `upper_relay.tscn`, `switchyard.tscn`, and `freight_descent.tscn`.

---

## Visuals, Character Rig & Audio

### Runner Rig & Art Dressing (`art/`)
- **First-Person & Full-Body Visuals (`art/runner_visuals.gd`)**: Combines a full `vector_runner.glb` body (casting grounded shadows and driving the full-body camera through skill rolls) with separate first-person left glove (`left_glove.glb`) and right portal-emitter gauntlet (`right_gauntlet.glb`) viewmodels that dynamically brace on landings/slides, reach toward walls on wallruns/climbs/vaults, and emit muzzle pulses/sparks (`art/vector_fx.gd`) when firing portals.
- **Rooftop Architecture (`art/rooftop_art.gd`, `art/rooftop_dressing.gd`)**: Adds procedural skyline buildings, rooftop numbers, panel finish shaders (`art/shaders/panel_finish.gdshader`), and custom 3D prop replacements without altering gameplay collision.
- **Optional Art Review Helpers**: Enabling `review_helpers` on the `RooftopArt` node exposes <kbd>F</kbd> (cast FX preview), <kbd>V</kbd> (third-person orbit review camera), <kbd>G</kbd> (cycle Korsa Interceptor guard animations), and a `VIEW RUNNER` inspection toggle in the Pause menu.

### Hybrid Sound System (`scripts/sound_manager.gd`)
Uses a 16-player audio pool with recorded sound banks under `res://sfxs/` (loaded via `ResourceLoader.list_directory` for export compatibility) plus procedural WAV fallbacks:
- **Recorded SFX Banks**: Surface-matched walking and running footsteps, wallrun/wall-climb steps and hits, jump/springboard take-offs, soft and hard landings, rolling, sliding, trimmed ledge grab/mantle hand contacts, cyan/magenta portal shots, invalid-surface buzz, portal exit whoosh, and victory fanfare.
- **Procedural Fallbacks**: Synthesized tones and noise cues for checkpoints, Runner Bag pickups, pad boosts, and crumbling platforms.
- **Attributions**: Listed in [`sfxs/Attribution List.txt`](sfxs/Attribution%20List.txt) (Zapsplat, Portal 2 placeholder SFXs by Valve, Victory SFX by NCSFX).

---

## Developer Notes

### Portal Walls in Custom Levels
- **Free-Placement Walls**: Add any solid wall on collision layer `1` to the `portal_surface` group (or instance `scenes/rooftop_bulkhead.tscn`). Leave room for the full `1.8 m × 2.73 m` portal frame and keep space in front of each opening clear. Because portals carry exit momentum into the air, aim destination walls toward a clear landing.
- **Directional Walls**: Instance `scenes/directional_portal_wall.tscn` and rotate the node so its **PORTAL SIDE** face points toward the intended landing.

### Rebuilding Runner Animations
Quaternius's CC0 [Universal Animation Library](https://quaternius.itch.io/universal-animation-library) (idle, walk, jog, sprint, roll) and [Universal Animation Library 2](https://quaternius.itch.io/universal-animation-library-2) (slide entry and loop) are retargeted onto Vector's skeleton in `res://art/animations/quaternius_runner.res`.

To rebuild the animation resource from the extracted Standard GLBs ([Library 1](https://opengameart.org/content/universal-animation-library), [Library 2](https://opengameart.org/content/universal-animation-library-2)) after importing the project in Godot:

```sh
godot --headless --path . --script res://art/animations/retarget_quaternius.gd -- \
  /path/to/AnimationLibrary_Godot_Standard.glb /path/to/UAL2_Standard.glb \
  res://art/animations/quaternius_runner.res
```
