// Zone 4, the Storm works' exam (level.odin, the playtest plan): each room
// asks for two moves zones 1-3 taught. Where the basic bot could skip one,
// it must fail there, and the room's route must pass.
package kick_test

import "core:fmt"
import "core:math"
import "core:testing"

import game "../../src/game"

// [zone 4] The main run's zone 4 is the exam rooms, in order, and the main
// run's room fits its arrays (nothing dropped).
@(test)
zone4_is_the_exam :: proc(t: ^testing.T) {
	a, n := game.level_plan(game.MAIN_RUN)
	want := []string{"storm gate", "switch drop", "smoothie ladder", "storm post", "thump door", "spike well", "strong dig", "storm post", "wind shaft", "ghost stairs", "storm deck", "storm lift", "storm arena", "goal"}
	first := -1
	for p, i in a[:n] do if game.CHUNKS[p.chunk].name == "storm gate" {
		first = i
		break
	}
	testing.expect(t, first > 0 && first + len(want) == n, "the storm gate, and the run ends with zone 4")
	if first < 0 do return
	for w, i in want do testing.expectf(t, game.CHUNKS[a[first + i].chunk].name == w, "zone 4 step %v: %v (got %v)", i, w, game.CHUNKS[a[first + i].chunk].name)
	s := setup({20, 29.5})
	defer free(s)
	game.start_level(s, game.MAIN_RUN)
	r := &s.room
	testing.expect(t, r.solid_n < game.MAX_SOLIDS && r.spike_n < game.MAX_SPIKES && r.semi_n < game.MAX_SEMIS && r.block_n < game.MAX_BLOCKS, "solids, spikes, semis, blocks")
	testing.expect(t, r.wind_n < game.MAX_WINDS && r.checkpoint_n < game.MAX_CHECKPOINTS && r.water_n < game.MAX_WATERS && r.flow_n < game.MAX_FLOWS, "winds, checkpoints, waters, flows")
	en := 0
	for e in s.enemies do if e.home != {} do en += 1
	testing.expect(t, en < game.MAX_ENEMIES, "enemies")
}

// [exam: S drop, switch, double jump] The switch drop: the basic bot and
// rolls (even a critical jump) can't get on; down through the plank, the
// switch, and its red steps can.
@(test)
zone4_switch_drop :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "switch drop")
	testing.expect(t, !basic_bot(s, x0, y0, 15), "the basic bot can't get on")
	for cap in ([]f32{9, 14}) {
		x0, y0 = teach_with(s, "switch drop")
		testing.expectf(t, !z1_roll(s, x0, y0, cap, 8), "rolling at %v: no way on", cap)
	}
	// Dropped in without the switch: jumps and critical jumps fall short.
	for cap in ([]f32{9, 14}) do for to in ([]f32{14, 18, 21, 23}) {
		x0, y0 = teach_with(s, "switch drop")
		s.ball.pos, s.ball.vel = {x0 + 5, y0 + game.SWITCH_PIT - 0.5}, {}
		ok, jumped := false, false
		for tt := f32(0); tt < 6 && !ok; tt += DT {
			b := &s.ball
			ok = past_chunk(s, x0, y0)
			s.key_move = b.vel.x < cap ? 1 : 0
			if !jumped && b.grounded && b.pos.x > x0 + to {
				game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
				jumped = true
			} else if jumped && !b.used_double && b.vel.y > -2 do game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
			game.tick(s, DT)
		}
		s.key_move = 0
		testing.expectf(t, !ok, "in the pit at %v u/s, a jump at %v and a double jump: no way on", cap, to)
	}
	x0, y0 = teach_with(s, "switch drop")
	P := f32(game.SWITCH_PIT)
	testing.expect(t, z1_stop_at(s, x0, 6.5), "onto the plank")
	game.handle_gesture(s, {kind = .Swipe, dir = {0, 1}, len = 1000})
	run(s, 1)
	testing.expect(t, s.ball.pos.y > y0 + P - 1, "down through it")
	testing.expect(t, z1_stop_at(s, x0, 11), "under the switch")
	game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
	run(s, 1.2)
	testing.expect(t, s.room.channel[.Red] && inside_solid(s, {x0 + 15, y0 + P - 3.5}), "the switch: the red steps")
	steps := []Step{{p = {12.4, P - 0.5}, act = 'J'}, {p = {15.25, P - 4.5}}, {p = {16.2, P - 4.5}, act = 'J'}, {p = {18.75, P - 8.5}}, {p = {19.7, P - 8.5}, act = 'J'}, {p = {22.25, P - 12.5}}, {p = {23.1, P - 12.5}, act = 'J'}, {p = {27, -game.SWITCH_UP - 0.5}}}
	testing.expectf(t, route_bot(s, x0, y0, steps, 20), "up the red steps: on (at %v)", s.ball.pos - {x0, y0})
}

