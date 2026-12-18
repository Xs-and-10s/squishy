/*
The title's stage: the real Squishy, on a small floor with a pool beside
it, showing off his moves. He rests, does a move, rests, does the next,
and so on round the list (DEMO_MOVES), each through the same calls a
player's gestures make. Tapping to play: jump, Hang Tap, air dash east,
off the screen, and the run starts.

The stage is its own little room (build_stage), with the camera held
still on it. Its ground and water are there but not drawn: Squishy moves
on nothing, against the dark (splashes and bubbles still show). Haptics are dropped while it plays (the phone shouldn't buzz
in your hand on a menu); the sounds stay.
*/
package game

import "core:math"

import "../gestures"

Demo_Act :: enum {
	Swipe,  // a swipe toward deg (y down: 0 E, 90 S, 270 N), len pt (1000 = a full one)
	Hang,   // a Hang Tap
	Spin,   // the disc gesture (the spread), along deg (duck on the ground, disc in the air)
	Tap,    // back to a ball
	Charge, // a finger held on Squishy's column (the dash charge)
	Lift,   // ...and lifted
	Roll,   // hold a roll toward deg's side (0 = let go)
	Shock,
	Hurt,   // a hit: he shrinks
	Heal,   // healed: he grows back
	Smoothie, // one walks in from the east...
	Kick,     // ...and once it's in reach, a kick toward deg
}

Demo_Step :: struct {
	at:  f32, // s into the move
	act: Demo_Act,
	deg: f32,
	len: f32,
}

DEMO_REST :: 0.65 // s at rest between moves (Mark, 2026-12-16: halved from 1.3, so the moves come quicker)
DEMO_SETTLE :: 0.2 // s after a move's last step before he heads home (halved from 0.4)
DEMO_FINGER :: u64(0xD3A0) // the charge's pretend finger
DEMO_HOME :: Vec2{0, -0.6}

// Jumps first, and between the others.
DEMO_MOVES := [?][]Demo_Step{
	{{0, .Swipe, 270, 1000}},                                                      // jump N
	{{0, .Spin, 0, 0}, {1.1, .Tap, 0, 0}},                                         // duck
	{{0, .Swipe, 270, 0}, {1.0, .Swipe, 270, 0}},                                  // hops N
	{{0, .Smoothie, 0, 0}, {0.1, .Kick, 0, 200}},                                  // kick E (at a Smoothie)
	{{0, .Swipe, 270, 1000}, {0.3, .Spin, 0, 0}, {2.4, .Tap, 0, 0}},               // jump N, disc-
	{{0, .Charge, 0, 0}, {0.75, .Swipe, 0, 200}, {0.8, .Lift, 0, 0}},              // charge, dash E
	{{0, .Swipe, 270, 1000}, {0.3, .Hang, 0, 0}, {0.75, .Swipe, 90, 200}},         // jump N, Hang Tap, thump
	{{0, .Hurt, 0, 0}, {1.4, .Heal, 0, 0}},                                        // hit: shrink, heal: grow
	{                                                                              // the pool
		{0, .Roll, 180, 0}, {0.5, .Roll, 0, 0},
		{1.0, .Swipe, 270, 200}, {1.4, .Swipe, 270, 200},                           // strokes N
		{1.9, .Swipe, 90, 200}, {2.3, .Swipe, 90, 200},                             // sink S
		{2.9, .Shock, 0, 0},
		{4.0, .Swipe, 270, 200}, {4.35, .Swipe, 270, 200}, {4.7, .Swipe, 315, 200}, // up and out
	},
	{{0, .Swipe, 270, 1000}, {0.3, .Hang, 0, 0}, {0.75, .Swipe, 270, 200}},        // jump N, Hang Tap, high jump N
	{{0, .Swipe, 270, 1000}, {0.3, .Spin, 90, 0}, {1.6, .Tap, 0, 0}},              // jump N, disc|
}

// The way out when you tap to play: jump, Hang Tap, air dash east.
DEMO_EXIT := [?]Demo_Step{{0, .Swipe, 270, 1000}, {0.3, .Hang, 0, 0}, {0.7, .Swipe, 0, 200}}
DEMO_EXIT_T :: 1.5 // s: then the run

Demo :: struct {
	move:    int,  // into DEMO_MOVES
	t:       f32,  // s into the move (or the rest)
	step:    int,  // the next step
	resting: bool,
	homing:  bool,
	exiting: bool, // tapped to play: on the way out
}

// The stage: a floor (top at y 0) with a pool on its west side, walls
// beyond the screen's edges.
build_stage :: proc(s: ^State) {
	r := &s.room
	r^ = {}
	r.lo = {-40, -30}
	r.size = {80, 70}
	r.start = DEMO_HOME
	add_solid(r, {-6.5, 3, 4.5, 37})   // the pool's bed (first: the others draw over its sides)
	add_solid(r, {-40, 0, 33.5, 40}) // west of the pool
	add_solid(r, {-2, 0, 42, 40})  // home
	add_solid(r, {-40, -30, 2, 70})
	add_solid(r, {38, -30, 2, 70})
	add_water(r, {-6.5, 0, 4.5, 3})
	refresh_live(r)
}

