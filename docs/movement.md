# Movement at a glance (constants pass)

Each number below was measured by running the game's own physics on a flat
floor with the default tuning (apex hang, fall gravity and the rest
included). Heights are in u; Squishy is 0.9 u across. The TUN panel shows the
same numbers live as you change values (see the end of this file).

## Jumps (how high above the start)

| Move | Launch (u/s) | Rise | Apex at | Airtime |
|---|---|---|---|---|
| Flick jump (short swipe) | `ground_speed` 12.5 | 2.0 | 0.39 s | 0.76 s |
| Full jump (0.75 in swipe) | `full_jump_speed` 20 | 5.0 | 0.57 s | 1.12 s |
| Critical full jump (rolling 12.5+) | 20 × `critical_jump` 1.2 | 7.1 | 0.67 s | 1.33 s |
| Super jump (charged, N) | `super_jump` 25 | 7.7 | 0.70 s | 1.39 s |
| Plain double jump | `double_jump_speed` 11 | 1.6 | 0.35 s | |
| Hang Tap N (from rest) | burst 32 for 0.12 s, then 14 | 6.5 | | |
| Hang Tap NE (from rest) | burst 32, then 11 | 3.7 up, 8.3 across | | |
| Hang Tap E dash (from rest) | burst 32, then 12 | 12.9 across to the floor 2 u below | | |
| Same-wall jump (climb) | `samewall_up` 12 | 1.9 | | |
| Opposite-wall jump | `oppo_up` 14 / `oppo_out` 10 | 2.5 up, 7.8 across | | |
| Attack pop (thump / down-dash on an enemy) | `attack_pop` 20 | 5.0 | | |
| Enemy pop (after any hit, in the air) | `enemy_pop` 9 | 1.1 | | |

A full jump holding the run covers 10.0 u at `roll_max` (9 u/s) and 14.4 u
at `run_max` (14 u/s); a critical one at run_max covers 16.9 u.

## Running

- 0 to `roll_max` 9 u/s: 0.33 s (1.5 u).
- Then to `run_max` 14 u/s: 1.97 s in all (20.5 u). Critical speed
  (12.5) comes at about 1.4 s.
- Letting go at 14 u/s: stops in 0.79 s, 7.5 u (`coast` 0.3 s, then
  `ground_friction` 28).
- Reversing at 9 u/s: stops in 0.09 s, 0.3 u (`brake` 80 × `skid` 1.5).
- Air turnaround from 9 to −9 u/s: 0.34 s (`air_brake` 70, then
  `air_accel` 42).

## Gravity

`gravity` 38 rising, × `fall_gravity` 1.5 falling, `max_fall` 18. Inside
`apex_band` 3 u/s of the apex, gravity × `apex_gravity` 0.5 (the apex hang).

## Changed in this pass

- **`super_jump` 19 → 25.** It was 4.6 u, lower than a plain full jump
  (5.0) once full jumps grew. Now it is the highest ground jump (7.7 u),
  just above a critical jump (7.1 u) and level with a boosted spring.

## The TUN panel (live tuning)

TUN (debug overlay, under RST) opens a panel over the top of the screen.
Squishy stays in view and playable below it; held sideways, the panel takes
the left side.

- **FEEL (the first page):** about 15 things you can feel, each measured
  live: jump height and time, fall weight, hop, double, super, critical,
  hang and climb heights, roll and run speed and time, stop distance and air
  turn time. Press − or + and the constants behind it are solved (by
  bisection on real physics runs) so the game hits the new value. Every
  other feel stays put: a floatier jump time lowers gravity and then
  re-solves every launch speed, so all the heights stay where they were.
  The solved constants show yellow on their own pages, and COPY lists them.
  These are taps only (a solve takes a moment), and RESET on FEEL restores
  every solved constant (see `src/game/feel.odin` for which feel moves
  which).
- **Pages:** FEEL, RUN, JUMP, GRAVITY, AIR, WALLS, HANG TAP, DASH + DISC. `<` and
  `>` flip through them, and long pages come in parts.
- **Rows:** each row has − and +. A tap moves one step, and holding repeats
  12 times a second after 0.4 s. The change takes effect at once, and a
  changed value turns yellow.
- **Live numbers:** under the title are the heights (flick, full, critical,
  super, double, Hang Tap N), the length of a full jump at top speed, and the
  time to reach speed. They come from real runs of the physics and update
  as you change values.
- **COPY** puts every changed value on the clipboard (and in the log) as
  `tuning.json5` lines with the old value, ready to paste into a message.
- **A/B** (the footer) tunes the feels by asking which of two feels
  better. It never asks for a number. Each round nudges one feel, and the
  feels take turns. One of A and B is how it is now, and the other is the
  nudge. Which is which is hidden, and the numbers are hidden too. The big
  button flips between them and shows which one is live, so you play, flip,
  play again, and then tap KEEP A or KEEP B.
  - Keeping the nudge makes it the new best, and that feel's next nudge
    goes the same way, 1.25 times as far.
  - Keeping the old one turns that feel's next nudge round, at 0.6 times
    the size.

  This is a simple evolution strategy steered by your picks: each feel
  closes in on what you like. END keeps the best and stops, and COPY lists
  the changes (`src/game/ab.odin`).
- **RESET** puts the current page back to its defaults, and **CLOSE** shuts
  the panel.

Nothing is saved: a relaunch starts from `tuning.json5`.
