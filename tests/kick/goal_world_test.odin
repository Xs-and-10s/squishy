package kick_test

import "core:math/linalg"
import "core:testing"

import game "../../src/game"

// Juice pass 2, goal & world (level.odin, water.odin, pixel.odin).

splash_bits :: proc(s: ^game.State) -> (n: int, avg: game.Vec2) {
	for b in s.remains.bits do if b.life > 0 && b.kind == .Juice {
		n += 1
		avg += b.vel
	}
	if n > 0 do avg /= f32(n)
	return
}

// Through a Lollipop: a trumpet fanfare and a slow-mo moment.
@(test)
goal_fanfare_and_slow_mo :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.start_level_with(s, {game.chunk_index("start"), game.chunk_index("goal")}, {false, false})
	run(s, 0.1)
	ring := game.goal_ring_center(s, 0)
	// Wait for its open moment, then put him through it.
	for game.goal_ring_width(s, 0) >= game.GOAL_EDGE_ON * 0.5 do game.tick(s, DT)
	game.take_sfx(s)
	s.ball.pos, s.ball.vel, s.ball.grounded = ring - {0.3, 0}, {12, 0}, false
	s.level.prev_x = s.ball.pos.x
	fan := false
	for i := 0; i < 10 && s.level.rings == 0; i += 1 {
		game.tick(s, DT)
	}
	for e in game.take_sfx(s) do if e.kind == .Fanfare do fan = true
	testing.expect_value(t, s.level.rings, 1)
	testing.expect(t, fan, "a fanfare")
	testing.expect_value(t, game.impact_scale(s), s.tuning.juice.goal_slow_scale)
}

// Falling into the water: drops thrown up out of it. Leaving it sideways
// (an air pocket's wall of water): thrown out sideways.
@(test)
water_splash_in_and_out :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	w := s.room.waters[0]
	s.ball.pos, s.ball.vel, s.ball.grounded = {w.x + w.w * 0.5, w.y - 0.3}, {0, 12}, false
	for i := 0; i < 20 && !s.ball.in_water; i += 1 do game.tick(s, DT)
	n, avg := splash_bits(s)
	testing.expectf(t, n >= 5, "a splash (%v)", n)
	testing.expectf(t, avg.y < -2, "thrown up out of the water (%v)", avg)
	s.remains = {}
	// Out through its left side, going left.
	s.ball.pos, s.ball.vel = {w.x + 0.15, w.y + w.h * 0.5}, {-10, 0}
	s.ball.in_water = true
	game.water_tick(s, DT) // (still in)
	s.ball.pos = {w.x - 0.05, w.y + w.h * 0.5}
	game.water_tick(s, DT)
	n, avg = splash_bits(s)
	testing.expectf(t, n >= 3, "a splash out (%v)", n)
	testing.expectf(t, avg.x < -1 && abs(avg.x) > abs(avg.y) * 0.5, "thrown out sideways (%v)", avg)
}

// On the phone: roll off the bank into the water with a thumb: a splash,
// and the picture waves while he's under.
@(test)
phone_roll_into_water_splashes :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel = s.room.water_spawn, {}
	for _ in 0 ..< 10 do thumb_frame(s)
	testing.expect_value(t, game.water_wave_amp(s), f32(0))
	w := s.room.waters[0]
	dir: f32 = s.ball.pos.x < w.x ? 1 : -1
	mv := thumb_down(s, 1, ball_pt(s) + {dir * 120, 150})
	hit := false
	for i := 0; i < 240 && !hit; i += 1 {
		thumb_frame(s)
		n, _ := splash_bits(s)
		hit = s.ball.in_water && n > 0
	}
	thumb_up(&mv)
	testing.expect(t, hit, "rolled in, with a splash")
	for _ in 0 ..< 10 do thumb_frame(s)
	if s.ball.in_water do testing.expect(t, game.water_wave_amp(s) > 0, "waves under the water")
}

// A vortex (pull 6) traps you: resting in it, it draws you to its eye and
// holds you there. A thumb Shock inside blows you out for a moment.
@(test)
phone_vortex_traps_then_shock_blows_out :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	lake_with(s, "vortex garden")
	vi := -1
	for f, i in s.room.flows[:s.room.flow_n] do if f.kind == .Vortex && vi < 0 do vi = i
	if !testing.expect(t, vi >= 0, "a vortex") do return
	f := s.room.flows[vi]
	c := game.Vec2{f.area.x + f.area.w * 0.5, f.area.y + f.area.h * 0.5}
	s.ball.pos, s.ball.vel, s.ball.grounded = c + {f.area.w * 0.3, 0}, {}, false
	for _ in 0 ..< 120 do thumb_frame(s)
	d := linalg.length(s.ball.pos - c)
	testing.expectf(t, d < f.core * 1.5, "drawn to the eye (%v u off)", d)
	for _ in 0 ..< 3 do thumb_frame(s)
	col := thumb_down(s, 1, ball_pt(s))
	thumb_up(&col)
	testing.expect_value(t, s.stats.kicks[.Shock], 1)
	testing.expect(t, s.room.flows[vi].blow > 0, "it blows out")
	for _ in 0 ..< 50 do thumb_frame(s)
	d2 := linalg.length(s.ball.pos - c)
	testing.expectf(t, d2 > d + 1.5, "pushed out (%v -> %v)", d, d2)
}

