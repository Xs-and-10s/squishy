package kick_test

import "core:math/linalg"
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

// The yellow Flit (Mark, 2026-12-19) on the storm deck: it flies its W-E
// path; a stomp, a kick and a double jump bounce off it unhurt (and don't
// hurt you); a Hang Tap dash pops it.
@(test)
yellow_flit_only_specials :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := storm_with(s, "storm deck")
	yi := -1
	for e, i in s.enemies do if e.alive && e.flit && e.tier == .Yellow do yi = i
	testing.expect(t, yi >= 0, "the storm deck has a yellow Flit")
	if yi < 0 do return
	park := game.Vec2{x0 + 2, y0 - 0.45}
	// It flies W-E and back.
	lo, hi := f32(1e9), f32(-1e9)
	for _ in 0 ..< 240 {
		s.ball.pos, s.ball.vel = park, {}
		game.tick(s, DT)
		lo, hi = min(lo, s.enemies[yi].pos.x - x0), max(hi, s.enemies[yi].pos.x - x0)
	}
	testing.expectf(t, lo < 19 && hi > 22, "it flies its path (x %v to %v)", lo, hi)

	// A stomp: bounced off, it's still there, no wound.
	e := &s.enemies[yi]
	s.ball.pos, s.ball.vel, s.ball.grounded = e.pos + {0, -1.2}, {0, 6}, false
	bounced := false
	for _ in 0 ..< 20 {
		game.tick(s, DT)
		if s.ball.vel.y < -5 do bounced = true
	}
	testing.expect(t, bounced && e.alive && s.life.wounds == 0, "a stomp bounces off it")

	// A down kick (S swipe) from just over it: bounced off.
	run(s, 0.5)
	s.ball.pos, s.ball.vel, s.ball.grounded = e.pos + {0, -1.0}, {0, 0}, false
	game.handle_gesture(s, {kind = .Swipe, dir = {0, 1}, len = 60})
	for _ in 0 ..< 10 do game.tick(s, DT)
	testing.expect(t, e.alive && s.life.wounds == 0, "an S kick doesn't pop it")

	// A double jump rising into it: bounced back down.
	run(s, 0.5)
	s.ball.pos, s.ball.grounded = e.pos + {0, 1.1}, false
	s.ball.used_double, s.ball.double_attack = true, true
	s.ball.vel = {0, -9}
	for _ in 0 ..< 6 do game.tick(s, DT)
	testing.expectf(t, e.alive && s.life.wounds == 0 && s.ball.vel.y > 0, "a double jump bounces off it (vel %v)", s.ball.vel)

	// A Hang Tap dash W into it (from over the last cloud): popped.
	run(s, 0.6)
	s.ball.pos, s.ball.vel, s.ball.grounded = e.pos + {3, 0}, {}, false
	s.ball.form, s.ball.used_hang = .Ball, false
	testing.expect(t, game.start_hang(s), "a Hang Tap")
	for _ in 0 ..< 6 do game.tick(s, DT)
	s.ball.pos.y = e.pos.y // (it bobs: on its line)
	game.swipe(s, {-1, 0})
	for _ in 0 ..< 30 do game.tick(s, DT)
	testing.expect(t, !e.alive && s.life.wounds == 0, "a Hang Tap dash pops it")
}

// The canyon's yellow Flit rises and sinks N-S across the dash's line, and
// no Flit ever overlaps another enemy (the storm deck's flies by its
// Smoothie).
@(test)
flit_paths_and_room :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "low roof canyon")
	yi := -1
	for e, i in s.enemies do if e.alive && e.flit && e.tier == .Yellow do yi = i
	testing.expect(t, yi >= 0, "the canyon has a yellow Flit")
	if yi < 0 do return
	top, low := f32(1e9), f32(-1e9)
	for _ in 0 ..< 300 {
		s.ball.pos, s.ball.vel = {x0 + 2, y0 - 0.45}, {}
		game.tick(s, DT)
		top, low = min(top, s.enemies[yi].pos.y - y0), max(low, s.enemies[yi].pos.y - y0)
	}
	testing.expectf(t, top < -1.2 && top > -1.9 && low > 4.5, "it flies from under the roof's spikes down into the canyon (%v to %v)", top, low)

	x0, y0 = storm_with(s, "storm deck")
	closest := f32(1e9)
	for _ in 0 ..< 600 {
		s.ball.pos, s.ball.vel = {x0 + 2, y0 - 0.45}, {}
		game.tick(s, DT)
		for a in s.enemies do for b in s.enemies {
			if !a.alive || !b.alive || !a.flit || a.pos == b.pos do continue
			closest = min(closest, linalg.length(a.pos - b.pos) - game.enemy_radius(s, a) - game.enemy_radius(s, b))
		}
	}
	testing.expectf(t, closest >= 0, "no Flit overlaps another enemy (closest gap %v)", closest)
}

// The red Flits (Mark, 2026-12-19) up the storm lift's shaft: asleep while
// you're on the floor before it; as the lift sets off they wake together and
// dive at you, keeping apart; standing still on it gets you hurt, and
// kicking them pops them (and they stay popped a while).
@(test)
red_flits_swarm_the_lift :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	for fight in ([]bool{false, true}) {
		x0, y0 := storm_with(s, "storm lift")
		s.ball.pos, s.ball.vel = {x0 + 4, y0 - 0.45}, {}
		run(s, 1)
		reds := 0
		for e in s.enemies do if e.alive && e.flit && e.tier == .Red && e.pos.x < x0 + 22 {
			reds += 1
			testing.expect(t, !e.awake, "asleep while you're on the floor before the lift")
		}
		testing.expect(t, reds == 3, "a swarm of three")
		s.ball.pos, s.ball.vel, s.ball.grounded = {x0 + 10.5, y0 - 1}, {}, false
		cool: f32
		apart := f32(1e9)
		hurt := false
		for _ in 0 ..< 960 { // (8 s)
			cool = max(cool - DT, 0)
			if fight && cool == 0 && fend_off(s) do cool = 0.25
			game.tick(s, DT)
			if s.life.wounds > 0 || s.life.dying do hurt = true
			for a in s.enemies do for b in s.enemies {
				if !a.alive || !b.alive || a.tier != .Red || b.tier != .Red || a.pos == b.pos do continue
				apart = min(apart, linalg.length(a.pos - b.pos))
			}
		}
		testing.expectf(t, apart > 2 * s.tuning.enemy.flit_radius, "they never overlap (closest %v)", apart)
		if !fight {
			testing.expect(t, hurt, "riding still, they get you")
		} else {
			left := 0
			for e in s.enemies do if e.alive && e.flit && e.tier == .Red && e.pos.x < x0 + 22 do left += 1
			testing.expectf(t, left == 0 && !hurt, "kicks pop all three (%v left, hurt %v)", left, hurt)
		}
	}
}
