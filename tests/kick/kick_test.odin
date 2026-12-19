// Kicks, the disc and the duck, on the real test room with default tuning.
package kick_test

import "core:math"
import "core:math/linalg"
import "core:testing"

import game "../../src/game"

DT :: f32(1.0 / 120.0)

setup :: proc(pos: game.Vec2) -> ^game.State {
	s := new(game.State)
	game.init(s, game.DEFAULT_TUNING)
	s.tuning.debug_overlay = true // (the sandbox's tests press its debug buttons)
	s.ball.pos = pos
	run(s, 0.1) // settle: contacts are known after a tick
	return s
}

run :: proc(s: ^game.State, secs: f32) {
	for t := f32(0); t < secs; t += DT do game.tick(s, DT)
}

dir_deg :: proc(deg: f32) -> game.Vec2 {
	a := deg * math.RAD_PER_DEG
	return {math.cos(a), math.sin(a)}
}

last_kick :: proc(s: ^game.State) -> game.Kick_Kind {
	k, _ := s.log[0].kind.(game.Kick_Kind)
	return k
}

@(test)
swipe_down_on_ground_jumps :: proc(t: ^testing.T) {
	s := setup({14, 29.5})
	s.tuning.kick.swipe_down_jumps = true // (off by default)
	defer free(s)
	testing.expect(t, s.ball.grounded, "starts on the floor")
	game.swipe(s, dir_deg(90))
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Ground)
	testing.expect(t, s.ball.vel.y < -s.tuning.kick.ground_speed * 0.9, "going up")
}

@(test)
diagonal_ground_kick_pushes_away :: proc(t: ^testing.T) {
	s := setup({14, 29.5})
	s.tuning.kick.swipe_down_jumps = true // (off by default)
	defer free(s)
	game.swipe(s, dir_deg(60)) // down-right
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Ground)
	testing.expect(t, s.ball.vel.x < 0, "pushed left, away from the kick")
}

@(test)
swipe_up_on_ground_jumps_anyway :: proc(t: ^testing.T) {
	s := setup({14, 29.5})
	defer free(s)
	game.swipe(s, dir_deg(270))
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Jump_Fallback)
	testing.expect(t, s.ball.vel.y < -s.tuning.kick.ground_speed * 0.9, "going up")
}

@(test)
ceiling_kick_goes_down :: proc(t: ^testing.T) {
	// Just under the low overhang (its underside is at y = 26).
	s := setup({25, 29.5})
	defer free(s)
	s.ball.pos = {41, 26.8}
	s.ball.vel = {}
	game.tick(s, DT)
	game.swipe(s, dir_deg(270))
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Ceiling)
	testing.expect(t, s.ball.vel.y > 10, "propelled down")
}

// In the shaft, against the left room wall (its face is at x = 2), high up.
wall_setup :: proc() -> ^game.State {
	s := setup({14, 29.5})
	s.ball.pos = {2.5, 18}
	s.ball.vel = {0, 3}
	s.ball.coyote_t = 0 // teleported, not rolled off
	run(s, 0.02)
	return s
}

@(test)
straight_into_wall_bounces_keeping_vertical :: proc(t: ^testing.T) {
	s := wall_setup()
	defer free(s)
	vy := s.ball.vel.y
	game.swipe(s, dir_deg(180)) // W, into the wall
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Wall_Bounce)
	testing.expect(t, s.ball.vel.x > 10, "bounced right")
	testing.expect_value(t, s.ball.vel.y, vy) // vertical kept
}

@(test)
down_on_wall_climbs_the_same_wall :: proc(t: ^testing.T) {
	s := wall_setup()
	defer free(s)
	y0 := s.ball.pos.y
	for _ in 0 ..< 4 {
		game.swipe(s, dir_deg(92)) // S (snapped)
		testing.expect_value(t, last_kick(s), game.Kick_Kind.Same_Wall_Jump)
		s.key_move = -1 // hold into the wall between jumps
		run(s, 0.45)
		testing.expect(t, s.ball.pos.x < 3, "stays on the wall")
	}
	testing.expectf(t, s.ball.pos.y < y0 - 3, "climbed: %v -> %v", y0, s.ball.pos.y)
}

@(test)
down_into_wall_leaps_to_the_opposite_wall :: proc(t: ^testing.T) {
	s := wall_setup()
	defer free(s)
	game.swipe(s, dir_deg(130)) // SW, into the left wall
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Oppo_Wall_Jump)
	testing.expect(t, s.ball.vel.x > 5 && s.ball.vel.y < -5, "up and away")
	// The pillar across the shaft (face at x = 5) is reached while still rising-ish.
	run(s, 0.3)
	side, _ := game.wall_near(s)
	testing.expectf(t, side == 1, "on the pillar: %v", s.ball.pos)
	// ...and leap back.
	game.swipe(s, dir_deg(45)) // SE, into the right-hand wall
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Oppo_Wall_Jump)
	testing.expect(t, s.ball.vel.x < -5, "back left")
}

@(test)
wall_slide :: proc(t: ^testing.T) {
	s := wall_setup()
	defer free(s)
	s.key_move = -1 // hold into the wall
	run(s, 0.5)
	testing.expect(t, s.ball.sliding, "sliding")
	testing.expect(t, s.ball.vel.y <= s.tuning.ball.wall_slide + 0.01, "slowly")
	run(s, 7)
	testing.expect(t, s.ball.grounded, "reached the floor")
	testing.expect(t, !s.ball.sliding, "rolling into the wall now, not sliding")
}

@(test)
swipes_snap_to_eight_directions :: proc(t: ^testing.T) {
	testing.expect_value(t, game.snap8(dir_deg(80)), game.Vec2{0, 1})
	testing.expect_value(t, game.snap8(dir_deg(-100)), game.Vec2{0, -1})
	testing.expect_value(t, game.snap8(dir_deg(10)), game.Vec2{1, 0})
	d := game.snap8(dir_deg(50))
	testing.expect(t, abs(d.x - d.y) < 1e-5 && d.x > 0, "SE")
}

// Jump height follows the swipe's length: a flick is a hop, a full-length
// swipe (kick.full_jump_in) a full jump, well over a 3 u staircase step.
@(test)
jump_height_follows_the_swipe :: proc(t: ^testing.T) {
	peak :: proc(len: f32) -> f32 {
		s := setup({20, 29.5})
		defer free(s)
		game.swipe(s, dir_deg(270), {len = len})
		top := f32(29.55)
		for _ in 0 ..< 240 {
			game.tick(s, DT)
			top = min(top, s.ball.pos.y)
		}
		return 29.55 - top
	}
	full := s_full_pt()
	hop, half, max_ := peak(30), peak(full * 0.5), peak(full)
	testing.expectf(t, hop < 2.9, "hop %v (must not clear a 3 u step)", hop)
	testing.expectf(t, half > hop + 0.5 && half < max_ - 0.5, "half %v", half)
	testing.expectf(t, max_ > 4.5, "full %v", max_)
	testing.expectf(t, peak(full * 3) == max_, "longer than full doesn't go higher")
}

s_full_pt :: proc() -> f32 {
	k := game.DEFAULT_TUNING.kick
	return k.full_jump_in * k.pt_per_inch
}

// The jump fires early and keeps growing while the finger keeps going.
@(test)
jump_grows_while_the_swipe_goes_on :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	f := &s.recognizer.fingers[0]
	f^ = {active = true, id = 7, start = {100, 100}, pos = {100, 60}}
	game.swipe(s, dir_deg(270), {finger = 7, from = {100, 100}, len = 40})
	v0 := s.ball.vel.y
	game.tick(s, DT)
	f.pos = {100, 100 - s_full_pt()} // the finger carries on to full length
	game.tick(s, DT)
	testing.expectf(t, s.ball.vel.y < v0 - 4, "grew: %v -> %v", v0, s.ball.vel.y)
}

@(test)
hang_tap_then_moves :: proc(t: ^testing.T) {
	Case :: struct {
		deg:  f32,
		kind: game.Kick_Kind,
	}
	for c in ([]Case{{270, .Hang_High_Jump}, {315, .Hang_Oblique_Jump}, {0, .Hang_Dash}, {90, .Thump}}) {
		s := setup({33, 29.5})
		s.ball.pos, s.ball.vel = {33, 18}, {6, -3}
		game.tick(s, DT)
		game.start_hang(s)
		p0 := s.ball.pos
		run(s, 0.4)
		testing.expectf(t, game.speed(s.ball.pos - p0) < 0.5, "slow motion: moved %v", s.ball.pos - p0)
		game.swipe(s, dir_deg(c.deg))
		testing.expect_value(t, last_kick(s), c.kind)
		testing.expect(t, s.ball.hang_t == 0, "hang over")
		free(s)
	}
	// Once per airtime.
	s := setup({33, 29.5})
	defer free(s)
	s.ball.pos = {33, 18}
	game.tick(s, DT)
	game.start_hang(s)
	game.swipe(s, dir_deg(270))
	game.start_hang(s)
	testing.expect(t, s.ball.hang_t == 0, "no second hang before landing")
}

@(test)
ground_dash_needs_a_charge :: proc(t: ^testing.T) {
	s := setup({33, 29.5})
	defer free(s)
	game.swipe(s, dir_deg(0))
	testing.expect(t, abs(s.ball.vel.x) < 1, "a plain sideways swipe doesn't dash")
	run(s, 0.2)
	game.swipe(s, dir_deg(0), {hold = 0.3})
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Ground_Dash)
	testing.expect(t, s.ball.vel.x > 10, "dashing")
}

// Let go of the direction to swipe: speed holds for kick.coast.
@(test)
critical_speed_survives_lifting_the_thumb :: proc(t: ^testing.T) {
	s := setup({33, 29.5})
	defer free(s)
	s.key_move = 1
	for i := 0; i < 400 && !game.is_critical(s); i += 1 do game.tick(s, DT)
	s.key_move = 0
	run(s, 0.15)
	testing.expect(t, game.is_critical(s), "still critical after letting go")
	game.swipe(s, dir_deg(270))
	testing.expect(t, s.ball.vel.y < -s.tuning.kick.ground_speed * 1.1, "the higher jump")
}

@(test)
critical_speed_jumps_higher :: proc(t: ^testing.T) {
	s := setup({33, 29.5})
	defer free(s)
	s.key_move = 1
	for i := 0; i < 400 && !game.is_critical(s); i += 1 do game.tick(s, DT)
	testing.expectf(t, game.is_critical(s), "reached critical speed (at %v, %v u/s)", s.ball.pos.x, s.ball.vel.x)
	game.swipe(s, dir_deg(270))
	testing.expect(t, s.ball.vel.y < -s.tuning.kick.ground_speed * 1.1, "higher jump")
}

@(test)
double_jump_and_air_dash_once_each :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos = {33, 20}
	s.ball.vel = {}
	s.ball.coyote_t = 0 // teleported, not rolled off
	run(s, 0.05)
	game.swipe(s, dir_deg(270))
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Double_Jump)
	run(s, 0.15)
	game.swipe(s, dir_deg(0))
	testing.expect(t, last_kick(s) != .Air_Dash && s.ball.vel.x < 1, "no air dash without a hang tap")
	s.ball.kick_cd = 0
	game.start_hang(s)
	game.swipe(s, dir_deg(0))
	run(s, 0.05)
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Hang_Dash)
	testing.expect(t, s.ball.vel.x > 10, "dashing")
	run(s, 0.3)
	n := s.stats.kicks[.Double_Jump]
	game.swipe(s, dir_deg(270))
	testing.expect_value(t, s.stats.kicks[.Double_Jump], n) // spent
}

@(test)
nothing_in_reach_buffers :: proc(t: ^testing.T) {
	s := setup({14, 29.5})
	defer free(s)
	s.ball.pos = {14, 28.5} // 1 u above the floor, falling
	s.ball.vel = {0, 8}
	game.tick(s, DT)
	s.ball.coyote_t = 0
	s.ball.used_double = true // (else N is the double jump)
	game.swipe(s, dir_deg(270))
	testing.expect(t, s.ball.pending_t > 0, "waiting for a target")
	run(s, 0.12)
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Jump_Fallback)
}

@(test)
kick_enemy :: proc(t: ^testing.T) {
	s := setup({14, 29.5})
	defer free(s)
	e := &s.enemies[0]
	e.pos = s.ball.pos + {1.2, 0}
	e.home = e.pos
	e.vel = {}
	game.swipe(s, dir_deg(0))
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Enemy)
	testing.expect(t, !e.alive, "the plain enemy goes down in one kick")
	testing.expect(t, e.vel.x > 5, "knocked along the swipe")
}

@(test)
spin_in_air_makes_a_disc_and_landing_ends_it :: proc(t: ^testing.T) {
	s := setup({14, 29.5})
	defer free(s)
	s.ball.pos = {45, 21} // clear of the overhang's spikes
	s.ball.vel = {}
	run(s, 0.02)
	game.spin(s, 38) // snaps to 45
	testing.expect_value(t, s.ball.form, game.Form.Disc)
	testing.expect_value(t, s.ball.tilt, 45)
	run(s, 0.5)
	testing.expect(t, s.ball.vel.x > 1, "a 45° down-right disc dives right")
	run(s, 3)
	testing.expect_value(t, s.ball.form, game.Form.Ball) // landed
}

@(test)
horizontal_disc_falls_slower :: proc(t: ^testing.T) {
	a := setup({14, 29.5})
	b := setup({14, 29.5})
	defer free(a)
	defer free(b)
	for s in ([]^game.State{a, b}) {
		s.ball.pos = {40, 8}
		s.ball.vel = {}
		run(s, 0.02)
	}
	game.spin(b, 0)
	run(a, 0.5)
	run(b, 0.5)
	testing.expectf(t, b.ball.vel.y < a.ball.vel.y * 0.5, "disc %v vs ball %v", b.ball.vel.y, a.ball.vel.y)
}

@(test)
tap_cancels_disc :: proc(t: ^testing.T) {
	s := setup({14, 29.5})
	defer free(s)
	s.ball.pos = {40, 10}
	run(s, 0.02)
	game.spin(s, 90)
	game.handle_gesture(s, {kind = .Tap})
	testing.expect_value(t, s.ball.form, game.Form.Ball)
}

@(test)
spin_on_ground_ducks :: proc(t: ^testing.T) {
	s := setup({14, 29.5})
	defer free(s)
	game.spin(s, 0)
	testing.expect_value(t, s.ball.form, game.Form.Duck)
	run(s, 0.2)
	testing.expect(t, s.ball.grounded, "still on the floor")
	game.handle_gesture(s, {kind = .Tap})
	testing.expect_value(t, s.ball.form, game.Form.Ball)
}

@(test)
updraft_lifts_the_disc :: proc(t: ^testing.T) {
	s := setup({14, 29.5})
	defer free(s)
	s.ball.pos = {57.5, 20}
	s.ball.vel = {}
	run(s, 0.02)
	game.spin(s, 0)
	y0 := s.ball.pos.y
	run(s, 1)
	testing.expectf(t, s.ball.pos.y < y0 - 1, "rose in the updraft: %v -> %v (vel %v, %v)", y0, s.ball.pos, s.ball.vel, s.ball.form)
}

// tuning.json5 parses and matches the defaults in tuning.odin (keep them in
// step; the file is what gets tuned, the defaults are the fallback).
@(test)
tuning_file_matches_defaults :: proc(t: ^testing.T) {
	loaded := game.load_tuning()
	d := game.DEFAULT_TUNING
	testing.expect_value(t, loaded.ball, d.ball)
	testing.expect_value(t, loaded.kick, d.kick)
	testing.expect_value(t, loaded.disc, d.disc)
	testing.expect_value(t, loaded.enemy, d.enemy)
	testing.expect_value(t, loaded.look, d.look)
	testing.expect_value(t, loaded.gestures, d.gestures)
	testing.expect_value(t, loaded.abilities, d.abilities)
	testing.expect_value(t, loaded.assist, d.assist)
	testing.expect_value(t, loaded.juice, d.juice)
	testing.expect_value(t, loaded.view_short, d.view_short)
}

@(test)
coyote_jump_off_an_edge :: proc(t: ^testing.T) {
	try_after :: proc(secs: f32) -> game.Kick_Kind {
		s := setup({20, 29.5})
		defer free(s)
		// On the first step (x 9 to 13, top 27), rolling off its right edge.
		s.ball.pos, s.ball.vel = {12.5, 26.55}, {8, 0}
		for i := 0; i < 200 && (s.ball.grounded || s.ball.pos.x < 13); i += 1 do game.tick(s, DT)
		run(s, secs)
		game.swipe(s, dir_deg(270))
		return last_kick(s)
	}
	testing.expect_value(t, try_after(0.05), game.Kick_Kind.Jump_Fallback)
	testing.expect(t, try_after(0.13) != .Jump_Fallback, "too late: no ground jump") // (later, the floor is in reach: a buffered landing jump)
}

// Landing fast with the finger on the far side brakes, harder the farther
// from Squishy the finger is.
@(test)
braking_scales_with_finger_distance :: proc(t: ^testing.T) {
	after :: proc(offset_pt: f32) -> f32 {
		s := setup({33, 29.5})
		defer free(s)
		s.screen = {1179, 2556}
		s.px_per_pt = 3
		run(s, 0.3) // camera settles
		s.ball.vel = {12, 0}
		ball_pt := game.world_to_px(s, s.ball.pos).x / 3
		s.recognizer.fingers[0] = {active = true, id = 5, role = .Move, pos = {ball_pt - offset_pt, 400}}
		run(s, 0.1)
		return s.ball.vel.x
	}
	near, far := after(40), after(200)
	testing.expectf(t, far < near - 2, "far %v should brake harder than near %v", far, near)
}

// Rising past the underside corner of a step (x 14 to 18, bottom y 25) by
// 0.2 u: slip round it, no bonk, no sideways fling.
@(test)
corner_correction_slips_round :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel = {14 - 0.45 + 0.2, 26.5}, {0, -18}
	s.ball.coyote_t = 0
	for i := 0; i < 60 && s.ball.pos.y > 23.5; i += 1 {
		game.tick(s, DT)
		testing.expect(t, !s.ball.ceiling, "no bonk")
	}
	testing.expectf(t, s.ball.pos.y <= 23.5, "went on up past it (y %v)", s.ball.pos.y)
	testing.expectf(t, abs(s.ball.vel.x) < 0.01, "no fling (vx %v)", s.ball.vel.x)
	testing.expect(t, s.ball.pos.x <= 14 - 0.45, "nudged out")
}