// The smoothie ladder's route: off the ledge at cap; each Smoothie in
// turn, a Hang Tap dash SE into it; then (from a pop, or a jump off the
// post it stood on) Hang Tap up (dir) and over.
ladder_bot :: proc(s: ^game.State, x0, y0: f32, cap: f32, up: game.Vec2, post := game.LADDER_B, trace := false, secs := f32(12)) -> bool {
	defer s.key_move = 0
	on_post := false
	for t := f32(0); t < secs; t += DT {
		b := &s.ball
		if past_chunk(s, x0, y0) do return true
		if s.life.dying do return false
		s.key_move = b.vel.x < cap ? 1 : 0
		if trace && int(t / DT + 0.5) % 6 == 0 do fmt.println("#", b.pos - {x0, y0}, b.vel, b.used_hang, b.hang_t)
		next := -1
		for e, i in s.enemies do if e.alive && e.pos.x > b.pos.x - 0.5 {
			if next < 0 || e.pos.x < s.enemies[next].pos.x do next = i
		}
		if next >= 0 {
			d := s.enemies[next].pos - b.pos
			dist := math.sqrt(d.x * d.x + d.y * d.y)
			ang := math.atan2(d.y, d.x) * 180 / math.PI
			if !b.grounded && !b.used_hang && b.hang_t <= 0 && b.burst_t <= 0 && dist < 6 && abs(ang - 45) < 25 {
				game.start_hang(s)
				for _ in 0 ..< 6 do game.tick(s, DT)
			} else if b.hang_t > 0 && ((abs(ang - 45) < 25 && dist < 4.3) || b.hang_t < 0.1) {
				game.swipe(s, {0.7071, 0.7071})
			}
		} else if !on_post {
			// Down onto the last one's post.
			dx := x0 + post.x + 0.5 - b.pos.x
			s.key_move = abs(dx) > 0.15 ? math.sign(dx) : 0
			on_post = b.grounded && abs(dx) < 0.3 // (in the middle: a jump off its edge is short)
		} else if b.grounded {
			s.key_move = 0
			game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
		} else {
			s.key_move = 1 // (over the top)
			if b.burst_t <= 0 && b.vel.y > -1 && !b.used_hang {
				game.start_hang(s)
				for _ in 0 ..< 6 do game.tick(s, DT)
				game.swipe(s, up)
			}
		}
		game.tick(s, DT)
	}
	return false
}

