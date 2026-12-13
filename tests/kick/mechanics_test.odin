package kick_test

import "core:testing"

import game "../../src/game"

// Juice pass 2, PR 5: mechanics (Mark's adds).

// Flying sideways into a wall fast: Squishy sticks a split second (no
// bounce), then a wall kick leaps off it. Slow, he doesn't stick.
@(test)
wall_splat_sticks_then_kicks_off :: proc(t: ^testing.T) {
	s := wall_setup()
	defer free(s)
	s.ball.pos, s.ball.vel = {4, 18}, {-14, 0}
	for i := 0; i < 30 && s.ball.wall_splat_t == 0; i += 1 do game.tick(s, DT)
	testing.expect(t, s.ball.wall_splat_t > 0, "stuck")
	y := s.ball.pos.y
	run(s, 0.08)
	testing.expectf(t, s.ball.vel.x <= 0.6 && abs(s.ball.vel.y) < 0.1, "no bounce, no fall (%v)", s.ball.vel)
	testing.expectf(t, abs(s.ball.pos.y - y) < 0.05, "held (%v → %v)", y, s.ball.pos.y)
	game.swipe(s, dir_deg(130)) // SW, into the wall: the opposite-wall leap
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Oppo_Wall_Jump)
	game.tick(s, DT)
	testing.expectf(t, s.ball.vel.x > 5 && s.ball.wall_splat_t == 0, "leapt off (%v)", s.ball.vel)

	slow := wall_setup()
	defer free(slow)
	slow.ball.pos, slow.ball.vel = {4, 18}, {-5, 0}
	run(slow, 0.4)
	testing.expect_value(t, slow.ball.wall_splat_t, f32(0))
}

// A duck slide under a plain enemy pops it up (not finished off, even at
// 1 HP); a jump into it from below (a head-butt) then finishes it.
@(test)
slide_pops_then_head_butt :: proc(t: ^testing.T) {
	s := setup({14, 29.5})
	defer free(s)
	e := &s.enemies[0]
	e.pos = s.ball.pos + {3, -0.1}
	e.home, e.vel, e.x0, e.x1 = e.pos, {}, e.pos.x - 0.1, e.pos.x + 0.1
	run(s, 0.1)
	s.ball.vel = {8, 0}
	game.spin(s, 0)
	testing.expect_value(t, s.ball.form, game.Form.Duck)
	for i := 0; i < 60 && !e.popped; i += 1 do game.tick(s, DT)
	testing.expect(t, e.popped && e.alive, "popped up, still alive")
	testing.expect(t, e.vel.y < -5, "up into the air")
	testing.expect_value(t, s.life.wounds, 0)
	game.handle_gesture(s, {kind = .Tap}) // stand
	game.swipe(s, dir_deg(270)) // N: jump up into it
	for i := 0; i < 90 && e.alive; i += 1 do game.tick(s, DT)
	testing.expect(t, !e.alive, "head-butted")
}

// On the phone: an S swipe underwater dives faster than sinking (Mark:
// it sank no faster than letting go).
@(test)
phone_s_dive_beats_sinking :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.grounded = {-30, 16}, {}, false
	for _ in 0 ..< 60 do thumb_frame(s)
	sink := s.ball.vel.y
	testing.expectf(t, sink > 2 && sink <= s.tuning.water.sink_max + 0.01, "sinking (%v)", sink)
	y0 := s.ball.pos.y
	th := thumb_down(s, 1, ball_pt(s) + {80, -120})
	thumb_stroke(&th, {0, 90}, 2)
	thumb_up(&th)
	testing.expect_value(t, s.stats.kicks[.Stroke], 1)
	testing.expectf(t, s.ball.vel.y > sink * 1.8, "diving (%v vs %v)", s.ball.vel.y, sink)
	for _ in 0 ..< 18 do thumb_frame(s)
	testing.expectf(t, s.ball.pos.y - y0 > sink * 0.4 * 1.5, "went further than sinking (%v)", s.ball.pos.y - y0)
}

// The level clock counts down from logic.time_limit; the last hurry_at s
// it hurries; at 0 the run starts over from the level's start.
@(test)
level_clock_counts_down_and_times_out :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.begin_run(s, 93746)
	lim := s.tuning.logic.time_limit
	testing.expect(t, lim == 900, "15:00 (Mark, 2026-12-13: 10:00 ran out around zone 4)")
	thumb_frame(s)
	testing.expect(t, game.shown_clock(s) > lim - 1, "counts down from 15:00")
	testing.expect(t, !game.hurrying(s), "no hurry yet")
	s.level.time = lim - 30
	testing.expect(t, game.hurrying(s), "hurry-up under 1:00")
	thumb_frame(s)
	testing.expect_value(t, s.bed.tempo, s.tuning.logic.hurry_tempo)
	start := s.ball.pos
	s.ball.pos.x += 20
	s.level.time = lim - 0.01
	for _ in 0 ..< 3 do thumb_frame(s)
	testing.expectf(t, s.level.time < 1 && !s.level.time_up, "a fresh run (%v)", s.level.time)
	testing.expect(t, s.run.time_up_at > 0, "TIME UP shown")
	testing.expectf(t, abs(s.ball.pos.x - start.x) < 2, "back at the start (%v vs %v)", s.ball.pos, start)
	testing.expect_value(t, s.run.mode, game.Mode.Play)
}