// Dropping onto a step's top corner (x 19, top 21): the goo squishes onto
// it, never bounces up or flies sideways. Without corner_absorb it did.
@(test)
corner_absorbs_instead_of_bouncing :: proc(t: ^testing.T) {
	worst :: proc(absorb: bool) -> (up, side: f32) {
		s := setup({20, 29.5})
		defer free(s)
		s.tuning.assist.corner_absorb = absorb
		s.ball.pos, s.ball.vel = {18.85, 19}, {0, 15}
		s.ball.coyote_t = 0
		for _ in 0 ..< 30 {
			game.tick(s, DT)
			up = max(up, -s.ball.vel.y)
			side = max(side, abs(s.ball.vel.x))
		}
		return
	}
	up, side := worst(true)
	testing.expectf(t, up < 0.5 && side < 0.5, "absorbed: up %v side %v", up, side)
	up, side = worst(false)
	testing.expectf(t, up > 2, "(the old bounce, for comparison: up %v)", up)
}

// Falling past a step's side (x 14, top 24) with the center 0.3 u below its
// top, moving toward it: roll up onto it.
@(test)
ledge_pop_onto_a_step :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel = {14 - 0.46, 24.3}, {6, 2}
	s.ball.coyote_t = 0
	run(s, 0.1)
	testing.expect(t, s.stats.kicks[.Ledge_Pop] == 0, "not a kick") // logged only
	popped := false
	for e in s.log do if k, ok := e.kind.(game.Kick_Kind); ok && k == .Ledge_Pop do popped = true
	testing.expect(t, popped, "popped")
	testing.expect(t, s.ball.grounded && s.ball.pos.y < 24, "standing on top")
	testing.expect(t, s.ball.vel.x > 2.5, "kept its speed") // (6 u/s, less 0.1 s of ground friction)
}

// Mark: the pop's snap was a visible jump. The physics still snaps (as
// forgiving as before), but he's drawn easing up onto the step: no frame
// moves him more than a small step, and he ends where the physics is.
@(test)
ledge_pop_is_drawn_smoothly :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel = {14 - 0.46, 24.3}, {6, 2}
	s.ball.coyote_t = 0
	prev, _, _ := game.ball_look(s)
	biggest, snapped: f32
	for _ in 0 ..< 30 {
		before := s.ball.pos
		game.update(s, 1.0 / 60)
		snapped = max(snapped, s.ball.pos.y - before.y < -0.3 ? before.y - s.ball.pos.y : 0)
		c, _, _ := game.ball_look(s)
		biggest = max(biggest, abs(c.y - prev.y))
		prev = c
	}
	testing.expectf(t, snapped > 0.5, "the physics still snaps (%v u)", snapped)
	testing.expectf(t, biggest < 0.35, "drawn in small steps (biggest %v u a frame)", biggest)
	testing.expectf(t, linalg.length(s.ball.snap) < 0.01, "caught up (%v)", s.ball.snap)
}

// The same pop onto the dais (x 25 to 31, top 29) with the plain enemy at
// its edge: it's shoved back, unhurt; with ledge_pop_damage, hurt. A spiked
// one blocks the pop and bumps you.
@(test)
ledge_pop_with_an_enemy :: proc(t: ^testing.T) {
	pop :: proc(spiked, damage: bool) -> (s: ^game.State, popped: bool) {
		s = setup({20, 29.5})
		s.tuning.assist.ledge_pop_damage = damage
		e := &s.enemies[0]
		e.spiked = spiked
		e.hp = spiked ? 2 : 1
		e.pos, e.vel = {25.6, 28.45}, {}
		s.ball.pos, s.ball.vel = {25 - 0.46, 29.3}, {5, 0}
		s.ball.coyote_t = 0
		for _ in 0 ..< 3 do game.tick(s, DT)
		for l in s.log do if k, ok := l.kind.(game.Kick_Kind); ok && k == .Ledge_Pop do popped = true
		return
	}
	s, popped := pop(false, false)
	testing.expect(t, popped, "popped")
	testing.expect(t, s.enemies[0].alive && s.enemies[0].vel.x > 4, "shoved back, unhurt")
	testing.expect_value(t, s.stats.ouches, 0)
	free(s)

	s, popped = pop(false, true)
	testing.expect(t, popped && !s.enemies[0].alive, "implicit kick defeats it")
	free(s)

	s, popped = pop(true, false)
	testing.expect(t, !popped, "spiked blocks the pop")
	testing.expect_value(t, s.stats.ouches, 1)
	testing.expect(t, s.ball.vel.x < 0, "bumped off")
	free(s)
}

// Apex hang: lighter gravity round the top of a jump.
@(test)
apex_gravity_is_lighter :: proc(t: ^testing.T) {
	dv :: proc(vy: f32) -> f32 {
		s := setup({20, 29.5})
		defer free(s)
		s.ball.pos, s.ball.vel = {34, 20}, {0, vy}
		s.ball.coyote_t = 0
		s.ball.grounded = false
		game.tick(s, DT)
		return s.ball.vel.y - vy
	}
	testing.expectf(t, dv(-1) < dv(-10) * 0.7, "apex %v vs rising %v", dv(-1), dv(-10))
}

@(test)
fall_speed_is_capped :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel = {58, 3}, {0, 0}
	s.tuning.kick.coyote = 0
	top := f32(0)
	for _ in 0 ..< 60 {
		game.tick(s, DT)
		top = max(top, s.ball.vel.y)
	}
	testing.expectf(t, top <= s.tuning.ball.max_fall + 0.01, "fell at %v", top)
}

// A swipe W just before the wall is in reach still bounces off it
// (kick_buffer); a swipe down waits jump_buffer.
@(test)
kick_buffer_catches_a_wall :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.tuning.abilities.air_dash = false
	s.ball.pos, s.ball.vel = {3.6, 18}, {-6, 0}
	s.ball.coyote_t, s.ball.kick_cd = 0, 0
	game.tick(s, DT)
	game.swipe(s, dir_deg(180))
	testing.expect_value(t, s.ball.pending_t, s.tuning.assist.kick_buffer)
	run(s, 0.12)
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Wall_Bounce)
	testing.expect(t, s.ball.vel.x > 5, "bounced away")

	s.ball.pos, s.ball.vel = {34, 20}, {0, 0} // nothing near
	s.ball.kick_cd, s.ball.coyote_t = 0, 0
	game.tick(s, DT)
	s.ball.used_double = true
	game.swipe(s, dir_deg(270))
	testing.expect_value(t, s.ball.pending_t, s.tuning.assist.jump_buffer)
}

// The shaft at the far left (x 2 to 5, up to y 8), climbed with real
// touches through the recognizer, 60 fps: same-wall jumps (swipe S at each
// jump's top) and opposite-wall jumps (swipe down into each wall on
// arrival). Each with the swipe starting off Squishy's column, on it (was a
// hang tap: S became a hang drop), after the thumb rests 0.2 s (was locked as
// a move finger: down swipes ignored, and it peeled Squishy off the wall),
// and a little late.
CLIMB_FRAME :: 1.0 / 60.0

Climb_Swipe :: struct { offset, rest: f32 }

ball_pt :: proc(s: ^game.State) -> game.Vec2 {
	return game.world_to_px(s, s.ball.pos) / s.px_per_pt
}

climb :: proc(oppo: bool, sw: Climb_Swipe) -> (top: bool) {
	s := new(game.State)
	defer free(s)
	game.init(s, game.DEFAULT_TUNING)
	s.screen = {1179, 2556}
	s.px_per_pt = 3
	s.ball.pos = {2.46, 29.5}
	for _ in 0 ..< 60 do game.update(s, CLIMB_FRAME)
	s.ball.pos, s.ball.vel, s.ball.coyote_t = {2.46, 24}, {}, 0
	id := u64(1)
	best := s.ball.pos.y
	phase := 0 // 0 waiting, 1 resting, 2 stroking
	t_phase := f32(0)
	p: game.Vec2
	jumps := 0
	last_side := 0
	for i := 0; i < 60 * 12 && jumps < 30; i += 1 {
		b := &s.ball
		side, _ := game.wall_near(s)
		now := s.frame_time
		switch phase {
		case 0:
			// a player starts the swipe at the apex (same) or on reaching the wall (oppo)
			ready := (side != 0 && !b.grounded && (oppo ? side != last_side : b.vel.y >= -1)) || (b.grounded && jumps == 0)
			if ready {
				p = ball_pt(s) + {sw.offset, 150}
				if oppo && side > 0 do p.x = ball_pt(s).x - sw.offset
				game.touch(s, {id, .Down, p, now})
				phase, t_phase = 1, 0
				last_side = side
			}
		case 1:
			t_phase += CLIMB_FRAME
			if t_phase >= sw.rest do phase, t_phase = 2, 0
		case 2:
			d := game.Vec2{0, 1}
			if oppo || jumps == 0 && false {
				side2 := side != 0 ? side : -1
				d = {f32(side2) * 0.7071, 0.7071}
			}
			p += d * 25
			t_phase += CLIMB_FRAME
			if t_phase >= 4 * CLIMB_FRAME {
				game.touch(s, {id, .Up, p, now})
				id += 1
				phase = 0
				jumps += 1
			} else {
				game.touch(s, {id, .Move, p, now})
			}
		}
		game.update(s, CLIMB_FRAME)
		best = min(best, s.ball.pos.y)
		if s.ball.pos.y < 7.6 do break
	}
	return best < 7.6 // standing on the pillar or the ledge at the shaft's top
}

@(test)
climb_the_left_shaft_both_ways :: proc(t: ^testing.T) {
	for oppo in ([]bool{false, true}) {
		for sw in ([]Climb_Swipe{{offset = 80}, {offset = 0}, {offset = 80, rest = 0.2}, {offset = 80, rest = 2 * CLIMB_FRAME}, {offset = 80, rest = 8 * CLIMB_FRAME}}) {
			testing.expectf(t, climb(oppo, sw), "%s, %v: didn't reach the top", oppo ? "opposite-wall" : "same-wall", sw)
		}
	}
}

// Drifted just out of reach of a wall: a wall jump still works for
// kick.wall_coyote; a same-wall jump snaps back against the wall.
@(test)
wall_coyote_and_snap :: proc(t: ^testing.T) {
	s := wall_setup()
	defer free(s)
	s.ball.pos.x += 0.7 // out of reach (0.6)
	game.tick(s, DT)
	game.swipe(s, dir_deg(90))
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Same_Wall_Jump)
	testing.expectf(t, s.ball.pos.x < 2 + 0.46, "snapped back to the wall (x %v)", s.ball.pos.x)
}

// [21] Hang tap, then S: ground thump. Sideways speed gone; lands on the
// plain enemy and defeats it, bouncing up; bounces off a spiked one unhurt.
@(test)
hang_thump :: proc(t: ^testing.T) {
	thump_onto :: proc(spiked: bool) -> (s: ^game.State) {
		s = setup({20, 29.5})
		e := &s.enemies[0]
		e.spiked = spiked
		e.hp = spiked ? 2 : 1
		e.pos, e.home = {46, 29.45}, {46, 29.45}
		e.x0, e.x1 = 46, 46
		run(s, 0.3)
		s.ball.pos, s.ball.vel = {e.pos.x, 25}, {6, 0}
		s.ball.coyote_t = 0
		game.tick(s, DT)
		game.start_hang(s)
		game.swipe(s, dir_deg(90))
		return
	}
	s := thump_onto(false)
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Thump)
	testing.expect(t, s.ball.vel.x == 0 && s.ball.vel.y > 20, "straight down, hard")
	pop := f32(0)
	for _ in 0 ..< 36 {
		game.tick(s, DT)
		pop = min(pop, s.ball.vel.y)
	}
	testing.expect(t, !s.enemies[0].alive, "plain one defeated")
	testing.expectf(t, pop <= -s.tuning.kick.attack_pop + 0.5, "popped up like a full jump (%v)", pop)
	testing.expect_value(t, s.stats.ouches, 0)
	free(s)

	s = thump_onto(true)
	hit := false
	for _ in 0 ..< 36 {
		game.tick(s, DT)
		if s.ball.vel.y < -5 do hit = true
	}
	testing.expect(t, hit, "bounced up off it")
	testing.expect(t, s.enemies[0].alive && s.enemies[0].hp == 2, "spiked one unhurt")
	testing.expect_value(t, s.stats.ouches, 0)
	free(s)
}

// A thump landing next to an enemy hurts it too (thump_radius).
@(test)
thump_shockwave :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	e := &s.enemies[0]
	e.pos, e.home, e.x0, e.x1 = {47.4, 29.45}, {47.4, 29.45}, 47.4, 47.4
	run(s, 0.2)
	s.ball.pos, s.ball.vel = {46, 27}, {}
	s.ball.coyote_t = 0
	game.tick(s, DT)
	game.start_hang(s)
	game.swipe(s, dir_deg(90))
	run(s, 0.3)
	testing.expect(t, !s.enemies[0].alive, "hurt by the landing")
}

// [22] SE/SW in the air: a downward air dash; near the floor it waits to
// be a jump instead. Air dashes hurt plain enemies at any speed.
@(test)
diagonal_air_dash :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	s.tuning.kick.swipe_down_jumps = true // (off by default)
	defer free(s)
	s.ball.pos, s.ball.vel = {34, 20}, {}
	s.ball.coyote_t = 0
	game.tick(s, DT)
	game.swipe(s, dir_deg(45))
	testing.expect(t, last_kick(s) != .Air_Dash, "not without a hang tap")
	s.ball.kick_cd = 0
	game.start_hang(s)
	game.swipe(s, dir_deg(45))
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Air_Dash)
	testing.expect(t, s.ball.vel.x > 10 && s.ball.vel.y > 10, "down-right")

	s.tuning.kick.air_dash_needs_hang = false // (the floor check, in real time)
	s.ball.pos, s.ball.vel = {14, 28.6}, {0, 4} // just above the floor
	s.ball.used_dash, s.ball.kick_cd, s.ball.dash_t, s.ball.coyote_t = false, 0, 0, 0
	game.swipe(s, dir_deg(135))
	testing.expect(t, last_kick(s) != .Air_Dash, "no dash into the floor")
	run(s, 0.15)
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Ground)
}

@(test)
air_dash_hurts :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.tuning.ball.speed_hit = 0 // ramming off: only the dash counts
	s.tuning.kick.dash_speed = 8
	e := &s.enemies[0]
	e.pos, e.home, e.x0, e.x1 = {46, 29.45}, {46, 29.45}, 46, 46
	run(s, 0.2)
	s.ball.pos, s.ball.vel = {44.3, 29.4}, {}
	s.ball.coyote_t = 0
	game.tick(s, DT)
	s.tuning.kick.enemy_reach = 0 // a ram, not a kick
	game.start_hang(s)
	game.swipe(s, dir_deg(0))
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Hang_Dash)
	for i := 0; i < 36 && s.enemies[0].alive; i += 1 do game.tick(s, DT)
	testing.expect(t, !s.enemies[0].alive, "dashed through it")
	testing.expectf(t, s.ball.vel.x >= 7.9, "plowed on at full speed (%v)", s.ball.vel.x)
	testing.expect(t, !s.ball.used_hang, "hang back")
}

// [23] NE/NW double jumps go that way, even turning round.
@(test)
diagonal_double_jump :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel = {34, 20}, {-5, 0}
	s.ball.coyote_t = 0
	game.tick(s, DT)
	game.swipe(s, dir_deg(315)) // NE
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Double_Jump)
	testing.expect(t, s.ball.vel.x >= s.tuning.kick.double_jump_side - 0.01, "right")
	testing.expect(t, s.ball.vel.y < -10, "up")
}

// [25] Kicking an enemy in the air gives back the air moves.
@(test)
enemy_kick_refreshes :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	e := &s.enemies[0]
	e.pos, e.home, e.x0, e.x1 = {46, 29.45}, {46, 29.45}, 46, 46
	run(s, 0.2)
	s.ball.pos, s.ball.vel = {45.2, 28}, {}
	s.ball.coyote_t = 0
	s.ball.used_dash, s.ball.used_double, s.ball.used_hang = true, true, true
	game.tick(s, DT)
	game.swipe(s, dir_deg(60))
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Enemy)
	testing.expect(t, !s.ball.used_dash && !s.ball.used_double && !s.ball.used_hang, "all back")
}

// [27] On the left wall the camera leaves the left move zone wide.
@(test)
camera_keeps_ball_off_the_edges :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.screen = {1179, 2556}
	s.px_per_pt = 3
	s.ball.pos = {2.46, 18}
	for _ in 0 ..< 240 do game.update(s, f64(DT))
	x := game.world_to_px(s, s.ball.pos).x / s.screen.x
	testing.expectf(t, x >= s.tuning.camera_edge_margin - 0.01, "ball at %v of the width", x)
}

// [28] A downward air dash onto an enemy pops you off diagonally, about a
// full jump high.
@(test)
down_dash_pops_off :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	e := &s.enemies[0]
	e.pos, e.home, e.x0, e.x1 = {46, 29.45}, {46, 29.45}, 46, 46
	run(s, 0.2)
	s.ball.pos, s.ball.vel = {44.4, 27.2}, {}
	s.ball.coyote_t = 0
	game.tick(s, DT)
	game.start_hang(s)
	game.swipe(s, dir_deg(45))
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Air_Dash)
	for i := 0; i < 36 && s.enemies[0].alive; i += 1 do game.tick(s, DT)
	testing.expect(t, !s.enemies[0].alive, "hit")
	testing.expectf(t, s.ball.vel.y < -s.tuning.kick.attack_pop + 1 && s.ball.vel.x > 3, "popped up and on (%v)", s.ball.vel)
}

