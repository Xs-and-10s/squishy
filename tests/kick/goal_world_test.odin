package kick_test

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
