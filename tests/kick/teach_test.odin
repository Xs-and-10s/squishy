// Teach spots (the playtest plan): each move gets one spot where it is the
// only way on. Proven by a pair of bots: the basic bot (roll, jump, double
// jump, wall slide and wall climbs, everything the playtester used to skip
// the lessons) must fail, and the move's own route must pass.
package kick_test

import "core:testing"

import game "../../src/game"

// A level of the start, one chunk (which way round) and the goal; the
// chunk's left edge and entry floor. The disc is in hand (the shrine gave it).
teach_with :: proc(s: ^game.State, chunk: string, flip := false) -> (x0, y0: f32) {
	ids := []int{game.chunk_index("start"), game.chunk_index(chunk), game.chunk_index("goal")}
	game.start_level_with(s, ids, {false, flip, false})
	s.level.has_disc = true
	p := s.level.placed[1]
	return p.x, p.y
}

// Past the chunk: beyond its right edge, on (or over) its exit floor.
past_chunk :: proc(s: ^game.State, x0, y0: f32) -> bool {
	p := s.level.placed[1]
	c := game.CHUNKS[p.chunk]
	exit := y0 + (p.flip ? -c.rise : c.rise)
	return s.ball.pos.x > x0 + c.w + 0.5 && s.ball.pos.y < exit + 0.5
}

// The basic bot: holds right; jumps at anything in the way (a full jump);
// double jumps near the top; on a wall, holds into it (the slide) and
// climbs it with same-wall jumps, over and over. Everything but the
// lessons: no Hang Tap, thump, dashes, disc, springs' boost or Shock.
basic_bot :: proc(s: ^game.State, x0, y0: f32, secs: f32) -> bool {
	cool: f32
	for t := f32(0); t < secs; t += DT {
		b := &s.ball
		if past_chunk(s, x0, y0) do return true
		cool = max(cool - DT, 0)
		s.key_move = 1
		if s.life.dying {
			game.tick(s, DT)
			continue
		}
		if cool == 0 {
			if b.grounded && inside_solid(s, {b.pos.x + 1.0, b.pos.y - 0.2}) {
				game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
				cool = 0.15
			} else if game.on_wall(s) {
				game.handle_gesture(s, {kind = .Swipe, dir = {0, 1}, len = 1000}) // climb
				cool = 0.15
			} else if !b.grounded && !b.used_double && b.vel.y > -3 {
				game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
				cool = 0.15
			} else if b.grounded {
				// A ledge above and ahead: jump for it.
				game.handle_gesture(s, {kind = .Swipe, dir = {0.7071, -0.7071}, len = 1000})
				cool = 0.4
			}
		}
		game.tick(s, DT)
	}
	return false
}

// [teach] The basic bot can climb a plain cliff (a wall too tall to jump):
// the reason the playtester never needed the lessons.
@(test)
teach_basic_bot_climbs_walls :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "wall chimney")
	testing.expect(t, basic_bot(s, x0, y0, 20), "the basic bot climbs the wall chimney")
}

// Up an updraft as the disc: roll gently to the updraft's middle (x, from
// the chunk's left edge), stop, jump straight up, go disc- (flat) on the
// way up, ride it up, and steer right over the top onto the ledge (top,
// from the entry floor).
disc_up_bot :: proc(s: ^game.State, x0, y0, x, top: f32, secs: f32) -> bool {
	phase := 0
	defer s.key_move = 0
	for t := f32(0); t < secs; t += DT {
		b := &s.ball
		if past_chunk(s, x0, y0) do return true
		switch phase {
		case 0: // roll there, gently (a thumb near the column)
			dx := x0 + x - b.pos.x
			want := clamp(dx * 2, -4, 4) // u/s: slower as it gets there
			s.key_move = abs(dx) < 0.3 ? 0 : (b.vel.x < want ? 1 : -1)
			if abs(dx) < 0.3 && b.grounded && abs(b.vel.x) < 0.3 do phase = 1
		case 1: // jump straight up
			game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
			phase = 2
		case 2: // the disc on the way up
			if b.vel.y > -8 {
				game.spin(s, 0)
				phase = 3
			}
		case 3: // ride it...
			s.key_move = 0
			if b.pos.y < y0 + top - 1 do phase = 4
		case 4: // ...then over the top
			s.key_move = 1
		}
		game.tick(s, DT)
	}
	return false
}

// The teach spots so far: the chunk, the route that teaches its move.
Teach_Spot :: struct {
	chunk: string,
	steps: []Step,
	disc:  [2]f32, // or (if steps is empty) up its updraft as the disc: the updraft's x, the ledge's top
}