// [28] A hang tap's jump (N/NE/NW) rising into an enemy hurts it and gives
// back the double jump and hang (enemy ladders). A plain double jump
// doesn't attack (double_jump_attacks_need_hang): it bumps.
@(test)
double_jump_attacks :: proc(t: ^testing.T) {
	climb_into :: proc(hang: bool) -> (s: ^game.State, kind: game.Kick_Kind) {
		s = setup({20, 29.5})
		e := &s.enemies[0]
		e.pos, e.home, e.x0, e.x1 = {46, 25.5}, {46, 29.45}, 46, 46
		s.ball.pos, s.ball.vel = {45.8, 28.1}, {} // out of kick reach: the jump itself hits
		s.ball.coyote_t = 0
		game.tick(s, DT)
		if hang do game.start_hang(s)
		else do s.tuning.kick.double_jump_speed = 11 // (slower than speed_hit: a ram would hurt it)
		s.ball.used_double = false
		game.swipe(s, dir_deg(270))
		kind = last_kick(s)
		for i := 0; i < 24 && s.enemies[0].alive && s.stats.ouches == 0; i += 1 do game.tick(s, DT)
		return
	}
	s, kind := climb_into(true)
	testing.expect_value(t, kind, game.Kick_Kind.Hang_High_Jump)
	testing.expect(t, !s.enemies[0].alive, "hit on the way up")
	testing.expect(t, !s.ball.used_double && !s.ball.used_hang, "double jump and hang back")
	testing.expect(t, s.ball.vel.y < -5, "still climbing")
	free(s)

	s, kind = climb_into(false)
	testing.expect_value(t, kind, game.Kick_Kind.Double_Jump)
	testing.expect(t, s.enemies[0].alive, "a plain double jump doesn't attack")
	free(s)
}

// [29] The wall aids show beside a true wall, not a platform's side, and
// not in a room that doesn't turn them on.
@(test)
wall_aids_only_at_true_walls :: proc(t: ^testing.T) {
	s := wall_setup()
	defer free(s)
	testing.expect(t, game.wall_aid_side(s) != 0, "the shaft's wall")
	s.room.wall_aids = false
	testing.expect_value(t, game.wall_aid_side(s), 0)
	s.room.wall_aids = true
	// Beside the first step's side (x 9, top 27, 1 u tall), in the air.
	s.ball.pos, s.ball.vel = {9 - 0.46, 27.5}, {}
	s.ball.coyote_t = 0
	s.tuning.assist.ledge_pop = 0
	game.tick(s, DT)
	side, _ := game.wall_near(s)
	testing.expect(t, side != 0, "it is a wall for kicks")
	testing.expect_value(t, game.wall_aid_side(s), 0)
}

// Real touches on Squishy's column: a wiggle there makes the disc (and
// cancels the hang the touch began); a plain touch stays a hang; on the
// ground the same wiggle ducks.
band_touch :: proc(s: ^game.State, wiggle: bool) {
	s.screen = {1179, 2556}
	s.px_per_pt = 3
	p := game.world_to_px(s, s.ball.pos) / 3 + {0, 120}
	tt := s.frame_time
	game.touch(s, {1, .Down, p, tt})
	if !wiggle do return
	for i in 1 ..= 8 do game.touch(s, {1, .Move, p + {f32(i) * 3, 0}, tt + f64(i) * 0.012})
	for i in 1 ..= 8 do game.touch(s, {1, .Move, p + {24 - f32(i) * 3, 0}, tt + 0.1 + f64(i) * 0.012})
	game.touch(s, {1, .Up, p, tt + 0.2})
}

@(test)
disc_from_the_band :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	wiggle_on(s) // (the retired wiggle, still kept working)
	defer free(s)
	s.ball.pos, s.ball.vel = {34, 20}, {5, 0}
	s.ball.coyote_t = 0
	for _ in 0 ..< 3 do game.update(s, f64(DT))
	band_touch(s, false)
	testing.expect(t, s.ball.hang_t == 0, "the hang waits a beat")
	for _ in 0 ..< 12 do game.update(s, f64(DT)) // the finger rests 0.1 s
	testing.expect(t, s.ball.hang_t > 0, "a band touch that rests in the air starts the hang")
	game.touch(s, {1, .Up, game.world_to_px(s, s.ball.pos) / 3 + {0, 120}, s.frame_time})
	// One touch that lands on the column and wiggles: the hang it began was
	// never meant, so it's given back.
	s.ball.hang_t, s.ball.used_hang = 0, false
	band_touch(s, true)
	testing.expect_value(t, s.ball.form, game.Form.Disc)
	testing.expect_value(t, s.ball.tilt, 0)
	testing.expect(t, s.ball.hang_t == 0 && !s.ball.used_hang, "the wiggle cancels the hang and keeps it for later")

	g := setup({20, 29.5})
	wiggle_on(g) // (the retired wiggle, still kept working)
	defer free(g)
	band_touch(g, true)
	testing.expect_value(t, g.ball.form, game.Form.Duck)
}

// A swipe up on the ground jumps exactly like a swipe down.
@(test)
swipe_up_and_down_jump_the_same :: proc(t: ^testing.T) {
	peak :: proc(deg, len: f32) -> f32 {
		s := setup({20, 29.5})
		s.tuning.kick.swipe_down_jumps = true // (off by default)
		defer free(s)
		game.swipe(s, dir_deg(deg), {len = len})
		top := s.ball.pos.y
		for _ in 0 ..< 240 {
			game.tick(s, DT)
			top = min(top, s.ball.pos.y)
		}
		return 29.55 - top
	}
	for l in ([]f32{30, 60, 120}) do testing.expectf(t, abs(peak(90, l) - peak(270, l)) < 0.01, "len %v: down %v up %v", l, peak(90, l), peak(270, l))
}

// The flat disc rises in the updraft (x 55 to 60, air at 11 u/s up).
@(test)
disc_sails_up_the_updraft :: proc(t: ^testing.T) {
	for tilt in ([]f32{0, 45, 90}) {
		s := setup({20, 29.5})
		defer free(s)
		s.ball.pos, s.ball.vel = {57.5, 26}, {0, 0}
		s.ball.coyote_t = 0
		game.tick(s, DT)
		game.spin(s, tilt)
		top := s.ball.pos.y
		for _ in 0 ..< 240 {
			game.tick(s, DT)
			top = min(top, s.ball.pos.y)
		}
		rise := 26 - top
		if tilt == 0 do testing.expectf(t, rise > 5, "flat disc sails up (%v)", rise)
	}
}

// Sliding (ducked) into the dais's side: standing up must still work
// (it used to stay squashed: no room right against the wall).
@(test)
duck_against_a_wall_stands_up :: proc(t: ^testing.T) {
	s := setup({22, 29.5})
	defer free(s)
	s.ball.vel = {9, 0}
	game.spin(s, 0) // duck slide toward the dais (x 25)
	testing.expect_value(t, s.ball.form, game.Form.Duck)
	run(s, 1)
	testing.expectf(t, s.ball.pos.x > 24, "slid up to the dais (%v)", s.ball.pos)
	game.handle_gesture(s, {kind = .Tap})
	testing.expect_value(t, s.ball.form, game.Form.Ball)
	game.spin(s, 0)
	run(s, 0.3)
	game.swipe(s, dir_deg(270))
	testing.expect_value(t, s.ball.form, game.Form.Ball)
}

// Thumb-like touches at 60 fps, in points, for the phone-real tests below.
Thumb :: struct {
	s:  ^game.State,
	id: u64,
	p:  game.Vec2,
}

thumb_frame :: proc(s: ^game.State) {
	game.update(s, 1.0 / 60.0)
}

thumb_down :: proc(s: ^game.State, id: u64, p: game.Vec2) -> Thumb {
	game.touch(s, {id, .Down, p, s.frame_time})
	thumb_frame(s)
	return {s, id, p}
}

// Moves by d over n frames (one touch event per frame, like the phone).
thumb_move :: proc(th: ^Thumb, d: game.Vec2, n: int) {
	for _ in 0 ..< n {
		th.p += d / f32(n)
		game.touch(th.s, {th.id, .Move, th.p, th.s.frame_time})
		thumb_frame(th.s)
	}
}

thumb_up :: proc(th: ^Thumb) {
	game.touch(th.s, {th.id, .Up, th.p, th.s.frame_time})
	thumb_frame(th.s)
}

phone :: proc(pos: game.Vec2) -> ^game.State {
	s := setup(pos)
	s.screen = {1179, 2556}
	s.px_per_pt = 3
	for _ in 0 ..< 30 do thumb_frame(s)
	return s
}


// Rolling left with one thumb, the other rests on Squishy's column a
// moment, then wiggles: a duck slide that stays a duck.
@(test)
phone_duck_slide_while_running :: proc(t: ^testing.T) {
	s := phone({50, 29.5}) // open floor to the left, up to the dais (x 31)
	wiggle_on(s) // (the retired wiggle, still kept working)
	defer free(s)
	mv := thumb_down(s, 1, ball_pt(s) + {-120, 150})
	for _ in 0 ..< 40 do thumb_frame(s) // rolling left
	band := thumb_down(s, 2, ball_pt(s) + {0, 100})
	for _ in 0 ..< 6 do thumb_frame(s) // rests
	thumb_move(&band, {22, 4}, 4)
	thumb_move(&band, {-22, -4}, 4)
	thumb_up(&band)
	thumb_up(&mv)
	testing.expect_value(t, s.ball.form, game.Form.Duck)
	for _ in 0 ..< 20 do thumb_frame(s)
	testing.expect_value(t, s.ball.form, game.Form.Duck)
	testing.expectf(t, s.ball.vel.x < -2, "sliding left (%v at %v)", s.ball.vel, s.ball.pos)
}

// A real thumb: it lands, wobbles a few pt while it settles (settle
// frames), then the stroke eases in and speeds up (it doesn't jump to full
// speed on the first frame like thumb_move).
thumb_stroke :: proc(th: ^Thumb, d: game.Vec2, settle: int) {
	wobble := []game.Vec2{{2, 1}, {-1, 2}, {1, -2}, {-2, -1}}
	for i in 0 ..< settle {
		game.touch(th.s, {th.id, .Move, th.p + wobble[i % len(wobble)], th.s.frame_time})
		thumb_frame(th.s)
	}
	weights := []f32{1, 2, 4, 7, 10, 12}
	sum: f32
	for w in weights do sum += w
	for w in weights {
		th.p += d * (w / sum)
		game.touch(th.s, {th.id, .Move, th.p, th.s.frame_time})
		thumb_frame(th.s)
	}
}

// Squishy mid-air, nothing in reach, hang unspent.
phone_air :: proc() -> ^game.State {
	s := phone({34, 29.5})
	s.ball.pos, s.ball.vel, s.ball.coyote_t = {34, 18}, {}, 0
	for _ in 0 ..< 3 do thumb_frame(s)
	return s
}

dashes :: proc(s: ^game.State) -> int {
	return s.stats.kicks[.Hang_Dash] + s.stats.kicks[.Air_Dash]
}

// [pass 2, 1] A quick sideways thumb swipe in the air that happens to start
// on Squishy's column is not a dash (kick.hang_dash_arm): every dash
// direction, short and long, crisp and with a settle wobble first. The
// hang it began is given back, and a real hang tap afterwards still dashes.
@(test)
phone_quick_sideways_from_column_no_dash :: proc(t: ^testing.T) {
	for deg in ([]f32{0, 180, 45, 135}) {
		for l in ([]f32{50, 120}) {
			for settle in 0 ..= 3 {
				s := phone_air()
				th := thumb_down(s, 1, ball_pt(s) + {4, 130})
				thumb_stroke(&th, dir_deg(deg) * l, settle)
				thumb_up(&th)
				for _ in 0 ..< 4 do thumb_frame(s)
				testing.expectf(t, dashes(s) == 0, "swipe %v, %v pt, settle %v: dashed (%v)", deg, l, settle, s.log[0].kind)
				testing.expectf(t, s.ball.hang_t == 0 && !s.ball.used_hang, "swipe %v, settle %v: hang spent or still slow", deg, settle)

				// Then a real hang tap: tap, lift, swipe that way. It dashes.
				tap := thumb_down(s, 2, ball_pt(s) + {0, 130})
				for _ in 0 ..< 3 do thumb_frame(s)
				thumb_up(&tap)
				for _ in 0 ..< 6 do thumb_frame(s)
				sw := thumb_down(s, 3, ball_pt(s) + {60, 130})
				thumb_stroke(&sw, dir_deg(deg) * 90, 1)
				thumb_up(&sw)
				testing.expectf(t, dashes(s) == 1, "swipe %v, settle %v: real hang tap then swipe didn't dash (%v)", deg, settle, s.log[0].kind)
				free(s)
			}
		}
	}
}

// [pass 2, 1] Touch the column, rest a beat (the slow motion shows), then
// swipe with the same thumb: that is a real hang tap, so it dashes.
@(test)
phone_rest_on_column_then_dash :: proc(t: ^testing.T) {
	for deg in ([]f32{0, 180, 45, 135}) {
		s := phone_air()
		th := thumb_down(s, 1, ball_pt(s) + {-3, 130})
		thumb_stroke(&th, dir_deg(deg) * 90, 11) // 0.2 s wobbling in place
		thumb_up(&th)
		testing.expectf(t, dashes(s) == 1, "swipe %v after a rest: no dash (%v)", deg, s.log[0].kind)
		free(s)
	}
}

// Every hang move, by every way a thumb does it: tap the column and lift,
// then swipe with a new touch (starting on the column, or off it); or rest
// on the column, then swipe with that same finger.
@(test)
phone_hang_moves :: proc(t: ^testing.T) {
	Path :: enum { Tap_Then_Band_Swipe, Tap_Then_Off_Swipe, Rest_Then_Swipe }
	Move :: struct { deg: f32, kind: game.Kick_Kind }
	moves := []Move{{270, .Hang_High_Jump}, {315, .Hang_Oblique_Jump}, {0, .Hang_Dash}, {45, .Air_Dash}, {90, .Thump}}
	for path in Path {
		for m in moves {
			s := phone({34, 29.5})
			s.ball.pos, s.ball.vel, s.ball.coyote_t = {34, 18}, {}, 0
			for _ in 0 ..< 3 do thumb_frame(s)
			d := dir_deg(m.deg) * 90
			switch path {
			case .Tap_Then_Band_Swipe, .Tap_Then_Off_Swipe:
				tap := thumb_down(s, 1, ball_pt(s) + {0, 140})
				for _ in 0 ..< 3 do thumb_frame(s)
				thumb_up(&tap)
				for _ in 0 ..< 8 do thumb_frame(s)
				off := path == .Tap_Then_Off_Swipe ? game.Vec2{110, 0} : {}
				sw := thumb_down(s, 2, ball_pt(s) + {0, 140} + off)
				thumb_move(&sw, d, 5)
				thumb_up(&sw)
			case .Rest_Then_Swipe:
				sw := thumb_down(s, 1, ball_pt(s) + {0, 140})
				for _ in 0 ..< 12 do thumb_frame(s)
				thumb_move(&sw, d, 5)
				thumb_up(&sw)
			}
			testing.expectf(t, s.stats.kicks[m.kind] == 1, "%v, swipe %v: no %v (log %v %v %v)", path, m.deg, m.kind, s.log[0].kind, s.log[1].kind, s.log[2].kind)
			free(s)
		}
	}
}


// [hang N] Jump, hang tap (tap and lift), swipe N: the hang's high jump,
// a fixed strength whatever the swipe's length: about 6 u up.
@(test)
phone_jump_hang_high_jump :: proc(t: ^testing.T) {
	for l in ([]f32{50, 90, 200}) {
		s := phone({46, 29.5}) // (clear of the semisolids: the first jump mustn't land)
		j := thumb_down(s, 1, ball_pt(s) + {60, 140})
		thumb_move(&j, {0, -120}, 6)
		thumb_up(&j)
		for i := 0; i < 60 && s.ball.vel.y < 0; i += 1 do thumb_frame(s)
		y0 := s.ball.pos.y
		tap := thumb_down(s, 2, ball_pt(s) + {0, 140})
		for _ in 0 ..< 3 do thumb_frame(s)
		thumb_up(&tap)
		for _ in 0 ..< 8 do thumb_frame(s)
		sw := thumb_down(s, 3, ball_pt(s) + {60, 140})
		thumb_move(&sw, {0, -l}, 5)
		thumb_up(&sw)
		top := s.ball.pos.y
		for _ in 0 ..< 90 {
			thumb_frame(s)
			top = min(top, s.ball.pos.y)
		}
		testing.expect_value(t, s.stats.kicks[.Hang_High_Jump], 1)
		testing.expectf(t, y0 - top > 5.5, "swipe %v pt: rose %v u", l, y0 - top)
		free(s)
	}
}

// Rolling at critical speed, the other thumb rests on the column and
// wiggles: a duck slide that keeps going.
@(test)
phone_duck_slide_at_critical_speed :: proc(t: ^testing.T) {
	s := phone({33, 29.5})
	wiggle_on(s) // (the retired wiggle, still kept working)
	defer free(s)
	mv := thumb_down(s, 1, ball_pt(s) + {150, 150})
	for i := 0; i < 400 && !game.is_critical(s); i += 1 do thumb_frame(s)
	testing.expect(t, game.is_critical(s), "reached critical speed")
	band := thumb_down(s, 2, ball_pt(s) + {0, 100})
	for _ in 0 ..< 6 do thumb_frame(s)
	thumb_move(&band, {22, 4}, 4)
	thumb_move(&band, {-22, -4}, 4)
	thumb_up(&band)
	thumb_up(&mv)
	testing.expect_value(t, s.ball.form, game.Form.Duck)
	for _ in 0 ..< 20 do thumb_frame(s)
	testing.expect_value(t, s.ball.form, game.Form.Duck)
	testing.expect(t, s.ball.vel.x > 10, "still sliding fast")
}

