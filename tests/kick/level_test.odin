package kick_test

import "core:testing"
import "core:math/linalg"
import game "../../src/game"

// Is there ground with its top at y, under x (within a rect, not at its
// very edge)?
ground_at :: proc(s: ^game.State, x, y: f32) -> bool {
	r := &s.room
	for q in r.live[:r.live_n] {
		if abs(q.y - y) < 0.01 && x > q.x + 0.05 && x < q.x + q.w - 0.05 do return true
	}
	for q in r.semis[:r.semi_n] {
		if abs(q.y - y) < 0.01 && x > q.x && x < q.x + q.w do return true
	}
	return false
}

inside_solid :: proc(s: ^game.State, p: game.Vec2) -> bool {
	for q in s.room.live[:s.room.live_n] do if game.in_rect(q, p) do return true
	return false
}

// [level] The same seed always builds the same level; different seeds
// build different ones.
@(test)
level_seed_is_repeatable :: proc(t: ^testing.T) {
	a, na := game.level_plan(1234)
	b, nb := game.level_plan(1234)
	testing.expect(t, na == nb && a == b, "same seed, same plan")
	differ := 0
	for seed in u32(1) ..< 40 {
		c, nc := game.level_plan(seed)
		if nc != na || c != a do differ += 1
	}
	testing.expectf(t, differ >= 35, "other seeds differ (%v of 39)", differ)
}

// [level] Hundreds of seeds, each built for real: start, checkpoint and
// goal where they belong; every seam has ground on both sides at the same
// height; the floor stays in its span; nothing spawns inside a wall;
// every chunk's steps and gaps are within the jump and the run; and the
// room's arrays never overflow.
@(test)
level_many_seeds_check :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	tn := s.tuning
	climb_max := 0.85 * game.feel_measure(tn, .Jump_Height)
	// A running jump: roll top speed for the time up and down again (a
	// margin taken off).
	gap_max := 0.6 * game.feel_measure(tn, .Run_Speed) * 2 * game.feel_measure(tn, .Jump_Time)
	for c in game.CHUNKS {
		testing.expectf(t, c.climb <= climb_max, "%v: a %v u step (the jump makes %v)", c.name, c.climb, climb_max)
		testing.expectf(t, c.gap <= gap_max, "%v: a %v u gap (the run makes %v)", c.name, c.gap, gap_max)
	}
	for seed in u32(1) ..= 300 {
		game.start_level(s, seed)
		lv := &s.level
		r := &s.room
		if !testing.expectf(t, lv.n >= 9, "seed %v: %v chunks", seed, lv.n) do return
		first, last := game.CHUNKS[lv.placed[0].chunk], game.CHUNKS[lv.placed[lv.n - 1].chunk]
		testing.expectf(t, first.kind == .Start && last.kind == .Goal, "seed %v: start to goal", seed)
		testing.expectf(t, r.checkpoint_n == len(game.LEVEL_ZONES) - 1, "seed %v: a checkpoint between zones (%v)", seed, r.checkpoint_n)
		testing.expect(t, r.solid_n < game.MAX_SOLIDS && r.spike_n < game.MAX_SPIKES && r.semi_n < game.MAX_SEMIS, "room arrays")
		testing.expect(t, r.water_n < game.MAX_WATERS && r.flow_n < game.MAX_FLOWS, "room water arrays")
		storm := false
		for i in 0 ..< lv.n {
			p := lv.placed[i]
			c := game.CHUNKS[p.chunk]
			exit := p.y + (p.flip ? -c.rise : c.rise)
			span := f32(game.LEVEL_FLOOR_SPAN) + (c.zone == .Lake ? 6 : 0) // (the lake shore steps 6 down past it; the exit comes back up)
			if c.zone == .Storm do storm = true
			if storm do span = game.LEVEL_FLOOR_SPAN + 6 + game.STORM_CLIMB // (a climb, from its door to the goal)
			testing.expectf(t, abs(exit) <= span, "seed %v: floor in its span (%v)", seed, exit)
			// The seams: ground on both sides of each edge.
			// (Lake water joins rooms too: water at the seam counts.)
			_, wet_in := game.water_at(s, {p.x + 0.5, p.y + 2})
			_, wet_out := game.water_at(s, {p.x + c.w - 0.5, exit + 2})
			ok_in := ground_at(s, p.x + 0.5, p.y) || wet_in
			ok_out := ground_at(s, p.x + c.w - 0.5, exit) || wet_out
			if !ok_in || !ok_out {
				testing.expectf(t, false, "seed %v: %v (flip %v) ground at its edges (%v, %v)", seed, c.name, p.flip, ok_in, ok_out)
				return
			}
			if i + 1 < lv.n do testing.expectf(t, lv.placed[i + 1].y == exit && lv.placed[i + 1].x == p.x + c.w, "seed %v: chunks meet", seed)
		}
		testing.expectf(t, !inside_solid(s, r.start), "seed %v: start in the open", seed)
		for e in s.enemies {
			if !e.alive do continue
			if e.fish {
				_, wet := game.water_at(s, e.pos)
				testing.expectf(t, wet && !inside_solid(s, e.pos), "seed %v: fish at %v in open water", seed, e.pos)
				continue
			}
			testing.expectf(t, !inside_solid(s, e.pos), "seed %v: enemy at %v in the open", seed, e.pos)
			if e.flit do continue // (it flies)
			testing.expectf(t, inside_solid(s, e.pos + {0, 0.7}), "seed %v: enemy at %v on the ground", seed, e.pos)
		}
		g := lv.goal
		testing.expectf(t, g.x > r.lo.x && g.x < r.lo.x + r.size.x && ground_at(s, g.x, g.y), "seed %v: goal on the ground", seed)
	}
}