// [teach] At each teach spot the basic bot fails (the slick cliff can't be
// climbed) and the move's route passes.
@(test)
teach_spots_need_their_move :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	spots := []Teach_Spot{
		{chunk = "updraft cliff", disc = {10.5, -13}}, // the disc in the updraft
		{chunk = "wind shaft", disc = {11, -14}}, // the disc against the gust
	}
	for sp in spots {
		x0, y0 := teach_with(s, sp.chunk)
		testing.expectf(t, !basic_bot(s, x0, y0, 25), "%v: the basic bot can't get past", sp.chunk)
		x0, y0 = teach_with(s, sp.chunk)
		ok: bool
		if len(sp.steps) > 0 do ok = route_bot(s, x0, y0, sp.steps, 25) || past_chunk(s, x0, y0)
		else do ok = disc_up_bot(s, x0, y0, sp.disc.x, sp.disc.y, 25)
		testing.expectf(t, ok, "%v: its move's route gets past (at %v)", sp.chunk, s.ball.pos - {x0, y0})
	}
}

// [teach] A slick side isn't a wall: no wall slide, no wall jump, no wall
// aids. Its top is a floor like any other.
@(test)
teach_slick_is_no_wall :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "updraft cliff")
	// Hold right into the cliff's face from the air beside it.
	s.ball.pos = {x0 + 12.4, y0 - 4}
	s.ball.vel = {}
	s.ball.grounded = false
	s.key_move = 1
	for _ in 0 ..< 10 do game.tick(s, DT)
	testing.expect(t, s.ball.wall_side == 0 && !s.ball.sliding, "no wall slide on the slick face")
	testing.expect(t, !game.on_wall(s), "and no wall to jump off")
	// On its top: grounded.
	s.ball.pos = {x0 + 13.5, y0 - 13.6}
	s.ball.vel = {}
	for _ in 0 ..< 30 do game.tick(s, DT)
	testing.expect(t, s.ball.grounded, "its top is a floor")
}

// [teach] Strong blocks hold an attack: a thump breaks one row and pops you
// back up with your air moves back; weak (plain) breakables let it dig on
// through every row.
@(test)
teach_strong_blocks_hold :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	dig :: proc(s: ^game.State, strong: bool) -> (rows_broken: int, popped: bool) {
		x0, y0 := teach_with(s, "start")
		_ = y0
		// A 3-deep pit of 2-wide blocks, over the start's floor.
		r := &s.room
		for row in 0 ..< 3 {
			rect := game.Rect{x0 + 6, -3 + f32(row), 2, 1}
			if strong do game.add_strongs(r, rect)
			else do game.add_breakables(r, rect)
		}
		game.refresh_live(r)
		s.ball.pos = {x0 + 7, -6}
		s.ball.vel = {}
		s.ball.grounded = false
		game.start_hang(s)
		game.handle_gesture(s, {kind = .Swipe, dir = {0, 1}, len = 1000})
		before := s.stats.broken
		for _ in 0 ..< 30 {
			game.tick(s, DT)
			if s.ball.vel.y < -1 do popped = true
		}
		return s.stats.broken - before, popped
	}
	n, popped := dig(s, false)
	testing.expectf(t, n == 6, "weak: the thump digs through all 3 rows (%v blocks)", n)
	n, popped = dig(s, true)
	testing.expectf(t, n == 2 && popped, "strong: one row (%v blocks), and a pop back (%v)", n, popped)
	testing.expect(t, !s.ball.used_hang, "the Hang Tap is back: dig on")
}

// [teach] The main run (seed 0): a set order, every zone's lessons in it
// (the disc shrine, the shock gate, the thump door), checkpoints between
// the zones and the goal at the end; and it plays the same every time.
@(test)
teach_main_run_is_fixed :: proc(t: ^testing.T) {
	a, na := game.level_plan(game.MAIN_RUN)
	b, nb := game.level_plan(game.MAIN_RUN)
	testing.expect(t, na == nb && a == b, "the same every time")
	testing.expect(t, na == len(game.LEVEL_RUN), "every step placed")
	names: [dynamic]string
	defer delete(names)
	for p in a[:na] do append(&names, game.CHUNKS[p.chunk].name)
	has :: proc(names: []string, n: string) -> bool {
		for x in names do if x == n do return true
		return false
	}
	for want in ([]string{"hatch", "thump pit", "disc shrine", "updraft cliff", "shock gate", "thump door", "wind shaft"}) {
		testing.expectf(t, has(names[:], want), "the main run has the %v", want)
	}
	cps := 0
	for n in names do if n == "checkpoint" do cps += 1
	testing.expect(t, cps == 3 && names[0] == "burrow" && names[na - 1] == "goal", "the burrow, 3 checkpoints between the zones, goal")
	s := setup({20, 29.5})
	defer free(s)
	game.start_level(s, game.MAIN_RUN)
	testing.expect(t, s.level.on && s.level.n == na && s.level.disc_at != {}, "it builds, disc pickup and all")
}