// From the column in the air, a quick swipe (touch and swipe in one
// motion, crisp or with a short settle wobble) is a plain move: no hang. A thumb
// that rests a beat first (kick.hang_wait) or taps gets the hang, and its
// swipe is the hang's jump or thump (N/NE/NW/S). Mark, 2026-12-11.
@(test)
phone_one_motion_from_the_column :: proc(t: ^testing.T) {
	Move :: struct { deg: f32, kind: game.Kick_Kind }
	for m in ([]Move{{270, .Hang_High_Jump}, {315, .Hang_Oblique_Jump}, {225, .Hang_Oblique_Jump}, {90, .Thump}}) {
		for settle in 0 ..= 1 { // a wobble longer than kick.hang_wait is a rest
			s := phone_air()
			th := thumb_down(s, 1, ball_pt(s) + {4, 140})
			thumb_stroke(&th, dir_deg(m.deg) * 90, settle)
			thumb_up(&th)
			testing.expectf(t, s.stats.kicks[m.kind] == 0 && s.ball.hang_t == 0 && !s.ball.used_hang, "quick %v, settle %v: plain (%v)", m.deg, settle, s.log[0].kind)
			free(s)
		}
		// Rest a beat, then the same stroke: the hang move.
		s := phone_air()
		th := thumb_down(s, 1, ball_pt(s) + {4, 140})
		for _ in 0 ..< 6 do thumb_frame(s)
		testing.expectf(t, s.ball.hang_t > 0, "rest %v: hang", m.deg)
		thumb_stroke(&th, dir_deg(m.deg) * 90, 0)
		thumb_up(&th)
		testing.expectf(t, s.stats.kicks[m.kind] == 1, "rest %v: no %v (%v)", m.deg, m.kind, s.log[0].kind)
		free(s)
	}
}

// At critical speed the column for a landing thumb is wider and leads the
// ball: a thumb landing 50 pt ahead of Squishy still starts the slide.
@(test)
phone_duck_at_speed_thumb_ahead :: proc(t: ^testing.T) {
	s := phone({33, 29.5})
	wiggle_on(s) // (the retired wiggle, still kept working)
	defer free(s)
	mv := thumb_down(s, 1, ball_pt(s) + {150, 150})
	for i := 0; i < 400 && !game.is_critical(s); i += 1 do thumb_frame(s)
	band := thumb_down(s, 2, ball_pt(s) + {50, 100})
	thumb_move(&band, {22, 4}, 3)
	thumb_move(&band, {-22, -4}, 3)
	thumb_up(&band)
	thumb_up(&mv)
	testing.expect_value(t, s.ball.form, game.Form.Duck)
}

// A sloppy slide wiggle at critical speed, at 60 fps: one there-and-back
// along an ellipse (round ends), tilted up-right, its long axis `amp` pt.
// Never a jump: always the duck slide.
@(test)
phone_sloppy_slide_wiggles :: proc(t: ^testing.T) {
	Wig :: struct { amp, tilt_deg: f32, frames: int }
	for w in ([]Wig{{40, 0, 8}, {90, -30, 8}, {120, -20, 10}, {60, 25, 6}, {30, -40, 12}}) {
		s := phone({33, 29.5})
		wiggle_on(s) // (the retired wiggle, still kept working)
		mv := thumb_down(s, 1, ball_pt(s) + {150, 150})
		for i := 0; i < 400 && !game.is_critical(s); i += 1 do thumb_frame(s)
		c := ball_pt(s) + {10, 100}
		th := thumb_down(s, 2, c)
		a := w.tilt_deg * math.RAD_PER_DEG
		ax, ay := game.Vec2{math.cos(a), math.sin(a)}, game.Vec2{-math.sin(a), math.cos(a)}
		for i in 1 ..= w.frames {
			ph := f32(i) / f32(w.frames) * 2 * math.PI // out and back once
			p := c + ax * (w.amp * 0.5 * (1 - math.cos(ph))) + ay * (w.amp * 0.15 * math.sin(ph))
			game.touch(s, {2, .Move, p, s.frame_time})
			th.p = p
			thumb_frame(s)
		}
		thumb_up(&th)
		thumb_up(&mv)
		testing.expectf(t, s.ball.form == .Duck, "%v: form %v, read as %s", w, s.ball.form, string(s.input_log[0].buf[:s.input_log[0].n]))
		testing.expectf(t, s.ball.grounded, "%v: jumped", w)
		free(s)
	}
}

// A real column swipe on the ground still jumps, on lift.
@(test)
phone_column_swipe_on_ground_jumps :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	th := thumb_down(s, 1, ball_pt(s) + {0, 140})
	thumb_move(&th, {0, -90}, 5)
	// With the wiggle retired nothing needs the swipe to wait for the lift.
	testing.expect(t, s.ball.vel.y < -10, "jumped mid-stroke")
	thumb_up(&th)
}

// [pass 2, round 2] iOS recycles touch ids (UITouch objects): Mark's real
// sequence was jump, tap the column and lift, then swipe E from the column
// with a new touch that got the tap's id back. It was read as the tap's own
// quick swipe (no dash). A lifted touch is never the hang's finger.
@(test)
phone_hang_tap_then_dash_with_a_recycled_touch_id :: proc(t: ^testing.T) {
	for deg in ([]f32{0, 180, 45, 135}) {
		for start in ([]game.Vec2{{3, 130}, {70, 130}}) { // on the column, off it
			s := phone({34, 29.5})
			j := thumb_down(s, 1, ball_pt(s) + {60, 140})
			thumb_stroke(&j, {0, -160}, 1)
			thumb_up(&j)
			for i := 0; i < 60 && s.ball.vel.y < -2; i += 1 do thumb_frame(s)
			tap := thumb_down(s, 2, ball_pt(s) + {0, 130})
			for _ in 0 ..< 3 do thumb_frame(s)
			thumb_up(&tap)
			testing.expect(t, s.ball.hang_t > 0, "hang tap began a hang")
			for _ in 0 ..< 5 do thumb_frame(s)
			sw := thumb_down(s, 2, ball_pt(s) + start) // same id as the tap
			thumb_stroke(&sw, dir_deg(deg) * 80, 0)
			thumb_up(&sw)
			testing.expectf(t, dashes(s) == 1, "swipe %v from %v with the tap's id: no dash (%v)", deg, start, s.log[0].kind)
			free(s)
		}
	}
}

// [round 3, 1] Every hang move launches like the thump: full burst speed
// at once (no gravity eating N), so 0.1 s in it has gone about 3 u along
// its line, whichever way. Then it eases off: N still tops out about where
// the old high jump did.
@(test)
hang_moves_launch_explosively :: proc(t: ^testing.T) {
	Move :: struct { deg: f32, kind: game.Kick_Kind }
	for m in ([]Move{{270, .Hang_High_Jump}, {315, .Hang_Oblique_Jump}, {0, .Hang_Dash}, {180, .Hang_Dash}, {45, .Air_Dash}, {90, .Thump}}) {
		s := setup({34, 29.5})
		// Upward moves away from the spiked enemy's platform overhead.
		at := m.deg > 180 ? game.Vec2{44, 18} : {34, 18}
		s.ball.pos, s.ball.vel, s.ball.coyote_t = at, {0, 3}, 0
		game.tick(s, DT)
		testing.expect(t, game.start_hang(s), "hang")
		run(s, 0.1)
		p0 := s.ball.pos
		d := game.snap8(dir_deg(m.deg))
		game.swipe(s, d)
		testing.expectf(t, s.stats.kicks[m.kind] == 1, "%v: no %v (%v)", m.deg, m.kind, s.log[0].kind)
		run(s, 0.1)
		went := linalg_dot(s.ball.pos - p0, d)
		testing.expectf(t, went > 2.9, "%v: only %v u along in 0.1 s", m.deg, went)
		if m.deg == 270 {
			top := s.ball.pos.y
			for _ in 0 ..< 120 {
				game.tick(s, DT)
				top = min(top, s.ball.pos.y)
			}
			testing.expectf(t, p0.y - top > 5.5 && p0.y - top < 11, "N rose %v u", p0.y - top)
		}
		free(s)
	}
}

linalg_dot :: proc(a, b: game.Vec2) -> f32 {
	return a.x * b.x + a.y * b.y
}

// [round 3, 2] The hang's slow motion is the whole world's: the enemies
// (and the wind's streaks, the goo) run on the slowed clock too.
@(test)
hang_slows_the_whole_world :: proc(t: ^testing.T) {
	travel :: proc(hang: bool) -> (enemy: f32, world: f64) {
		s := setup({20, 29.5})
		defer free(s)
		s.ball.pos, s.ball.vel, s.ball.coyote_t = {50, 10}, {}, 0
		run(s, 0.3) // the enemy gets going
		if hang do game.start_hang(s)
		x0, w0 := s.enemies[0].pos.x, s.world_time
		run(s, 0.25)
		return abs(s.enemies[0].pos.x - x0), s.world_time - w0
	}
	e_slow, w_slow := travel(true)
	e_norm, w_norm := travel(false)
	k := game.DEFAULT_TUNING.kick.hang_scale
	testing.expectf(t, e_slow < e_norm * k * 1.5 && e_slow > 0, "enemy moved %v in a hang, %v without", e_slow, e_norm)
	testing.expectf(t, abs(w_slow - w_norm * f64(k)) < 0.01, "world clock %v in a hang, %v without", w_slow, w_norm)
}

// [round 3, 4] The updraft reaches the ceiling: a flat disc rides it up and
// is pressed there, still a disc.
@(test)
updraft_pins_the_disc_to_the_ceiling :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.coyote_t = {57.5, 26}, {}, 0
	game.tick(s, DT)
	game.spin(s, 0)
	run(s, 5)
	testing.expect_value(t, s.ball.form, game.Form.Disc)
	testing.expectf(t, s.ball.ceiling && s.ball.pos.y < 2 + s.tuning.ball.radius + 0.1, "pinned to the ceiling (at %v)", s.ball.pos)
	run(s, 1)
	testing.expectf(t, s.ball.ceiling && s.ball.form == .Disc, "still pinned (at %v, %v)", s.ball.pos, s.ball.form)
}

// [round 3, 5, redone] The sidewind across the top of the room (x 12 to
// 54, y 2 to 8, blowing right). Riding pose = 45° downwind side down: it's
// carried along, held in the band, over the wall's top (x 52, top y 6)
// and out into the updraft. 45° the other way drops out fast; on edge it's
// blown along a little and drops. Mirrored for a wind blowing left.
Wind_Run :: struct {
	in_band_t: f32, // s spent in the band before first leaving it
	x_end:     f32,
	left_by:   f32, // x where it first left the band
}

wind_run :: proc(tilt: f32, start, vel: game.Vec2, wind_x: f32, secs: f32) -> Wind_Run {
	s := setup({20, 29.5})
	defer free(s)
	for &w in s.room.winds[:s.room.wind_n] do if w.vel.x != 0 do w.vel.x = wind_x
	s.ball.pos, s.ball.vel, s.ball.coyote_t = start, vel, 0
	game.tick(s, DT)
	game.spin(s, tilt)
	r := Wind_Run{left_by = -1}
	entered := false
	for t := f32(0); t < secs; t += DT {
		game.tick(s, DT)
		p := s.ball.pos
		inside := p.x >= 12 && p.x <= 54 && p.y >= 2 && p.y <= 8
		entered ||= inside
		if entered && r.left_by < 0 {
			if inside do r.in_band_t = t
			else do r.left_by = p.x
		}
	}
	r.x_end = s.ball.pos.x
	return r
}

@(test)
sidewind_riding_pose :: proc(t: ^testing.T) {
	// Blowing right, right side down: rides all the way and over the wall.
	ride := wind_run(45, {16, 5}, {}, 10, 5)
	testing.expectf(t, ride.left_by > 53.5, "fell out of the band at x %v", ride.left_by)
	testing.expectf(t, ride.x_end > 54, "didn't clear the wall (ended at x %v)", ride.x_end)
	// Jumping up into it (rising fast) and going disc: caught, held in.
	caught := wind_run(45, {20, 9}, {0, -9}, 10, 2)
	testing.expectf(t, caught.left_by < 0 || caught.left_by > 35, "jumped in, fell out at x %v", caught.left_by)
	// The other 45°: out and down, fast.
	out := wind_run(135, {16, 5}, {}, 10, 1)
	testing.expectf(t, out.left_by >= 0 && out.in_band_t < 0.4, "135 stayed in %v s", out.in_band_t)
	// On edge: blown right, then drops out.
	edge := wind_run(90, {16, 5}, {}, 10, 1.5)
	testing.expectf(t, edge.left_by > 16.5 && edge.in_band_t < 1, "vertical: in %v s, left at x %v", edge.in_band_t, edge.left_by)
	// Mirrored: blowing left, left side down rides left.
	west := wind_run(135, {48, 5}, {}, -10, 3.5)
	testing.expectf(t, west.left_by < 0 || west.left_by < 13, "west ride fell out at x %v", west.left_by)
	testing.expectf(t, west.x_end < 20, "west ride ended at x %v", west.x_end)
	westout := wind_run(45, {48, 5}, {}, -10, 1)
	testing.expectf(t, westout.in_band_t < 0.4, "west, 45 stayed in %v s", westout.in_band_t)
}

// [round 4] A kick snaps the goo out toward it and shoots a foot out that
// way; it's back to rest (spring rebound and all) within half a second.
@(test)
kick_stretches_the_goo :: proc(t: ^testing.T) {
	s := setup({14, 29.5})
	defer free(s)
	game.update(s, 0.2)
	game.swipe(s, dir_deg(270)) // kick the ground
	game.update(s, 1.0 / 60)
	l := &s.look
	testing.expectf(t, l.squash < -0.15 && abs(l.squash_axis.y) > 0.9, "snapped out along the kick (squash %v axis %v)", l.squash, l.squash_axis)
	for _ in 0 ..< 3 do game.update(s, 1.0 / 60)
	testing.expectf(t, l.foot_w > 0 && l.foot_dir.y > 0.9, "foot out downward (w %v dir %v)", l.foot_w, l.foot_dir)
	for _ in 0 ..< 30 do game.update(s, 1.0 / 60)
	testing.expectf(t, l.foot_w == 0 && abs(l.squash) < 0.1, "back to rest (foot %v squash %v)", l.foot_w, l.squash)
}

// [round 4, 2] A jump from an upward swipe still kicks the ground: the foot
// goes down (against the jump), not up the swipe.
@(test)
up_swipe_jump_foot_kicks_the_ground :: proc(t: ^testing.T) {
	for deg in ([]f32{270, 315, 225}) {
		s := setup({14, 29.5})
		game.update(s, 0.2)
		game.swipe(s, dir_deg(deg))
		for _ in 0 ..< 3 do game.update(s, 1.0 / 60)
		l := &s.look
		testing.expectf(t, l.foot_w > 0 && l.foot_dir.y > 0.6, "swipe %v: foot %v", deg, l.foot_dir)
		if deg != 270 do testing.expectf(t, l.foot_dir.x * dir_deg(deg).x < 0, "swipe %v: foot not opposite the jump (%v)", deg, l.foot_dir)
		free(s)
	}
}

// [round 4, 3] Down-swipes don't jump off the ground any more (by default):
// swipes point where Squishy goes. An up-swipe just before landing is
// buffered like the down-swipe used to be.
@(test)
down_swipe_on_ground_no_jump :: proc(t: ^testing.T) {
	for deg in ([]f32{90, 45, 135}) {
		s := setup({14, 29.5})
		game.swipe(s, dir_deg(deg))
		run(s, 0.3)
		testing.expectf(t, s.ball.grounded && s.stats.kicks[.Ground] == 0, "swipe %v jumped", deg)
		free(s)
	}
	// Falling, an N swipe just before landing still jumps on landing.
	s := setup({14, 29.5})
	defer free(s)
	s.ball.used_double = true
	s.ball.pos, s.ball.vel, s.ball.coyote_t = {14, 28.3}, {0, 6}, 0
	game.swipe(s, dir_deg(270))
	run(s, 0.25)
	testing.expectf(t, s.stats.kicks[.Jump_Fallback] == 1, "buffered up-swipe didn't jump (%v)", s.log[0].kind)
}

// [polish 1] Real points per inch per device, scaled to the phone the
// jumps were tuned on: unchanged on a 460 ppi 3x iPhone (Mark's), the same
// inches of thumb elsewhere.
@(test)
device_points_per_inch :: proc(t: ^testing.T) {
	Case :: struct { model: string, scale, want: f32 }
	for c in ([]Case{
		{"iPhone16,1", 3, 160},     // 15 Pro: the tuning phone
		{"iPhone17,3", 3, 160},     // 16
		{"iPhone14,4", 3, 165.6},   // 13 mini: smaller points per inch... more of them
		{"iPhone12,1", 2, 170.1},   // 11 (326 ppi, 2x)
		{"iPhone16,1", 2.6, 184.6}, // Display Zoom: bigger points
		{"iPad13,1", 2, 137.7},
		{"iPad14,1", 2, 170.1},     // iPad mini 6
		{"arm64", 2, 160},          // not a phone: the tuning stays
	}) {
		s := new(game.State)
		game.init(s, game.DEFAULT_TUNING)
		game.apply_device_pt_per_inch(s, game.device_pt_per_inch(c.model, c.scale))
		testing.expectf(t, abs(s.tuning.kick.pt_per_inch - c.want) < 0.2, "%v at %v: %v, want %v", c.model, c.scale, s.tuning.kick.pt_per_inch, c.want)
		free(s)
	}
}

// [polish 2] Flying the disc into a wall: back to a ball and straight into
// a wall slide (no holding needed for disc.wall_slide s), ready to jump.
@(test)
disc_into_wall_wall_slides :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.coyote_t = {47, 12}, {10, 0}, 0
	game.tick(s, DT)
	game.spin(s, 0)
	for i := 0; i < 120 && s.ball.form == .Disc; i += 1 do game.tick(s, DT)
	testing.expect_value(t, s.ball.form, game.Form.Ball)
	run(s, 0.1)
	testing.expectf(t, s.ball.sliding && s.ball.wall_side == 1, "wall sliding (side %v)", s.ball.wall_side)
	run(s, 0.4)
	testing.expectf(t, s.ball.sliding && s.ball.vel.y <= s.tuning.ball.wall_slide + 0.01, "still sliding slowly (%v)", s.ball.vel)
	// A wall jump from it: S climbs.
	game.swipe(s, dir_deg(90))
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Same_Wall_Jump)
}

