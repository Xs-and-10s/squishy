// Kicks, the disc and the duck, on the real test room with default tuning.
package kick_test

import "core:math"
import "core:testing"

import game "../../src/game"

DT :: f32(1.0 / 120.0)

setup :: proc(pos: game.Vec2) -> ^game.State {
	s := new(game.State)
	game.init(s, game.DEFAULT_TUNING)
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
	defer free(s)
	testing.expect(t, s.ball.grounded, "starts on the floor")
	game.swipe(s, dir_deg(90))
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Ground)
	testing.expect(t, s.ball.vel.y < -10, "going up")
}

@(test)
diagonal_ground_kick_pushes_away :: proc(t: ^testing.T) {
	s := setup({14, 29.5})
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
	testing.expect(t, s.ball.vel.y < -10, "going up")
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
	run(s, 5)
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

// Full jump (finger held) clears a 3 u step; a quick flick doesn't.
@(test)
jump_height_follows_the_swipe :: proc(t: ^testing.T) {
	peak :: proc(hold: bool) -> f32 {
		s := setup({20, 29.5})
		defer free(s)
		if hold do s.recognizer.fingers[0] = {active = true, id = 7}
		game.swipe(s, dir_deg(90), hold ? 7 : 0)
		y0, top := f32(29.55), f32(29.55)
		for _ in 0 ..< 240 {
			game.tick(s, DT)
			top = min(top, s.ball.pos.y)
		}
		return y0 - top
	}
	hop, full := peak(false), peak(true)
	testing.expectf(t, hop < 2.5, "hop %v", hop)
	testing.expectf(t, full > 3.3 && full < 4.5, "full %v", full)
}

@(test)
critical_speed_jumps_higher :: proc(t: ^testing.T) {
	s := setup({33, 29.5})
	defer free(s)
	s.key_move = 1
	for i := 0; i < 400 && !game.is_critical(s); i += 1 do game.tick(s, DT)
	testing.expectf(t, game.is_critical(s), "reached critical speed (at %v, %v u/s)", s.ball.pos.x, s.ball.vel.x)
	game.swipe(s, dir_deg(90))
	testing.expect(t, s.ball.vel.y < -s.tuning.kick.ground_speed * 1.1, "higher jump")
}

@(test)
double_jump_and_air_dash_once_each :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos = {33, 20}
	s.ball.vel = {}
	run(s, 0.05)
	game.swipe(s, dir_deg(270))
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Double_Jump)
	run(s, 0.15)
	game.swipe(s, dir_deg(0))
	run(s, 0.05)
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Air_Dash)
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
	game.swipe(s, dir_deg(90))
	testing.expect(t, s.ball.pending_t > 0, "waiting for a target")
	run(s, 0.12)
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Ground)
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
	s.ball.pos = {40, 20}
	s.ball.vel = {}
	run(s, 0.02)
	game.spin(s, 16) // snaps to 15
	testing.expect_value(t, s.ball.form, game.Form.Disc)
	testing.expect_value(t, s.ball.tilt, 15)
	run(s, 0.5)
	testing.expect(t, s.ball.vel.x > 1, "a 15° down-right disc glides right")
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
	testing.expect_value(t, loaded.view_short, d.view_short)
}
