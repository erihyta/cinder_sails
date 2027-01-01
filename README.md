# Cinder Sails

Top-down sailing, trading and broadside prototype in the spirit of Windward Horizon. Godot 4.8, GDScript.

| | |
|---|---|
| ![Town](docs/screenshots/harbour_town.jpg) | ![Sailing](docs/screenshots/sailing.jpg) |
| ![Afternoon](docs/screenshots/headland.jpg) | ![Crossfire at dusk](docs/screenshots/guns.jpg) |
| ![Harbour by night](docs/screenshots/beacon.jpg) | ![Storm](docs/screenshots/storm.jpg) |

Open `game/project.godot` in Godot 4.8 and press F5.

| Input | Does |
|---|---|
| W / S | more / less sail (hold S when furled to back up) |
| A / D | steer |
| (nothing) | your guns fire by themselves at enemies in range and beside the ship |
| Q | hold fire / let the guns fire again |
| 1 / 2 / 3 | use the skill in that slot. Barrels go in any direction: hold to aim, let go to throw, right click to call off. A tap throws at the enemy, or at your own ship for repair and fog. Ramming Speed: hold to see the lane ahead, let go to charge. Ships have 1 slot, 2 from tier 3, 3 from tier 5 |
| Hold E | show the range of your guns |
| Shift | class ability (siege mortar: hold to see where it lands, release to fire) |
| Left click a ship | your guns prefer it while it is in range and arc; click water to clear |
| R | round shot / chain shot (chain tears sails) |
| B | raise or strike the black flag (merchants become prey, patrols fight you) |
| F (hold) | dive for a wreck or treasure while lying still over it |
| F | enter port: put your gold in the bank (safe if you sink), trade eight goods, take a contract, repair (slow and free, or at once for gold), buy a ship in place of yours, upgrade its hull, cannons, crew and sails, choose skills (explosive, fire, repair, fog and whirlpool barrels, Ramming Speed), buy and fit gear |
| Hold Space | swing round on the bow anchor, if one is fitted |
| Right-drag, Left / Right arrows (or Z / C) | turn and tilt the camera |
| Wheel | zoom |
| N | throw the treasure sketch away, to be free for another bottle |
| Esc | settings (fullscreen, damage numbers), save and quit; the game pauses |
| F1 | admin panel: give yourself gold and XP (editor and debug builds only) |

Touch buttons appear on touchscreens; start with `-- touch` to see them on a PC, and `-- low` for phone graphics settings.

## Layout

- `game/sim/` rules, 2D, no nodes. `game/client/` 3D view, HUD, input. `game/data/` ship table.
- `docs/ARCHITECTURE.md`, `docs/OCEAN.md`, `docs/SHIPS.md` (roster and what is planned).
- `game/tools/bake_textures.py` bakes the tiling textures (needs numpy and Pillow).
- `experiments/ocean_bench/` FFT ocean benchmark.

## The effects pack

EffectBlocks is paid and may not be redistributed, so it is git-ignored. On a fresh checkout copy the pack's
`effectblocks` folder to `game/polyblocks/effectblocks`. The game renders smoke, spray, shot trails,
flames, sparks, timber and lighting on its own. The pack adds impact bursts, cinders, smoke columns and skill effects.

## Visual tuning

- `game/client/terrain.gd` builds the shoreline, layered rock shelves, trees, towns and quay. The coastline uses the simulation heightfield. The extra relief starts above the beach.
- `game/tools/bake_trees.mjs` generates the oak, aspen and pine meshes. The first lines list the commands to rebuild them from the repository root. Godot loads the baked assets directly, so playing requires no Node.js installation. Edit `game/client/shaders/foliage.gdshader` for wind and canopy lighting.
- `game/client/ship_builder.gd` uses the existing class, rig and hull paint for sail borders and fittings. A custom look can override `sails.bands` (0–4) and `sails.border` (Color) without changing the hull or gun markers.
- `game/client/fx.gd` combines the pack with wind-driven smoke and water plumes. `game/client/salvo.gd` batches shot trails, sparks, timber and flames. Low detail reduces the batch limits and caps muzzle and impact flashes at two lights.

## Checks

    godot --headless --path game --script res://tests/test_sim.gd
    godot --headless --path game --script res://tests/shots.gd -- nosave only=models,looks
    godot --path game --script res://tests/shots.gd -- nosave out=<existing folder>

For shorter visual checks, append `only=arrival,broadside,coast` to the last command. It captures the starting view, a volley, and Copperhook in morning light, afternoon haze and darkness. Append `low` to check the cheaper effects.

Use `only=waterline` to compare the hull at rest, the bow wave under sail, a hard turn, the fading wake and a heavy ship in a storm. The test checks that the wake survives the turn and clears after stopping.

Use `only=rain,squall,whirl` to check rain across camera angles, the whirlpool opening and clearing, and a ship caught in the current. The squall test checks that the center holds steady during the storm and releases after expiry.

To capture a four-ship fight with two broadsides, a mortar and burning oil, run the following command with an existing output folder. Fixed frame timing keeps the camera and impacts consistent across machines.

    godot --fixed-fps 60 --path game --script res://tests/shots.gd -- nosave only=crossfire out=<existing folder>

## Third-party

- Trees generated with [EZ-Tree](https://github.com/dgreenheck/ez-tree) 1.1.0. Leaf textures by Daniel Greenheck ([MIT licence](game/client/trees/LICENSE.txt)).
- `experiments/ocean_bench` is derived from [GodotOceanWaves](https://github.com/2Retr0/GodotOceanWaves) (MIT, licence file included). To run it, copy `assets/skybox.png` and `assets/water/clipmap_high.obj` from there.
- Rajdhani font by Indian Type Foundry (SIL Open Font License, included).
- EffectBlocks by [Bukkbeek](https://bukkbeek.itch.io) is used but not included.
