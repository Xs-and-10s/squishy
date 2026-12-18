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

**Steer a jump** (`spent_slides`): after a swipe fires, keep the finger
down and slide it sideways: it's a move finger again, so where it is (left
or right of Squishy) steers you in the air.

The camera (`src/game/camera.odin`, `camera_*` in tuning.json5):

- **Sideways** it leads where you're going (`camera_lookahead`, at most
  `camera_lead_max` u). The lead eases (`camera_lead_rate`), so a
  turnaround swings the view across instead of snapping. Inside a small
  dead zone (`camera_dead_zone`) the view doesn't move; at rest it slowly
  centers Squishy again (`camera_recenter`).
- **Up and down** it works like Super Mario World: on a floor or a wall
  Squishy sits `camera_ground_y` down the screen; in the air the camera
  holds that height while he stays between `camera_window_top` and
  `camera_window_bottom`, so jumps don't bob the screen. Rising out of the
  window drags it along; landing eases it to the new floor.
- **Long falls** (past the floor you left, faster than `camera_fall_speed`)
  raise the window's bottom toward `camera_fall_y`, so you see where you'll
  land.
- **Bursts**: the farther Squishy is from where the camera wants him, the
  faster it follows (`camera_catchup`), so dashes and Hang Tap moves don't
  drag him to the edge.
- **Guards**: Squishy stays at least `camera_edge_margin` (25%) of the
  width from either side (past the room's edge is drawn solid), so the move
  zone on the wall side is never squeezed against the screen edge, and never
  lower than `camera_ball_max_y` (70%) down the screen (iOS Reachability).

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
| on the ground             | N/NE/NW            | jump, toward the swipe (`swipe_up_jumps`)                                |
| on the ground             | S/SE/SW            | **duck** on solid ground, drop through a semisolid (`kick.drag_duck`; see "Duck while running" below). `swipe_down_jumps` turns the old kick-the-ground jump back on instead |
| in the air                | N/NE/NW            | **double jump**, once per airtime; NE/NW really go that way (`double_jump_side`). It doesn't attack; a hang tap's N/NE/NW jumps do (`double_jump_attacks_need_hang`) |
| in a hang tap             | E/W, SE/SW         | **air dash**, only during a hang tap (`air_dash_needs_hang`; without one, a sideways swipe in the air does nothing); hurts plain enemies (`dash_hits`). SE/SW waits instead if a floor or wall is about to come in reach (it becomes that jump) |
| on the ground, after a charge | E/W            | **ground dash** (see Squishy's column below)                             |

"On a wall" means within `kick.reach` (0.6 u) of it. Landing or touching a
wall, or kicking an enemy in the air (`enemy_refresh`), gives back the
double jump, air dash and hang. The abilities can be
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

**Squishy's column** (`neutral_pt`, 30 pt each side of the ball; for a touch
landing there, wider at speed by `neutral_speed_pt` per u/s and stretched
`neutral_lead` s ahead of a moving Squishy, the faint
band on the overlay) doesn't move you. Touching it:

- **in the air: hang tap.** The hang waits a beat: it starts once the
  touch rests on the column for `hang_wait` (0.08 s) or taps and lifts. A
  swipe sooner is a plain swipe, even one that starts right on Squishy, so a
  quick NE/NW is a plain double jump (no slow motion, no glow, no burst).
  After the hang starts, the same finger's swipe (or a new one) is the hang
  move for the jumps and the thump (N/NE/NW/S). **Dashes (E/W/SE/SW) need a real hang
  tap:** tap and lift first, or rest the touch on the column for
  `hang_dash_arm` (0.15 s; the slow motion shows) before swiping. A
  quicker sideways swipe that just started on the column is a plain swipe:
  no dash, and the hang is given back. (`hang_arm` > 0 does the same for
  every direction, except upward ones with `hang_quick_up`.) Heavy slow motion (`hang_scale`, about 8x
  slower) for `hang_time` (1 s), once per airtime. The slow motion is the
  whole world's (enemies, wind, the goo), not just Squishy's; touches stay
  in real time. A glowing white ring closes in and a pointed starburst
  grows from the goo as the hang runs down (additive triangles, no shader:
  `look.hang_*`). Every hang move then launches explosively, like the
  thump: `hang_burst_time` (0.12 s) at its burst speed (32 u/s) with no
  gravity, then it eases to its carry speed (`hang_*_carry`), with a flash,
  a shockwave and a streak. Then swipe: **N** high
  jump, **NE/NW** oblique jump, **E/W** dash, **S** ground thump:
  sideways speed killed, straight down at `thump_speed`; it hurts the enemy
  it lands on (bouncing you up) and any within `thump_radius` (1 u) of where
  it lands. Spiked enemies are immune (you bounce off unhurt) unless
  `thump_hits_spiked`. Thumping onto an enemy pops you up `attack_pop`
  (20, a full jump). Tap and lift
  first, or keep the finger down and swipe from it.
- **from disc form**: the same hang tap, and Squishy stays a disc through
  the slow motion; a spread re-tilts (and ends the hang), a swipe is the
  hang move as a ball. (The retired wiggle counted anywhere during a hang,
  `disc.hang_any_wiggle`.) Going disc (or re-tilting) inside a wind zone gives
  the hang tap back (`disc.wind_refreshes_hang`), so flights chain there:
  sail the sidewind disc\, hang tap over the updraft, spread disc-, ride
  up. Only in wind, or hang jump + disc would fly forever.
- **on the ground: dash charge.** The same star grows while it charges (no
  slow motion), and the dash launches like a hang move: a burst at full
  speed, the flash and the streak. Hold it for `dash_charge` (0.2 s; the
  ring turns gold), then flick **E/W** to dash. A plain sideways swipe no
  longer dashes, so small moves stay small.

**Coyote time.** For `coyote` (0.1 s) after rolling off an edge, a swipe
up still jumps off the ground you just left (it beats a same-wall jump off
the ledge's side).

**Thumb distance sets your speed** (`thumb_fence`). Squishy's column
grows toward where he's going as he speeds up; the thumb pushing him is a
wall it can't grow past (the faint blue line on the overlay). So a thumb
near the column holds a steady roll, a thumb farther out lets him build to
a run, and pulling the thumb back in eases him down to match
(`fence_ease`, no brake). Slide the thumb across to the other side and
it's the turnaround skid (above `skid_speed`, with a squash).
The distance is measured from where the camera puts Squishy at that speed,
so his drifting back on screen as the camera leads him doesn't count.

**Braking** (turning round, or landing against your motion) scales with
how far from Squishy your finger is: `brake_near` (0.6x) just outside
Squishy's column, full `brake` (80) at `brake_reach_pt` (120 pt) beyond it.
Faster than `roll_max` it's a skid (`skid`, 1.5x): momentum dies fast when
you ask to go the other way (Mario 64). Letting go stops on
`ground_friction` (28) after the `coast`. In the air, `air_accel` (42)
steers and `air_brake` (70) turns you round.

Details:

- **Buffer.** A swipe with nothing to do waits for a target: a swipe
  N/NE/NW waits `assist.jump_buffer` (0.15 s) once the double jump is spent
  (S/SE/SW with `swipe_down_jumps`), so swiping just before landing still
  jumps; anything else waits `assist.kick_buffer` (0.12 s), so
  a swipe just before a wall or enemy is in reach still counts.
- **Fast swipes fire early.** A swipe fires when you lift, or as soon as a
  straight stroke is `swipe_early` (70 pt) long, whichever comes first.
- **Speed is an attack** (no charge move): touching an enemy at
  `ball.speed_hit` (12.5 u/s, critical speed) or faster hurts it, unless
  it's spiked. Slower, or spiked, you're bumped off, and that's a hit
  (see Health below).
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
- **Walls are sticky** (`kick.wall_*`). On a wall in the air the goo
  glows (`look.wall_glow`) and faint arrows show the two wall jumps:
  "climb" (swipe S) and "leap" (swipe down into the wall)
  (`wall_hints`). Only beside true walls (`wall_aid_height` 3 u, not
  platform edges) and only in rooms that turn them on (`room.wall_aids`:
  the sandbox does; later, only the first levels). Opposite-wall jumps go higher and faster (`oppo_up` 14,
  `oppo_out` 10) and the wall slide is slower (`wall_slide` 2).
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

## Attacks in the air (enemy ladders)

- **Thump** onto an enemy: hurt it, pop up a full jump (`attack_pop`).
- **Downward air dash** (SE/SW, from a hang) into one: hurt it, pop off diagonally
  (`attack_pop` up, `dash_pop_side` sideways).
- **Sideways air dash** (E/W, from a hang) into one: plow straight through at full speed, and
  the hang comes back (`plow_refreshes_hang`).
- **A hang tap's jump** (N/NE/NW) rising into one: hurt it and keep climbing; the double
  jump and hang come back (`double_jump_attacks`).
- Spiked enemies only take kicks (two); everything else bumps you off.

## Disc: the two-finger spread

Mark tried it on 2026-12-18 ("better than the wiggle") and it replaced the wiggle.

Put two fingers down together (within `spread_window`, 0.25 s) and spread
them apart, like zooming in, anywhere on the screen. Once their gap has grown
`spread_start_pt` (12 pt), each finger moving at least `spread_each_pt`
(3 pt) away from the other, they're a pair: from then on neither rolls the
ball, kicks, jumps, wiggles, starts a hang tap or charges a dash. When the
first of the two lifts, a gap grown by `spread_pt` (40 pt) or more makes the
disc (a duck on the ground), tilted along the line between
the two fingers right then, snapped to the same four tilts as the table
below: level = disc-, upright = disc|, right finger lower = disc\, left
finger lower = disc/. Turning the fingers while spreading is fine: only
the end line counts. A pinch (zoom out) or too small a spread makes no disc.
`spread_pt` 0 turns it off. The TUN panel's SPREAD page has the numbers.
A held move thumb plus a swipe from the other thumb is never a spread: the
thumbs didn't land together, or only one of them moved away. On desktop a
right-drag spreads two fingers out from where it pressed.

The line between the two fingers (or the retired wiggle's axis) locks the
disc's tilt to the nearest of four, each owning a 45° sector (so anything
within 22.5° of level is flat):

| Fingers' line (within 22.5°) | Tilt               | Flies like                                   |
|------------------------|--------------------|----------------------------------------------------|
| level                  | flat               | floats, keeps its speed; sails up an updraft       |
| diagonal down-right    | 45° down-right     | a fast dive along the slope, to the right          |
| diagonal down-left     | 45° down-left      | the same, to the left                              |
| vertical               | vertical (on edge) | drops like a knife, sideways drift killed          |

### The wiggle (retired 2026-12-18)

`gestures.spin_on` false turns it off. Its code is kept, and so are its tests, which turn it back on. With it off,
a column swipe no longer waits (it fires at `swipe_early`, 40 pt, like any other,
not at `band_swipe_early`, and not on the lift on the ground). Before it was retired:

Put a finger on **Squishy's column** (the neutral band), then wiggle it
quickly there and back, an ellipse that's almost a line: one reversal
(`spin_reversals` 1) of legs at least `spin_leg_min` (12 pt) within
`spin_window` (0.8 s). The finger may rest on the column first for as long
as you like. A wiggle that starts anywhere else does nothing
(`spin_band_only`), so it's never mistaken for a swipe or a move.

In the air the band touch starts a hang tap at once; the wiggle cancels it
(normal time again, and the hang is still yours for later). On the ground a swipe from the column fires on lift (`ground_band_waits`),
so a big first wiggle leg can't jump before the finger comes back; and a
there-and-back the sampler didn't call (round ends, long legs) still counts
as a wiggle on lift. A single flick
from the band, with no wiggle back, stays a swipe (the hang moves, or the
ground dash). So that a wiggle has room, a swipe from the band fires early
only after `band_swipe_early` (70 pt), or on lift.

The disc is a flat plate: air across its face is resisted hard
(`disc.normal_drag`), along its edge barely (`disc.plane_drag`), and some of
the across-face speed it loses becomes along-edge speed downhill
(`disc.lift`, strongest at 45°, none flat or on edge). Because it pushes
against the *air*, an **updraft** (the green column on the right, floor to
ceiling: ride it up flat and it pins you to the ceiling, still a disc) lifts it
like a sail. The round ball barely feels the updraft.

- **Spin again** (from the band) in the air to change the tilt.
- Each wind zone has a `pull` (room.odin): a disc in it is pulled toward
  its middle line, the updraft's x (disc- and disc| only; disc\ and disc/
  slide out on purpose), the sidewind's y. A level-wide wind gets 0: an
  updraft lets you steer freely, a sidewind ride holds your height.
- **Sidewind** across the top of the room (above the spiked enemy's
  platform, blowing right). Riding pose: tilt 45° with the downwind side
  down (right side down here). The wind pushes on the face, out and up, so
  it's light (`ride_gravity`), carried at about the wind's speed
  (`ride_speed`) and pulled softly toward the band's middle (`ride_pull`,
  `ride_damp`): it rides you over the wall's top into the updraft. Tilt the
  other 45° to get pushed down and out (`exit_push`). On edge it's just
  blown along and drops; flat it slices through. Mirrored for a wind
  blowing left.
