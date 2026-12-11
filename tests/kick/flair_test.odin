package kick_test

import "core:math/linalg"
import "core:testing"

import game "../../src/game"

// Juice pass 2, kicks and speed (flair.odin).

chain_links :: proc(s: ^game.State) -> (links: [8]int, n: int) {
	for e in game.take_sfx(s) do if e.kind == .Chain && n < 8 {
		links[n] = game.chain_link(e.scale)
		n += 1
	}
	return
}

// On the phone: Squishy beside a Smoothie, a thumb swipe at it. The goo
// foot reaches past its edge into it, and a little star flashes there.
@(test)
phone_kick_foot_reaches_into_the_enemy :: proc(t: ^testing.T) {
	s := phone({44, 29.5})
	defer free(s)
	juice_enemy(s, {45.4, 29.45})
	sw := thumb_down(s, 1, ball_pt(s) + {0, 140})
	thumb_move(&sw, {90, 0}, 4)
	thumb_up(&sw)
	testing.expectf(t, s.stats.kicks[.Enemy] == 1, "kicked it (log %v)", s.log[0].kind)
	r := game.ball_radius(s)
	edge := (s.enemies[0].pos.x - s.ball.pos.x - s.tuning.enemy.radius) / r
	testing.expectf(t, s.look.foot_into > edge + 0.3, "the foot reaches past its near edge, into it (%v radii, edge at %v)", s.look.foot_into, edge)
	testing.expectf(t, s.look.foot_into > s.tuning.look.kick_foot_reach, "farther than a plain kick (%v)", s.look.foot_into)
	testing.expectf(t, linalg.dot(s.look.foot_dir, game.Vec2{1, 0}) > 0.9, "toward it (%v)", s.look.foot_dir)
	testing.expect(t, s.flair.star_left > 0, "a star")
}

// A jump (a kick at the ground) keeps the plain foot and no star.
@(test)
flair_jump_is_plain :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.swipe(s, dir_deg(270))
	testing.expectf(t, last_kick(s) == .Ground || last_kick(s) == .Jump_Fallback, "a jump (%v)", last_kick(s))
	testing.expect_value(t, s.look.foot_into, f32(0))
	testing.expect_value(t, s.flair.star_left, f32(0))
}

// Air attacks in one airtime rise up the scale; landing starts over; a
// ground hit doesn't count.
@(test)
flair_chain_tones_rise :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	e := juice_enemy(s, {46, 29.45})
	game.take_sfx(s)
	game.hit_enemy(s, 0, {1, 0})
	l, n := chain_links(s)
	testing.expect_value(t, n, 0) // (on the ground)
	s.ball.grounded = false
	for _ in 0 ..< 4 {
		e.alive, e.hp = true, 2
		game.hit_enemy(s, 0, {1, 0})
	}
	l, n = chain_links(s)
	testing.expect_value(t, n, 4)
	for i in 0 ..< n do testing.expect_value(t, l[i], i + 1)
	for i in 1 ..< 9 do testing.expectf(t, game.chain_hz(i + 1) > game.chain_hz(i), "rises at %v", i)
	s.ball.pos, s.ball.vel = {20, 29.5}, {}
	run(s, 0.3)
	testing.expect(t, s.ball.grounded, "landed")
	testing.expect_value(t, s.flair.chain, 0)
}

// On the phone: a stomp, then an air kick at a second Smoothie in the same
// airtime: two rising tones.
@(test)
phone_stomp_then_air_kick_chain :: proc(t: ^testing.T) {
	s := phone({40, 29.5})
	defer free(s)
	juice_enemy(s, {46, 29.45})
	s.enemies[1].pos, s.enemies[1].home, s.enemies[1].x0, s.enemies[1].x1, s.enemies[1].vel = {47.3, 27.3}, {47.3, 27.3}, 47.3, 47.3, {}
	s.ball.pos, s.ball.vel, s.ball.grounded = {46, 28.3}, {0, 5}, false
	game.take_sfx(s)
	for i := 0; i < 30 && s.stats.defeated == 0; i += 1 do thumb_frame(s)
	testing.expect(t, s.stats.defeated == 1, "stomped")
	// (keep the second one hovering where it is)
	for _ in 0 ..< 6 {
		s.enemies[1].pos, s.enemies[1].vel = {47.3, s.ball.pos.y}, {}
		thumb_frame(s)
	}
	s.enemies[1].pos, s.enemies[1].vel = s.ball.pos + {1.3, 0}, {}
	sw := thumb_down(s, 1, ball_pt(s) + {0, 140})
	thumb_move(&sw, {90, 0}, 4)
	thumb_up(&sw)
	l, n := chain_links(s)
	testing.expectf(t, n == 2 && l[0] == 1 && l[1] == 2, "two rising tones (%v %v; log %v)", n, l, s.log[0].kind)
}

// Past trail_speed Squishy leaves after-images; slower, none.
@(test)
flair_speed_trail :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	run(s, 0.3)
	testing.expect(t, s.flair.trail[0] == {}, "none at rest")
	s.ball.pos, s.ball.vel, s.ball.grounded = {20, 20}, {16, 0}, false
	s.ball.dash_t = 0.2
	for _ in 0 ..< 6 {
		s.ball.vel = {16, 0}
		game.tick(s, DT)
	}
	testing.expect(t, s.flair.trail[0] != {}, "after-images")
}