// [exam: Hang Tap dashes on enemies] The smoothie ladder: the basic bot,
// and a dash into the first Smoothie alone, don't get there; a dash into
// the first, its pop onto the second (a dash or a stomp), then a jump off
// its post and Hang Tap up, do.
@(test)
zone4_smoothie_ladder :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "smoothie ladder")
	testing.expect(t, !basic_bot(s, x0, y0, 12), "the basic bot can't get across")
	for cap in ([]f32{4, 6, 9}) {
		x0, y0 = teach_with(s, "smoothie ladder")
		testing.expectf(t, ladder_bot(s, x0, y0, cap, {0, -1}, secs = 15), // (at 4 u/s the walk in is slow)
			 "dash SE into the first, onto the second, Hang Tap N: across (off at %v u/s; at %v)", cap, s.ball.pos - {x0, y0})
	}
	// Only the first Smoothie: from its post, a jump and a Hang Tap don't reach.
	for cap in ([]f32{6, 9}) do for up in ([]game.Vec2{{0, -1}, {0.7071, -0.7071}, {1, 0}}) {
		x0, y0 = teach_with(s, "smoothie ladder")
		for &e in s.enemies do if e.alive && e.pos.x > x0 + game.LADDER_B.x - 1 do e.home, e.alive = {}, false
		testing.expectf(t, !ladder_bot(s, x0, y0, cap, up, game.LADDER_A), "the first Smoothie only, then Hang Tap %v: short (off at %v u/s)", up, cap)
	}
}

// [exam: wall swing, kick] The spike well: the basic bot (holding on)
// lands on the spikes; dropping off the lip and holding back into its face
// swings under onto the floor beneath, and a kick clears the Smoothie in
// the low way on.
@(test)
zone4_spike_well :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "spike well")
	testing.expect(t, !basic_bot(s, x0, y0, 10), "the basic bot can't get through")
	for cap in ([]f32{3, 6, 9, 14}) {
		x0, y0 = teach_with(s, "spike well")
		testing.expectf(t, !z1_roll(s, x0, y0, cap, 6), "rolling off at %v: the spikes", cap)
	}
	for cap in ([]f32{3.5, 5, 7}) {
		x0, y0 = teach_with(s, "spike well")
		ok, back := false, false
		for tt := f32(0); tt < 20 && !ok && !s.life.dying; tt += DT {
			b := &s.ball
			ok = past_chunk(s, x0, y0)
			if !back && !b.grounded && b.pos.y > y0 + 0.5 do back = true
			s.key_move = back && !b.grounded ? -1 : (b.vel.x < cap ? 1 : 0)
			// Under the well, the Smoothie: kick it.
			for e in s.enemies do if e.alive && b.grounded && e.pos.x > b.pos.x && e.pos.x - b.pos.x < 2 && abs(e.pos.y - b.pos.y) < 1 do game.handle_gesture(s, {kind = .Swipe, dir = {1, 0}, len = 1000})
			game.tick(s, DT)
		}
		s.key_move = 0
		testing.expectf(t, ok, "off the lip at %v u/s, holding back in: swung under and on (at %v)", cap, s.ball.pos - {x0, y0})
	}
}

// [exam: thump, strong blocks] The strong dig: the basic bot can't get
// down; thump, pop, Hang Tap, thump (three rows) digs through.
@(test)
zone4_strong_dig :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "strong dig")
	testing.expect(t, !basic_bot(s, x0, y0, 12), "the basic bot can't get through")
	x0, y0 = teach_with(s, "strong dig")
	testing.expect(t, z1_stop_at(s, x0, 11), "to the middle")
	game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
	thumps := 0
	ok := false
	for tt := f32(0); tt < 12 && !ok; tt += DT {
		b := &s.ball
		ok = past_chunk(s, x0, y0)
		if b.pos.y > y0 + 3.5 do s.key_move = 1
		else if !b.grounded && !b.used_hang && b.vel.y > -1 && b.pos.y < y0 {
			game.start_hang(s)
			game.handle_gesture(s, {kind = .Swipe, dir = {0, 1}, len = 1000})
			thumps += 1
		} else if b.grounded do game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
		game.tick(s, DT)
	}
	s.key_move = 0
	testing.expectf(t, ok, "dug through (%v thumps; at %v)", thumps, s.ball.pos - {x0, y0})
	testing.expectf(t, thumps == 3, "three thumps (%v)", thumps)
}

_ :: fmt


