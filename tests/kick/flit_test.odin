package kick_test

import "core:testing"
import game "../../src/game"

// The Flit hovers in its spot (no falling), a stomp on it pops it like a
// Smoothie and pops you up, and rolling into it from the side hurts.
@(test)
flit_hovers_pops_and_hurts :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "smoothie drop")
	fi := -1
	for e, i in s.enemies do if e.alive && e.flit do fi = i
	testing.expect(t, fi >= 0, "the smoothie drop has a Flit")
	if fi < 0 do return
	home := s.enemies[fi].pos
	// Park Squishy out of the way on the ledge.
	s.ball.pos, s.ball.vel = {x0 + 3, y0 - 0.45}, {}
	run(s, 2)
	testing.expectf(t, abs(s.enemies[fi].pos.y - home.y) < 0.3, "it hovers (%v from home)", s.enemies[fi].pos - home)

	// Falling onto it: a stomp. It pops; you pop up.
	s.ball.pos, s.ball.vel = home + {0, -2}, {0, 6}
	s.ball.grounded = false
	popped := false
	for _ in 0 ..< 30 {
		game.tick(s, DT)
		if !s.enemies[fi].alive && s.ball.vel.y < -5 do popped = true
	}
	testing.expect(t, popped, "a stomp pops it and pops you up")
	testing.expect(t, s.life.wounds == 0, "a stomp doesn't hurt")

	// Back again (Squishy parked on the ledge); floating into its side at a
	// crawl hurts.
	for tt := f32(0); tt < s.tuning.enemy.respawn + 0.8; tt += DT {
		s.ball.pos, s.ball.vel = {x0 + 3, y0 - 0.45}, {}
		game.tick(s, DT)
	}
	testing.expect(t, s.enemies[fi].alive, "it comes back")
	s.ball.pos, s.ball.vel = s.enemies[fi].pos + {-0.95, 0}, {3, 0}
	s.ball.grounded = false
	for _ in 0 ..< 30 do game.tick(s, DT)
	testing.expect(t, s.life.wounds == 1, "touching its side hurts")
}