// A goal level: the start and the goal; the goal chunk's left edge (the
// checkered strip's start) and the takeoff mark.
goal_level :: proc(s: ^game.State) -> (strip, mark: f32) {
	game.start_level_with(s, {game.chunk_index("start"), game.chunk_index("goal")}, {false, false})
	run(s, 0.1)
	return 14, 14 + game.GOAL_TAKEOFF
}

// Runs at speed v along the runway from x (held there like a thumb on the
// fence) and jumps a full jump on the mark (jump = false: rolls on through).
runway :: proc(s: ^game.State, x, mark, v: f32, jump: bool, phase: f64) {
	s.world_time += phase
	s.ball.pos, s.ball.vel = {x, -0.45}, {v, 0}
	s.level.prev_x = x
	jumped := false
	for _ in 0 ..< 1200 { // (10 s)
		if s.level.done && s.level.rings == 3 do break
		if !jumped && s.ball.grounded do s.ball.vel.x = v
		if jump && !jumped && s.ball.pos.x >= mark - 0.05 {
			s.key_move = 1
			game.swipe(s, {0, -1}, {len = 1000})
			jumped = true
		}
		game.tick(s, DT)
	}
	s.key_move = 0
}

// [goal] Rolling through, at any speed and any moment, ring 3 (on the
// ground) turns edge-on for you: the run finishes.
@(test)
goal_roller_always_finishes :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	for v in ([]f32{5, 9, 13.5}) do for ph in ([]f64{0, 0.4, 0.9, 1.5}) {
		strip, mark := goal_level(s)
		runway(s, strip, mark, v, false, ph)
		testing.expectf(t, s.level.done && s.level.passed[2], "rolling at %v u/s (phase %v): through ring 3", v, ph)
	}
}

// [goal] The race start: from the strip at critical speed, jumping on the
// mark goes through all three, whatever the rings' phase when you came.
@(test)
goal_triple_from_the_runway :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	for ph in ([]f64{0, 0.3, 0.7, 1.1, 1.6}) {
		strip, mark := goal_level(s)
		runway(s, strip, mark, 13.5, true, ph)
		testing.expectf(t, s.level.rings == 3, "phase %v: a triple (%v)", ph, s.level.rings)
	}
}

// [goal] The takeoff cue: at critical speed it lights, ticks three times
// and springs on the mark; too slow, it stays grey and silent.
@(test)
goal_cue_counts_down :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	strip, mark := goal_level(s)
	s.ball.pos, s.ball.vel = {strip, -0.45}, {13.3, 0}
	lit := false
	for s.ball.pos.x < mark + 0.5 {
		s.ball.vel.x = 13.3
		game.tick(s, DT)
		if s.level.cue_lit do lit = true
	}
	testing.expect(t, lit && s.level.cue_ticks == 3, "lit, three ticks (the last on the mark)")
	strip, mark = goal_level(s)
	s.ball.pos, s.ball.vel = {strip, -0.45}, {8, 0}
	lit = false
	for s.ball.pos.x < mark + 0.5 {
		s.ball.vel.x = 8
		game.tick(s, DT)
		if s.level.cue_lit do lit = true
	}
	testing.expect(t, !lit && s.level.cue_ticks == 0, "too slow: grey, no ticks")
}

// [goal] Practice Lollipops: one at each zone's end in the main run (the
// Meadow's on the ground, the Cliffs' up a jump, the Lake's over the
// fountain's bank). Through one edge-on: passed, but the run goes on;
// into its face: bounced back.
@(test)
goal_practice_lollipops :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.start_level(s, game.MAIN_RUN)
	lv := &s.level
	testing.expectf(t, lv.practice_n == 3, "three practice Lollipops (%v)", lv.practice_n)
	p := lv.practice[0]
	testing.expect(t, abs(p.foot.y - p.center.y - game.GOAL_RING) < 0.01, "the first sits on the ground")
	testing.expect(t, p.foot.y - lv.practice[1].center.y > 3, "the second is up a jump")
	// Through it edge-on.
	for game.practice_width(s, 0) >= game.GOAL_EDGE_ON * 0.5 do s.world_time += 0.01
	s.ball.pos, s.ball.vel = {p.center.x - 0.3, p.foot.y - 0.45}, {8, 0}
	lv.prev_x = s.ball.pos.x
	run(s, 0.05)
	testing.expect(t, lv.practice[0].passed && !lv.done, "passed; the run goes on")
	// Face-on: a bounce.
	game.start_level(s, game.MAIN_RUN)
	for game.practice_width(s, 0) < 0.9 do s.world_time += 0.01
	s.ball.pos, s.ball.vel = {p.center.x - 0.3, p.foot.y - 0.45}, {8, 0}
	lv.prev_x = s.ball.pos.x
	run(s, 0.05)
	testing.expect(t, !lv.practice[0].passed && s.ball.vel.x < 0, "face-on: bounced back")
}