// [level] LVL builds a level from a new seed and drops Squishy at its
// start; again, a different seed; LAB goes back to the sandbox. RST keeps
// the seed.
@(test)
phone_level_button :: proc(t: ^testing.T) {
	s := phone({50, 29.5})
	defer free(s)
	q := game.debug_button_rect(s, .Level)
	tap_at(s, 9, {q.x + q.w / 2, q.y + q.h / 2})
	testing.expect(t, s.level.on, "in the level")
	seed := s.level.seed
	testing.expect(t, seed != 0, "a seed")
	for _ in 0 ..< 60 do thumb_frame(s)
	testing.expectf(t, s.ball.grounded && abs(s.ball.pos.x - s.room.start.x) < 0.5, "standing at the start (%v)", s.ball.pos)
	tap_at(s, 9, {q.x + q.w / 2, q.y + q.h / 2})
	testing.expectf(t, s.level.seed != seed, "a new seed (%v, %v)", seed, s.level.seed)
	seed = s.level.seed
	rst := game.debug_button_rect(s, .Restart)
	tap_at(s, 9, {rst.x + rst.w / 2, rst.y + rst.h / 2})
	testing.expect(t, s.level.on && s.level.seed == seed, "RST: the same level again")
	game.debug_press(s, .Lab) // (retired from the overlay, 2026-12-17)
	testing.expect(t, !s.level.on, "LAB: back in the sandbox")
	testing.expect(t, s.room.lab.x > 60, "the sandbox's labs are back")
}

// [level] Falling into a pit (below the level's bottom) splats you; the
// goal ring ends the run and stops its clock.
@(test)
level_pit_and_goal :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.start_level(s, 77)
	run(s, 0.5)
	testing.expect(t, !s.life.dying, "fine at the start")
	s.ball.pos = {s.room.start.x, s.room.lo.y + s.room.size.y + 2}
	run(s, 0.05)
	testing.expect(t, s.life.dying, "the pit splats")
	game.start_level(s, 77)
	// The goal ring: going past it while it's a full circle doesn't count...
	ring := game.goal_ring_center(s, 2)
	s.world_time = ring_time(2, false)
	s.ball.pos, s.ball.vel = ring - {0.3, 0}, {10, 0}
	s.level.prev_x = s.ball.pos.x
	run(s, 0.05)
	testing.expect(t, !s.level.done, "past the ring face-on: not yet")
	// ...going through it while it's edge-on does.
	game.start_level(s, 77)
	s.world_time = ring_time(2, true)
	s.ball.pos, s.ball.vel = ring - {0.3, 0}, {10, 0}
	s.level.prev_x = s.ball.pos.x
	run(s, 0.05)
	testing.expect(t, s.level.done, "through the ring")
	testing.expect(t, s.level.pass_speed > 5, "its speed kept")
	tm := s.level.time
	run(s, 0.5)
	testing.expect_value(t, s.level.time, tm)
}