// [polish 2] Flying the disc into an enemy: back to a ball, bounced off.
// A plain one takes a hit; a spiked one hurts you.
@(test)
disc_into_enemy :: proc(t: ^testing.T) {
	for spiked in ([]bool{false, true}) {
		s := setup({20, 29.5})
		i := spiked ? 1 : 0
		e := &s.enemies[i]
		s.ball.pos, s.ball.vel, s.ball.coyote_t = e.pos + {-1.6, -0.15}, {8, 0}, 0
		game.tick(s, DT)
		game.spin(s, 0)
		hp := e.hp
		for k := 0; k < 60 && s.ball.form == .Disc; k += 1 do game.tick(s, DT)
		testing.expect_value(t, s.ball.form, game.Form.Ball)
		testing.expectf(t, s.ball.vel.x < 0, "bounced back (%v)", s.ball.vel)
		if spiked {
			testing.expectf(t, s.stats.ouches == 1 && e.hp == hp, "spiked: ouches %v hp %v", s.stats.ouches, e.hp)
		} else {
			testing.expectf(t, (e.hp < hp || !e.alive) && s.stats.ouches == 0, "plain: hp %v -> %v, ouches %v", hp, e.hp, s.stats.ouches)
		}
		free(s)
	}
}

// [polish 3] Less slippery: turning round at top speed skids to a stop
// fast even with the thumb just outside Squishy's column; letting go stops
// sooner; in the air, holding the other way turns you round quickly.
@(test)
snappier_turnarounds :: proc(t: ^testing.T) {
	stop_time :: proc(v0: f32, offset_pt: f32, hold: bool) -> f32 {
		s := setup({33, 29.5})
		defer free(s)
		s.screen = {1179, 2556}
		s.px_per_pt = 3
		run(s, 0.3)
		s.ball.vel = {v0, 0}
		if hold {
			ball_pt := game.world_to_px(s, s.ball.pos).x / 3
			s.recognizer.fingers[0] = {active = true, id = 5, role = .Move, pos = {ball_pt - offset_pt, 400}}
		}
		for i := 0; i < 240; i += 1 {
			game.tick(s, DT)
			if s.ball.vel.x <= 0.01 do return f32(i + 1) * DT
		}
		return 99
	}
	near := stop_time(s_run_max(), 70, true)
	testing.expectf(t, near < 0.25, "turning at top speed, thumb near: %v s to stop", near)
	let_go := stop_time(9, 0, false)
	testing.expectf(t, let_go < 0.4, "let go at 9 u/s: %v s to stop", let_go)

	s := setup({34, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.coyote_t = {34, 18}, {9, 0}, 0
	s.key_move = -1
	s.tuning.juice.skid_slow = 0 // (the physics alone: the skid's beat of slow-mo adds ~0.05 s on purpose)
	turned := f32(99)
	for i := 0; i < 120; i += 1 {
		game.tick(s, DT)
		if s.ball.vel.x <= -5 {
			turned = f32(i + 1) * DT
			break
		}
	}
	// Mark's A/B picks (2026-12-11) turned air_brake down to air_accel's pull.
	testing.expectf(t, turned < 0.35, "air turnaround 9 -> -5 u/s took %v s", turned)
}

s_run_max :: proc() -> f32 {
	return game.DEFAULT_TUNING.ball.run_max
}

// [polish 4, 1] The thumb fences Squishy's column: held close, a steady
// roll that doesn't build; slid farther out, he speeds up; slid back in,
// he eases down to match (still rolling, no brake).
@(test)
phone_thumb_distance_sets_speed :: proc(t: ^testing.T) {
	s := phone({32, 29.5}) // the open runway to the right
	defer free(s)
	for _ in 0 ..< 90 do thumb_frame(s) // the camera centers him
	th := thumb_down(s, 1, ball_pt(s) + {70, 150})
	for _ in 0 ..< 80 do thumb_frame(s)
	near := s.ball.vel.x
	testing.expectf(t, near > 2 && near < s.tuning.ball.roll_max - 2, "thumb near: %v u/s at %v move %v fence %v", near, s.ball.pos, s.ball.move, s.ball.fence_pt)
	thumb_move(&th, {80, 0}, 10)
	for _ in 0 ..< 30 do thumb_frame(s)
	far := s.ball.vel.x
	testing.expectf(t, far > near + 3, "thumb far: %v u/s (near %v)", far, near)
	thumb_move(&th, {-80, 0}, 10)
	for _ in 0 ..< 20 do thumb_frame(s)
	back := s.ball.vel.x
	testing.expectf(t, back < far - 2 && abs(back - near) < 1.5, "thumb back in: %v u/s (far %v near %v)", back, far, near)
	testing.expectf(t, s.ball.pos.x < 60, "still on the runway: %v", s.ball.pos)
	thumb_up(&th)
}

// [polish 4, 2] The ground dash launches like a hang move: full burst
// speed at once (about 3 u in 0.1 s), with the launch's light. While the
// charge fills, the same star grows as in a hang tap (no slow motion).
@(test)
ground_dash_bursts :: proc(t: ^testing.T) {
	s := phone({33, 29.5})
	defer free(s)
	th := thumb_down(s, 1, ball_pt(s) + {0, 140})
	for _ in 0 ..< 6 do thumb_frame(s)
	g, on := game.hang_charge(s)
	testing.expectf(t, on && g > 0.2 && g < 1, "charging star (%v, %v)", g, on)
	testing.expect_value(t, s.ball.hang_t, f32(0)) // no slow motion
	for _ in 0 ..< 10 do thumb_frame(s)
	x0 := s.ball.pos.x
	thumb_move(&th, {90, 0}, 4) // fires mid-stroke (40 pt)
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Ground_Dash)
	thumb_up(&th)
	for _ in 0 ..< 4 do thumb_frame(s)
	testing.expectf(t, s.ball.pos.x - x0 > 2.9, "only %v u in about 0.15 s", s.ball.pos.x - x0)
	testing.expect(t, s.ball.burst_at > 0, "launch light")
}

// [polish 4, 5] Jumping into the updraft (x 55 to 60) with sideways speed
// and going disc-: its pull keeps you in it, all the way up. In a
// level-wide updraft (pull 0) you steer freely; a level-wide sidewind ride
// holds your height.
@(test)
updraft_keeps_the_disc_in :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.coyote_t = {56, 24}, {6, -8}, 0
	game.tick(s, DT)
	game.spin(s, 0)
	out := false
	for _ in 0 ..< 360 {
		game.tick(s, DT)
		if s.ball.pos.x > 60.2 || s.ball.pos.x < 54.8 do out = true
	}
	testing.expectf(t, !out && s.ball.form == .Disc, "slid out (at %v)", s.ball.pos)
	testing.expectf(t, s.ball.pos.y < 10, "rode up (at %v)", s.ball.pos)

	// Level-wide updraft, no middle: drift goes on.
	w := setup({20, 29.5})
	defer free(w)
	w.room.winds[0] = {area = {2, 2, 60, 28}, vel = {0, -11}, pull = 0}
	w.ball.pos, w.ball.vel, w.ball.coyote_t = {30, 24}, {6, -8}, 0
	game.tick(w, DT)
	game.spin(w, 0)
	run(w, 1)
	testing.expectf(t, w.ball.pos.x > 33, "level-wide updraft steers freely (x %v)", w.ball.pos.x)

	// Level-wide sidewind, no middle: a disc\\ ride keeps its height.
	h := setup({20, 29.5})
	defer free(h)
	h.room.winds[1] = {area = {2, 2, 60, 28}, vel = {10, 0}, pull = 0}
	h.ball.pos, h.ball.vel, h.ball.coyote_t = {8, 16}, {}, 0
	game.tick(h, DT)
	game.spin(h, 45)
	y0 := h.ball.pos.y
	run(h, 1.5)
	testing.expectf(t, abs(h.ball.pos.y - y0) < 0.6 && h.ball.pos.x > 18, "held %v -> %v", y0, h.ball.pos)
}

// [polish 4, 3 and 4] The chain, with thumb-like touches: ride the
// sidewind disc\, tap Squishy's column over the updraft (a hang tap from
// disc form: slow motion), then spread disc- and ride the
// updraft up. Going disc in the wind gave the hang tap back first.
@(test)
phone_sidewind_hang_updraft_chain :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.coyote_t = {44, 5}, {}, 0
	s.ball.used_hang = true // spent earlier in the jump
	thumb_frame(s)
	// Spread disc\ (over the column: one finger lands on it).
	two_finger_spread(s, ball_pt(s) + {0, 130}, 45)
	testing.expectf(t, s.ball.form == .Disc && s.ball.tilt == 45, "disc\\\\ (%v %v)", s.ball.form, s.ball.tilt)
	testing.expect(t, !s.ball.used_hang, "going disc in the wind gave the hang tap back")
	for i := 0; i < 240 && s.ball.pos.x < 56.5; i += 1 do thumb_frame(s)
	testing.expectf(t, s.ball.pos.x >= 56.5 && s.ball.form == .Disc, "sailed to the updraft (%v)", s.ball.pos)
	// Tap the column: hang tap, from disc form.
	tap := thumb_down(s, 2, ball_pt(s) + {0, 130})
	thumb_up(&tap)
	testing.expect(t, s.ball.hang_t > 0, "hang tap from disc form")
	for _ in 0 ..< 10 do thumb_frame(s) // getting your bearings, in slow motion
	// Spread disc-, anywhere.
	two_finger_spread(s, ball_pt(s) + {90, 160}, 0)
	testing.expectf(t, s.ball.form == .Disc && s.ball.tilt == 0, "disc- (%v %v)", s.ball.form, s.ball.tilt)
	testing.expect(t, s.ball.hang_t == 0, "the spread ended the hang")
	y0 := s.ball.pos.y
	for _ in 0 ..< 60 do thumb_frame(s)
	testing.expectf(t, s.ball.pos.x > 54.8 && s.ball.pos.x < 60.2 && s.ball.pos.y <= y0 + 0.2, "riding the updraft (%v from y %v)", s.ball.pos, y0)
}

// [polish 4, round 2] Both: the thumb on the side you're going fences your
// speed; slide it across to the other side and it's a turnaround skid
// (from fence speed too, not only above roll_max), with a squash.
@(test)
phone_fence_then_skid :: proc(t: ^testing.T) {
	s := phone({33, 29.5})
	defer free(s)
	th := thumb_down(s, 1, ball_pt(s) + {70, 150})
	for _ in 0 ..< 50 do thumb_frame(s)
	v0 := s.ball.vel.x
	testing.expectf(t, v0 > 4.5, "rolling at fence speed (%v)", v0)
	thumb_move(&th, {-170, 0}, 6) // across Squishy to the other side
	skidded := false
	stop := -1
	for i in 0 ..< 30 {
		thumb_frame(s)
		skidded ||= s.ball.skidding
		if s.ball.vel.x <= 0 && stop < 0 do stop = i
	}
	testing.expectf(t, skidded && stop >= 0 && stop < 12, "skid: %v, stopped after %v frames (from %v u/s)", skidded, stop, v0)
	thumb_up(&th)
}

// [polish 4, round 2] During a hang tap, a wiggle anywhere makes the disc
// (no need to find the column again); without a hang it must start there.
@(test)
phone_hang_wiggle_anywhere :: proc(t: ^testing.T) {
	for hang in ([]bool{true, false}) {
		s := phone({20, 29.5})
		wiggle_on(s) // (the retired wiggle, still kept working)
		s.ball.pos, s.ball.vel, s.ball.coyote_t = {34, 18}, {}, 0
		thumb_frame(s)
		if hang {
			tap := thumb_down(s, 1, ball_pt(s) + {0, 130})
			for _ in 0 ..< 3 do thumb_frame(s)
			thumb_up(&tap)
			testing.expect(t, s.ball.hang_t > 0, "hang")
		}
		w := thumb_down(s, 2, ball_pt(s) + {110, 160})
		thumb_move(&w, {26, 0}, 4)
		thumb_move(&w, {-26, 0}, 4)
		thumb_up(&w)
		if hang do testing.expectf(t, s.ball.form == .Disc, "hang: off-column wiggle made no disc (%v)", s.ball.form)
		else do testing.expectf(t, s.ball.form == .Ball, "no hang: off-column wiggle made a disc")
		free(s)
	}
}

// [PR 6] Debug warp: a tap on the overlay's WRP corner button drops
// Squishy at rest in the sidewind with Hang Tap ready; a column touch then
// starts the hang. The button tap moves nothing and is no swipe.
@(test)
phone_debug_warp :: proc(t: ^testing.T) {
	s := phone({34, 29.5})
	defer free(s)
	s.ball.used_hang = true
	mv := thumb_down(s, 1, ball_pt(s) + {120, 150}) // a held move thumb
	game.debug_press(s, .Warp) // (retired from the overlay, 2026-12-17)
	testing.expect(t, abs(s.ball.pos.x - s.room.warp.x) < 0.5 && abs(s.ball.pos.y - s.room.warp.y) < 0.5, "warped to the sidewind")
	testing.expect(t, !s.ball.used_hang && s.ball.hang_t == 0, "hang tap ready")
	testing.expect(t, s.stats.kicks == {}, "the button tap is no kick")
	thumb_up(&mv)
	for _ in 0 ..< 3 do thumb_frame(s)
	col := thumb_down(s, 3, ball_pt(s))
	for _ in 0 ..< 6 do thumb_frame(s) // rests a beat
	testing.expect(t, s.ball.hang_t > 0, "column touch hangs after the warp")
	thumb_up(&col)
}

// [PR 6] Debug restart: RST puts the ball back at the start and the
// enemies back, keeping the stats.
@(test)
phone_debug_restart :: proc(t: ^testing.T) {
	s := phone({44, 20})
	defer free(s)
	for &e in s.enemies do if e.alive && !e.spiked do e.alive, e.respawn = false, 99
	s.stats.defeated = 1
	q := game.debug_button_rect(s, .Restart)
	btn := thumb_down(s, 2, {q.x + 1, q.y + 1})
	thumb_up(&btn)
	alive := 0
	for e in s.enemies do if e.alive do alive += 1
	testing.expect_value(t, alive, 4)
	testing.expect(t, abs(s.ball.pos.x - s.room.start.x) < 0.5, "ball back at the start")
	testing.expect_value(t, s.stats.defeated, 1)
}

// Squishy's place on the screen, 0..1 each way.
screen_frac :: proc(s: ^game.State) -> game.Vec2 {
	return game.world_to_px(s, s.ball.pos) / s.screen
}

// [camera 1] A jump in place doesn't bob the screen: in the air the camera
// holds the floor's height while he stays inside the window.
@(test)
camera_jump_holds_height :: proc(t: ^testing.T) {
	s := phone({46, 29.5})
	defer free(s)
	for _ in 0 ..< 60 do thumb_frame(s)
	y0 := s.camera.y
	s.ball.vel.y = -12
	top, moved: f32 = 99, 0
	for _ in 0 ..< 90 {
		thumb_frame(s)
		top = min(top, s.ball.pos.y)
		moved = max(moved, abs(s.camera.y - y0))
	}
	testing.expectf(t, top < 28, "jumped (top %v)", top)
	testing.expectf(t, moved < 0.2, "camera moved %v u during the jump", moved)
}

// [camera 1] Rising out of the window's top (here a launch up the room),
// the camera follows; landing on a higher floor it settles there.
@(test)
camera_follows_out_of_the_window :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	for _ in 0 ..< 60 do thumb_frame(s)
	s.ball.pos, s.ball.vel = {21, 20}, {0, -3} // just over the platform at y 21
	lowest: f32 = 1
	for _ in 0 ..< 120 {
		thumb_frame(s)
		lowest = min(lowest, screen_frac(s).y)
	}
	testing.expect(t, s.ball.grounded, "landed on the platform")
	testing.expectf(t, lowest > s.tuning.camera_window_top - 0.03, "ball went to %v of the screen", lowest)
	testing.expectf(t, abs(screen_frac(s).y - s.tuning.camera_ground_y) < 0.03, "settled at %v down the screen", screen_frac(s).y)
}

// [camera 2] A turnaround swings the view across instead of snapping.
@(test)
camera_turnaround_swings :: proc(t: ^testing.T) {
	s := phone({40, 29.5})
	defer free(s)
	s.key_move = 1
	for _ in 0 ..< 60 do thumb_frame(s)
	s.key_move = -1
	prev, jump: f32 = s.camera.x, 0
	for _ in 0 ..< 60 {
		thumb_frame(s)
		jump = max(jump, abs(s.camera.x - prev))
		prev = s.camera.x
	}
	testing.expectf(t, jump < 0.3, "camera jumped %v u in one frame", jump)
	testing.expect(t, s.cam.lead < -1, "now leading left")
}

// [camera 3] A Hang Tap dash (32 u/s) doesn't drag Squishy to the edge
// guard: the follow speeds up with the distance.
@(test)
camera_keeps_up_with_a_dash :: proc(t: ^testing.T) {
	s := phone_air()
	defer free(s)
	s.ball.pos = {20, 12}
	for _ in 0 ..< 30 do thumb_frame(s)
	testing.expect(t, !s.ball.grounded, "still in the air")
	col := thumb_down(s, 1, ball_pt(s)) // a tap: the Hang Tap
	thumb_up(&col)
	for _ in 0 ..< 3 do thumb_frame(s)
	th := thumb_down(s, 2, ball_pt(s) + {0, 80})
	thumb_stroke(&th, {90, 0}, 2)
	thumb_up(&th)
	testing.expect(t, dashes(s) == 1, "dashed")
	edge: f32 = 0
	for _ in 0 ..< 30 {
		thumb_frame(s)
		edge = max(edge, screen_frac(s).x)
	}
	testing.expectf(t, edge < 0.7, "ball reached %v across the screen", edge)
}

