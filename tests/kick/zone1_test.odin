// Zone 1, the Meadow's lessons (level.odin, the playtest plan): a teach
// spot for each move. Where the basic bot (jumps, double jumps, wall
// climbs) could skip a lesson, it must fail there, and the move's own
// route must pass.
package kick_test

import "core:math"
import "core:testing"

import game "../../src/game"

// Ticks, holding right at no more than cap u/s (a thumb near the column),
// till past the chunk. Jumps (a swipe len pt long, up and right) at the
// takeoff (x from the chunk's left edge), if one's given.
z1_roll :: proc(s: ^game.State, x0, y0: f32, cap: f32, secs: f32, takeoff: f32 = -1, len: f32 = 0) -> bool {
	jumped := false
	defer s.key_move = 0
	for t := f32(0); t < secs; t += DT {
		b := &s.ball
		if past_chunk(s, x0, y0) do return true
		s.key_move = b.vel.x < cap ? 1 : 0
		if takeoff >= 0 && !jumped && b.grounded && b.pos.x >= x0 + takeoff {
			game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = len})
			jumped = true
		}
		game.tick(s, DT)
	}
	return false
}

// Rolls gently to x (from the chunk's left edge) and stops there.
z1_stop_at :: proc(s: ^game.State, x0, x: f32, secs: f32 = 15) -> bool {
	defer s.key_move = 0
	for t := f32(0); t < secs; t += DT {
		b := &s.ball
		dx := x0 + x - b.pos.x
		want := clamp(dx * 2, -4, 4)
		s.key_move = abs(dx) < 0.3 ? 0 : (b.vel.x < want ? 1 : -1)
		if abs(dx) < 0.3 && b.grounded && abs(b.vel.x) < 0.3 do return true
		game.tick(s, DT)
	}
	return false
}

// Ticks till the ball's moving down (the top of a jump), at most secs.
z1_apex :: proc(s: ^game.State, secs: f32 = 2) {
	for t := f32(0); t < secs && s.ball.vel.y < -0.5; t += DT do game.tick(s, DT)
}

z1_level :: proc(s: ^game.State, chunk: string) -> (x0, y0: f32) {
	return teach_with(s, chunk)
}

// [zone 1] The main run's zone 1 is the lessons, in order, and builds.
@(test)
zone1_is_the_lessons :: proc(t: ^testing.T) {
	a, n := game.level_plan(game.MAIN_RUN)
	want := []string{"burrow", "kerb ledge", "smoothie corridor", "post", "plank room", "well", "swing ledge", "island", "runway shelf", "post", "dash pit", "charge shaft", "hatch", "thump pit", "checkpoint"}
	for w, i in want do testing.expectf(t, game.CHUNKS[a[i].chunk].name == w, "step %v: %v (got %v)", i, w, game.CHUNKS[a[i].chunk].name)
	_ = n
}

// [1 roll] Out of the burrow (a swipe up just bonks its roof), onto the
// mesa, and under the rock.
@(test)
zone1_burrow :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.start_level_with(s, {game.chunk_index("burrow"), game.chunk_index("goal")}, {false, false})
	x0, y0 := s.level.placed[0].x, s.level.placed[0].y
	// A jump in the burrow: the roof stops it.
	game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
	top := s.ball.pos.y
	for _ in 0 ..< 60 {
		game.tick(s, DT)
		top = min(top, s.ball.pos.y)
	}
	testing.expectf(t, top > y0 - 1.0, "the burrow's roof stops a jump (rose to %v)", y0 - top)
	steps := []Step{{p = {15, -3}}}
	ok := route_bot(s, x0, y0, steps, 15)
	testing.expectf(t, ok, "out of the burrow, over the mesa and under the rock (at %v)", s.ball.pos - {x0, y0})
}

// [2 jump] The kerb, then the floating ledge (a full jump), then the way on.
@(test)
zone1_kerb_ledge :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := z1_level(s, "kerb ledge")
	ok := route_bot(s, x0, y0, {{p = {9, -1.3}}, {p = {17, -6.3}}, {p = {25, -7.8}}}, 20)
	testing.expectf(t, ok, "the kerb, the ledge and up (at %v)", s.ball.pos - {x0, y0})
}

// [5 S drop] The plank room: the basic bot is stuck; S on the plank drops
// you through and out under the wall.
@(test)
zone1_plank_room :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := z1_level(s, "plank room")
	testing.expect(t, !basic_bot(s, x0, y0, 20), "the basic bot can't get past")
	x0, y0 = z1_level(s, "plank room")
	testing.expect(t, z1_stop_at(s, x0, 9), "onto the plank")
	game.handle_gesture(s, {kind = .Swipe, dir = {0, 1}, len = 1000})
	testing.expectf(t, z1_roll(s, x0, y0, 99, 8), "S drops through, out under the wall (at %v)", s.ball.pos - {x0, y0})
}