// A simple bot: hold right; jump (a full swipe up) when the ground ahead
// ends, a step or wall is ahead, or spikes or an enemy are just ahead.
// Gives up after secs. Returns whether it reached the goal.
level_bot :: proc(s: ^game.State, secs: f32) -> bool {
	r := &s.room
	stroke_t: f32
	for t := f32(0); t < secs; t += DT {
		if s.level.done || s.ball.pos.x > s.level.goal.x do return true // (past the goal: the ring's timing isn't the bot's job)
		b := &s.ball
		s.key_move = 1
		rad := s.tuning.ball.radius
		if b.in_water {
			// Swimming: hold right and stroke up and on (NE) now and then
			// (at the surface that hops out); Shock a fish that comes near.
			stroke_t += DT
			if stroke_t > 0.35 {
				stroke_t = 0
				game.handle_gesture(s, {kind = .Swipe, dir = {0.7071, -0.7071}, len = 1000})
			}
			for e in s.enemies do if e.alive && e.fish && e.stun == 0 && linalg.length(e.pos - b.pos) < 2.5 do game.shock(s)
			game.tick(s, DT)
			continue
		}
		foot := b.pos.y + rad
		// On the ground, or just over it (a landing bounce): a swipe kicks the ground.
		near := b.grounded || (inside_solid(s, {b.pos.x, foot + 0.5}) && b.vel.y > -3)
		if near && !s.life.dying {
			jump := false
			ahead := 0.6 + abs(b.vel.x) * 0.1 // jump earlier the faster you go
			// Ground ahead?
			gx := b.pos.x + ahead
			if !inside_solid(s, {gx, foot + 0.2}) && !ground_at(s, gx, foot) do jump = true
			// A step or wall ahead?
			if inside_solid(s, {b.pos.x + rad + 0.6, foot - 0.3}) do jump = true
			// Spikes ahead?
			for sp in r.spikes[:r.spike_n] do if sp.area.x - b.pos.x < ahead + 0.8 && sp.area.x + sp.area.w > b.pos.x do jump = true
			for e in s.enemies do if e.alive && e.pos.x - b.pos.x > 0 && e.pos.x - b.pos.x < ahead + 1.5 && abs(e.pos.y - b.pos.y) < 2 do jump = true
			if jump do game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
		}
		game.tick(s, DT)
	}
	return s.level.done || s.ball.pos.x > s.level.goal.x
}

// [level] The bot plays every chunk on its own (both ways round, between
// a start and a goal): the easy ones (difficulty 1 and 2) must be beatable
// by just running right and jumping at what's ahead, as Sonic-paced play
// expects. Difficulty 3 may ask for more (aiming a jump, slowing down).
@(test)
level_bot_runs_each_easy_chunk :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	st, gl := game.chunk_index("start"), game.chunk_index("goal")
	for c, i in game.CHUNKS {
		if c.kind != .Plain || c.diff > 2 || c.wet || c.zone == .Storm do continue // (lake rooms: swim_bot_crosses_each_lake_room; the Storm works: storm_test)
		for flip in ([]bool{false, true}) {
			if flip && !c.flippable do continue
			game.start_level_with(s, {st, i, gl}, {false, flip, false})
			testing.expectf(t, level_bot(s, 20), "%v (flip %v): the bot stuck at %v", c.name, flip, s.ball.pos)
		}
	}
}

// [stomp] Falling onto a Smoothie from a jump: it's defeated and Squishy
// pops off its top (a hop's worth), instead of plowing through it.
@(test)
stomp_pops_off_a_smoothie :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	e := &s.enemies[0]
	e.pos, e.home, e.x0, e.x1 = {46, 29.45}, {46, 29.45}, 46, 46
	s.ball.pos, s.ball.vel = {46, 26}, {0, 14}
	s.ball.coyote_t, s.ball.grounded = 0, false
	popped := false
	for _ in 0 ..< 40 {
		game.tick(s, DT)
		if s.ball.vel.y < -8 do popped = true
		if popped do break
	}
	testing.expect(t, !s.enemies[0].alive, "stomped")
	testing.expect(t, popped, "popped up off it")
	testing.expect_value(t, s.stats.ouches, 0)
	for _ in 0 ..< 30 do game.tick(s, DT)
	testing.expectf(t, s.ball.pos.y < 28, "rising off it, not through it (%v)", s.ball.pos)
}