// [camera 4] A long fall: the view leads down (he's above the middle at
// full fall speed) and he never sinks below camera_ball_max_y.
@(test)
camera_looks_down_on_a_fall :: proc(t: ^testing.T) {
	s := phone({46, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel = {46, 9}, {}
	s.ball.grounded = false
	thumb_frame(s)
	lowest, fast_frac: f32 = 0, 1
	for _ in 0 ..< 120 {
		thumb_frame(s)
		if s.ball.grounded do break
		lowest = max(lowest, screen_frac(s).y)
		if s.ball.vel.y > 16 do fast_frac = min(fast_frac, screen_frac(s).y)
	}
	testing.expectf(t, lowest <= s.tuning.camera_ball_max_y + 0.01, "sank to %v", lowest)
	testing.expectf(t, fast_frac < 0.5, "at full fall he sat %v down the screen", fast_frac)
}

// [health 1, 2, 6] With spikes_kill off (Sonic style), landing on the
// overhang's spikes wounds Squishy and
// throws him up; during mercy they don't hurt; after it, the second hit
// splats him. Touches during the splat are ignored, and he reforms at the
// start (no checkpoint touched), healed, with Hang Tap ready.
@(test)
phone_spikes_wound_then_splat :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	s.tuning.health.spikes_kill = false
	s.ball.pos, s.ball.vel, s.ball.grounded = {41.5, 22}, {}, false
	hit := false
	for _ in 0 ..< 60 {
		thumb_frame(s)
		if s.life.wounds > 0 {hit = true; break}
	}
	testing.expect(t, hit, "the spikes hurt")
	testing.expectf(t, s.ball.vel.y < -5, "thrown up (%v)", s.ball.vel)
	testing.expect(t, s.life.mercy_t > 0 && !s.life.dying, "wounded, in mercy")
	// Still in mercy: sitting on the spikes does nothing.
	s.ball.pos, s.ball.vel = {41.5, 24.4}, {}
	thumb_frame(s)
	testing.expect_value(t, s.life.wounds, 1)
	s.ball.pos, s.ball.vel = {46, 29.5}, {} // off them till mercy ends
	for s.life.mercy_t > 0 do thumb_frame(s)
	testing.expectf(t, s.life.wounds == 1, "still wounded after mercy (%v, %v)", s.life.wounds, s.ball.pos)
	s.ball.pos, s.ball.vel = {41.5, 24.4}, {}
	thumb_frame(s)
	testing.expect(t, s.life.dying, "second hit splats")
	col := thumb_down(s, 7, ball_pt(s))
	testing.expect(t, s.ball.hang_t == 0, "no hang while splatting")
	thumb_up(&col)
	for _ in 0 ..< 150 do thumb_frame(s)
	testing.expect(t, !s.life.dying && s.life.wounds == 0, "reformed, healed")
	testing.expectf(t, abs(s.ball.pos.x - s.room.start.x) < 0.5, "at the start (%v)", s.ball.pos)
	testing.expect(t, !s.ball.used_hang, "hang tap ready")
}

// [health 3, 4] Touching a checkpoint makes it the respawn point and heals.
@(test)
checkpoint_heals_and_respawns :: proc(t: ^testing.T) {
	s := setup({19.6, 14.5}) // the step under the spiked enemy's ledge
	defer free(s)
	game.bump_off(s, {-1, 0})
	testing.expect_value(t, s.life.wounds, 1)
	s.ball.pos, s.ball.vel = {21.5, 14.5}, {}
	run(s, 0.4) // (past the hit's freeze and slow-mo)
	testing.expect_value(t, s.life.checkpoint, 1)
	testing.expect_value(t, s.life.wounds, 0)
	s.life.mercy_t = 0
	game.bump_off(s, {-1, 0})
	s.life.mercy_t = 0
	game.bump_off(s, {-1, 0})
	testing.expect(t, s.life.dying, "splat")
	run(s, 2)
	testing.expectf(t, abs(s.ball.pos.x - 21.5) < 0.2 && s.ball.pos.y < 15, "back at the checkpoint (%v)", s.ball.pos)
}

// [health 2] In mercy Squishy passes through an enemy (no bump, no hit).
@(test)
mercy_passes_through_enemies :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.bump_off(s, {-1, 0})
	testing.expect_value(t, s.life.wounds, 1)
	v := s.ball.vel
	game.bump_off(s, {1, 0})
	testing.expect_value(t, s.life.wounds, 1)
	testing.expect(t, s.ball.vel == v, "no knockback in mercy")
}

// [health round 2, 6] Spikes kill in one hit (Mega Man X): floor and
// ceiling. Mercy protects you from them.
@(test)
spikes_kill_in_one_hit :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.grounded = {41.5, 23}, {}, false
	run(s, 0.4)
	testing.expect(t, s.life.dying, "floor spikes kill at full health")

	c := setup({20, 29.5})
	defer free(c)
	c.ball.pos, c.ball.vel, c.ball.grounded = {50, 21}, {0, -12}, false
	run(c, 0.4)
	testing.expect(t, c.life.dying, "ceiling spikes (under the right platform) kill")

	m := setup({20, 29.5})
	defer free(m)
	game.bump_off(m, {-1, 0}) // wounded: in mercy
	m.ball.pos, m.ball.vel, m.ball.grounded = {41.5, 23}, {}, false
	run(m, 0.4)
	testing.expect(t, !m.life.dying && m.life.wounds == 1, "mercy protects from spikes")
}

// [health round 2, 3] Healing grows him back: smoothly, not a snap.
@(test)
healing_grows_back :: proc(t: ^testing.T) {
	s := setup({19.6, 14.5})
	defer free(s)
	game.bump_off(s, {-1, 0})
	run(s, 0.6)
	_, small, _ := game.ball_look(s)
	r := s.tuning.ball.radius
	testing.expectf(t, abs(small - r * s.tuning.health.wound_scale) < 0.03, "wounded size %v", small)
	s.ball.pos, s.ball.vel = {21.5, 14.5}, {}
	game.tick(s, DT)
	game.tick(s, DT)
	_, early, _ := game.ball_look(s)
	testing.expectf(t, early < r * 0.85, "grows, not a snap (%v)", early)
	run(s, 0.6)
	_, full, _ := game.ball_look(s)
	testing.expectf(t, abs(full - r) < 0.02, "full size again (%v)", full)
}

// [health round 3, 2] Each checkpoint heals once: walking back to it
// wounded doesn't heal again (it still saves).
@(test)
checkpoint_heals_once :: proc(t: ^testing.T) {
	s := setup({19.6, 14.5})
	defer free(s)
	game.bump_off(s, {-1, 0})
	s.ball.pos, s.ball.vel = {21.5, 14.5}, {}
	run(s, 0.4) // (past the hit's freeze and slow-mo)
	testing.expect_value(t, s.life.wounds, 0)
	s.ball.pos = {19.6, 14.5}
	run(s, 1.5) // mercy over
	game.bump_off(s, {-1, 0})
	s.ball.pos, s.ball.vel = {21.5, 14.5}, {}
	run(s, 0.4)
	testing.expect_value(t, s.life.wounds, 1)
	testing.expect_value(t, s.life.checkpoint, 1)
}

// [semisolids] Jump up through a semisolid platform from below and land on
// its top.
@(test)
semi_jump_up_through_and_land :: proc(t: ^testing.T) {
	s := setup({35, 29.5})
	defer free(s)
	s.ball.vel.y = -18
	s.ball.grounded = false
	rose_through := false
	for _ in 0 ..< 240 {
		game.tick(s, DT)
		if s.ball.pos.y < 27 - 0.5 do rose_through = true
	}
	testing.expect(t, rose_through, "rose up through it")
	testing.expectf(t, s.ball.grounded && abs(s.ball.pos.y - (27 - s.tuning.ball.radius)) < 0.05, "standing on it (%v)", s.ball.pos)
}

// [semisolids] Swipe S standing on one: drop through to the floor below.
// Swipe up on one: an ordinary jump.
@(test)
semi_swipe_s_drops_through :: proc(t: ^testing.T) {
	s := setup({35, 26.5})
	defer free(s)
	run(s, 0.2)
	testing.expect(t, s.ball.grounded, "standing on the semisolid")
	game.swipe(s, dir_deg(90))
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Drop)
	run(s, 1)
	testing.expectf(t, s.ball.grounded && s.ball.pos.y > 29, "dropped to the floor (%v)", s.ball.pos)

	u := setup({35, 26.5})
	defer free(u)
	run(u, 0.2)
	game.swipe(u, dir_deg(-90))
	testing.expect(t, u.ball.vel.y < -5, "an up-swipe on it jumps")
}

// [semisolids] With a real thumb on the phone: a quick swipe down on the
// semisolid drops through; it doesn't jump.
@(test)
phone_semi_drop :: proc(t: ^testing.T) {
	s := phone({35, 26.5})
	defer free(s)
	for _ in 0 ..< 20 do thumb_frame(s)
	testing.expect(t, s.ball.grounded, "on the semisolid")
	th := thumb_down(s, 1, ball_pt(s) + {90, 60})
	thumb_stroke(&th, {0, 90}, 2)
	thumb_up(&th)
	for _ in 0 ..< 60 do thumb_frame(s)
	testing.expectf(t, s.ball.pos.y > 29, "dropped through (%v)", s.ball.pos)
	testing.expect_value(t, s.stats.kicks[.Drop], 1)
}

// [semisolids] SE/SW on a semisolid drops through drifting that way.
@(test)
semi_diagonal_drop_drifts :: proc(t: ^testing.T) {
	s := setup({35, 26.5})
	defer free(s)
	run(s, 0.2)
	game.swipe(s, dir_deg(45)) // SE
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Drop)
	testing.expectf(t, s.ball.vel.x >= 2.9, "drifts right (%v)", s.ball.vel)
	run(s, 0.6)
	testing.expectf(t, s.ball.pos.y > 27, "below the semisolid (%v)", s.ball.pos)
}

// [water] Falling in: the splash takes most of the speed, then a slow sink
// no faster than water.sink_max.
@(test)
water_splash_and_slow_sink :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.grounded = {-30, 12}, {0, 12}, false
	fastest: f32 = 0
	entered := false
	for _ in 0 ..< 240 {
		game.tick(s, DT)
		if s.ball.in_water {
			if !entered {entered = true; continue}
			fastest = max(fastest, s.ball.vel.y)
		}
	}
	testing.expect(t, entered, "in the water")
	testing.expectf(t, fastest <= s.tuning.water.sink_max + 0.01, "sank at %v u/s", fastest)
}

// [water] Every swipe is a stroke that way, unlimited (no double jump in
// water); E darts sideways.
@(test)
water_strokes :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.grounded = {-19, 26}, {}, false
	run(s, 0.1)
	testing.expect(t, s.ball.in_water, "in the water")
	y0 := s.ball.pos.y
	for _ in 0 ..< 3 {
		game.swipe(s, dir_deg(-90))
		run(s, 0.25)
	}
	testing.expect_value(t, s.stats.kicks[.Stroke], 3)
	testing.expect_value(t, s.stats.kicks[.Double_Jump], 0)
	testing.expectf(t, s.ball.pos.y < y0 - 2, "rose with the strokes (%v -> %v)", y0, s.ball.pos.y)
	x0 := s.ball.pos.x
	game.swipe(s, dir_deg(0))
	run(s, 0.4)
	testing.expectf(t, s.ball.pos.x > x0 + 1.5, "darted right (%v -> %v)", x0, s.ball.pos.x)
}

// [water] An up-stroke at the surface hops out, high enough to land on the
// east bank (its top is at the waterline).
@(test)
water_surface_hop_onto_the_bank :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.grounded = {-13.5, 14.4}, {}, false
	run(s, 0.05)
	testing.expect(t, s.ball.in_water, "at the surface")
	game.swipe(s, dir_deg(-45)) // NE
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Surface_Hop)
	s.key_move = 1
	run(s, 1)
	testing.expectf(t, s.ball.grounded && s.ball.pos.x > -12 && s.ball.pos.y < 14, "on the bank (%v)", s.ball.pos)
}

// [water] The disc keeps most of its speed in water; the ball loses most.
@(test)
water_disc_glides :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.grounded = {-14, 27}, {-10, 0}, false
	game.tick(s, DT)
	game.spin(s, 0) // disc- (flat)
	testing.expect_value(t, s.ball.form, game.Form.Disc)
	s.ball.vel = {-10, 0}
	run(s, 1)
	testing.expectf(t, -s.ball.vel.x > 5.5, "the disc kept %v u/s", s.ball.vel.x)

	b := setup({20, 29.5})
	defer free(b)
	b.ball.pos, b.ball.vel, b.ball.grounded = {-14, 27}, {-10, 0}, false
	game.tick(b, DT)
	b.ball.vel = {-10, 0}
	run(b, 1)
	testing.expectf(t, -b.ball.vel.x < 2, "the ball kept %v u/s", b.ball.vel.x)
}

// [water] The way in: from the shaft's top, left through the opening, down
// to the east bank and into the water.
@(test)
water_room_way_in :: proc(t: ^testing.T) {
	s := setup({1, 7.5}) // on the ledge through the opening
	defer free(s)
	s.key_move = -1
	wet := false
	for _ in 0 ..< 600 {
		game.tick(s, DT)
		if s.ball.in_water {wet = true; break}
	}
	testing.expectf(t, wet, "reached the water (%v)", s.ball.pos)
}

// [water] With a real thumb: swipes in water are strokes.
@(test)
phone_water_stroke :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.grounded = {-19, 26}, {}, false
	for _ in 0 ..< 30 do thumb_frame(s)
	th := thumb_down(s, 1, ball_pt(s) + {80, 120})
	thumb_stroke(&th, {0, -90}, 2)
	thumb_up(&th)
	testing.expect_value(t, s.stats.kicks[.Stroke], 1)
}

// [water 2, 3] S on a semisolid drops through, underwater and above the water.
@(test)
water_semi_drop :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel = {-18.5, 22.5}, {}
	run(s, 0.6)
	testing.expect(t, s.ball.in_water && s.ball.grounded, "standing on the underwater semisolid")
	game.swipe(s, dir_deg(90))
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Drop)
	run(s, 1)
	testing.expectf(t, s.ball.pos.y > 23, "dropped through (%v)", s.ball.pos)

	a := setup({20, 29.5})
	defer free(a)
	a.ball.pos, a.ball.vel = {-41, 10}, {}
	run(a, 0.3)
	testing.expect(t, a.ball.grounded && !a.ball.in_water, "on a semisolid above the water")
	game.swipe(a, dir_deg(135)) // SW
	testing.expect_value(t, last_kick(a), game.Kick_Kind.Drop)
}

// [water 5] A swipe that keeps going strokes again every chain_pt: one long
// held N swipe, several strokes (queued, stroke_cd apart).
@(test)
phone_water_chain_strokes :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.grounded = {-19, 26.5}, {}, false
	for _ in 0 ..< 30 do thumb_frame(s)
	th := thumb_down(s, 1, ball_pt(s) + {90, 150})
	thumb_stroke(&th, {0, -170}, 2)
	for _ in 0 ..< 60 do thumb_frame(s)
	thumb_up(&th)
	testing.expectf(t, s.stats.kicks[.Stroke] >= 3, "%v strokes", s.stats.kicks[.Stroke])
}

// [water 6, 2] In water a column touch is the shock, not a hang tap or a
// dash charge: a plain enemy in range is hurt, a spiked one stunned.
@(test)
phone_water_shock :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	plain, spiked := &s.enemies[2], &s.enemies[3]
	s.ball.pos, s.ball.vel, s.ball.grounded = plain.pos + {1.8, -1}, {}, false
	spiked.pos, spiked.home = plain.pos + {3.5, 0}, plain.pos + {3.5, 0}
	for _ in 0 ..< 3 do thumb_frame(s)
	testing.expect(t, s.ball.in_water, "in the water")
	col := thumb_down(s, 1, ball_pt(s))
	thumb_up(&col)
	testing.expect(t, s.ball.hang_t == 0 && s.ball.charge_finger == 0, "no hang, no charge")
	testing.expect_value(t, s.stats.kicks[.Shock], 1)
	testing.expect(t, !plain.alive, "the plain one is hurt")
	testing.expect(t, spiked.alive && spiked.stun > 0, "the spiked one is stunned")
	again := thumb_down(s, 2, ball_pt(s))
	thumb_up(&again)
	testing.expect_value(t, s.stats.kicks[.Shock], 1) // recharging
}

// [water 7, 8, 9] On the seabed N/NE/NW are strokes, never jumps; a swipe
// at an enemy in water is a stroke too (no kicks underwater).
@(test)
water_seabed_strokes_no_kicks :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel = {-22.5, 29.5}, {}
	run(s, 0.3)
	testing.expect(t, s.ball.in_water && s.ball.grounded, "on the seabed")
	for d in ([3]f32{-90, -45, -135}) {
		game.swipe(s, dir_deg(d))
		testing.expect_value(t, last_kick(s), game.Kick_Kind.Stroke)
		run(s, 1.5)
	}
	testing.expect(t, s.stats.kicks[.Ground] + s.stats.kicks[.Jump_Fallback] + s.stats.kicks[.Super_Jump] == 0, "no jumps")
	e := &s.enemies[2]
	s.ball.pos, s.ball.vel = e.pos + {-1.3, 0}, {}
	game.swipe(s, dir_deg(0))
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Stroke)
	testing.expect_value(t, s.stats.kicks[.Enemy], 0)
}

// [land 1] Charged (a thumb held on Squishy's column), then a swipe N: the
// super jump, well above a full jump.
@(test)
phone_super_jump :: proc(t: ^testing.T) {
	s := phone({46, 29.5})
	defer free(s)
	y0 := s.ball.pos.y
	th := thumb_down(s, 1, ball_pt(s))
	for _ in 0 ..< 20 do thumb_frame(s) // charge
	thumb_stroke(&th, {0, -110}, 0)
	thumb_up(&th)
	testing.expect_value(t, s.stats.kicks[.Super_Jump], 1)
	top := s.ball.pos.y
	for _ in 0 ..< 90 {
		thumb_frame(s)
		top = min(top, s.ball.pos.y)
	}
	testing.expectf(t, y0 - top > 4.5, "rose %v u", y0 - top)
}

// [water 4] The H2O button drops Squishy on the east bank by the water.
@(test)
phone_debug_water_button :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	game.debug_press(s, .Water) // (retired from the overlay, 2026-12-17)
	testing.expectf(t, abs(s.ball.pos.x - s.room.water_spawn.x) < 0.5, "by the water (%v)", s.ball.pos)
}

// [water 3, 1] The shock fires on the column touch's lift; a spread with a
// finger on the column makes the disc without a shock.
@(test)
phone_water_spread_no_shock :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.grounded = {-19, 26}, {}, false
	for _ in 0 ..< 3 do thumb_frame(s)
	two_finger_spread(s, ball_pt(s), 0) // one finger lands on the column (the shock's touch)
	testing.expect_value(t, s.ball.form, game.Form.Disc)
	testing.expect_value(t, s.stats.kicks[.Shock], 0)
}

// [water 3, 2] No wall-jump hints underwater.
@(test)
water_no_wall_hints :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel = {-53.5, 20}, {}
	run(s, 0.05)
	testing.expect(t, s.ball.in_water, "in the water")
	s.ball.pos = {-12.5, 20} // beside the east bank's wall, under water
	run(s, 0.05)
	testing.expect_value(t, game.wall_aid_side(s), 0)
}