// [6 wall jumps] The well: up its walls.
@(test)
zone1_well :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := z1_level(s, "well")
	testing.expectf(t, basic_bot(s, x0, y0, 20), "wall jumps get out (at %v)", s.ball.pos - {x0, y0})
}

// [wall swing] Hold right off the edge: down the overhang's face, and
// swing under it onto the ledge. No swipes at all.
@(test)
zone1_wall_swing :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := z1_level(s, "swing ledge")
	slid := false
	ok := false
	s.key_move = 1
	for tt := f32(0); tt < 10; tt += DT {
		if past_chunk(s, x0, y0) {
			ok = true
			break
		}
		if s.ball.sliding do slid = true
		game.tick(s, DT)
	}
	s.key_move = 0
	testing.expectf(t, ok && slid, "a wall slide (%v), then swung onto the ledge (at %v)", slid, s.ball.pos - {x0, y0})
}

// [7 double jump] The island: the basic bot (which jumps only at walls)
// can't get up; a double jump to the island and a jump on can.
@(test)
zone1_island :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := z1_level(s, "island")
	testing.expect(t, !basic_bot(s, x0, y0, 20), "the basic bot can't get past")
	x0, y0 = z1_level(s, "island")
	ok := route_bot(s, x0, y0, {{p = {9.5, -8.5}}, {p = {18, -12.5}}}, 20)
	testing.expectf(t, ok, "double jump to the island, jump on (at %v)", s.ball.pos - {x0, y0})
}

// [8 critical speed] The runway shelf: at 9 u/s nothing gets you up (the
// kicker's just floor); at full speed the kicker throws you onto it.
@(test)
zone1_runway_shelf :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := z1_level(s, "runway shelf")
	testing.expect(t, !z1_roll(s, x0, y0, 9, 10), "rolling at 9 u/s: the kicker does nothing")
	x0, y0 = z1_level(s, "runway shelf")
	got := false
	s.key_move = 1
	for tt := f32(0); tt < 8; tt += DT {
		game.tick(s, DT)
		if s.ball.grounded && s.ball.pos.y < y0 - 13 && s.ball.pos.x > x0 + 30 {
			got = true
			break
		}
	}
	s.key_move = 0
	testing.expectf(t, got, "at full speed the kicker throws you up onto the shelf (at %v)", s.ball.pos - {x0, y0})
}

// [9 Hang Tap] The hatch: the basic bot can't get through it (even when it
// blinks open, a double jump falls back); jump, Hang Tap, wait for it to
// open, swipe up: through.
@(test)
zone1_hatch :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := z1_level(s, "hatch")
	testing.expect(t, !basic_bot(s, x0, y0, 20), "the basic bot can't get past")
	// Jump + double jump, over and over in the shaft: never through.
	x0, y0 = z1_level(s, "hatch")
	testing.expect(t, z1_stop_at(s, x0, 6.5), "into the shaft")
	through := false
	for _ in 0 ..< 12 {
		game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
		z1_apex(s)
		game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
		for tt := f32(0); tt < 2 && !(s.ball.grounded && tt > 0.1); tt += DT {
			game.tick(s, DT)
			if s.ball.pos.y < y0 - 13.5 do through = true
		}
	}
	testing.expect(t, !through, "jumps and double jumps never get through")
	// The Hang Tap.
	x0, y0 = z1_level(s, "hatch")
	testing.expect(t, z1_stop_at(s, x0, 6.5), "into the shaft")
	game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
	z1_apex(s)
	testing.expect(t, game.start_hang(s), "a Hang Tap at the top")
	hatch := -1
	for k, i in s.room.blocks[:s.room.block_n] do if k.kind == .Ghost do hatch = i
	waited: f32
	for ; waited < 1 && !s.room.blocks[hatch].gone; waited += DT do game.tick(s, DT)
	testing.expectf(t, s.room.blocks[hatch].gone && s.ball.hang_t > 0, "it opens during the Hang Tap (after %v s)", waited)
	game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
	testing.expectf(t, z1_roll(s, x0, y0, 99, 6), "up through the hatch (at %v)", s.ball.pos - {x0, y0})
}

