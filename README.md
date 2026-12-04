# Mirror's Edge Rooftop Parkour (Godot 4)

A grounded, physics-based first-person parkour game inspired by *Mirror's Edge*. Emphasizes momentum (flow), real-life human movement limits, ledge mantling, skill rolls, and the iconic stark white & Runner Red rooftop aesthetic.

---

## 🎮 Parkour Controls

| Action | Key / Input | Description |
|---|---|---|
| **Move** | <kbd>W</kbd> <kbd>A</kbd> <kbd>S</kbd> <kbd>D</kbd> | Ground movement. Running continuously forward builds **Momentum (Flow)**. |
| **Look** | Mouse | First-person camera with authentic Runner Dot to prevent motion sickness. |
| **Jump** | <kbd>Space</kbd> | Jump distance scales with forward momentum (no arcade double jumps!). |
| **Sprint** | Press <kbd>Shift</kbd> | Toggles sprint mode. Keep moving forward to build flow up to 10.2 m/s. |
| **Slide** | Press / Hold <kbd>Ctrl</kbd> or <kbd>C</kbd> | Slide under low ventilation ducts and pipes while sprinting. |
| **Auto-vault** | Move toward a reachable ledge or low obstacle | Vaults automatically when the path and landing are clear. |
| **Skill Roll** | Press <kbd>Ctrl</kbd> before high drop impact | Braces through a forward roll, absorbing impact and preserving sprint momentum. |
| **Hard Landing** | Fail to roll from high drop | Impact slam and stumble immobilizes the runner for 0.65s and resets momentum. |
| **Wall Jump** | Press <kbd>Space</kbd> against a wall while airborne | Rise once per wall contact. Press <kbd>Space</kbd> again to kick away as the camera turns. |
| **Wallrun** | Jump alongside a vertical wall with momentum | Run along the wall and look around with the mouse. |
| **Wall-Boost** | Press <kbd>Space</kbd> during a wallrun or just before reaching a side wall | Launches in the direction you aim, with a brief speed boost and clearance from the wall. |
| **Place portals** | Left click or <kbd>Q</kbd> for cyan, right click for purple | Link two marked walls. Shoot an existing opening with the opposite color to swap the ends, or recolor a single opening. |
| **Restart Checkpoint** | <kbd>R</kbd> | Respawns instantly at the current rooftop checkpoint. |
| **Pause Menu** | <kbd>Esc</kbd> | Releases mouse and opens the pause menu. |

---

### Portal walls in custom levels

Add the `portal_surface` group to a solid wall on the world collision layer.
The `scenes/rooftop_bulkhead.tscn` prefab already has it. Leave room for the
entire frame (1.8 m wide by 2.73 m high) and keep the space in front of each
opening clear for the player. Portals carry the runner's exit speed into the air,
so place the destination wall facing the intended landing.

The amber-framed `scenes/directional_portal_wall.tscn` uses one fixed opening.
Shoot anywhere on the wall, including the frame, back, or sides. The opening
appears on the pale face marked **Portal Side**. The arrows and rear indicator
show the placed portal color. Rotate the whole wall to aim
that face at a clear landing. **Bearing Run**, after Portal Tutorial, teaches
back-face placement and a sideways rooftop transfer.

### Runner animation sources

Quaternius's first library provides idle, walk, jog, sprint and roll. The second
provides the slide entry and loop. Both packs are CC0. The clips are baked onto
Vector's skeleton with the runner's position controlled by gameplay.
[Universal Animation Library](https://quaternius.itch.io/universal-animation-library),
[Universal Animation Library 2](https://quaternius.itch.io/universal-animation-library-2).

To rebuild the resource, extract the GLBs from Quaternius's Standard archives
and run the command below after importing the project in Godot.
[Standard archive](https://opengameart.org/content/universal-animation-library),
[Library 2 Standard archive](https://opengameart.org/content/universal-animation-library-2).

```sh
godot --headless --path . --script res://art/animations/retarget_quaternius.gd -- \
  /path/to/AnimationLibrary_Godot_Standard.glb /path/to/UAL2_Standard.glb \
  res://art/animations/quaternius_runner.res
```

## 🔴 Runner Vision & Environmental Obstacles

True to *Mirror's Edge*, the environment features minimalist white/grey architecture with **Runner Red** objects indicating the flow path:

1. **Springboard AC Units (`scenes/ac_unit.tscn`)**:
   - Heavy industrial HVAC units with **Runner Red** rubber launch pads. Stepping on them propels you across long rooftop gaps.
2. **Slide Vents (`scenes/vent_duct.tscn`)**:
   - Industrial air ducts hovering 1m above the roof. Slide under at full sprint!
3. **Red Balance Pipes (`scenes/balance_pipe.tscn`)**:
   - Narrow steel conduits spanning between rooftop towers, requiring precise balance.
4. **Wallrun Billboards (`scenes/wallrun_panel.tscn`)**:
   - Red hoarding panels mounted along skyscraper alleyway gaps for horizontal wall running.
5. **Tic-Tac Parapet Walls**:
   - 3.2m tall red-topped walls that require a jump and a wall jump to reach the top.
6. **Runner Messenger Bags (`scenes/collectible.tscn`)**:
   - 6 hidden yellow courier satchels scattered across the rooftops for thorough exploration.
7. **Extraction Door (`scenes/finish_goal.tscn`)**:
   - The iconic red exit doorway with an illuminated green sign marking the end of the run!

---

## 🎧 Procedural Sound Design (`scripts/sound_manager.gd`)

Zero external audio files required! Synthesizes 12 custom grounded audio effects in real-time:
- Rhythmic footsteps calibrated to ground speed
- Leg push jump take-offs
- Hand slaps on concrete ledges (`grab`)
- Effort pull-up sounds (`mantle`)
- 360° cloth whoosh for parkour rolls
- Heavy landing crunch & stun thuds
- Metal springboard thumps
- Clean runner checkpoint chimes and extraction completion fanfare

---

## 🏙️ Rooftop Course Progression (`scenes/main.tscn`)

- **Rooftop 1**: Warmup roof with an AC speed vault, low slide duct, Runner Bag #1, and an edge springboard.
- **Rooftop 2**: Rooftop gap leap and auto-vault onto **Checkpoint 1**, followed by a 3.2m wall jump and vault to the upper deck.
- **Rooftop 3**: Alleyway chasm with a Red Wallrun Billboard and floating Runner Bag #3, landing on the **Checkpoint 2** catwalk.
- **Rooftop 4**: Long Red Balance Pipe crossing, leading to a high 5m vertical drop requiring a **Timed Parkour Roll (<kbd>Ctrl</kbd>)** to reach **Checkpoint 3**.
- **Rooftop 5**: Second slide duct, hidden Runner Bag, and a high-velocity springboard launch over the final abyss.
- **Rooftop 6 (Summit Tower)**: Extraction helipad roof with Runner Bag #6 and the final Red Rooftop Extraction Door!