// [ram] Rolling into a Smoothie at ramming speed hurts it and bounces
// Squishy back off it (only a sideways air dash goes through).
@(test)
ram_bounces_off_a_smoothie :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	e := &s.enemies[0]
	e.pos, e.home, e.x0, e.x1 = {46, 29.45}, {46, 29.45}, 46, 46
	s.ball.pos, s.ball.vel = {44.9, 29.5}, {s.tuning.ball.speed_hit + 3, 0}
	for _ in 0 ..< 40 do game.tick(s, DT)
	testing.expect(t, !s.enemies[0].alive, "rammed")
	testing.expectf(t, s.ball.pos.x < 46, "bounced back, not through (%v)", s.ball.pos)
	testing.expect_value(t, s.stats.ouches, 0)
}

// [checkpoint doorway] Landing on a checkpoint's lintel from above doesn't
// reach it (you stand on the lintel); rolling through the doorway does.
@(test)
checkpoint_doorway :: proc(t: ^testing.T) {
	s := setup({19.6, 14.5}) // the step under the spiked enemy's ledge; the post at x 21.5
	defer free(s)
	l := game.checkpoint_lintel({21.5, 15})
	s.ball.pos, s.ball.vel = {21.5, l.y - 2}, {}
	run(s, 0.6)
	testing.expectf(t, s.ball.grounded && abs(s.ball.pos.y - (l.y - s.tuning.ball.radius)) < 0.1, "on the lintel (%v)", s.ball.pos)
	testing.expect_value(t, s.life.checkpoint, 0)
	s.ball.pos, s.ball.vel = {19.8, 14.5}, {}
	s.key_move = 1
	for _ in 0 ..< 120 do if s.ball.pos.x < 22.5 do game.tick(s, DT)
	s.key_move = 0
	testing.expect_value(t, s.life.checkpoint, 1)
}

// [kick knockback] Kicks have no knockback for Squishy: rolling into a
// ground kick stops the roll (no bounce back); an air kick leaves his
// flight as it was (no pop).
@(test)
kicks_have_no_knockback :: proc(t: ^testing.T) {
	s := setup({14, 29.5})
	defer free(s)
	e := &s.enemies[0]
	e.pos, e.home, e.vel = s.ball.pos + {1.2, 0}, s.ball.pos + {1.2, 0}, {}
	s.ball.vel = {6, 0}
	game.swipe(s, dir_deg(0))
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Enemy)
	testing.expectf(t, s.ball.vel.x == 0, "the roll stops, no recoil (%v)", s.ball.vel)
	testing.expect(t, e.vel.x > 5, "the enemy flies")

	s2 := setup({14, 29.5})
	defer free(s2)
	e2 := &s2.enemies[0]
	s2.ball.pos, s2.ball.vel, s2.ball.coyote_t, s2.ball.grounded = {20, 22}, {3, 2}, 0, false
	e2.pos, e2.home, e2.vel = {21.2, 22}, {21.2, 22}, {}
	v := s2.ball.vel
	game.swipe(s2, dir_deg(0))
	testing.expect_value(t, last_kick(s2), game.Kick_Kind.Enemy)
	testing.expectf(t, s2.ball.vel == v, "the flight as it was (%v, was %v)", s2.ball.vel, v)
}

// [kick knockback] ...except a downward air kick (S, SE, SW): it pops you
// off the enemy like a stomp.
@(test)
down_air_kick_pops :: proc(t: ^testing.T) {
	s := setup({14, 29.5})
	defer free(s)
	e := &s.enemies[0]
	s.ball.pos, s.ball.vel, s.ball.coyote_t, s.ball.grounded = {43, 27.6}, {3, 4}, 0, false
	e.pos, e.home, e.vel, e.x0, e.x1 = {44, 29.45}, {44, 29.45}, {}, 44, 44
	game.swipe(s, dir_deg(45)) // SE
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Enemy)
	testing.expectf(t, s.ball.vel.y <= -s.tuning.kick.stomp_pop + 0.01, "popped up (%v)", s.ball.vel)
	testing.expectf(t, abs(s.ball.vel.x - 3) < 0.01, "no knockback sideways (%v)", s.ball.vel)
}