// [9 Hang Tap] The hatch reads: a Hang Tap under it sets its rhythm (it
// first opens logic.hatch_lock s in, lamps counting 1, 2, 3 before), and a
// launch any time it looks open gets through (logic.hatch_hold); one while
// it looks shut doesn't.
@(test)
zone1_hatch_readable :: proc(t: ^testing.T) {
	lock_at: [2]f32
	for run in 0 ..< 2 {
		s := setup({20, 29.5})
		defer free(s)
		x0, _ := z1_level(s, "hatch")
		z1_stop_at(s, x0, 6.5)
		if run == 1 do for _ in 0 ..< 7 do game.tick(s, DT) // (another moment in its cycle)
		game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
		z1_apex(s)
		testing.expect(t, game.start_hang(s), "a Hang Tap at the top")
		h := z1_hatch(s)
		stages: [5]bool
		waited: f32
		for ; waited < 1 && !s.room.blocks[h].gone; waited += DT {
			game.tick(s, DT)
			stages[s.room.blocks[h].stage] = true
		}
		lock_at[run] = waited
		testing.expectf(t, stages[1] && stages[2] && stages[3], "the lamps count in, 1, 2, 3 (%v)", stages)
		testing.expectf(t, abs(waited - s.tuning.logic.hatch_lock) < 0.03, "it opens hatch_lock s into the Hang Tap (after %v s)", waited)
	}
	// Launch at each moment of the hang: through whenever it looked open, never when it looked shut.
	opened, shut := 0, 0
	for wait_ticks := 0; wait_ticks < 118; wait_ticks += 3 {
		s := setup({20, 29.5})
		x0, y0 := z1_level(s, "hatch")
		z1_stop_at(s, x0, 6.5)
		game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
		z1_apex(s)
		game.start_hang(s)
		h := z1_hatch(s)
		for _ in 0 ..< wait_ticks do game.tick(s, DT)
		looked_open := s.room.blocks[h].gone
		if s.ball.hang_t <= 0 {
			free(s)
			break
		}
		game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
		through := false
		for _ in 0 ..< 90 {
			game.tick(s, DT)
			if s.ball.pos.y < y0 - 13.5 do through = true
		}
		if looked_open {
			opened += 1
			testing.expectf(t, through, "launched while it looked open (%v ticks in): through", wait_ticks)
		} else if through {
			shut += 1
		}
		free(s)
	}
	testing.expectf(t, opened >= 10, "it's open a good while in the hang (%v launches)", opened)
	// (Just before it opens, a launch still makes it: the first full-speed
	// tick opens it under you. 67 ms of grace, early side only.)
	testing.expectf(t, shut <= 3, "a launch while it looks shut doesn't get through (%v did)", shut)
}

z1_hatch :: proc(s: ^game.State) -> int {
	for k, i in s.room.blocks[:s.room.block_n] do if k.kind == .Ghost do return i
	return -1
}

// [10 thump] The thump pit: the basic bot can't get past; a thump on its
// floor breaks through and drops you on.
@(test)
zone1_thump_pit :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := z1_level(s, "thump pit")
	testing.expect(t, !basic_bot(s, x0, y0, 20), "the basic bot can't get past")
	x0, y0 = z1_level(s, "thump pit")
	testing.expect(t, z1_stop_at(s, x0, 18), "onto the breakable floor")
	game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 0})
	z1_apex(s)
	game.start_hang(s)
	game.handle_gesture(s, {kind = .Swipe, dir = {0, 1}, len = 1000})
	testing.expectf(t, z1_roll(s, x0, y0, 99, 8), "the thump breaks through, and on (at %v)", s.ball.pos - {x0, y0})
}

_ :: math

// [wall swing] Its feel target (TUN's FEEL page): how far under a wall's
// end you swing by 3 u below it. Zone 1's swing ledge is tucked 1.5 u
// under its overhang (3 u down), so tuning mustn't take it below that; setting it solves
// air control and keeps the jumps where they were.
@(test)
zone1_swing_reach_feel :: proc(t: ^testing.T) {
	tn := game.DEFAULT_TUNING
	reach := game.feel_measure(tn, .Swing_Reach)
	testing.expectf(t, reach > 1.5, "the default swing reaches past the swing ledge's tuck (%v u)", reach)
	jump := game.feel_measure(tn, .Jump_Height)
	game.feel_set(&tn, .Swing_Reach, reach + 0.3)
	testing.expectf(t, abs(game.feel_measure(tn, .Swing_Reach) - (reach + 0.3)) < 0.05, "set to %v: %v", reach + 0.3, game.feel_measure(tn, .Swing_Reach))
	testing.expect(t, tn.ball.air_accel > game.DEFAULT_TUNING.ball.air_accel, "by more air control")
	testing.expect(t, abs(game.feel_measure(tn, .Jump_Height) - jump) < 0.02, "the jump stays put")
}

