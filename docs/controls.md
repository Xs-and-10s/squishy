# Controls (sandbox)

Three touch controls, all relative to Squishy, anywhere on the screen.
Every number below is in `tuning.json5`.

## Move: hold left or right of the ball

Hold a finger anywhere on the screen left of the ball (its x on screen) to
roll left, right of it to roll right. A finger right on top of the ball
(within its radius) does nothing, and a finger on each side cancels out.

A finger moves the ball **the moment it lands**: no delay before rolling.
If, within `move_lock` (0.14 s), it leaves `move_slop` (14 pt), it was the
start of a swipe or spin and stops moving the ball. The cost is a nudge of a
few frames toward wherever a swipe started; on a phone that should be
invisible, but it's the first thing to check.

A held move finger can also **flick** (`flick_min`, 55 pt within
`swipe_max_time`) to kick, so one thumb can roll and then kick.

The debug overlay draws a faint vertical line through the ball: that's the
left/right boundary.

## Kick: swipe

One gesture for every kick. The game looks for the nearest kickable thing in
the swipe's direction, within reach of the ball's surface (`kick.reach`
0.6 u, enemies `kick.enemy_reach` 1.3 u, within `kick.cone` 60° of the
swipe), and you go the other way:

| Kick              | Swipe                                     | Result                                                        |
|-------------------|-------------------------------------------|---------------------------------------------------------------|
| Ground            | toward the floor (down, or down-diagonal) | jump; a diagonal also pushes you sideways, away from the kick |
| Wall, straight in | horizontally into a wall (≤ 20° below)    | bounce off, vertical speed kept                               |
| Wall, down along  | down, parallel to a wall (≥ 62° below)    | wall-jump upward                                              |
| Wall, oblique     | down-diagonal into a wall (20°–62°)       | ricochet: back along the mirror of the swipe, toward the opposite wall or platform |
| Ceiling           | up, under a ceiling                       | propelled downward                                            |
| Enemy             | toward an enemy                           | the attack: it's knocked along the swipe, you recoil and pop up if airborne |

Details that came up while building it:

- **Swipe up to jump.** Kicking the ground means swiping *down*. Most
  players will swipe *up* to jump first, so with `swipe_up_jumps` a swipe up
  with nothing above you, while you're on the ground, jumps anyway. Turn it
  off to try the pure kick-the-ground rule.
- **Buffer.** A swipe with nothing in reach waits `kick.buffer` (0.12 s) for
  a target, so swiping down just before landing still jumps.
- **Fast swipes fire early.** A swipe fires when you lift, or as soon as a
  straight stroke is `swipe_early` (70 pt) long, whichever comes first.
- **Speed is an attack** (no charge move): touching an enemy at
  `ball.speed_hit` (13 u/s) or faster hurts it, unless it's spiked. Slower,
  or spiked, you're bumped off. There's no player health yet; bumps count
  as "ouch" on the overlay.
- Kicking while a disc turns you back into a ball first.

## Disc: spin (the pizza-dough wiggle)

Wiggle a finger quickly back and forth, an ellipse that's almost a line:
three legs (`spin_reversals` 2) of at least `spin_leg_min` (16 pt) within
`spin_window` (0.7 s). The wiggle's angle locks the disc's tilt to the
nearest of:

| Wiggle along           | Tilt               | Flies like                                        |
|------------------------|--------------------|---------------------------------------------------|
| horizontal             | flat               | floats, keeps its speed                           |
| slightly down-right/left | 15° down-right/left | a long glide that way                           |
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