// [goal] Into the ring's face (not edge-on): it bounces you back; through
// it edge-on: the goal, with a star burst.
@(test)
goal_ring_bounces_a_miss :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.start_level(s, 77)
	ring := game.goal_ring_center(s, 2)
	s.world_time = ring_time(2, false) // face-on
	s.ball.pos, s.ball.vel = ring - {0.3, 0}, {10, 0}
	s.level.prev_x = s.ball.pos.x
	run(s, 0.05)
	testing.expect(t, !s.level.done, "not through")
	testing.expectf(t, s.ball.vel.x < -4 && s.ball.pos.x < ring.x, "bounced back (%v at %v)", s.ball.vel, s.ball.pos)
	game.start_level(s, 77)
	s.world_time = ring_time(2, true)
	s.ball.pos, s.ball.vel = ring - {0.3, 0}, {10, 0}
	s.level.prev_x = s.ball.pos.x
	run(s, 0.05)
	testing.expect(t, s.level.done, "through")
}

// [wall climb] The Meadow's wall-climb chunk can be climbed: up the shaft
// with same-wall jumps (S swipes, holding into the wall), onto the cliff.
@(test)
wall_climb_chunk_climbs :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	wc := game.chunk_index("wall climb")
	game.start_level_with(s, {game.chunk_index("start"), wc, game.chunk_index("goal")}, {false, false, false})
	testing.expect(t, s.room.wall_aids, "zone 1 shows the wall aids")
	cliff_x := f32(14 + 16.5)
	s.ball.pos, s.ball.vel, s.ball.coyote_t, s.ball.grounded = {cliff_x - 0.5, -1.5}, {}, 0, false
	s.key_move = 1
	run(s, 0.1)
	for _ in 0 ..< 12 {
		if s.ball.pos.y < -9.6 do break
		game.swipe(s, dir_deg(92))
		s.key_move = 1
		run(s, 0.45)
	}
	run(s, 0.6)
	testing.expectf(t, s.ball.grounded && s.ball.pos.y < -9 && s.ball.pos.x > cliff_x, "up on the cliff (%v)", s.ball.pos)
}

// The world time when Lollipop i is face-on (open = false) or edge-on.
ring_time :: proc(i: int, open: bool) -> f64 {
	arrive := game.GOAL_ARRIVE
	tm := f64(arrive[i] - arrive[0])
	return open ? tm + 3.14159265 / f64(2 * game.GOAL_TURN) : tm
}

// [goal] A full jump at critical speed from the takeoff mark, timed to the
// first Lollipop's opening, goes through all three. Off by a little (in
// timing or speed) it still gets the first.
@(test)
goal_triple_lollipop :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	st, gl := game.chunk_index("start"), game.chunk_index("goal")
	jump :: proc(s: ^game.State, early: f64, speed: f32) -> int {
		game.start_level_with(s, {game.chunk_index("start"), game.chunk_index("goal")}, {false, false})
		run(s, 0.1)
		s.ball.pos, s.ball.vel = {14 + game.GOAL_TAKEOFF, -0.45}, {speed, 0}
		s.key_move = 1
		run(s, 0.02)
		s.level.prev_x = s.ball.pos.x
		arrive := game.GOAL_ARRIVE
		s.world_time = ring_time(0, true) - f64(arrive[0]) + early
		game.swipe(s, {0, -1}, {len = 1000})
		run(s, 3) // (the Lollipop's slow-mo stretches it)
		s.key_move = 0
		return s.level.rings
	}
	_, _ = st, gl
	testing.expectf(t, jump(s, 0, 13.5) == 3, "right on: all three (%v)", s.level.rings)
	for e in ([]f64{-0.1, 0.1}) do for v in ([]f32{12.8, 14.2}) {
		n := jump(s, e, v)
		testing.expectf(t, n >= 1 && s.level.passed[0], "a little off (%v s, %v u/s): the first at least (%v)", e, v, n)
	}
}