// [water 4] The shock's three stages: armed on the touch (nothing shows),
// the build-up once the finger rests still past shock_show, fired on the
// lift. A quick tap fires without showing it; a wiggle never shows it.
@(test)
phone_water_shock_stages :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	wiggle_on(s) // (the retired wiggle, still kept working)
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.grounded = {-19, 26}, {}, false
	for _ in 0 ..< 3 do thumb_frame(s)
	held := thumb_down(s, 1, ball_pt(s))
	testing.expect(t, game.shock_build(s) == 0, "armed, nothing shown yet")
	for _ in 0 ..< 20 do thumb_frame(s)
	testing.expectf(t, game.shock_build(s) > 0.99, "built up (%v)", game.shock_build(s))
	testing.expect_value(t, s.stats.kicks[.Shock], 0)
	thumb_up(&held)
	testing.expect_value(t, s.stats.kicks[.Shock], 1)

	q := phone({20, 29.5})
	wiggle_on(q) // (the retired wiggle, still kept working)
	defer free(q)
	q.ball.pos, q.ball.vel, q.ball.grounded = {-19, 26}, {}, false
	for _ in 0 ..< 3 do thumb_frame(q)
	wig := thumb_down(q, 1, ball_pt(q))
	shown := false
	for d in ([4]f32{20, -20, 20, -20}) {
		for _ in 0 ..< 3 {
			wig.p.x += d / 3
			game.touch(q, {wig.id, .Move, wig.p, q.frame_time})
			thumb_frame(q)
			if game.shock_build(q) > 0 do shown = true
		}
	}
	thumb_up(&wig)
	testing.expect(t, !shown, "a wiggle never shows the build-up")
}

// [water sections] The current in the middle carries you west, and the disc
// rides it too; swimming against it barely holds you.
@(test)
water_current_carries :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.grounded = {-24, 20}, {}, false
	run(s, 1)
	testing.expectf(t, s.ball.pos.x < -27, "carried west (%v)", s.ball.pos)

	a := setup({20, 29.5})
	defer free(a)
	a.ball.pos, a.ball.vel, a.ball.grounded = {-24, 20}, {}, false
	a.key_move = 1
	run(a, 1)
	testing.expectf(t, a.ball.pos.x < -24 && a.ball.pos.x > s.ball.pos.x + 2, "swimming against it (%v vs %v)", a.ball.pos, s.ball.pos)

	d := setup({20, 29.5})
	defer free(d)
	d.ball.pos, d.ball.vel, d.ball.grounded = {-24, 20}, {}, false
	game.tick(d, DT)
	game.spin(d, 0) // disc-
	d.ball.vel = {}
	run(d, 1)
	testing.expect_value(t, d.ball.form, game.Form.Disc)
	testing.expectf(t, d.ball.vel.x < -2, "the disc rides the current (%v u/s)", d.ball.vel.x)

	// Under the current the water is still.
	u := setup({20, 29.5})
	defer free(u)
	u.ball.pos, u.ball.vel, u.ball.grounded = {-24, 27}, {}, false
	run(u, 0.5)
	testing.expectf(t, abs(u.ball.pos.x + 24) < 0.3, "still under the current (%v)", u.ball.pos)
}

// [water sections] The upwelling lifts you to the surface, the fountain
// throws you above it, and holding E lands you on the semisolid there.
@(test)
water_upwelling_fountain :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel = {-37.5, 29.5}, {}
	top := s.ball.pos.y
	for _ in 0 ..< 360 {
		game.tick(s, DT)
		top = min(top, s.ball.pos.y)
	}
	testing.expectf(t, top < 7, "lifted out by the fountain (top %v)", top)
	s.key_move = 1
	landed := false
	for _ in 0 ..< 240 {
		game.tick(s, DT)
		if s.ball.pos.x > -34.5 do s.key_move = 0
		if s.ball.grounded && abs(s.ball.pos.y - 7) < 0.6 && s.ball.pos.x > -35 do landed = true
	}
	testing.expectf(t, landed, "landed on the high semisolid (%v)", s.ball.pos)
}

// [water sections] The whirlpool swings you side to side (the back of the
// swing shows), pulls you down slowly, and spits you out under the shelf;
// the upwelling at the chamber's east end takes you back up.
@(test)
water_whirlpool_down_and_out :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.grounded = {-48, 15}, {}, false
	lo, hi, back: f32 = 0, -100, 0
	lo = 0
	through := -1.0
	for i in 0 ..< 840 {
		game.tick(s, DT)
		if s.ball.pos.y < 23 {
			lo = min(lo, s.ball.pos.x)
			hi = max(hi, s.ball.pos.x)
		}
		back = max(back, game.whirl_back(s))
		if through < 0 && s.ball.pos.y > 25 do through = f64(i) * f64(DT)
	}
	testing.expectf(t, lo < -49.5 && hi > -46.5, "swung side to side (%v..%v)", lo, hi)
	testing.expectf(t, back > 0.9, "went round the back (%v)", back)
	testing.expectf(t, through > 3, "spat out through the spout after %v s", through)
	testing.expectf(t, s.ball.pos.y > 25 && s.ball.whirl == 0, "in the chamber (%v)", s.ball.pos)

	u := setup({20, 29.5})
	defer free(u)
	u.ball.pos, u.ball.vel = {-41.75, 29.5}, {}
	run(u, 2)
	testing.expectf(t, u.ball.pos.y < 23.5, "back up through the gap (%v)", u.ball.pos)
}

// [water sections] Near the top a few strokes get you out of the whirlpool;
// deep down they don't.
@(test)
water_whirlpool_escape :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.grounded = {-48, 15}, {}, false
	run(s, 0.3)
	testing.expect(t, s.ball.whirl != 0, "caught")
	for _ in 0 ..< 3 {
		game.swipe(s, dir_deg(0))
		run(s, 0.2)
	}
	run(s, 1)
	testing.expectf(t, s.ball.whirl == 0 && s.ball.pos.x > -43 && s.ball.pos.y < 20, "stroked out near the top (%v)", s.ball.pos)

	d := setup({20, 29.5})
	defer free(d)
	d.ball.pos, d.ball.vel, d.ball.grounded = {-48, 22}, {}, false
	run(d, 0.2)
	for _ in 0 ..< 3 {
		game.swipe(d, dir_deg(0))
		run(d, 0.2)
	}
	run(d, 2)
	testing.expectf(t, d.ball.pos.y > 25, "deep down, no way out but the spout (%v)", d.ball.pos)
}

// [water sections] With a real thumb: E strokes out of the whirlpool's top.
@(test)
phone_water_whirlpool_escape :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.grounded = {-48, 15}, {}, false
	for _ in 0 ..< 20 do thumb_frame(s)
	testing.expect(t, s.ball.whirl != 0, "caught")
	for i in 0 ..< 3 {
		th := thumb_down(s, u64(1 + i), ball_pt(s) + {-60, 150})
		thumb_stroke(&th, {90, 0}, 2)
		thumb_up(&th)
		for _ in 0 ..< 8 do thumb_frame(s)
	}
	for _ in 0 ..< 60 do thumb_frame(s)
	testing.expectf(t, s.stats.kicks[.Stroke] >= 3, "three strokes (%v)", s.stats.kicks[.Stroke])
	testing.expectf(t, s.ball.whirl == 0 && s.ball.pos.x > -43, "out of the whirlpool (%v)", s.ball.pos)
}

// [water sections] With a real thumb: ride the upwelling, then hold the
// move thumb W at the top to land on the west semisolid.
@(test)
phone_water_fountain_steer :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.grounded = {-37.5, 29}, {}, false
	for _ in 0 ..< 200 do thumb_frame(s)
	testing.expectf(t, s.ball.pos.y < 9 && !s.ball.in_water, "in the fountain (%v)", s.ball.pos)
	mv := thumb_down(s, 1, ball_pt(s) + {-150, 160})
	landed := false
	for i := 0; i < 120 && s.ball.pos.x > -38.5; i += 1 do thumb_frame(s)
	thumb_up(&mv)
	for _ in 0 ..< 120 {
		thumb_frame(s)
		if s.ball.grounded && abs(s.ball.pos.y - 10) < 0.6 && s.ball.pos.x < -38 do landed = true
	}
	testing.expectf(t, landed, "landed on the west semisolid (%v)", s.ball.pos)
}

// An iPhone 15 held sideways: 2556 x 1179 px, the island's side and the
// home bar kept clear (safe area insets, pt).
phone_land :: proc(pos: game.Vec2) -> ^game.State {
	s := setup(pos)
	s.screen = {2556, 1179}
	s.px_per_pt = 3
	s.safe = {59, 0, 59, 21}
	for _ in 0 ..< 30 do thumb_frame(s)
	return s
}

// [landscape 3] Sideways the camera frames for 12 u of height: on a floor
// Squishy sits at camera_land.ground_y, and falling he never sinks below
// camera_land.ball_max_y (no Reachability sideways).
@(test)
landscape_camera_framing :: proc(t: ^testing.T) {
	s := phone_land({21.5, 14.5}) // the checkpoint's step: room below it
	defer free(s)
	for _ in 0 ..< 180 do thumb_frame(s)
	testing.expectf(t, abs(screen_frac(s).y - s.tuning.camera_land.ground_y) < 0.03, "on the floor at %v down", screen_frac(s).y)
	s.ball.pos, s.ball.vel = {58, 3}, {}
	lowest: f32
	for _ in 0 ..< 120 {
		thumb_frame(s)
		if !s.ball.grounded do lowest = max(lowest, screen_frac(s).y)
	}
	testing.expectf(t, lowest <= s.tuning.camera_land.ball_max_y + 0.01, "sank to %v", lowest)
	// Rolling right, the lead looks further ahead than upright can.
	r := phone_land({32, 29.5})
	defer free(r)
	r.key_move = 1
	for _ in 0 ..< 70 do thumb_frame(r)
	testing.expectf(t, r.cam.lead > s.tuning.camera_lead_max + 0.8, "lead %v", r.cam.lead)
}

// [landscape 1, 5] Sideways the column still follows Squishy: a thumb's
// distance from him sets the speed (the fence), and a touch on him in the
// air is the Hang Tap.
@(test)
landscape_thumb_fence_and_hang :: proc(t: ^testing.T) {
	s := phone_land({32, 29.5})
	defer free(s)
	for _ in 0 ..< 90 do thumb_frame(s)
	th := thumb_down(s, 1, ball_pt(s) + {70, 100})
	for _ in 0 ..< 80 do thumb_frame(s)
	near := s.ball.vel.x
	testing.expectf(t, near > 2 && near < s.tuning.ball.roll_max - 2, "thumb near: %v u/s", near)
	thumb_move(&th, {80, 0}, 10)
	for _ in 0 ..< 30 do thumb_frame(s)
	testing.expectf(t, s.ball.vel.x > near + 3, "thumb far: %v u/s (near %v)", s.ball.vel.x, near)
	thumb_up(&th)

	a := phone_land({34, 29.5})
	defer free(a)
	a.ball.pos, a.ball.vel, a.ball.coyote_t = {34, 18}, {}, 0
	for _ in 0 ..< 3 do thumb_frame(a)
	tap := thumb_down(a, 2, ball_pt(a) + {0, 60})
	for _ in 0 ..< 6 do thumb_frame(a) // rests a beat
	testing.expect(t, a.ball.hang_t > 0, "a touch on Squishy's column in the air starts the hang")
	thumb_up(&tap)
}

// [landscape 2] The HUD keeps clear of the island's side and the rounded
// corners: debug buttons inside the right inset, pips past the left one.
@(test)
landscape_safe_area :: proc(t: ^testing.T) {
	s := phone_land({20, 29.5})
	defer free(s)
	w := s.screen.x / s.px_per_pt
	for b in game.Debug_Button {
		q := game.debug_button_rect(s, b)
		testing.expectf(t, q.x + q.w <= w - s.safe[2] && q.x >= s.safe[0], "%v at %v", b, q)
	}
	// A touch on a button is the button, not a move.
	q := game.debug_button_rect(s, .Restart)
	th := thumb_down(s, 7, {q.x + q.w * 0.5, q.y + q.h * 0.5})
	for _ in 0 ..< 10 do thumb_frame(s)
	testing.expect_value(t, s.ball.move, f32(0))
	thumb_up(&th)
}

// [landscape 4] Turning the phone drops held fingers: a move thumb held
// while upright doesn't keep him rolling sideways.
@(test)
turning_drops_fingers :: proc(t: ^testing.T) {
	s := phone({32, 29.5})
	defer free(s)
	for _ in 0 ..< 30 do thumb_frame(s)
	th := thumb_down(s, 1, ball_pt(s) + {120, 150})
	for _ in 0 ..< 30 do thumb_frame(s)
	testing.expect(t, s.ball.move > 0, "moving")
	game.set_screen(s, {2556, 1179})
	for _ in 0 ..< 60 do thumb_frame(s)
	testing.expect_value(t, s.ball.move, f32(0))
	testing.expectf(t, abs(s.ball.vel.x) < 1, "stopped (%v)", s.ball.vel.x)
	// The finger's later events don't bring it back.
	thumb_move(&th, {5, 0}, 3)
	thumb_up(&th)
	for _ in 0 ..< 10 do thumb_frame(s)
	testing.expect_value(t, s.ball.move, f32(0))
}

// [platforms] Ice: let go and Squishy slides much farther than on a plain
// floor.
@(test)
ice_slides :: proc(t: ^testing.T) {
	stop :: proc(at: game.Vec2) -> f32 {
		s := setup(at)
		defer free(s)
		s.ball.vel.x = 6
		x0 := s.ball.pos.x
		run(s, 3)
		return s.ball.pos.x - x0
	}
	ice := stop({65.6, 29.5})
	testing.expect(t, ice < 75.5 - 65.6, "stayed on the ice (just about)")
	plain := stop({40, 29.5})
	testing.expectf(t, ice > plain * 3, "ice %v u, plain %v u", ice, plain)
}

// [platforms] Breakable blocks: a kick E at the wall of them breaks one; N
// from below in the air breaks the shelf; a thump digs down through it; a
// Hang Tap dash plows through the wall. Rolling into them doesn't.
@(test)
breakable_blocks :: proc(t: ^testing.T) {
	s := setup({77.45, 29.5})
	defer free(s)
	game.swipe(s, dir_deg(0))
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Break)
	testing.expect_value(t, s.stats.broken, 1)

	a := setup({20, 29.5})
	defer free(a)
	a.ball.pos, a.ball.vel, a.ball.grounded = {83.5, 27}, {}, false
	game.tick(a, DT)
	game.swipe(a, dir_deg(-90))
	testing.expect_value(t, last_kick(a), game.Kick_Kind.Break)

	d := setup({82.5, 24.54}) // on top of the shelf
	defer free(d)
	testing.expect(t, d.ball.grounded, "on the shelf")
	d.ball.pos.y = 22
	d.ball.grounded = false
	run(d, 0.05)
	game.start_hang(d)
	game.swipe(d, dir_deg(90)) // thump
	run(d, 1)
	testing.expectf(t, d.stats.broken >= 1 && d.ball.pos.y > 27, "dug through (%v broken, at %v)", d.stats.broken, d.ball.pos)

	h := setup({20, 29.5})
	defer free(h)
	h.ball.pos, h.ball.vel, h.ball.grounded = {75.5, 28.3}, {}, false
	game.tick(h, DT)
	game.start_hang(h)
	run(h, 0.2)
	game.swipe(h, dir_deg(0))
	run(h, 0.4)
	testing.expectf(t, h.stats.broken >= 1 && h.ball.pos.x > 79, "plowed through (%v broken, at %v)", h.stats.broken, h.ball.pos)

	r := setup({76, 29.5})
	defer free(r)
	r.key_move = 1
	run(r, 1)
	testing.expectf(t, r.stats.broken == 0 && r.ball.pos.x < 78, "a plain roll just stops (%v)", r.ball.pos)
}

// [platforms, Mark's round 2] Breaking is on purpose: landing on a block
// from a jump, jumping and double jumping beside a wall of them, never
// break any; a dash breaks only the one block it hits.
@(test)
breakable_only_on_purpose :: proc(t: ^testing.T) {
	l := setup({20, 29.5})
	defer free(l)
	l.ball.pos, l.ball.vel, l.ball.grounded = {83, 20}, {0, 6}, false
	run(l, 1)
	testing.expectf(t, l.stats.broken == 0 && l.ball.grounded, "landed on the shelf (%v, %v broken)", l.ball.pos, l.stats.broken)

	w := setup({77.45, 29.5})
	defer free(w)
	w.tuning.kick.ground_speed, w.tuning.kick.double_jump_speed = 12.5, 11 // (the heights this wall was laid out for)
	game.swipe(w, dir_deg(-90))
	run(w, 0.2)
	game.swipe(w, dir_deg(-90)) // double jump
	w.key_move = 1
	run(w, 1)
	testing.expectf(t, w.stats.broken == 0, "jumping beside the wall broke %v", w.stats.broken)

	d := setup({20, 29.5})
	defer free(d)
	d.ball.pos, d.ball.vel, d.ball.grounded = {75.5, 28.5}, {}, false
	game.tick(d, DT)
	game.start_hang(d)
	run(d, 0.2)
	game.swipe(d, dir_deg(0))
	run(d, 0.15)
	testing.expectf(t, d.stats.broken == 1, "the dash broke %v blocks", d.stats.broken)
}

// [platforms, Mark's round 2] Floating ice cracks when kicked N from below,
// and the third hit breaks it.
@(test)
floating_ice_cracks :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	ice: ^game.Block
	for &b in s.room.blocks[:s.room.block_n] do if b.kind == .Ice && b.hits > 0 do ice = &b
	for i in 0 ..< 3 {
		s.ball.pos, s.ball.vel, s.ball.grounded = {70.5, 27}, {}, false
		s.ball.kick_cd = 0
		game.tick(s, DT)
		game.swipe(s, dir_deg(-90))
		testing.expect_value(t, last_kick(s), game.Kick_Kind.Break)
		testing.expect_value(t, ice.gone, i == 2)
		run(s, 0.5)
	}
	testing.expect_value(t, ice.cracks, 3)
	// Sideways kicks don't crack it.
	a := setup({20, 29.5})
	defer free(a)
	a.ball.pos, a.ball.vel, a.ball.grounded = {68.2, 26}, {}, false
	game.tick(a, DT)
	game.swipe(a, dir_deg(0))
	for &b in a.room.blocks[:a.room.block_n] do if b.kind == .Ice && b.hits > 0 do testing.expect_value(t, b.cracks, 0)
}