- Measured headless: dropped into the updraft, the flat disc rises about
  11 u in 2 s and is still climbing (about 6 u/s); 45° dives out of it
  sideways; on edge it just drops.
- **Tap** (a quick touch-and-lift anywhere) turns it back into a ball.
  Landing does too. So does kicking.
- **On the ground**, a spin **ducks**: a flat, low slide (`disc.duck_radius`
  shrinks the collider, so you can slide under low gaps). Tap to stand up
  (only where there's room).
- Holding left/right steers the disc a little (`disc.air_control`).
- **Into a wall:** back to a ball and straight into a wall slide, held for
  `disc.wall_slide` (1 s) without holding toward the wall, so you can line
  up a wall jump.
- **Into an enemy** (`disc.hits_enemies`): back to a ball and bounced off.
  A plain enemy takes a hit, like a kick; a spiked one hurts you.

## Duck while running: pull the thumb down (`kick.drag_duck`)

The wiggle is hard at a run (Mark, 2026-12-18), so the move thumb does it:

- **Pull your resting move thumb down**: at least `gestures.drag_pt` (30 pt,
  about 5 mm) down within `drag_time` (0.3 s), within `drag_deg` (45°) of
  straight down, on a fairly straight path. On solid ground that's a
  **duck**; on a semisolid it **drops through** (22.5° to 45° off vertical
  counts as SE/SW and drifts that way).
- The thumb is still a move thumb, so you keep pushing: a held slide keeps
  its speed (only `disc.duck_friction` once you let go). Run, pull down,
  slide under, no stop.
- **Ease it back up** (`drag_up_pt` 30 pt within `drag_up_time` 1 s) to
  stand, where there's room. A tap stands too, and an up-flick jumps you
  out of the duck. No automatic stand-up, so you can stay low under a
  Smoothie.
- Sideways slides along the fence never count, nor slow drift.
- A pull in the air (the last `assist.jump_buffer`, 0.15 s) ducks or drops
  you on landing. Nothing in water, in a Hang Tap (the thump is a swipe), or
  on a wall (there the thumb's flick down is a wall jump).
- A fresh swipe S/SE/SW on solid ground ducks too.
- The TUN panel's DUCK page has the numbers.

## Semisolid platforms

The thin, lighter planks with a dashed underside are semisolid
(jump-through): you rise up through them from below and land on their top.
Standing on one, swipe **S** to drop straight through it, or **SE/SW** to
drop through drifting that way (`semi_drop_side`) (`kick.semi_drop` 0.25 s
ignoring semisolids, starting down at `semi_drop_speed`). An up-swipe
on one is an ordinary jump. Enemies stand on them like floors. The sandbox
has two over the runway, a full jump apart.

## Platform types, batch 1 (the platform lab)

East of the main room, through the gap at the bottom of its right wall
(or the **LAB** overlay button, left of the island). Tuning: `blocks`.

- **Ice floor** (the lab's first 10 u): speeding up takes `ice_accel`
  (0.4) of its usual strength, stopping and turning round only `ice_grip`
  (0.06). Getting going is easy; stopping is the trouble.
- **Floating ice** (above the ice floor): a direct hit N or S (a kick N
  from below, S standing on it, a thump, an attacking jump into it) cracks
  it: one small crack, then a web as it clouds over; the third hit breaks
  it. Sideways kicks don't.
- **Breakable blocks** (tight 1 u tiles) break on purpose only: an attack
  aimed at one. A kick at it (E/W at a wall of them; N from below in the
  air; S standing on one; SE/SW at a wall stay wall jumps), a dash or Hang
  Tap move driving into it (you plow on through), ramming it on the ground
  at speed, a thump onto it (digs straight down), an attacking jump rising
  into it, and the shock underwater. Only the one block aimed at breaks
  (a thump: every block under you);
  landing on them, rolling into them, jumping beside them never break any.
  These are the **weak** kind: an attack plows on through every block in
  its path while it lasts (a thump digs through every row).
- **Strong blocks** (dark stone with a steel band and two rivets; the
  right half of the shelf, two rows deep) break the same ways, but hold
  the attack: it breaks one block (a thump: the row under you), then it
  ends and you pop back off at `blocks.strong_pop` (9 u/s) with your air
  moves back. A strong floor three rows deep is three thumps: thump, pop,
  Hang Tap, thump.
- **Slick walls** (glazed wet stone: dark teal with gloss streaks running
  down and a bright wet edge) are solid, and their tops are floors, but
  their sides aren't walls: no wall slide, wall jumps, wall bounces, wall
  splat or wall aids. Teach spots use them so a cliff can't be climbed
  round the lesson (the updraft cliff and the wind shaft so far).
- Over a spike pit (checkpoint just before it):
  - **Clouds** (white puffs, top-only: jump up through them): stand on one
    and it holds you `cloud_wait` (0.8 s), then poofs away; it's back
    `cloud_regrow` (3 s) later.
  - **Cracked stone** (the middle one): shakes `crumble_shake` (0.5 s),
    then crumbles for good; it's back when you respawn.
- **Dark cloud** (a climb on light clouds from the far wall's ledge leads
  up to it): top-only like a cloud, but it stays: a rest stop, with a
  checkpoint on it. Landing on it starts rain beneath it for `rain_time`
  (4 s, kept going while you stand there): a downdraft of `rain_speed` down
  to the first solid below (clouds don't stop it) that pushes the disc and a
  rising ball down.
- **Spring**: a pinball plunger. Landing launches you at `spring_burst`
  at once (like a Hang Tap move), then you carry on: about 9 u. An up-swipe
  just before landing (it waits, it isn't a jump off the spring) or within
  `spring_window` (0.15 s) after the bounce: about 13 u, enough for the
  ledge on the lab's far wall.
- **Bumpers** over the pit: touch one, however lightly, and it launches you
  straight away from its middle at full force (`bumper_burst`, then
  `bumper_speed`), ending any dash or thump.

## Platform types, batch 2 (the moving-platform lab)

East of the first lab, through the gap at the bottom of its far wall (or
press **LAB** twice: in the first lab it takes you on to the second).
Tuning: `movers`. Every moving platform but the belt is **top only**, like a
semisolid: you jump (or swim) up through it, S drops through it, and
nothing ever squashes you (one that would push you into a ceiling lets you
through). Standing on any of them carries you; leaving one, you keep its
speed (`carry_x` of its sideways speed, `carry_up` of its upward speed: a
jump off a rising platform goes higher).

- **Belts** (conveyors, solid; chevrons show the way they run): the floor
  belt runs back at you (rolling into it is slower), the raised one runs
  your way.
- **Seesaw**: your weight tips it toward you (`seesaw_weight`, at most
  `seesaw_max` 22°); off it, it rights itself. A thump on one end slams it
  down (`seesaw_thump`). A jump from it reaches the high shelf beyond.
  - **It's slippery when tipped.** Gravity pulls you downhill (plus
    `seesaw_slide` more) and it grips less (`seesaw_grip`), so sitting
    still you slide off the low end. Rolling uphill still climbs it.
  - **Enemies:** they weigh it down (`seesaw_enemy` 0.4 of your weight).
    Smoothie (plain, orange) loses its footing once it tips past
    `seesaw_slip` 18° and slides downhill, into you if you're below. Spiky
    (red) hovers, so it never slides.
  - **The throw** (`src/game/weight.odin`):
    - Everything has a mass: Squishy, Spiky and Smoothie are 1, the
      kettlebell is 4.
    - A slam (a plank swinging faster than `seesaw_fling_omega`) throws
      whatever is on its rising end. Your thump is a slam. A weight landing
      on an end is too: mass × landing speed × `seesaw_slam`.
    - The throw speed is `seesaw_fling` × (slam / a thump's) ÷
      mass^`seesaw_mass_power`, capped at `seesaw_fling_max`.
    - Off a level plank it goes straight up. Off a tipped one it goes up and
      out, away from the pivot: sideways is speed × sin(tip) ×
      `seesaw_fling_out`.
    - A thump plants you for `seesaw_thump_stick` 1.2 s (no slide), so you
      can wait on the low end for the throw back.
  - **The kettlebell** (iron, stamped "100", mass 4):
    - It sits where it lands and doesn't tip the plank, which rights itself
      under it. It's solid to you.
    - Knocked off the seesaw, it goes home after `weight_home_time` 3 s.
  - **The lab:** the kettlebell sits on the right end, and a high ledge
    lies far left (x 111..119, y 19.5).
    - Thump the left end and stay put. The bell pops up about 2.6 u.
    - It drops back about 0.85 s later, and its slam throws you about 9.4 u
      up and 13 u out, onto the ledge.
- **Raft** (logs, on the pool): floats, bobs, sinks a little under you
  (`raft_sink`), and drifts with the current near the surface
  (`raft_drift` of its speed) to the far edge: a ferry. It's back at the
  start when you respawn.
  - **Thump dip:** a thump landing on it pushes it under (`raft_thump`
    u/s, at most `raft_dip_max` 0.6 u) with spray off both ends, and it bobs
    back up past level (`raft_spring`, `raft_damp`). A plain landing dips it
    a little (`raft_land` of the impact). You stay dry. Over lava, this dip
    is meant to touch you to the lava.
- **Shuttle** (gold-trimmed metal plank, its track dotted): there and
  back, easing at the ends: one over the pool, one as an elevator.
- **Ferris wheel**: three planks round a circle; they stay level.
- **Ride platform** (an arrow on it shows where it goes): waits until you
  stand on it, sets off after `ride_delay`, carries you over at
  `ride_speed`, waits there while you're on it; `ride_return` s after you
  get off it heads home. (Platforms toggled by switches come with the
  switches, in batch 3.)

The route: belts, seesaw to the shelf, the shuttle or the raft over the
pool, a checkpoint, the elevator, a ledge, the Ferris wheel, then the ride
platform west to the top ledge (a checkpoint).

## Platform types, batch 3 (the logic lab)

East of the moving-platform lab, through the gap under its far wall (or
**LAB** a third time). Tuning: `logic`. Switches drive level-local
channels (red, green, purple); toggle blocks and movers listen to one.

- **One-way wall** (glassy, chevrons): you pass through it the way the
  arrows go; from the other side it's a wall (wall jumps work on it). The
  chevrons stay put and pulse a soft glow.
- **Switch box** (the "^" block, red when ON, blue when OFF; the "^" says hit it from below): bonk it from
  below with a jump, or hit it like a breakable (kick, dash, thump into
  it). Red blocks are there while it's ON, blue ones while it's OFF (the
  others show as dashed outlines). A row of blue blocks over the box (out of reach) shows OFF at a glance. Here ON makes a red bridge over the
  spikes and takes away the blue wall past them. It stays as you left it,
  also after a respawn. A red shuttle over the ghost blocks runs only
  while it's ON (a switch-toggled moving platform: it stops where it is
  when OFF).
- **Ghost blocks** (pale, over spikes): there for part of a steady cycle,
  gone for the rest, in a wave across the row. They flicker for
  `ghost_warn` (0.4 s) before they go.
- **Button** (green floor plate): step onto it and green steps are there
  for `button_time` (12 s; a button can have its own time; a bar over it shows the time left). They flicker
  for the last `button_warn` (1.5 s), then go. Standing on it doesn't keep
  it on: step off and on again to restart it.
- **Thump plate** (heavy steel, a down arrow): only a thump presses it
  (rolling or landing on it doesn't). Here it opens the purple door below
  for good.
- A toggle block that comes back where you are waits until you're out of
  it.
- **Boss gate** (Mega Man X shutter): roll into it from the front and it
  slides up (`gate_open` 0.5 s); once you're through it shuts behind you
  and locks. Its light over it is green while you're free to go through,
  red once it's locked. Buttons, thump plates and gates reset when you
  respawn.

## Resting on a ledge (`assist`)

Stopped on a ledge's corner with nothing pressed: with the center at most
`ledge_hold` (0.2 u) past the edge Squishy sits still (a real ball would
creep round the corner pixel by pixel); further out he rolls off at once,
at least `ledge_roll` (3 u/s).

## Low steps (`assist.step_up`)

Rolling into an edge no taller than `step_up` (0.3 u: a button or thump
plate, a seam between two floors) rolls you up over it: it isn't a corner
to squish on (`corner_absorb` still holds when you drop onto a corner).

## Super jump

On the ground, hold a finger on Squishy's column (the charge star), then
swipe N/NE/NW: the super jump (`kick.super_jump` 19 u/s, about 5 u; a full
jump is about 3). Over a big foe, then Hang Tap + thump. On its way up it
head-butts through breakable blocks (the one it hits breaks and it keeps
rising); a plain jump only bonks.

## Water (first pass: the controls)

West of the shaft is the water room: climb the shaft, go left through the
opening at its top, drop to the east bank and roll in. Numbers under
`water` in tuning.json5.

- In water gravity is weak, you sink slowly (`sink_max`), the water drags
  on you, and holding left or right swims that way (`swim_speed`).
- **Every swipe is a stroke** that way, unlimited, `stroke_cd` apart: N,
  NE and NW push up like a Super Mario World stroke, S dives, E/W dart.
  **Chain strokes:** a swipe that keeps going the same way strokes again
  every `gestures.chain_pt` (40 pt); they queue, `stroke_cd` apart, so the
  longer the swipe the more strokes. No kicks, jumps (also on the seabed),
  double jumps or air dashes underwater. S/SE/SW on a semisolid still drops
  through.
- **Shock** (replaces the Hang Tap and the dash charge in water): touch
  Squishy's column and lift, in three stages: the touch arms it; once the
  finger has rested still for `shock_show` (0.1 s) crackling arcs build up
  round Squishy (with a light haptic tick), full after `shock_ramp`; the
  lift fires it. A quick tap fires without the build-up showing; a swipe or
  a wiggle (the disc) never shows it and doesn't shock. It's an electric ring that hurts plain enemies within
  `shock_radius` of him and stuns and shoves spiked ones (`shock_cd`
  apart). While it charges, light builds inside the goo with sparks
  jumping in it, a buzzing hum rises and the phone rumbles harder; on
  release, jagged bolts crack out to the reach (and to each enemy in it), inside a smooth ring (`shock_ring`: 1 a
  shockwave spreading out in `shock_ring_time` 0.1 s, 2 a ring at the
  reach's edge, 0 none; the overlay's **RNG** button, left of CRU, cycles it)
  with a buzzing zap and a rumbling haptic. There's a plain and a spiked enemy on the seabed to try it on.
- **Surface hop:** an up-stroke with your center within `hop_depth` of the
  surface pops you out (`hop_speed`), enough to land on a bank at the
  waterline.
- **Splash:** entering the water takes most of your speed (`entry_keep_*`).
- **Disc:** keeps most of its speed (`disc_drag`, ~75% a second) and
  hardly sinks: the way to glide far.
- **H2O** (overlay button) drops you on the east bank by the water.
- No wall-jump hints (glow, arrows) underwater.

### Water sections

Four kinds of water, east to west (`Room.flows`, room.odin; the fountain's
feel is `water.fountain_*`):

- **Placid** by the east bank: still water, a semisolid underwater to
  stand on, and the two underwater enemies.
- **Current** through the middle (6 u/s west, y 17 to 24): the water's
  drag pulls you toward the water's speed, so you're carried. Swimming and
  strokes are relative to the water: swimming against it barely holds you.
  Swim over or under it; the disc rides it too.
- **Upwelling + fountain**: water rising from the seabed to the surface,
  then a column of spray above it that throws you past the semisolids.
  Steer out of it (hold a direction) onto the one either side; fall back in
  and it lifts you again. Where it breaks the surface the water domes up
  and boils with foam, drops shoot up the column, and a frothy crest tops
  it, spilling drops out over the sides (looks only). The dome is
  see-through like the water and drawn over Squishy, so he rides up inside
  it. Wind and fountain zones have no tinted backdrop by default (only
  their particles show them); the overlay's **BG** button (left of RNG)
  flips `look.zone_tint`.
- **Whirlpool** in the west end: a funnel from the surface down to a spout
  in a shelf. It swings you side to side (its spin seen from the side; on
  the back half Squishy looks smaller and darker), wide and slow at the top,
  quick and narrow deep down, while pulling you down. Near the top a few
  strokes get you out; deep down there's no way back. The spout spits you
  into a chamber under the shelf; an upwelling at its east end takes you
  back up (`water.whirl_*`; swing and pull speeds per whirlpool).
- (A **vortex**, a spiral in the screen's plane that draws you in, is in
  the code but not placed: kept for later water levels.)
- **Look:** each stroke is a jellyfish bell pulse (the goo pushes out the
  back); sinking, the bell flattens a little.

## Health and the fail loop

- **Hits** (`health` in tuning.json5): being bumped off an enemy is a
  hit. The first
  one wounds Squishy: the goo is drawn smaller (`wound_scale`) and dimmer,
  the hitbox stays the same. For `mercy` (1.2 s) after a hit nothing hurts
  you: he flickers and passes through enemies. The pips at the top left
  show the hits you have left.
- **The last hit** (`hits`, 2) splats him (splat.odin). Drops of every size
  burst out in slow motion (`splat_scale` for `splat_slow` 0.35 s, then easing
  back to full speed) and stick where they land, flattening into splotches.
  On a wall they run slowly down (`drip_speed`) and fall off the bottom; on a
  ceiling they hang, then drip. After `splat_time` (1.2 s) the drops peel off
  and fly back to the last checkpoint along arcs, a little after each other
  (`fly_stagger`), at `fly_speed` (clamped to `fly_min`..`fly_max` s), with the
  camera going along. They pull together into Squishy, who pops back up to
  size with a wobble, healed, with Hang Tap ready. A checkpoint farther than
  `fly_far` (30 u) fades out (`fade_time`), cuts, and the drops gather from
  round it. No lives, no game over. Touches during the splat are ignored.
- **Spikes** (floors, ceilings, walls; they point away from what they sit
  on; steel, in 1 u tiles of two teeth, the size of a block) kill in one hit, Mega Man X style (`spikes_kill`; false makes them an
  ordinary hit that throws you off). Mercy protects you from them. The
  sandbox has a strip on top of the low overhang and one under the high
  platform on the right.
- **Healing** grows the goo back to full size with a little wobble.
- **Checkpoints** are the glowing posts: touch one and it lights up and
  becomes where you reform. Each one heals you once (`checkpoint_heals_once`):
  after that its orb dims, and walking back to it saves but doesn't heal. Until you touch one, you reform at the level's start (an implicit
  checkpoint, with no post). The sandbox has one, on the step under the
  spiked enemy's ledge (retry the sidewind from there). RST on the overlay resets health and checkpoints too.

## Landscape

Upright and sideways both work. The screen's short side always shows
`view_short` (12 u), so the scale is the same either way: upright shows 12 u
across and about 26 down, sideways 26 across and 12 down, and every pt
distance (swipe lengths, the column, the thumb fence) feels the same.

- The column follows Squishy sideways too (Mark's pick): the same rules,
  measured from him.
- The camera frames differently sideways (`camera_land`): more look-ahead
  (`lookahead`, `lead_max`), the window a bit lower, and Squishy can sit
  lower (`ball_max_y` 0.8: Reachability is upright only). Near the room's
  floor the room's bottom edge still holds the view.
- The HUD keeps to iOS's safe area: health pips and the overlay start past
  the island's side, the debug buttons end before the other side, and the
  stats line sits above the home bar.
- Turning the phone drops every finger (a held move thumb stops) and lets
  the camera find the floor again.

## Debug overlay: what your touches were read as

Under the state line, the last four touches as the game read them, newest
first: `N 85pt col 0.04s quick!: double jump` means a swipe N, 85 pt long,
starting on Squishy's column (`col`), held 0.04 s first; `hang` means it
came during a hang tap, `quick!` that it started moving too soon after
the touch that began the hang (`hang_dash_arm` for dashes, `hang_arm` for
the rest), so the hang was given back and it was a plain swipe. `col touch: HANG` / `charge` / `hang used up` say what a
touch on the column did; `wiggle 12: flat` a disc wiggle.

Two buttons sit in the top-right corner, beside the Dynamic Island (only
while the overlay is on). **WRP** drops Squishy at rest into the
sidewind's upwind end with Hang Tap ready, to practise the sidewind,
Hang Tap and updraft chain without the climb. **RST** restarts: the ball
back at the start and the enemies back (the stats are kept). A tap on
either lets go of every held finger.

## Not tested yet

- Everything here was tuned headless (unit tests and rendered frames), not
  by hand. Feel on a real phone is unknown.
- The disc collides as a circle; flying it edge-on through a gap narrower
  than the ball doesn't work yet.
- Orientation-based secrets are out of scope for the sandbox.

## Haptics (juice pass 1)

Every event has its own pattern (`src/game/haptics.odin`, the `Buzz`
list), made of taps (Core Haptics transients) and short buzzes
(continuous events). Each frame's haptics are sent to the phone as one
pattern, so a two-step feel keeps its timing. Sharpness runs from a dull
thud (0) to a crisp click (1).

- Moving: a jump is a light, crisp tap. A double jump is two rising taps,
  and a wall jump is a grip, then a spring off. A landing scales with the
  impact: soft is one dull tap, hard adds a short thud.
- Attacks: an enemy hit is heavy and sharp with a low tail. A dash or a
  Hang Tap move's burst is a crisp hit with a buzz. A thump landing is a
  deep thud.
- The Hang Tap: a deep swell as the world slows, then a slow heartbeat
  (`heartbeat`, every `heartbeat_every` s) for as long as the slow motion
  lasts.
- Rolling: on stone at speed, a light tick every `roll_tick` u (stronger
  the faster you go). Ice is smooth: no ticks.
- Platforms: a spring is rising taps then the launch. A bumper is a sharp
  pop. A break is a crunch of three fading taps, and cracking ice is a thin
  click.
- Level logic: a switch box clicks, and a button clicks softly. A button's
  countdown ticks once a second, then 4 a second in its last
  `logic.button_warn` s (until timer sounds come in a later juice pass).
  A thump plate is a heavy thud. A boss gate rumbles while it moves and
  clunks when it locks.
- Hurt: a sharp hit and a low buzz. The splat is big and wet, dying
  away.

`haptic.strength` scales everything, and `haptics: false` turns it all
off.

## Sound (juice pass 3)

Every sound is synthesized (`src/game/synth.odin`): oscillators (sine,
triangle, square, saw) and noise, with pitch glides, a quick envelope, an
optional low-pass and a wobble. There are no audio files. Each `Buzz` event
also has a sound (`src/game/sound.odin`), so whatever you feel, you also hear.

- **Squishy is goo:** soft, round sine bloops that glide up for jumps and
  down for landings (a hard landing adds a splat), with a little wobble.
  Wall jumps squelch, then spring off.
- **The world is harder:** noise thwacks for kicks and hits, a crunch for
  breaking blocks, a boing for springs and enemy bounces, a ringing bonk for
  bumpers.
- **Level logic is clean:** triangle and square blips for switches, buttons,
  gates and the countdown tick.
- **The beds are continuous** and follow the game:
  - Rolling grit gets brighter with speed; ice is a thin hiss instead.
  - Air rushes past at speed in the air (more in disc form).
  - Underwater there is a deep wash.
  - The Hang Tap has a deep drone (detuned saws at 41 Hz, low-passed, so
    their overtones carry the depth on a phone speaker).
  - A moving gate rumbles.
  - Rain hisses and patters, loudest in it and fading out within
    `sound.rain_near` (10 u). Far thunder rolls when a dark cloud starts
    raining.
- **Round 1 with Mark:**
  - Floating ice shatters like crystal: ringing high partials, not a
    crunch.
  - Stone breaks heavier, with grit and a rumble.
  - The jump is a soft push and then a bouncy bloop, with no air whoosh. The
    air bed now only starts at real speed.
  - The Hang Tap adds a deep boom, and its moves start with a pop.
  - The button clunks and then plays two notes up.
  - The thump plate is a heavy iron slam that rings and then latches.
- **Slow motion** muffles the whole mix (`sound.slow_muffle`) and plays new
  sounds lower (`slow_pitch`). Water muffles it too (`water_muffle`).
- **`sound.crush`** (0 to 1) bit-crushes the mix, for when the pixel look
  comes in.

**Latency.** SDL's device buffer is 256 sample frames (about 32 ms, against
about 64 ms by default), and the game queues only this frame plus 12 ms. Bluetooth
headphones add their own delay on top, typically 150 to 250 ms from the codec
and radio, which no app can remove. The debug overlay shows the total
iOS reports (for example `audio 190ms BT`).

The phone's mute switch silences the game, and your music keeps playing
under it (the iOS "ambient" audio category). `sound.volume` scales
everything, and `sounds: false` turns it all off. To hear the whole
vocabulary without the game, run `odin run tools/sfx -- sounds.wav [crush]`,
which writes every event and then each bed to a WAV file.

## Impact (juice pass 2, part 1; JUI)

Every hit runs through one place (`impact` in juice.odin), and each effect has
its own number under `juice` (0 turns it off). The **JUI** debug button (left of
BG) flips the whole pass; it reads `jui` while off. The TUN panel has a JUICE
page.

- **Hit-stop:** the world (Squishy too) freezes for `stop` 0.05 s on a hit,
  `stop_kill` 0.08 on a defeat, `stop_hurt` 0.1 when Squishy is hurt. Touches
  keep coming in.
- **Slow-mo:** then `slow` 0.12 s at `slow_scale` 0.35.
- **Shake:** scaled to the hit (`shake_hit` 0.12 u, `shake_kill` 0.2,
  `shake_hurt` 0.3, `shake_thump` 0.25, `shake_hazard` 0.1), dying away over
  `shake_time` 0.25 s. It moves on the pixel grid.
- **Flash:** a screen-wide white flash (`flash` 0.3 for `flash_time` 0.06 s)
  on every hit Squishy is part of. An enemy knocked into spikes doesn't flash
  or freeze.
- **Squash:** Squishy knocked back by a hit (hurt, or a ram's recoil; not a
  wall bump) stretches the whole picture along the knockback, around him
  (`squash` 0.05 over 0.2 s). Pixel look only.
- **Ring:** a quick shockwave ring (`ring` 1.6 u in 0.15 s) where a hit lands.
- **Pierce:** a Hang Tap air dash plowing through an enemy adds a rumble
  (haptic and sound).

## Enemy deaths (juice pass 2, part 2)

All under `juice` too, and off with JUI.

- **Hit bits:** a hit that doesn't defeat throws `bits` 6 bits the way it was hit.
- **Fruit pop:** a defeat bursts `pop_bits` 14 drops of juice (orange, or red
  for a Spiky) with a wet pop, and leaves the skin as a corpse. The corpse
  falls, lands and flattens over `corpse_flat` 0.12 s, with x eyes; a Spiky's
  spikes wilt.
- **Corpses** (`corpses`) stay after the enemy comes back, but not after
  Squishy respawns or the room is rebuilt. At most 8; the oldest goes first.
- **Nibbly:** shocked, it is electrocuted first (`zap` 0.7 s: it shakes and flickers between lit-up yellow and an x-ray of its bones, with bolts), then rolls belly-up and floats up at
  `fish_float` 0.8 u/s until it thaws. Every `bubbles` 2.5 s it breathes out a
  few bubbles that wiggle side to side as they rise and pop at the surface.

## Kicks and speed (juice pass 2, part 3)

Under `juice`, off with JUI.

- **Exaggerated kicks:** a kick that strikes something (an enemy, a wall, the
  ceiling, a block, a switch) shoots the goo foot out at once, past the
  target's near edge and `kick_into` 0.5 radii into it, with a leg of goo so
  it stays one body. The hit's freeze holds it there. Drawing only.
- **Kick star:** a little of the Hang Tap's star where such a kick lands
  (`kick_star` 0.22 u for `kick_star_time` 0.14 s).
- **Speed trail:** past `trail_speed` 13 u/s, `trail` 5 fading after-images,
  `trail_gap` 0.03 s apart.
- **Chain tones** (`chain`): in one airtime, each air attack that hits an
  enemy (stomp, air kick, thump, dash, double-jump ram) plays a note a step
  up the major scale from C5. Landing starts over; the Shock doesn't count.

## Goal and world (juice pass 2, part 4)

Under `juice`, off with JUI.

- **Lollipop glint:** a star flashes on a Lollipop while it's open (`glint`).
- **Fanfare:** each Lollipop gone through plays a trumpet ta-ta-ta-TAAA, a
  third higher for each in the run; the triple adds a trill on top.
- **Lollipop slow-mo:** `goal_slow` 0.6 s at `goal_slow_scale` 0.3.
- **Race flag** (`flag`): a black and white checkered strip on the ground
  along the whole goal platform.
  (The takeoff mark is drawn over the rock again: the Lake's redrawn rock had
  hidden it.)
- **Splash:** `splash` 10 drops thrown out of the water at whichever side he
  crosses, going in or out (sideways at an air pocket), with a lighter sound
  coming out.
- **Underwater waves:** while Squishy is in water the picture waves side to
  side, strip by strip (`water_wave` 1.5 pt; pixel look only).
- **Vortex:** far stronger in the vortex garden (spin 10, core 1.5, inflow 3;
  was 6 / 1.2 / 1.2), with foam spiralling in and a dark, pulsing eye.
- **Rolling sound:** the whoosh is gone. It's a soft patter of tacky little
  contacts, more the faster you go, over a faint low body.

## Live tuning (TUN)

The debug overlay's TUN button opens a live tuning panel for the movement
numbers. Each value has − and + buttons, and the jump heights and run times
those values produce are shown as you change them. COPY puts your changes
on the clipboard. The panel and the measured numbers are described in
docs/movement.md.

## The pixel look (PIX)

Like tinymonopole, the game is drawn pixelated: the scene goes into a
low-res render target and is stretched over the screen with nearest
sampling (`src/game/pixel.odin`). The block size is `look.pixel` in points
(default 3, Mark's pick: 9 px blocks on a 3x iPhone, so Squishy is about
9 blocks across). The health pips and the debug overlay stay crisp. While
pixelated, the camera moves on the block grid, so the world scrolls whole
blocks instead of shimmering. Stamps like the kettlebell's "100" use a 3x5
pixel font, one font pixel per block. Thin outlines (blocks, toggles,
movers) are at least one block thick so they don't break up.

The overlay's **PIX** button (under WRP) cycles the block size: 4, 6, 0
(smooth, for comparison), 2, 3.

The synth's bit-crusher goes with it: `sound.crush` 0.75 (Mark's pick). The
overlay's **CRU** button (under H2O) cycles it 1, 0 (clean), 0.25, 0.5,
0.75, with a sound so you hear the change.

## The run frame (title, HUD, pause, end screen)

`src/game/frame.odin`. The app opens on the **title**: the name, the seed
the run will use, and the real Squishy on a little stage (a floor with a
pool; `src/game/demo.odin`) showing his moves. He rests, does a move,
rests, does the next: jump, duck, hops, a kick at a Smoothie that walks
in, jump + flat disc, charge + dash, jump + Hang Tap + thump, a hit and
heal (shrink, grow), strokes and sinking in the pool + the Shock, jump +
Hang Tap + high jump, jump + vertical disc. The moves go through the same
calls a player's gestures do. The stage's ground and water are there but not drawn, so he moves on nothing against the dark. Tap anywhere to play: he jumps, Hang Taps
and air-dashes east off the screen, and the seed's run starts. **NEW
SEED** rolls another; **SANDBOX** goes to the test rooms with the debug
overlay on. No haptics play on the title. Sideways, the stage is on the
left and the name and buttons on the right.

- **HUD:** the health pips (top left), the run timer and zone (top
  middle, under the island), and the **pause** button (top right; under
  the debug buttons while they're up).
- **The debug overlay is hidden in a run.** Three quick taps on the timer
  bring it up (and three more hide it); F1 on desktop.
- **Pause:** the world stops and goes quiet, and held thumbs are let go.
  RESUME, RESTART (the same seed from the start), QUIT (to the title).
- **End screen**, 1.2 s after the goal: the time (and NEW BEST or the best
  for this seed, this session), the speed through the ring, splats,
  enemies defeated, and the seed. PLAY AGAIN (same seed), NEW LEVEL,
  TITLE.
- Menus act on a lift over the button the touch went down on, and only
  for touches that began after the menu opened, so a thumb still down
  from play can't press anything.
- Escape on desktop (Back on Android) pauses, resumes, and goes back to
  the title; at the title it quits.

## The generated level (LVL)

**The main run and REMIX.** Seed 0 is the main run: the hand-built level
(`LEVEL_RUN` in `level.odin`), each zone's chunks in a set order so its
lessons (the disc shrine and updraft, the shock gate, the thump door, the
wind shaft) are always there. The app's title plays it by default and
shows MAIN RUN. **REMIX** on the title (and on the end screen) rolls a
seed for the generator below; on a remix the title shows REMIX <seed>
and a **MAIN RUN** button goes back. Until the zone rebuilds land, the
main run uses the slice's existing chunks for zones 2 to 4. `tools/shot` `G0` builds it.

**Zone 1, the Meadow's lessons** (`.Lesson` chunks: main run only, never in
a remix). One teach spot per move, each safe to fail:
burrow (roll out; a 1.3 u roof), the mesa and the rock you roll under;
kerb ledge (a flick under a low roof, then a floating ledge only a full
swipe reaches); Smoothie corridor (kick it: no room to jump); a post; plank room (S drops through); well (wall
jumps); swing ledge (the **wall swing**: slide down an overhang's face
holding into it and air control carries you under it onto the ledge;
FEEL's **swing reach**, solved through `ball.air_accel`, guards it);
island (double jump); runway shelf (the **kicker pad**: cross it at
critical speed and it throws you up at `blocks.kicker_up` onto the shelf;
slower, it's floor; its chevrons light gold when you're fast enough), then
a Spiky; a post; the **dash pit** (Mark's idea: a 3 u gap with spikes on
its floor, its far wall and the roof over it, 1.6 u up: rolling falls in,
jumps rise into the roof's spikes; only the charged ground dash, flying
flat, crosses); the **charge shaft** (Mark's idea: S through a plank under a
low roof into a closed, slick room whose way out is 13.5 u up: a double
jump or a super jump alone falls short, a super jump plus a double jump
gets there; a Hang Tap N off a full jump does too, the expert's way); the **hatch** (a fast ghost block, open 0.04 s of every
0.1 s: two leaves, a blur in real time; in a Hang Tap under it the
Hang Tap sets its rhythm (it first opens `logic.hatch_lock` 0.45 s in),
count-in lamps behind the waterfalls tick amber 1, 2, 3, the leaves part
(pop), and the lamps drain green while it's open; a launch while it looks
open holds it open, `logic.hatch_hold`; jump, Hang Tap, swipe up as it opens); the thump pit (the zone's practice
Lollipop, then thump through a breakable floor into zone 2).
Bot tests: `tests/kick/zone1_test.odin`.

**Zone 2, the Cliffs' lessons** (the disc and the dashes): the **shrine
well** (the disc's shrine at the foot of a slick well with an updraft: go
flat and ride it out, 17 u up); the **crawl wall** (climb over, or duck
and slide through the 0.7 u crawlway: the shortcut); a post; the **low roof
canyon** (a 6 u canyon under hanging spikes: hop, Hang Tap, dash E under
them; fall in and the near wall climbs back out; its spikes run on past
the far lip and down the far wall under it, which closes Mark's fast
roll-off-and-double-jump skip); a post; the **canyon
glide** (60 u over, 12 down: only the flat disc's glide); a post; the
**dash wall** (the dash pit again, walled with breakables: the dash flies
across and plows through); the **smoothie drop** (under a low roof, a
Flit hovering down a spiked pit (it was a Smoothie on a post), the way on
12 u over it (13 was too hard): a Hang Tap dash SE into it pops you up and gives the Hang Tap
back, then Hang Tap N or NE at the top of the pop (one too soon throws
the pop's rise away; the spot's ghost shows the timing); a jump and a
double jump, or one Hang Tap, fall short, unless a full-speed roll off
the lip lands on the Flit); a post;
the **wind bridge** (a spiked corridor with a sidewind through it: only
the ride, disc 45 with its downwind side down, crosses; its roof's first
tile has no spikes, so you can jump off the ledge into the ride or drop
in, Hang Tap and ride (Mark: both good); then flat up the updraft at its
end). **ZON** (debug, right of LVL): in a level, skip to the next zone's
checkpoint, as your respawn, with the clock started over (and the disc in
hand past its shrine). Bot tests: `tests/kick/zone2_test.odin`.

**Zone 3, the Lake's lessons** (caves round one lake, and Shock): the lake
shore; the **sealed grotto** (Shock, teach: a current, 14 u/s, too strong
to stroke back against, carries you down a tunnel into a cave whose only
way out is plugged with **shock crystals**); the **lake basin** (a
breather, two Nibblies); the **Nibbly tunnel** (Shock, test: 2 u high, a
Nibbly coming at you, no way round; freeze it and slip past, or take a
bite); the **lake post** (a checkpoint on a rock island); the shock gate;
the diving bell; the **vortex door** (Shock, twist: a vortex fills the
corridor before the doorway; its eye holds you and flushes you back;
Shock inside it to blow out); the lake exit. Bot tests:
`tests/kick/zone3_test.odin`.

**Zone 4, the Storm works' exam** (each room asks for two moves you
learned, most with a machine; slick wet metal stops wall climbs): the storm
gate; the **switch drop** (S drop through a plank under a low roof into a
slick pit; jump into the switch box and its red steps come; up them with
jumps and double jumps: 17 u, past a critical jump and a double jump); the
**smoothie ladder** (a ledge under a low roof over a spiked pit, two
Flits hovering down and across (they were Smoothies on posts): Hang Tap
dash SE into the first, its pop onto the second, then Hang Tap N at the
top of that pop up to the way on, 12.5 u over the second; a Hang Tap dash
near a Flit bends onto it, `kick.dash_aim`, since a miss is a fall); the **storm post** (a checkpoint);
the **thump door** (the lid now sits flush on the spring, and the cliff is
slick and 16 u: thump the plate, then the spring's boost and a Hang Tap N;
no jumping off the lid, no critical jump); the **spike well** (wall swing:
the way on is back under the ledge you came off: drop off, hold back into
its face, slide down and swing under its end onto the floor beneath; a
Smoothie in the low way on: kick it); the **strong dig** (thump through
banded stone three rows deep: thump, pop, Hang Tap, thump); the storm post;
the wind shaft; the ghost stairs (their cliff is slick now); the storm
deck; the storm lift. Bot tests: `tests/kick/zone4_test.odin`.

**Thump onto a spring** (Mark's idea): a super spring, `blocks.spring_thump`
34 (about 20 u straight up, past the boost's 13), and like every bounce your
air moves come back, Hang Tap included. In the thump door, once the lid is
gone, it gets you up the cliff alone (the boost and a Hang Tap N still
work too).

**A thump digs a hole you fit**: a thump now hits every breakable or
strong block your width lands on, not just the ones touched, so a dig
never leaves a one-block hole you'd snag on.

**Shock crystals** (`Block_Kind.Crystal`): yellow glass with a bolt inside.
Solid; only a Shock breaks them (strokes and attacks don't). While a Shock
charges (a finger on Squishy's column in the water) they light up and
flicker (`crystal_glow`), and those within 14 u hum along with it (a
glassy ring, `Sound_Bed.crystal`), so even a stray touch shows the link.

**Vortex eye**: a vortex's core holds you (`water.vortex_hold`, extra drag,
so strokes die there), and after `water.vortex_flush` s in it you're
flushed back to the checkpoint like a pit (Mark). A Shock inside blows you
out, as before.

**The disc's show** (Mark's idea, `show.odin`, `logic.disc_show`): taking
the disc takes the controls for a moment. Squishy stops, rolls a step
east, jumps, goes flat disc in slow motion (0.33, Mark's ask) as the
updraft lifts him, goes back to a ball, lands, and the controls come back.
A touch ripple shows each step's gesture (a held touch east of him, a
swipe up, the wiggle, a tap). Touches and keys are ignored meanwhile and
the level clock stops.

Ramming blocks at speed (rolling at `ball.speed_hit` or faster) also counts
for a moment after leaving the ground (coyote time), so a landing dash
that skips off the floor still plows through.

**Climbing with up-swipes** (`kick.up_climbs`, on): in the air on a wall, a
swipe up is a same-wall jump too, like S (Mark climbs with up-swipes), so
a double jump beside a wall becomes a climb. The wall aids' climb arrow
points up, and the hints show on the ground against a wall too (climb
only; the leap is for the air).

The vertical slice's level is built by a seeded generator from hand-made
chunks (`src/game/level.odin`). The overlay's **LVL** button (right of LAB)
builds a level from a new seed and drops Squishy at its start; press it
again for another. **RST** rebuilds the same seed; **LAB**, **H2O** and
**WRP** go back to the sandbox. The seed shows in the overlay's input log
and on the goal banner.

- A chunk is a small room written in Odin, in its own coordinates (x from
  0 to its width, y = 0 the floor you come in on). It lists its width, its
  rise (where the floor leaves), its difficulty (1 to 5), whether it can be
  flipped left to right, and the biggest step and gap it asks for. Every
  chunk starts and ends with at least 3 u of ground, so any two join.
- A level is: the start, four zone chunks, a checkpoint, four more, and
  the goal. Difficulty climbs across each half, a hard chunk is always
  followed by an easier one, the same chunk never comes twice running, and
  the floor stays within 14 u of the start's.
- Chunks belong to a zone (`Zone`: Meadow, Cliffs, Lake, Storm) or to any.
  A level runs the zones in order (`LEVEL_ZONES`: the Meadow, the
  Cliffs, then the Lake for now): each zone is 4 chunks and ends at a
  checkpoint (the last one at the goal), each a step harder than the
  last. A zone's own chunks are 3x likelier than the generic ones
  (`ZONE_WEIGHT`), and a zone has at most one generic chunk
  (`LEVEL_GENERIC_MAX`).
  Meadow chunks: a breakable wall, a Smoothie pair, a Smoothie on a mesa,
  a spring at the foot of a cliff, cloud steps over a pit, a semisolid
  climb, a crumbling bridge, and a wall climb (a cliff with a pillar
  beside it: wall-jump up the shaft). Only the Meadow shows the wall aids
  (glow, climb and leap arrows), drawn crisp over the pixel look.
- **The Cliffs** go up. Their door is the **disc shrine**: a ring of
  stone doorways (the checkpoint's, in a circle) seen from the side. Roll
  in through the left doorway and out the right; the middle doorway faces
  you, and through it the disc floats over an altar, turning, with a
  the two-finger spread pulsing under it. In a level the
  spread makes no disc in the air until you roll through it (a duck on
  the ground still works); then DISC! / WIGGLE IN THE AIR shows. Each new
  run (and RESTART) takes it back. The sandbox, the title and a level with
  no shrine have it always. Cliffs chunks: ledge hop, spring tower (two
  springs up two cliffs), spring gap (a spring throws you over a pit),
  cloud ladder, updraft cliff (13 u: go disc in the updraft and steer
  out over the top), wall chimney (wall jumps, no aids), crumble steps.
- **The Lake** is one big body of water (Mark: less runner, more of what
  the sandbox promised, SMW and Sonic underwater in Squishy's way). The
  lake shore steps 6 u down into it, then four lake rooms (`Chunk.wet`:
  water from the surface to `LAKE_BED`, 26 u deep, at both ends, so they
  join; never one twice) and the lake exit, whose upwelling and fountain
  throw you 6 u up onto the far bank. No generic chunks there, no air
  meter. The rooms (each flippable; flows mirror):
  - rock gate: a rock wall out of the water, too tall to jump: dive under.
  - river tunnel: a shelf splits the lake; the river under it runs your
    way at 8 u/s (a Sonic tube), two Nibblies patrol above. Flipped, the
    river runs against you: go over the top.
  - vortex garden: three vortices in a chain down to the gap under a wall.
  - whirlpool drop: a whirlpool swings you down to its spout under the
    wall; an upwelling past it brings you back up.
  - shock gate: a wall all the way down, plugged with breakables at the
    bottom: Shock it open (one Shock can freeze its Nibbly guard too).
  - diving bell: swim under its wall into the air pocket, hop out and
    double jump to the doorway in the rock wall. A Nibbly lurks over it.
  Rock is drawn again over the water, so walls stay solid-looking.
- **The Storm works** (zone 4) is a climb through machinery, behind the
  storm gate (the boss gate: it shuts behind you). Its own rooms only,
  never one twice, and it may climb `STORM_CLIMB` (60 u) over its door;
  the storm lift (ride it) takes you up to the goal. The rooms:
  - switch tower (14 u up): stand on the blue step, jump into the switch
    box over it; red comes and blue goes (your step too): double jump to
    the red step, then up to the ledge.
  - button sprint (12 u up): the button gives 6 s of green steps.
  - thump door (12 u up): thump the plate (Hang Tap, S) and the purple
    lid over the spring goes for good; the spring's boost takes you up.
  - wind shaft (14 u up): an updraft with a gust across it: the disc.
    A Spiky paces the top.
  - belt works (flippable): belts and a shuttle over a spike floor.
  - ghost stairs (10 u up): ghost blocks in a wave, a one-way wall behind
    you, a Spiky under them.
  - storm deck (flippable): dark clouds over a pit, a Smoothie on the
    middle one.
  A Hang Tap plus a double jump can skip the button and the thump door
  (fine for the slice; tighter levels later).
- **Zone looks** (zones.odin): each zone has its sky, its rock (and its
  top: grass, sandstone, wet stone, iron) and its air: fireflies in the
  Meadow, dust blowing past the Cliffs, bubbles in the Lake's water, and
  in the Storm works rain driving across everything and lightning every
  5 to 11 s with far thunder. Across the checkpoint between two zones the
  look blends from one to the next. The sandbox and title keep the plain
  night look.
- **Music** (music.odin, `sound.music` 0.5): a two-bar synth loop per zone
  (a lead, a bass, a hat): the Meadow bright pentatonic, the Cliffs dorian
  with a pulse lead, the Lake slow sine, the Storm works driving phrygian
  saw. Over each checkpoint between zones it fades to silence, and past it
  the next zone's tune starts from its top and fades in (never two at
  once). Paused and on the end screen it plays softer; the title plays the
  Meadow's; the sandbox none. `tools/sfx out.wav 0.75 music` writes them.
- **Nibbly**, the Lake fish (the Lake's enemy; `Enemy.fish` in the code), lives in one pool. While
  Squishy is in its water it swims after him (`enemy.fish_speed` 3.5 u/s;
  holding a direction swims 5, so you can outswim it), turning slowly
  (`fish_turn`) so a quick dodge makes it overshoot. It can't be defeated
  (Mark's call): nothing hurts it, and touching it hurts you. The Shock
  freezes it for `fish_stun` (7 s): pale, still, its eye an x, sparks on
  it, flickering as it thaws. Frozen, it's harmless: swim past. Out of
  its water it drifts home (`fish_home`). Kicks never target one.
- Ground reaches down to the level's bottom; falling past it (a pit)
  splats you back to the last checkpoint.
- Landing on a Smoothie from a jump or a fall defeats it and pops you off
  its top (`kick.stomp_pop`, a hop). Ramming one at speed hurts it and
  bounces you back; only a sideways air dash goes through. A double jump
  that rams one counts as a kick: it's knocked away and you keep climbing.
- Kicks have no knockback for Squishy (`kick.enemy_recoil`, `enemy_pop` 0):
  the enemy flies, he doesn't. A ground kick while rolling at the enemy
  stops the roll; an air kick leaves his flight as it was (the air moves
  still come back). The exception: a downward air kick (S, SE, SW) pops
  you off the enemy like a stomp (`kick.stomp_pop`), so a row can be
  hop-kicked.
- The goal is **three Lollipops**: rings turning on stems. Go through any
  one while it's edge-on (it looks like a line, give or take:
  `GOAL_EDGE_ON`) to finish; into one while it looks like a full circle
  and it bounces you back off its face (with a flash). They sit on the arc
  of a full jump at critical speed from the takeoff mark: the first near
  its top (10 u up), the second on the way down, the third **on the
  ground** (its middle a ring's radius up, 19 u past the mark), so rolling
  through it counts. All three is a TRIPLE LOLLIPOP (about 13.5 u/s, a
  takeoff within about half a u of the mark). After you've finished, a
  closed one lets you by. A Hang Tap slows their turning too. GOAL! (and
  x2, x3) shows, then the end screen, with three Lollipop icons: gold for
  each one gone through, an outline for each missed.
  - **Race start** (`goal_sync`): on the checkered runway, heading for the
    mark on the ground, the rings' turn eases onto your run
    (`GOAL_SYNC_RATE`), so if you keep your speed and jump on the mark
    each one opens as you reach it. No waiting for the phase: the Triple
    is your speed, your takeoff spot and a full swipe.
  - **Ring 3 lets rollers through:** on the ground within
    `GOAL_YIELD_REACH` (2.5 u) of it, it turns edge-on for you. Rolling
    through always finishes.
  - **The takeoff cue** (`draw_goal_cue`): a ghost up-arrow standing on
    the checkered ground at the mark. Too slow: flat, grey, still. At
    critical speed and coming: lit, squashing down and shaking harder as
    you near the mark (timed on seconds to the mark at your speed, so the
    rhythm is the same at any speed), with three rising ticks (sound and
    haptic: tick, tick, TOCK, the last on the mark). On the mark it
    springs to full height, overshoots a little and settles: jump. Gold
    after a Triple.
  - A hurt Squishy jumps exactly like a healthy one (a wound is drawn
    smaller; the physics radius is the same), so a hurt Squishy can
    Triple too.
- **Practice Lollipops**: one at each zone's end. They turn like the goal's
  and bounce you off their face the same, but going through one only
  plays a small fanfare and turns it gold; the run goes on. The first
  checkpoint's sits on the ground past the post (roll through it when it's
  edge-on), the second's is up a jump (`PRACTICE_HIGH`, 4 u), and the
  Lake's stands at the lip of the far bank where the exit's fountain
  throws you over (`LAKE_PRACTICE_H`; the checkpoint after it has none).
- Checkpoints are stone doorways seen half side-on: two posts and a
  lintel. Go through between the posts (in front of the back one, behind
  the near one). You can stand on the lintel, and landing on it doesn't
  count. Unreached, the doorway glows green; reached, the stones do.
- Checks (tests/kick/level_test.odin): 300 seeds are built and checked for
  seams, the floor span, spawns in the open, the goal, and array sizes;
  every chunk's steps and gaps are checked against the measured jump and
  run; and a bot that just holds right and jumps at what's ahead beats
  every difficulty 1 and 2 chunk, both ways round.

## Move murals and the ghost demo (TCH)

Two fallback teaching aids on the main run, to try out and then keep some, all or none of.

- **Move murals.** A stone tablet in the background just before a teach spot, with pictograms and no words. A circle is Squishy, a dot is a touch, an arrow is a swipe (a doubled arrow is the double jump), two arrows pushed apart is the spread (the disc), rings are slow-mo (Hang Tap), a bolt is Shock, and a dot between panels means "then". There are 15 of them, from the plank room to the sealed grotto. The shrine well has none, because its disc show already teaches the disc.
- **Ghost demo.** After `logic.ghost_fails` (3) splats at a teach spot, or `logic.ghost_idle` (10) s spent at one, a see-through Squishy acts out the move from the spot's start, with a touch ripple where the finger goes. It loops while you're at that spot. It's recorded by running the real game on a copy of the state, so it always shows a solve that works. The sealed grotto has a mural only, with no ghost.
- **TCH** (debug row, right of ZON) cycles through: both on, murals only, ghost only, and none. The toggles are `logic.murals` and `logic.ghost`.
