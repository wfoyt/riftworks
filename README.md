# RIFTWORKS

A first-person rift-puzzle game in Godot 4.8 (Forward+ renderer, Jolt physics). Fire a cyan and a
magenta rift onto pale ceramic panels, walk (or fall, or fling yourself) through them, and work
through ten test chambers with molten slag, null fields, laser beamlines, lens cubes and lifts.

![Main menu](docs/screenshots/main_menu.jpg)

| | |
| --- | --- |
| ![Chamber 06, Beamline](docs/screenshots/beamline.jpg) | ![Chamber 01, Arrival](docs/screenshots/arrival_sun_shaft.jpg) |
| ![Chamber 02, Ascent](docs/screenshots/ascent.jpg) | ![Chamber 03, Payload](docs/screenshots/payload.jpg) |

## Requirements

- Godot **4.8** (standard build, not .NET).
- A Vulkan GPU. Ray-traced reflections need hardware ray-query support (e.g. NVIDIA RTX,
  AMD RDNA2+); without it the game falls back to screen-space reflections automatically.

## Run

```bash
tools/godot.sh --path .            # play
tools/godot.sh --path . -e         # open in the editor
```

`tools/godot.sh` uses `$GODOT` if set, otherwise `godot` on your `PATH`, otherwise a Steam install of
Godot. On first run (or after a fresh clone) Godot imports the assets automatically; for a headless
import use `tools/godot.sh --path . --headless --import`.

Progress and settings save to `user://riftworks_save.cfg`.

## Controls

| Input | Action |
| --- | --- |
| Mouse | look |
| W A S D / arrows | move |
| Space | jump |
| Left click (or Q) | fire cyan rift |
| Right click | fire magenta rift |
| E / F | pick up / drop a cube |
| R | restart chamber |
| Esc | pause |
| F12 | screenshot |

## Graphics

- **Hardware ray-traced reflections**: a RenderingDevice compositor effect builds a BLAS/TLAS of the
  chamber and traces reflection rays with `GL_EXT_ray_query`, then denoises them over time and space.
  Reflections pass through linked rifts, re-use on-screen pixels where they can, and otherwise
  shade hits with the chamber's actual area lights, the sun and ray-traced shadows.
  Toggle: *Settings → Ray traced reflections* (falls back to SSR when off or unsupported).
- **Baked voxel global illumination** per chamber (*Settings → Global illumination*: off / high / ultra).
- Shadowed area lights, light blades, accent-coloured wash lighting, volumetric fog with
  sun shafts through skylights, AgX tonemapping, MSAA 4× + SMAA.
- Live recursive rift views (*Settings → Rift recursion* 1–3).
- Procedural surface shaders (ceramic tiles, graphite panels, terrazzo, molten slag) and a
  Blender-built rift projector (`tools/blender/make_gun.py` → `assets/gun.glb`).

## Developer tools

All test windows open on the secondary monitor and never take keyboard focus.

```bash
tools/test.sh all                 # 21 functional tests incl. solving all 10 chambers
tools/test.sh solve7              # one test
tools/shot.sh out.png --level=4 --shot=menu --demo     # screenshot a chamber
tools/shot.sh out.png --level=6 --title                # with the chamber title card
tools/shot.sh out.png --shot=mainmenu --unlocked=10    # main menu / --shot=ending
```

Useful extra flags: `--debug` (GPU timings), `--rt=0` (no ray tracing), `--rtdebug=N` (RT debug views),
`--cam=x,y,z,tx,ty,tz`, `--frames=N`.