// [platforms] A cloud holds you a moment, poofs away and comes back;
// cracked stone crumbles for good, until you respawn.
@(test)
clouds_and_crumbling_stone :: proc(t: ^testing.T) {
	find :: proc(s: ^game.State, x: f32) -> ^game.Block {
		for &b in s.room.blocks[:s.room.block_n] do if b.rect.x == x do return &b
		return nil
	}
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel = {89.75, 25.4}, {}
	run(s, 0.3)
	c := find(s, 88.5)
	testing.expect(t, c.kind == .Cloud && s.ball.grounded && !c.gone && c.t > 0, "on the cloud, waiting")
	run(s, 0.3)
	testing.expect(t, s.ball.grounded && !c.gone, "still holds at 0.6 s")
	run(s, 0.4)
	testing.expectf(t, c.gone && !s.ball.grounded, "poofed (%v)", s.ball.pos)
	run(s, s.tuning.blocks.cloud_regrow + 2) // (the splat on the spikes below is in slow motion)
	testing.expect(t, !c.gone, "the cloud's back")

	st := setup({20, 29.5})
	defer free(st)
	st.ball.pos, st.ball.vel = {93.25, 24.4}, {}
	k := find(st, 92)
	run(st, 1.2)
	testing.expect(t, k.kind == .Crumble && k.gone, "the stone crumbled")
	run(st, 3)
	// It fell onto the spikes: after the respawn the stone is back.
	for i := 0; i < 1200 && (st.life.dying || st.life.fade_in > 0); i += 1 do game.tick(st, DT)
	testing.expect(t, !k.gone, "back after the respawn")

	// A cloud is top-only: jump up through it from below.
	u := setup({20, 29.5})
	defer free(u)
	u.ball.pos, u.ball.vel, u.ball.grounded = {89.75, 27.5}, {0, -14}, false
	top := f32(99)
	for i := 0; i < 120 && !(u.ball.grounded && u.ball.vel.y >= 0 && i > 10); i += 1 {
		game.tick(u, DT)
		top = min(top, u.ball.pos.y)
	}
	testing.expectf(t, top < 25 && u.ball.grounded && abs(u.ball.pos.y - 25.55) < 0.05, "up through the cloud and onto it (%v)", u.ball.pos)
}

// [platforms] A spring bounces you about 4 u; an up-swipe as you land
// (buffered) or just after the bounce sends you about twice as high.
@(test)
spring_bounce_and_boost :: proc(t: ^testing.T) {
	apex :: proc(swipe_before, swipe_after: bool) -> f32 {
		s := setup({20, 29.5})
		defer free(s)
		s.ball.pos, s.ball.vel = {101, 26}, {}
		top := f32(99)
		bounced := false
		for _ in 0 ..< 240 {
			if swipe_before && !bounced && s.ball.pos.y > 28.4 && s.ball.vel.y > 0 && s.ball.pending_t == 0 do game.swipe(s, dir_deg(-90))
			game.tick(s, DT)
			if !bounced && (last_kick(s) == .Spring || last_kick(s) == .Spring_Boost) {
				bounced = true
				if swipe_after do game.swipe(s, dir_deg(-90))
			}
			if bounced do top = min(top, s.ball.pos.y)
		}
		return 29 - top
	}
	plain := apex(false, false)
	testing.expectf(t, plain > 8 && plain < 10.5, "plain bounce %v u", plain)
	before := apex(true, false)
	after := apex(false, true)
	testing.expectf(t, before > 12, "boost from a swipe just before landing: %v u", before)
	testing.expectf(t, after > 12, "boost from a swipe just after: %v u", after)
}

// [platforms] A bumper knocks you straight away from its middle.
@(test)
bumper_knocks :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.grounded = {91, 18}, {0, 4}, false
	knocked := false
	for _ in 0 ..< 60 {
		game.tick(s, DT)
		if last_kick(s) == .Bumper {knocked = true; break}
	}
	testing.expect(t, knocked, "hit the bumper")
	testing.expectf(t, s.ball.vel.y < -30, "knocked up at full force at once (%v)", s.ball.vel)
	// A graze off its side: full force too, sideways.
	g := setup({20, 29.5})
	defer free(g)
	g.ball.pos, g.ball.vel, g.ball.grounded = {91 - 1.24, 20}, {0.5, 0}, false
	for _ in 0 ..< 30 {
		game.tick(g, DT)
		if last_kick(g) == .Bumper do break
	}
	testing.expectf(t, g.ball.vel.x < -30, "grazed: knocked away at full force (%v)", g.ball.vel)
}

// [platforms] With real thumbs: a flick E at the block wall breaks it, and
// an up-flick right as you bounce off the spring boosts.
@(test)
phone_platforms :: proc(t: ^testing.T) {
	s := phone({77.45, 29.5})
	defer free(s)
	th := thumb_down(s, 1, ball_pt(s) + {60, 150})
	thumb_stroke(&th, {90, 0}, 2)
	thumb_up(&th)
	testing.expect_value(t, s.stats.broken, 1)

	p := phone({20, 29.5})
	defer free(p)
	p.ball.pos, p.ball.vel, p.ball.grounded = {101, 26}, {}, false
	for i := 0; i < 120 && last_kick(p) != .Spring; i += 1 do thumb_frame(p)
	testing.expect_value(t, last_kick(p), game.Kick_Kind.Spring)
	up := thumb_down(p, 2, ball_pt(p) + {60, 200})
	thumb_stroke(&up, {0, -90}, 0)
	thumb_up(&up)
	testing.expect_value(t, last_kick(p), game.Kick_Kind.Spring_Boost)
}

// [platforms] The lab is through the gap at the bottom of the main room's
// right wall: roll right from the runway and you're in.
@(test)
lab_way_in :: proc(t: ^testing.T) {
	s := setup({50, 29.5})
	defer free(s)
	s.key_move = 1
	run(s, 2.5)
	testing.expectf(t, s.ball.pos.x > 65, "in the lab (%v)", s.ball.pos)
}

// [platforms, dark cloud] A dark cloud stays under you and rains beneath:
// the rain pushes a rising ball down; it stops a while after you leave.
@(test)
dark_cloud_rain :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	storm: ^game.Block
	for &b in s.room.blocks[:s.room.block_n] do if b.kind == .Storm do storm = &b
	s.ball.pos, s.ball.vel = {93, 5.4}, {}
	run(s, 2)
	testing.expectf(t, s.ball.grounded && abs(s.ball.pos.y - 5.55) < 0.05, "resting on the dark cloud (%v)", s.ball.pos)
	testing.expect(t, game.rain_at(s, {93, 12}) != {}, "raining below")
	testing.expect(t, game.rain_at(s, {97, 12}) == {}, "not beside it")
	// Off it (and out of the rain): it stops raining after rain_time.
	s.ball.pos, s.ball.vel = {106, 17.5}, {}
	run(s, s.tuning.blocks.rain_time + 0.5)
	testing.expect_value(t, storm.t, f32(0))

	rise :: proc(raining: bool) -> f32 {
		s := setup({20, 29.5})
		defer free(s)
		if raining do for &b in s.room.blocks[:s.room.block_n] do if b.kind == .Storm do b.t = 10
		s.ball.pos, s.ball.vel, s.ball.grounded = {92, 16}, {0, -12}, false
		top := s.ball.pos.y
		for _ in 0 ..< 90 {
			game.tick(s, DT)
			top = min(top, s.ball.pos.y)
		}
		return 16 - top
	}
	dry, wet := rise(false), rise(true)
	testing.expectf(t, wet < dry - 0.5, "the rain held the rise down (%v u vs %v dry)", wet, dry)
}

// [platforms, dark cloud] The climb: from the ledge past the spring, full
// jumps from cloud to cloud reach the dark cloud and its checkpoint.
@(test)
cloud_climb_to_dark_cloud :: proc(t: ^testing.T) {
	s := setup({106, 17.5})
	defer free(s)
	full := s.tuning.kick.full_jump_in * s.tuning.kick.pt_per_inch
	hop :: proc(s: ^game.State, move: f32, steer_until: f32, full: f32) -> bool {
		s.key_move = move
		game.swipe(s, dir_deg(-90), {len = full})
		for i in 0 ..< 150 {
			game.tick(s, DT)
			// Past the spot: steer back until stopped (a thumb would).
			if (s.ball.pos.x - steer_until) * move > 0 do s.key_move = s.ball.vel.x * move > 0.5 ? -move : 0
			if i > 10 && s.ball.grounded do return true
		}
		return false
	}
	testing.expect(t, hop(s, -1, 100.6, full) && abs(s.ball.pos.y - 14.05) < 0.1, "onto the first cloud")
	testing.expectf(t, hop(s, -1, 96.2, full) && abs(s.ball.pos.y - 11.05) < 0.1, "onto the second (%v)", s.ball.pos)
	testing.expectf(t, hop(s, 1, 99.8, full) && abs(s.ball.pos.y - 8.05) < 0.1, "onto the third (%v)", s.ball.pos)
	testing.expectf(t, hop(s, -1, 93.8, full) && abs(s.ball.pos.y - 5.55) < 0.1, "onto the dark cloud (%v)", s.ball.pos)
	run(s, 0.5)
	// Roll left through its doorway.
	s.key_move = -1
	for _ in 0 ..< 120 do if s.ball.pos.x > 92 do game.tick(s, DT)
	s.key_move = 0
	run(s, 0.3)
	cp := -1
	for c, i in s.room.checkpoints[:s.room.checkpoint_n] do if c == {92, 6} do cp = i
	testing.expect(t, cp >= 0 && s.life.checkpoint == cp + 1, "its checkpoint")
}

// [platforms, dark cloud] With real thumbs: from the last light cloud, a
// held move thumb and an up-flick land you on the dark cloud.
@(test)
phone_dark_cloud_landing :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel = {100.25, 7.9}, {}
	for _ in 0 ..< 10 do thumb_frame(s)
	mv := thumb_down(s, 1, ball_pt(s) + {-110, 160})
	up := thumb_down(s, 2, ball_pt(s) + {80, 200})
	thumb_stroke(&up, {0, -110}, 0)
	thumb_up(&up)
	landed, braking := false, false
	for i in 0 ..< 150 {
		thumb_frame(s)
		if s.ball.pos.x < 95 && mv.s != nil && !braking {
			// Over it: the thumb slides across to the other side to brake.
			braking = true
			thumb_move(&mv, {220, 0}, 4)
		}
		if mv.s != nil && s.ball.move > 0 && s.ball.vel.x > -0.3 {thumb_up(&mv); mv.s = nil}
		if i > 10 && s.ball.grounded && abs(s.ball.pos.y - 5.55) < 0.1 do landed = true
	}
	testing.expectf(t, landed && s.ball.grounded && abs(s.ball.pos.y - 5.55) < 0.1, "on the dark cloud (%v)", s.ball.pos)
}

// [platforms, round 3] A thump between two blocks breaks both (everything
// under you); with real thumbs too (a touch on Squishy, flicked down).
@(test)
thump_breaks_both_under :: proc(t: ^testing.T) {
	s := setup({83, 24.54}) // between the shelf's 2nd and 3rd blocks
	defer free(s)
	s.ball.pos.y, s.ball.grounded = 22, false
	run(s, 0.05)
	game.start_hang(s)
	game.swipe(s, dir_deg(90))
	run(s, 0.6)
	testing.expectf(t, s.stats.broken == 2, "broke %v", s.stats.broken)

	p := phone({83, 24.54})
	defer free(p)
	p.ball.pos, p.ball.vel, p.ball.grounded = {83, 21}, {}, false
	for _ in 0 ..< 3 do thumb_frame(p)
	th := thumb_down(p, 1, ball_pt(p) + {0, 50})
	thumb_stroke(&th, {0, 100}, 2)
	thumb_up(&th)
	for _ in 0 ..< 40 do thumb_frame(p)
	testing.expectf(t, last_kick(p) == .Thump || p.stats.kicks[.Thump] > 0, "a thump (%v)", last_kick(p))
	testing.expectf(t, p.stats.broken == 2, "thumb thump broke %v", p.stats.broken)
}

// [platforms, round 3] Resting on a ledge's corner: center a little past
// the edge, Squishy sits still (no creeping off); further out, he rolls
// off at once.
@(test)
ledge_rest_or_roll :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel = {85.15, 24.54}, {}
	run(s, 0.2)
	x := s.ball.pos.x
	run(s, 2)
	testing.expectf(t, s.ball.grounded && abs(s.ball.pos.x - x) < 0.01, "sat still (%v -> %v)", x, s.ball.pos.x)

	r := setup({20, 29.5})
	defer free(r)
	r.ball.pos, r.ball.vel = {85.32, 24.54}, {}
	run(r, 0.6)
	testing.expectf(t, r.ball.pos.y > 25.5, "rolled off (%v)", r.ball.pos)
}

// [control pass] Rolling fast through the air, a quick NE swipe whose
// thumb lands on Squishy's column (on him, or on the column's widened edge
// at speed) is a plain double jump: no hang, no slow motion, no burst
// (Mark, 2026-12-11: "a beat everywhere"). Resting first (or a tap) still
// starts a hang, and then it's the hang move.
@(test)
phone_air_ne_near_squishy_is_double_jump :: proc(t: ^testing.T) {
	fast :: proc() -> ^game.State {
		s := phone({34, 29.5})
		s.ball.pos, s.ball.vel, s.ball.coyote_t = {30, 16}, {11, -2}, 0
		for _ in 0 ..< 3 do thumb_frame(s)
		return s
	}
	for off in ([?]game.Vec2{{45, 150}, {-35, 150}, {0, 60}, {0, 0}}) {
		for settle in 0 ..= 1 {
			s := fast()
			defer free(s)
			testing.expectf(t, game.in_neutral(s, ball_pt(s) + off), "%v: in the column", off)
			th := thumb_down(s, 1, ball_pt(s) + off)
			testing.expectf(t, s.ball.hang_t == 0, "%v: no hang on touch-down", off)
			thumb_stroke(&th, {70, -70}, settle)
			thumb_up(&th)
			testing.expectf(t, s.stats.kicks[.Double_Jump] == 1 && s.stats.kicks[.Hang_Oblique_Jump] == 0, "%v settle %v: plain double jump (%v)", off, settle, last_kick(s))
			testing.expectf(t, s.ball.burst_t == 0 && s.ball.hang_t == 0, "%v settle %v: no burst, no slow-mo", off, settle)
		}
	}
	// On the edge, resting a moment: the hang starts, then it's a hang move.
	e := fast()
	defer free(e)
	r := thumb_down(e, 1, ball_pt(e) + {45, 150})
	for _ in 0 ..< 8 do thumb_frame(e)
	testing.expect(t, e.ball.hang_t > 0, "edge rest: hang")
	thumb_stroke(&r, {70, -70}, 0)
	thumb_up(&r)
	testing.expectf(t, e.stats.kicks[.Hang_Oblique_Jump] == 1, "edge rest: hang move (%v)", last_kick(e))
	// On the edge, a tap: the hang.
	p := fast()
	defer free(p)
	tp := thumb_down(p, 1, ball_pt(p) + {45, 150})
	thumb_up(&tp)
	for _ in 0 ..< 2 do thumb_frame(p)
	testing.expect(t, p.ball.hang_t > 0, "edge tap: hang")
}

// [land 1] A super jump head-butts through a breakable block over it (and
// keeps rising); a plain full jump just bonks.
@(test)
phone_super_jump_breaks :: proc(t: ^testing.T) {
	s := phone({46, 29.5})
	defer free(s)
	game.add_block(&s.room, .Breakable, {45.5, 25, 1, 1})
	game.refresh_live(&s.room)
	th := thumb_down(s, 1, ball_pt(s))
	for _ in 0 ..< 20 do thumb_frame(s) // charge
	thumb_stroke(&th, {0, -110}, 0)
	thumb_up(&th)
	top := s.ball.pos.y
	for _ in 0 ..< 60 {
		thumb_frame(s)
		top = min(top, s.ball.pos.y)
	}
	testing.expect(t, s.room.blocks[s.room.block_n - 1].gone, "broken")
	testing.expectf(t, top < 24, "on up through it (top %v)", top)
	// A plain jump doesn't.
	s2 := phone({46, 29.5})
	defer free(s2)
	game.add_block(&s2.room, .Breakable, {45.5, 25, 1, 1})
	game.refresh_live(&s2.room)
	game.swipe(s2, dir_deg(270), {len = 1000})
	for _ in 0 ..< 60 do thumb_frame(s2)
	testing.expect(t, !s2.room.blocks[s2.room.block_n - 1].gone, "a plain jump bonks")
}

// A fast skid turn kicks up dust the way Squishy was going, and gets its
// beat of slow motion; a slow turn round doesn't skid at all.
@(test)
skid_turn_dust :: proc(t: ^testing.T) {
	count_dust :: proc(s: ^game.State) -> (n: int, ahead: int) {
		for b in s.remains.bits do if b.life > 0 && b.kind == .Dust {
			n += 1
			if b.vel.x > 0 do ahead += 1
		}
		return
	}
	s := setup({33, 29.5})
	defer free(s)
	run(s, 0.3)
	s.ball.vel = {9, 0}
	s.key_move = -1
	game.tick(s, DT)
	n, ahead := count_dust(s)
	testing.expectf(t, n > 0, "a skid at 9 u/s kicked up %v puffs", n)
	testing.expectf(t, ahead == n, "%v of %v puffs went the way he was going", ahead, n)
	testing.expectf(t, s.impact.slow > 0, "a fast skid gets slow-mo (%v)", s.impact.slow)

	slow := setup({33, 29.5})
	defer free(slow)
	run(slow, 0.3)
	slow.ball.vel = {3, 0}
	slow.key_move = -1
	game.tick(slow, DT)
	n, _ = count_dust(slow)
	testing.expectf(t, n == 0 && slow.impact.slow == 0, "a slow turn: %v puffs, slow-mo %v", n, slow.impact.slow)
}
