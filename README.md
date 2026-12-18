# A Blob Called Squishy

(Squishy for short.)

A mobile 2D side-view platformer where you're a translucent, squishy, blue
metaball. You roll, kick and frisbee through levels at Sonic-ish pace.
Odin + SDL3, iPhone first.

**What's here now: the controls sandbox.** One test room (floor, walls,
ceiling, platforms, a low overhang, a narrow shaft, an updraft) with two
dummy enemies, the metaball body, and the three touch controls, so the
controls can be felt on a phone before any levels are built.

- Controls and why they work the way they do: [docs/controls.md](docs/controls.md)
- Every feel number: [tuning.json5](tuning.json5) (compiled in; edit and rebuild)

The infrastructure (SDL main callbacks, entry points, build scripts, XcodeGen
project, headless screenshot tool) is copied from `lostlink`.

## Layout

| Path                      | What                                                                    |
|---------------------------|-------------------------------------------------------------------------|
| `src/app.odin`            | SDL3 main callbacks: init, iterate, event, quit. Lifecycle and input.   |
| `src/entry.odin`          | Entry points: Odin `main` on desktop, exported `squishy_main` on iOS.   |
| `src/platform.odin`       | Haptics and system-gesture opt-outs (iOS via `ios/platform.m`).         |
| `src/desktop_input.odin`  | Desktop only: the mouse is a finger; arrow keys / A, D roll.            |
| `src/gestures/`           | The recognizer: touches in, Tap / Swipe / Spin out, finger roles. No SDL. |
| `src/game/game.odin`      | Game state, fixed-tick clock.                                           |
| `src/game/water.odin`     | Swimming: strokes, the surface hop, the splash, the disc in water; currents, fountain, whirlpool. |
| `src/game/health.odin`    | Hits, mercy, the splat and respawn, checkpoints, floor spikes.          |
| `src/game/camera.odin`    | The camera: eased lead, SMW-style height hold, fall look-down, guards.  |
| `src/game/input.odin`     | Gestures to actions; hold-left/right-of-the-ball movement.              |
| `src/game/physics.odin`   | Rolling, air control, disc (frisbee) flight, duck, circle-vs-box collision. |
| `src/game/kick.odin`      | Kick targeting and the kick outcomes (ground, walls, ceiling, enemy).   |
| `src/game/enemy.odin`     | Enemies: Smoothie and Spiky (pace), Nibbly (swims), Flit (hovers); hits, respawn. |
| `src/game/blocks.odin`    | Platforms with a behavior: breakable, ice, crumbling, clouds, springs, bumpers. |
| `src/game/movers.odin`    | Moving platforms: shuttles, Ferris wheel, ride platforms, belts, rafts, seesaws. |
| `src/game/logic.odin`     | Level logic: switch boxes, toggle blocks, buttons, thump plates, ghost blocks, one-way walls, the boss gate. |
| `src/game/room.odin`      | The test room's geometry (edit to reshape it).                          |
| `src/game/metaball.odin`  | The goo: satellite blobs on springs, squash/stretch/disc shape, field texture. |
| `src/game/draw.odin`      | Everything else on screen, and the debug overlay.                       |
| `src/game/tuning.odin`    | `Tuning`: defaults for every number in `tuning.json5`.                  |
| `tuning.json5`            | All feel numbers (first guesses until felt on a phone).                 |
| `tests/gestures/`         | The recognizer, driven by synthetic touches (taps, swipes, flicks, spins at each of the four tilts). |
| `tests/kick/`             | Every kick, disc, duck and updraft on the real room; tuning file parses. |
| `tools/shot/`             | Plays a little input script headless and saves a frame as BMP.          |
| `ios/`                    | XcodeGen spec, 3-line C `main`, haptics, privacy manifest, app icon.    |
| `tools/icon/`             | Python (Pillow) script that draws the 1024 px pixel-art app icon.       |
| `scripts/`                | Desktop run, iOS library build, SDL3.xcframework download.              |

## Requirements

| Tool     | Version                                       |
|----------|-----------------------------------------------|
| Odin     | `dev-2026-12` or newer                         |
| SDL3     | 3.4.20 (matches `vendor:sdl3` in dev-2026-12)  |
| Xcode    | 26 or newer                                    |
| XcodeGen | any recent (`brew install xcodegen`)           |
| iOS min  | 17.4                                           |
| Mac      | Apple Silicon (x86_64 simulators are excluded) |

## Desktop (fast iteration)

```sh
scripts/fetch_sdl_ios.sh          # once, macOS: SDL3.xcframework into vendor/
scripts/run_desktop.sh            # debug build + run
scripts/run_desktop.sh release    # optimized
```

The window starts as an upright phone. The mouse is one finger: click
left/right of the ball and hold to roll, drag quickly to swipe (kick),
right-drag to spread two fingers (disc), click to tap. Because a mouse
is only one finger, the keys also roll: **Left/Right** or **A/D**, so you can
hold a direction and swipe at the same time.
**O** turns the window between portrait and landscape, **R** puts the ball
back at the start, **F1** toggles the debug overlay, **Esc** quits. With the overlay on,
the **WRP** and **RST** corner buttons warp into the sidewind or restart
the room (on the phone too).

## iPhone

```sh
scripts/fetch_sdl_ios.sh                      # once: vendor/SDL3.xcframework
cd ios && xcodegen generate && open Squishy.xcodeproj
```

Pick your phone as the run destination and press Run. `ios/project.yml` uses
the same `DEVELOPMENT_TEAM` as lostlink and the bundle id
`com.xsand10s.squishy`. If Xcode says odin isn't found, create
`ios/local.env` (git-ignored) with `ODIN=/path/to/odin`, the same as
lostlink's.

Edit `tuning.json5` and press Run again to try new numbers; it's compiled in.

The simulator works too (pick an iPhone simulator), but one mouse finger
can't hold-to-roll and swipe at once, so the phone is the real test.

## Android

Not wired up yet (same as lostlink). The code already handles
`IS_ANDROID` and the Back key; what's missing is build glue: Odin builds
`-target:linux_arm64 -subtarget:android -build-mode:shared` exporting
`SDL_main`, inside a Gradle project from SDL's `android-project` template,
plus haptics through SDL's Android vibration. Say the word and it can be
its own task.

## Tests and tools

```sh
odin test tests/gestures                                  # no SDL at all
odin test tests/kick
odin run tools/shot -- /tmp/f.bmp 1179x2556 2.0 "0:R,0.5:K90,0.9:D15"
VIEW=3 odin run tools/shot -- /tmp/goo.bmp 900x900 0.5 "0:P26;20"   # close-up of the goo
```

`tools/shot`'s script is `time:action` pairs: `R`/`L`/`S` hold right / left /
let go, `K<deg>` swipe toward deg (y down: 0 right, 90 down, 270 up),
`J<deg>` the same as a full-length swipe (a full jump),
`D<deg>` spin along deg, `T` tap, `P<x>;<y>` place the ball.