// [13 ground dash] The dash pit: rolling (slow or flat out), jumps and
// double jumps all die on its spikes; the charged dash from the lip (a
// 1 u window) flies flat across.
@(test)
zone1_dash_pit :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	for cap in ([]f32{5, 9, 14}) {
		x0, y0 := z1_level(s, "dash pit")
		testing.expectf(t, !z1_roll(s, x0, y0, cap, 6), "rolling at %v u/s: no way across", cap)
	}
	x0, y0 := z1_level(s, "dash pit")
	testing.expect(t, !basic_bot(s, x0, y0, 10), "the basic bot can't get past")
	for dx in ([]f32{11.5, 12, 12.5, 13, 13.5}) {
		x0, y0 = z1_level(s, "dash pit")
		jumped, ok := false, false
		s.key_move = 1
		for tt := f32(0); tt < 6 && !ok; tt += DT {
			ok = past_chunk(s, x0, y0)
			if !jumped && s.ball.pos.x > x0 + dx {
				game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
				jumped = true
			}
			if jumped && !s.ball.grounded && !s.ball.used_double do game.handle_gesture(s, {kind = .Swipe, dir = {0.7071, -0.7071}, len = 1000})
			game.tick(s, DT)
		}
		s.key_move = 0
		testing.expectf(t, !ok, "a jump and a double jump (from %v) don't cross", dx)
	}
	for x in ([]f32{11, 11.5, 12}) {
		x0, y0 = z1_level(s, "dash pit")
		testing.expect(t, z1_stop_at(s, x0, x), "at the lip")
		game.swipe(s, {1, 0}, {hold = 0.3, charge = true})
		testing.expectf(t, z1_roll(s, x0, y0, 99, 4), "the dash from %v flies across (at %v)", x, s.ball.pos - {x0, y0})
	}
}

// [14 super jump] The charge shaft: drop through the plank into the room;
// a double jump or a super jump alone can't reach the way out (13.5 u up);
// a super jump with a double jump at its top can. The basic bot can't
// even get in.
@(test)
zone1_charge_shaft :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := z1_level(s, "charge shaft")
	testing.expect(t, !basic_bot(s, x0, y0, 15), "the basic bot can't get past")
	into_room :: proc(s: ^game.State, x0: f32) -> bool {
		if !z1_stop_at(s, x0, 5.5) do return false
		game.handle_gesture(s, {kind = .Swipe, dir = {0, 1}, len = 1000})
		run(s, 0.6)
		return z1_stop_at(s, x0, 10)
	}
	try_up :: proc(s: ^game.State, x0, y0: f32, super, double: bool) -> bool {
		if super do game.swipe(s, {0, -1}, {hold = 0.3, charge = true, len = 1000})
		else do game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
		z1_apex(s)
		if double do game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
		return z1_roll(s, x0, y0, 99, 4)
	}
	cases := [?]struct{super, double, want: bool}{{false, true, false}, {true, false, false}, {true, true, true}}
	for c in cases {
		x0, y0 = z1_level(s, "charge shaft")
		testing.expect(t, into_room(s, x0), "down through the plank, into the room")
		testing.expect(t, s.ball.pos.y > y0 + 2, "on the room's floor")
		got := try_up(s, x0, y0, c.super, c.double)
		testing.expectf(t, got == c.want, "super %v, double %v: out %v (want %v; at %v)", c.super, c.double, got, c.want, s.ball.pos - {x0, y0})
	}
}

// [6 wall jumps] Swiping up climbs too (Mark): the well, climbed with
// up-swipes only.
@(test)
zone1_well_up_swipes :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := z1_level(s, "well")
	cool: f32
	ok := false
	defer s.key_move = 0
	for tt := f32(0); tt < 20 && !ok; tt += DT {
		ok = past_chunk(s, x0, y0)
		cool = max(cool - DT, 0)
		s.key_move = 1
		if cool == 0 && (s.ball.grounded || game.on_wall(s)) && s.ball.pos.x > x0 + 7 {
			game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
			cool = 0.15
		}
		game.tick(s, DT)
	}
	testing.expectf(t, ok, "up-swipes climb out of the well (at %v)", s.ball.pos - {x0, y0})
	testing.expect(t, s.stats.kicks[.Same_Wall_Jump] > 0, "as same-wall jumps")
}
