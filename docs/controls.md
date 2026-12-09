# Controls (sandbox)

Three touch controls, all relative to Squishy, anywhere on the screen.
Every number below is in `tuning.json5`.

## Move: hold left or right of the ball

Hold a finger anywhere on the screen left of the ball (its x on screen) to
roll left, right of it to roll right. A finger right on top of the ball
(within its radius) does nothing, and a finger on each side cancels out.

A finger moves the ball **the moment it lands**: no delay before rolling.
If, within `move_lock` (0.14 s), it leaves `move_slop` (14 pt), it may be the
start of a swipe or spin and stops moving the ball; if it turns out to be
neither (it's still going after `swipe_max_time`, 0.35 s), it's a slide and
moves the ball again. So landing in the neutral zone and sliding left or
right, or sliding from one side across to the other, keeps moving you.

Holding at top rolling speed (`roll_max` 9 u/s) keeps building speed slowly
(`run_accel`) up to `run_max`. From `critical_speed` (12.5 u/s) on, the goo
glows and jumps are `critical_jump` (1.2x) higher. The runway from the
middle of the room to the updraft is long enough to get there.

In the air, holding into a wall is a **wall slide**: you stick and slide
down it slowly (`ball.wall_slide`), and roll into it once you reach the
floor.

## Kick: swipe

One gesture for every kick. The swipe is snapped to one of **eight
directions** (N, NE, E, SE, S, SW, W, NW) and then:

| Where                     | Swipe              | Result                                                                   |
|---------------------------|--------------------|--------------------------------------------------------------------------|
| an enemy in reach that way| toward it          | the attack. On a wall with a wall move (below), you do that too; otherwise you recoil (and pop up if airborne) |
| on a wall, in the air     | S                  | **same-wall jump**: pressed into the wall and up it; repeat to climb (Mega Man X) |
| on a wall                 | SE/SW into the wall| **opposite-wall jump**: leap up and away, to the wall or platform across |
| on a wall                 | E/W into the wall  | bounce off, vertical speed kept                                          |
| under a ceiling, in the air | N/NE/NW          | propelled down                                                           |
| on the ground             | S/SE/SW            | jump; a diagonal pushes you sideways, away from the kick                 |
| on the ground             | N/NE/NW            | jump too, toward the swipe (`swipe_up_jumps`)                            |
| in the air                | N/NE/NW            | **double jump**, once per airtime                                        |
| in the air                | E/W                | **air dash**, once per airtime                                           |
| on the ground, after a charge | E/W            | **ground dash** (see Squishy's column below)                             |

"On a wall" means within `kick.reach` (0.6 u) of it. Landing or touching a
wall gives back the double jump, air dash and hang. The abilities can be
switched off in `abilities` (they're meant to be unlocks later).

**Jump height follows the swipe's length on the glass.** A short flick is
a hop (about 2 u); a swipe of `full_jump_in` (0.75 in, about 120 pt) or
longer is a full jump (about 5.3 u), plenty for each 3 u step of the
staircase. The jump launches as soon as the swipe is recognized
(`swipe_early`, 40 pt) and keeps growing for `jump_grow_time` while your
finger keeps going, so there's no waiting for the lift. Falling is heavier
than rising (`fall_gravity`), like Super Mario World.

**Jumping at critical speed.** Two ways that keep your speed: flick your
rolling thumb upward without lifting it (`flick_up_only`: only upward
flicks of a held thumb count, sideways slides stay movement), or lift it
and swipe: for `coast` (0.3 s) after letting go at speed there's no
friction.

**Squishy's column** (`neutral_pt`, 30 pt each side of the ball, the faint
band on the overlay) doesn't move you. Touching it:

- **in the air: hang tap.** Heavy slow motion (`hang_scale`, about 8x
  slower) for `hang_time` (1 s), once per airtime. Then swipe: **N** high
  jump, **NE/NW** oblique jump, **E/W** dash, **S** drop. Tap and lift
  first, or keep the finger down and swipe from it.
- **on the ground: dash charge.** Hold it for `dash_charge` (0.2 s; the
  ring turns gold), then flick **E/W** to dash. A plain sideways swipe no
  longer dashes, so small moves stay small.

**Coyote time.** For `coyote` (0.1 s) after rolling off an edge, a swipe
down still jumps off the ground you just left (it beats a same-wall jump off
the ledge's side).

**Braking** (turning round, or landing against your motion) scales with
how far from Squishy your finger is: `brake_near` (0.3x) just outside
Squishy's column, full `brake` at `brake_reach_pt` (120 pt) beyond it.

Details:

- **Buffer.** A swipe with nothing to do waits for a target: a swipe
  S/SE/SW waits `assist.jump_buffer` (0.15 s), so swiping down just before
  landing still jumps; anything else waits `assist.kick_buffer` (0.12 s), so
  a swipe just before a wall or enemy is in reach still counts.
- **Fast swipes fire early.** A swipe fires when you lift, or as soon as a
  straight stroke is `swipe_early` (70 pt) long, whichever comes first.
- **Speed is an attack** (no charge move): touching an enemy at
  `ball.speed_hit` (12.5 u/s, critical speed) or faster hurts it, unless
  it's spiked. Slower, or spiked, you're bumped off. There's no player
  health yet; bumps count as "ouch" on the overlay.
- The plain enemy on the dais goes down in one kick, the spiked one in two.
- Kicking while a disc turns you back into a ball first.

## Forgiveness (`assist` in tuning.json5)

- **Corner correction.** Rising into the underside corner of a ledge by at
  most `corner_nudge` (0.3 u), Squishy slips round it instead of bonking.
  Speed is kept.
- **Ledge pop.** Hitting a platform's side with Squishy's center at most
  `ledge_pop` (0.5 u) below its top, moving toward it (or holding toward
  it), rolls Squishy up onto it. The 1 u dais is just too tall to pop from
  the floor, but falling or jumping short onto it pops. A plain enemy at
  the top is shoved back (`ledge_pop_knock` 8) and stunned, unhurt; set
  `ledge_pop_damage` to make the pop a full kick. A spiked enemy blocks the
  pop and bumps you off.
- **Corners absorb.** Hitting a corner (not a flat face) never bounces and
  never flings sideways: the goo keeps only its speed along the corner
  (`corner_absorb`; false brings the old bounce back).
- **Apex hang.** Round the top of a jump (vertical speed under `apex_band`,
  3 u/s), gravity is `apex_gravity` (0.5x): a little time to aim.
- **Walls are sticky** (`kick.wall_*`). On a wall in the air:
  - a swipe that starts on Squishy's column is just a swipe, not a hang tap
    (`hang_on_wall`), so swipe S from right on Squishy and you climb;
  - a thumb resting on the screen can flick down (S/SE/SW) to wall-jump
    without lifting (`wall_flicks`; elsewhere held thumbs only flick up);
  - holding away from the wall, it holds you `wall_stick` (0.15 s) first;
  - drift off it and wall jumps still work for `wall_coyote` (0.1 s);
  - a same-wall jump snaps you back against the wall (`wall_snap`).
- **Ledge pop also catches top corners**: arriving at a platform's top
  corner with your center a little above its top rolls you onto it
  instead of stalling on the corner.
- **Fall-speed cap.** `ball.max_fall` is 18 u/s (was 24), slow enough to
  steer on the way down.

## Disc: spin (the pizza-dough wiggle)

Wiggle a finger quickly back and forth, an ellipse that's almost a line:
three legs (`spin_reversals` 2) of at least `spin_leg_min` (16 pt) within
`spin_window` (0.7 s). The wiggle's angle locks the disc's tilt to the
nearest of:

| Wiggle along           | Tilt               | Flies like                                        |
|------------------------|--------------------|---------------------------------------------------|
| horizontal             | flat               | floats, keeps its speed                           |
| slightly down-right/left | 15° down-right/left | a long, gentle glide that way                   |
| a bit steeper          | 30° down-right/left | a gentle float that way, a little quicker        |
| diagonal               | 45° down-right/left | a steep, fast dive along the slope               |
| vertical               | vertical (on edge) | drops like a knife, sideways drift killed         |

The disc is a flat plate: air across its face is resisted hard
(`disc.normal_drag`), along its edge barely (`disc.plane_drag`), and some of
the across-face speed it loses becomes along-edge speed downhill
(`disc.lift`, strongest at 45°, none flat or on edge). Because it pushes
against the *air*, an **updraft** (the green column on the right) lifts it
like a sail. The round ball barely feels the updraft.

- **Spin again** in the air to change the tilt.
- **Tap** (a quick touch-and-lift anywhere) turns it back into a ball.
  Landing does too. So does kicking.
- **On the ground**, a spin **ducks**: a flat, low slide (`disc.duck_radius`
  shrinks the collider, so you can slide under low gaps). Tap to stand up
  (only where there's room).
- Holding left/right steers the disc a little (`disc.air_control`).

## Not tested yet

- Everything here was tuned headless (unit tests and rendered frames), not
  by hand. Feel on a real phone is unknown.
- The disc collides as a circle; flying it edge-on through a gap narrower
  than the ball doesn't work yet.
- Water, health, camera polish and orientation-based secrets are out of
  scope for the sandbox. Portrait and landscape both work: the screen's
  short side always shows `view_short` (12 u), so upright shows more height
  and sideways more width.
