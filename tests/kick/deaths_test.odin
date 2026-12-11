package kick_test

import "core:math/linalg"
import "core:testing"

import game "../../src/game"

// Juice pass 2, enemy deaths (deaths.odin).

live_bits :: proc(s: ^game.State, kind: game.Bit_Kind) -> int {
	n := 0
	for b in s.remains.bits do if b.life > 0 && b.kind == kind do n += 1
	return n
}

live_corpses :: proc(s: ^game.State) -> int {
	n := 0
	for c in s.remains.corpses do if c.on do n += 1
	return n
}

// A hit that doesn't defeat throws bits; a defeat pops the fruit: juice
// drops and a skin that falls, lands and flattens.
@(test)
deaths_hit_bits_and_fruit_pop :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.tuning.enemy.hp_plain = 2
	e := juice_enemy(s, {46, 29.45})
	e.hp = 2
	game.hit_enemy(s, 0, {1, 0})
	testing.expect_value(t, live_bits(s, .Spark), int(s.tuning.juice.bits))
	testing.expect_value(t, live_corpses(s), 0)
	game.hit_enemy(s, 0, {1, 0})
	testing.expect(t, !e.alive, "defeated")
	testing.expect_value(t, live_bits(s, .Juice), int(s.tuning.juice.pop_bits))
	testing.expect_value(t, live_corpses(s), 1)
	run(s, 1)
	c := s.remains.corpses[0]
	testing.expectf(t, c.ground && c.flat == 1, "landed, flat (%v)", c)
	testing.expectf(t, abs(c.pos.y - 29.6) < 0.5, "on the floor (%v)", c.pos)
	testing.expect_value(t, live_bits(s, .Juice), 0)
}

// Corpses outlast the enemy's respawn, not Squishy's; at most 8.
@(test)
deaths_corpses_outlast_the_respawn :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	e := juice_enemy(s, {46, 29.45})
	game.hit_enemy(s, 0, {1, 0})
	run(s, s.tuning.enemy.respawn + 0.5)
	testing.expect(t, e.alive, "it's back")
	testing.expect_value(t, live_corpses(s), 1)
	for _ in 0 ..< 12 {
		e.alive, e.hp = true, 1
		game.hit_enemy(s, 0, {1, 0})
	}
	testing.expect_value(t, live_corpses(s), game.CORPSE_N)
	game.respawn(s)
	testing.expect_value(t, live_corpses(s), 0)
}

// JUI off: no bits, no corpses.
@(test)
deaths_juice_off :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.tuning.juice.on = false
	juice_enemy(s, {46, 29.45})
	game.hit_enemy(s, 0, {1, 0})
	run(s, 0.1)
	testing.expect(t, s.remains == {}, "nothing")
}

// On the phone: roll up to a Smoothie and kick it (a thumb swipe at it):
// it pops, and its skin lies flat on the floor.
@(test)
phone_kick_leaves_a_skin :: proc(t: ^testing.T) {
	s := phone({44, 29.5})
	defer free(s)
	juice_enemy(s, {45.4, 29.45})
	sw := thumb_down(s, 1, ball_pt(s) + {0, 140})
	thumb_move(&sw, {90, 0}, 4)
	thumb_up(&sw)
	testing.expectf(t, s.stats.defeated == 1, "kicked it (log %v)", s.log[0].kind)
	for _ in 0 ..< 90 do thumb_frame(s)
	testing.expect_value(t, live_corpses(s), 1)
	c := s.remains.corpses[0]
	testing.expectf(t, c.ground && c.flat == 1, "flat on the floor (%v)", c)
}

// Nibbly breathes bubbles every juice.bubbles s; they wiggle side to side
// as they rise, and pop out of the water.
@(test)
deaths_nibbly_bubbles :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := lake_with(s, "rock gate")
	f := fish_near(s, {x0 + 25, y0 + 20})
	if !testing.expect(t, f != nil, "a Nibbly") do return
	s.ball.pos = {x0, y0 - 6} // (out of its water: it idles)
	s.remains = {}
	run(s, s.tuning.juice.bubbles + 0.1)
	if !testing.expect(t, live_bits(s, .Bubble) > 0, "bubbles") do return
	i := -1
	for b, k in s.remains.bits do if b.life > 0 && b.kind == .Bubble do i = k
	y := s.remains.bits[i].pos.y
	xs: [2]f32 = {1e9, -1e9}
	for _ in 0 ..< 60 {
		game.tick(s, DT)
		b := s.remains.bits[i]
		if b.life <= 0 do break
		xs = {min(xs[0], b.pos.x), max(xs[1], b.pos.x)}
	}
	testing.expectf(t, s.remains.bits[i].pos.y < y - 0.3 || s.remains.bits[i].life == 0, "rising (%v -> %v)", y, s.remains.bits[i].pos.y)
	testing.expectf(t, xs[1] - xs[0] > 0.05, "wiggling (%v)", xs)
	run(s, 6)
	for b in s.remains.bits do if b.life > 0 && b.kind == .Bubble {
		_, wet := game.water_at(s, b.pos)
		testing.expect(t, wet, "only in the water")
	}
}

// Frozen, Nibbly rolls belly-up and floats up; thawed, it rolls back.
@(test)
deaths_frozen_nibbly_floats_belly_up :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := lake_with(s, "rock gate")
	f := fish_near(s, {x0 + 25, y0 + 20})
	if !testing.expect(t, f != nil, "a Nibbly") do return
	s.ball.pos = {x0, y0 - 6}
	run(s, 0.5)
	f.stun = s.tuning.enemy.fish_stun
	testing.expect(t, game.fish_zapping(s, f^), "electrocuted first")
	y := f.pos.y
	run(s, s.tuning.juice.zap * 0.8)
	testing.expectf(t, f.roll == 0 && abs(f.pos.y - y) < 0.1, "still upright, not floating, while zapped (%v)", f.roll)
	run(s, 1)
	testing.expect(t, !game.fish_zapping(s, f^), "the zap's over")
	testing.expect_value(t, f.roll, f32(1))
	testing.expectf(t, f.pos.y < y - 0.4, "floats up (%v -> %v)", y, f.pos.y)
	run(s, s.tuning.enemy.fish_stun)
	testing.expect_value(t, f.roll, f32(0))
	_ = linalg.length(f.vel)
}