// [exam: thump, spring, Hang Tap] The thump door: the basic bot, critical
// jumps (and double jumps) off the runway, and a jump off the lid all fall
// short of the slick cliff; the thump, the spring's boost and a Hang Tap N
// get up it (the storm rooms' route).
@(test)
zone4_thump_door :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "thump door")
	testing.expect(t, !basic_bot(s, x0, y0, 15), "the basic bot can't get up")
	for to in ([]f32{13, 14, 15, 16}) {
		x0, y0 = teach_with(s, "thump door")
		s.ball.pos.x = x0 - 25 // (a long run-up: full speed)
		ok, jumped := false, false
		for tt := f32(0); tt < 6 && !ok; tt += DT {
			b := &s.ball
			ok = past_chunk(s, x0, y0)
			s.key_move = 1
			if !jumped && b.grounded && b.pos.x > x0 + to {
				game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
				jumped = true
			} else if jumped && !b.used_double && b.vel.y > -2 do game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
			game.tick(s, DT)
		}
		s.key_move = 0
		testing.expectf(t, !ok, "a critical jump at %v and a double jump: short", to)
	}
	x0, y0 = teach_with(s, "thump door")
	s.ball.pos, s.ball.vel = {x0 + 17.5, y0 - 2}, {}
	run(s, 0.5)
	testing.expect(t, s.ball.grounded && s.ball.pos.y < y0 - 1.5, "standing on the lid")
	game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
	for i := 0; i < 120; i += 1 {
		s.key_move = 1
		if !s.ball.used_double && s.ball.vel.y > -2 do game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
		game.tick(s, DT)
	}
	s.key_move = 0
	testing.expect(t, !past_chunk(s, x0, y0) && s.ball.pos.y > y0 - game.THUMP_UP, "off the lid, a jump and a double jump: short")
}


// [springs] A thump onto a spring (Mark's idea): a super spring, about 20 u
// straight up (higher than the boost), and the Hang Tap's back. In the
// thump door, with the lid gone, it gets you up the cliff on its own.
@(test)
zone4_thump_spring :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "thump door")
	s.room.channel[.Purple] = true // (the plate's thumped: the lid's gone)
	run(s, 0.1)
	s.ball.pos, s.ball.vel = {x0 + 17.5, y0 - 6}, {}
	run(s, 0.1)
	game.start_hang(s)
	game.handle_gesture(s, {kind = .Swipe, dir = {0, 1}, len = 1000})
	top := s.ball.pos.y
	bounced := false
	for i := 0; i < 240; i += 1 {
		game.tick(s, DT)
		if s.ball.vel.y < -5 do bounced = true
		if bounced {
			top = min(top, s.ball.pos.y)
			if s.ball.vel.y > 0 do break
		}
	}
	h := y0 - 0.5 - top
	testing.expectf(t, h > 18 && h < 23, "a thump onto the spring: about 20 u up (%v)", h)
	testing.expect(t, !s.ball.used_hang, "the Hang Tap's back")
	s.key_move = 1
	run(s, 1.5)
	s.key_move = 0
	testing.expectf(t, past_chunk(s, x0, y0), "and over the cliff (at %v)", s.ball.pos - {x0, y0})
}

// [smoothie ladder, Mark's line] A fall that would just miss a ladder
// Smoothie's head (kick.stomp_aim) is drawn onto it: a stomp.
@(test)
zone4_ladder_stomp_aim :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	for aim in ([]f32{0, 0.8}) {
		teach_with(s, "smoothie ladder")
		s.tuning.kick.stomp_aim = aim
		a := -1
		for e, i in s.enemies do if e.alive && (a < 0 || e.pos.x < s.enemies[a].pos.x) do a = i
		e := s.enemies[a]
		testing.expect(t, e.aim, "a ladder Smoothie is an aim spot")
		s.ball = {pos = e.pos + {-(0.5 + 0.55 + 0.5), -2.5}, shock_fx = -1}
		run(s, 0.5)
		testing.expectf(t, s.enemies[a].alive == (aim == 0), "stomp aim %v: %s", aim, aim == 0 ? "a near miss" : "drawn on: stomped")
	}
}