// The camera, held on the stage: the floor this far down the screen.
stage_camera :: proc(s: ^State) -> Vec2 {
	if s.screen.y <= 0 do return DEMO_HOME
	// Upright: in the middle, under the name. Sideways: on the left, with
	// the name and the buttons on the right.
	land := landscape(s)
	f: f32 = land ? 0.72 : 0.47
	x: f32 = land ? 0.5 - 0.3 : 0 // Squishy's home this far left of the middle (of the width)
	return {x * s.screen.x / px_per_u(s), -(f - 0.5) * s.screen.y / px_per_u(s)} // (upright: Squishy centered, Mark)
}

demo_reset :: proc(s: ^State) {
	s.run.demo = {resting = true}
	s.key_move = 0
}

// Each frame on the title (after the world's ticks).
demo_tick :: proc(s: ^State, dt: f32) {
	d := &s.run.demo
	b := &s.ball
	d.t += dt
	defer s.haptic_n = 0 // the world's and the moves' (after them)
	if d.exiting {
		demo_steps(s, DEMO_EXIT[:])
		if d.t >= DEMO_EXIT_T do begin_run(s, s.level.seed)
		return
	}
	if d.resting {
		if d.t >= DEMO_REST {
			d.resting, d.t, d.step = false, 0, 0
		}
		return
	}
	moves := DEMO_MOVES[d.move]
	if d.step < len(moves) {
		demo_steps(s, moves)
		return
	}
	// The move's done once he's settled; then home, then rest.
	if s.life.wounds > 0 || b.in_water || !b.grounded || b.form != .Ball || d.t < moves[len(moves) - 1].at + DEMO_SETTLE do return
	dx := DEMO_HOME.x - b.pos.x
	if abs(dx) > 0.35 {
		d.homing = true
		s.key_move = abs(dx) > 1.2 ? math.sign(dx) : math.sign(dx) * 0.6
		return
	}
	s.key_move = 0
	if abs(b.vel.x) > 0.3 do return
	d.homing = false
	s.enemies = {} // (a kicked Smoothie doesn't come back)
	d.move = (d.move + 1) % len(DEMO_MOVES)
	d.resting, d.t, d.step = true, 0, 0
}

demo_steps :: proc(s: ^State, steps: []Demo_Step) {
	d := &s.run.demo
	for d.step < len(steps) && steps[d.step].at <= d.t {
		st := steps[d.step]
		if st.act == .Kick && !demo_enemy_near(s) {
			d.t = st.at // (waits for it)
			return
		}
		demo_do(s, st)
		d.step += 1
	}
}

demo_do :: proc(s: ^State, st: Demo_Step) {
	b := &s.ball
	a := st.deg * math.RAD_PER_DEG
	dir := Vec2{math.cos(a), math.sin(a)}
	switch st.act {
	case .Swipe:
		charge := b.charge_finger == DEMO_FINGER
		hold := charge ? f64(b.charge_t) : 0
		swipe(s, dir, {len = st.len, hold = hold, charge = charge})
	case .Hang:
		start_hang(s)
	case .Spin:
		spin(s, st.deg)
	case .Tap:
		handle_gesture(s, {kind = .Tap})
	case .Charge:
		p := world_to_px(s, b.pos) / max(s.px_per_pt, 0.01)
		gestures.feed(&s.recognizer, {DEMO_FINGER, .Down, p, s.frame_time})
		gestures.set_charge(&s.recognizer, DEMO_FINGER)
		b.charge_finger, b.charge_t = DEMO_FINGER, 0
	case .Lift:
		gestures.feed(&s.recognizer, {DEMO_FINGER, .Cancel, {}, s.frame_time})
		for _ in gestures.take(&s.recognizer) {}
		if b.charge_finger == DEMO_FINGER do b.charge_finger, b.charge_t = 0, 0
	case .Roll:
		s.key_move = st.deg == 0 ? 0 : (math.cos(a) < 0 ? -1 : 1)
	case .Shock:
		shock(s)
	case .Hurt:
		hurt(s)
	case .Heal:
		s.life.wounds = 0
	case .Smoothie:
		// Walking west, turning back short of him (so it never bumps him).
		spawn_enemy(s, {pos = {4.8, -0.55}, x0 = 1.6, x1 = 6})
		for &e in s.enemies do if e.alive do e.facing = -1
	case .Kick:
		swipe(s, dir, {len = st.len})
	}
}

demo_enemy_near :: proc(s: ^State) -> bool {
	for e in s.enemies do if e.alive && abs(e.pos.x - s.ball.pos.x) < 2.0 do return true
	return false
}

// Tap to play: the way out, then the run.
demo_exit :: proc(s: ^State) {
	d := &s.run.demo
	if d.exiting do return
	b := &s.ball
	if b.in_water || !b.grounded || s.life.wounds > 0 || b.form != .Ball {
		// Mid-move: back home first, quietly.
		s.life = {}
		reset_ball(s)
		s.camera = stage_camera(s)
	}
	if b.charge_finger == DEMO_FINGER do demo_do(s, {act = .Lift})
	s.key_move = 0
	d^ = {exiting = true}
}
