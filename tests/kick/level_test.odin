package kick_test

import "core:testing"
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
		testing.expectf(t, r.checkpoint_n == 1, "seed %v: one checkpoint (%v)", seed, r.checkpoint_n)
		testing.expect(t, r.solid_n < game.MAX_SOLIDS && r.spike_n < game.MAX_SPIKES && r.semi_n < game.MAX_SEMIS, "room arrays")
		for i in 0 ..< lv.n {
			p := lv.placed[i]
			c := game.CHUNKS[p.chunk]
			exit := p.y + (p.flip ? -c.rise : c.rise)
			testing.expectf(t, abs(exit) <= game.LEVEL_FLOOR_SPAN, "seed %v: floor in its span (%v)", seed, exit)
			// The seams: ground on both sides of each edge.
			ok_in := ground_at(s, p.x + 0.5, p.y)
			ok_out := ground_at(s, p.x + c.w - 0.5, exit)
			if !ok_in || !ok_out {
				testing.expectf(t, false, "seed %v: %v (flip %v) ground at its edges (%v, %v)", seed, c.name, p.flip, ok_in, ok_out)
				return
			}
			if i + 1 < lv.n do testing.expectf(t, lv.placed[i + 1].y == exit && lv.placed[i + 1].x == p.x + c.w, "seed %v: chunks meet", seed)
		}
		testing.expectf(t, !inside_solid(s, r.start), "seed %v: start in the open", seed)
		for e in s.enemies {
			if !e.alive do continue
			testing.expectf(t, !inside_solid(s, e.pos), "seed %v: enemy at %v in the open", seed, e.pos)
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
	lab := game.debug_button_rect(s, .Lab)
	tap_at(s, 9, {lab.x + lab.w / 2, lab.y + lab.h / 2})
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
	g := s.level.goal
	s.ball.pos = g - {0, 0.5}
	run(s, 0.1)
	testing.expect(t, s.level.done, "the goal")
	tm := s.level.time
	run(s, 0.5)
	testing.expect_value(t, s.level.time, tm)
}

// A simple bot: hold right; jump (a full swipe up) when the ground ahead
// ends, a step or wall is ahead, or spikes or an enemy are just ahead.
// Gives up after secs. Returns whether it reached the goal.
level_bot :: proc(s: ^game.State, secs: f32) -> bool {
	r := &s.room
	for t := f32(0); t < secs; t += DT {
		if s.level.done do return true
		b := &s.ball
		s.key_move = 1
		rad := s.tuning.ball.radius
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
	return s.level.done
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
		if c.kind != .Plain || c.diff > 2 do continue
		for flip in ([]bool{false, true}) {
			if flip && !c.flippable do continue
			game.start_level_with(s, {st, i, gl}, {false, flip, false})
			testing.expectf(t, level_bot(s, 20), "%v (flip %v): the bot stuck at %v", c.name, flip, s.ball.pos)
		}
	}
}
