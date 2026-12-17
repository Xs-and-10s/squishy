// Zone 3, the Lake's lessons (level.odin, the playtest plan): caves round
// the lake, and Shock, taught in three steps.
package kick_test

import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:testing"

import game "../../src/game"

// A swim bot through one chunk (teach_with): follows points (from the
// chunk's left edge and entry floor), stroking toward each every 0.3 s, and
// at the last holds right and hops out. With shock, it Shocks a Nibbly
// that comes near and any crystal or breakable in reach. Returns whether
// it got past the chunk; wounds counts the hits it took.
z3_swim :: proc(s: ^game.State, x0, y0: f32, pts: []Vec2, shock: bool, secs: f32 = 40, trace := false) -> (ok: bool, wounds: int) {
	k := 0
	stroke_t: f32
	defer s.key_move = 0
	for t := f32(0); t < secs; t += DT {
		b := &s.ball
		if past_chunk(s, x0, y0) do return true, wounds
		if s.life.dying do return false, wounds
		before := s.life.wounds
		defer if s.life.wounds > before do wounds += 1
		for k < len(pts) && linalg.length(Vec2{x0, y0} + pts[k] - b.pos) < 1.2 do k += 1
		if k >= len(pts) {
			s.key_move = 1
			stroke_t += DT
			if b.in_water && stroke_t > 0.3 {
				stroke_t = 0
				game.handle_gesture(s, {kind = .Swipe, dir = {0.7071, -0.7071}, len = 1000})
			}
			if b.grounded && inside_solid(s, {b.pos.x + 1.2, b.pos.y}) do game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
			game.tick(s, DT)
			continue
		}
		if trace && int(t / DT + 0.5) % 15 == 0 do fmt.println("#", k, b.pos - {x0, y0}, b.vel, b.in_water, s.life.swirl)
		d := Vec2{x0, y0} + pts[k] - b.pos
		s.key_move = abs(d.x) > 0.4 ? math.sign(d.x) : 0
		stroke_t += DT
		if b.in_water {
			if stroke_t > 0.3 {
				stroke_t = 0
				game.handle_gesture(s, {kind = .Swipe, dir = snap8(d), len = 1000})
			}
			if shock {
				near := false
				for e in s.enemies do if e.alive && e.fish && e.stun == 0 && linalg.length(e.pos - b.pos) < 2.8 do near = true
				for q in s.room.blocks[:s.room.block_n] {
					if !q.gone && (q.kind == .Breakable || q.kind == .Crystal) && linalg.length(game.closest_point(q.rect, b.pos) - b.pos) < 2 do near = true
				}
				for f in s.room.flows[:s.room.flow_n] {
					if f.kind == .Vortex && f.blow <= 0 && linalg.length(b.pos - Vec2{f.area.x + f.area.w * 0.5, f.area.y + f.area.h * 0.5}) < 2 do near = true
				}
				if near do game.shock(s)
			}
		}
		game.tick(s, DT)
	}
	return false, wounds
}

GROTTO_ROUTE := []Vec2{{2, 3}, {2, 16.5}, {6, 16.5}, {16, 17}, {24, 24.5}, {29.5, 24}, {30, 3}, {31.5, 1}}

// [21 Shock, teach] The sealed grotto: the current carries you in, the
// crystals hold till a Shock, and there's no swimming back out.
@(test)
zone3_sealed_grotto :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "sealed grotto")
	ok, _ := z3_swim(s, x0, y0, GROTTO_ROUTE, false, 25)
	testing.expect(t, !ok, "without a Shock: shut in")
	inside := s.ball.pos.x > x0 + 14 && s.ball.pos.x < x0 + 26 && s.ball.pos.y > y0 + 14
	testing.expectf(t, inside, "...in the grotto (at %v)", s.ball.pos - {x0, y0})
	x0, y0 = teach_with(s, "sealed grotto")
	ok, _ = z3_swim(s, x0, y0, GROTTO_ROUTE, true)
	testing.expectf(t, ok, "a Shock at the plug: out (at %v)", s.ball.pos - {x0, y0})
}

// ...and once in, the current won't let you swim back out.
@(test)
zone3_grotto_no_way_back :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "sealed grotto")
	z3_swim(s, x0, y0, GROTTO_ROUTE[:4], false, 6)
	testing.expectf(t, s.ball.pos.x > x0 + 14, "in the grotto (at %v)", s.ball.pos - {x0, y0})
	ok, _ := z3_swim(s, x0, y0, {{6, 16.5}, {2, 16.5}, {2, 3}}, false, 15)
	testing.expectf(t, !ok && s.ball.pos.x > x0 + 6, "the current holds you in (at %v)", s.ball.pos - {x0, y0})
}

NIBBLY_ROUTE := []Vec2{{2, 3}, {2, 21}, {5, 21}, {31, 21}, {32, 3}, {33.5, 1}}

// [21 Shock, test] The Nibbly tunnel: no way round it. Without a Shock it
// bites; frozen, you slip past unhurt.
@(test)
zone3_nibbly_tunnel :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "nibbly tunnel")
	ok, wounds := z3_swim(s, x0, y0, NIBBLY_ROUTE, false)
	testing.expectf(t, !ok || wounds > 0, "without a Shock: bitten (ok %v, wounds %v)", ok, wounds)
	x0, y0 = teach_with(s, "nibbly tunnel")
	ok, wounds = z3_swim(s, x0, y0, NIBBLY_ROUTE, true)
	testing.expectf(t, ok && wounds == 0, "a Shock: past unhurt (ok %v, wounds %v, at %v)", ok, wounds, s.ball.pos - {x0, y0})
}

DOOR_ROUTE := []Vec2{{2, 3}, {2, 18}, {6, 18}, {12, 18}, {26, 18}, {29.5, 3}, {31.5, 1}}

// [21 Shock, twist] The vortex door: it pulls you in and (held in its eye)
// flushes you back; a Shock inside blows you out, and on through the door.
@(test)
zone3_vortex_door :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "vortex door")
	ok, _ := z3_swim(s, x0, y0, DOOR_ROUTE, false, 30)
	testing.expectf(t, !ok, "without a Shock: no way through (at %v)", s.ball.pos - {x0, y0})
	for route in ([][]Vec2{{{2, 3}, {2, 15.6}, {6, 15.6}, {26, 15.6}, {29.5, 3}, {31.5, 1}}, {{2, 3}, {2, 20.4}, {6, 20.4}, {26, 20.4}, {29.5, 3}, {31.5, 1}}}) {
		x0, y0 = teach_with(s, "vortex door")
		ok, _ = z3_swim(s, x0, y0, route, false, 30)
		testing.expectf(t, !ok, "nor hugging the rock (%v)", route[1])
	}
	x0, y0 = teach_with(s, "vortex door")
	ok, _ = z3_swim(s, x0, y0, DOOR_ROUTE, true)
	testing.expectf(t, ok, "a Shock in it: blown out, through the door (at %v)", s.ball.pos - {x0, y0})
}

// The vortex's eye flushes you back, like a pit (Mark).
@(test)
zone3_vortex_flushes :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "vortex door")
	s.ball.pos = {x0 + game.DOOR_VX, y0 + game.DOOR_TOP + game.DOOR_H * 0.5}
	flushed := false
	for _ in 0 ..< 600 {
		game.tick(s, DT)
		if s.life.dying {
			flushed = true
			break
		}
	}
	testing.expect(t, flushed, "held in its eye: flushed")
}

// [zone 3] The main run's zone 3 is the lessons, in order, and the lake
// is still one body of water (no air between its rooms).
@(test)
zone3_is_the_lessons :: proc(t: ^testing.T) {
	a, n := game.level_plan(game.MAIN_RUN)
	want := []string{"lake shore", "sealed grotto", "lake basin", "nibbly tunnel", "lake post", "shock gate", "diving bell", "vortex door", "lake exit", "checkpoint"}
	first := -1
	for p, i in a[:n] do if game.CHUNKS[p.chunk].name == "lake shore" {
		first = i
		break
	}
	if !testing.expect(t, first > 0, "the lake shore is in the run") do return
	for w, i in want do testing.expectf(t, game.CHUNKS[a[first + i].chunk].name == w, "zone 3 step %v: %v (got %v)", i, w, game.CHUNKS[a[first + i].chunk].name)
	s := setup({20, 29.5})
	defer free(s)
	game.start_level(s, game.MAIN_RUN)
	lv := &s.level
	x0, x1, y: f32
	for p in lv.placed[:lv.n] {
		c := game.CHUNKS[p.chunk]
		if c.name == "lake shore" do x0, y = p.x + 11, p.y + 6
		if c.name == "lake exit" do x1 = p.x + 13
	}
	for x := x0; x < x1; x += 0.5 {
		q := Vec2{x, y + game.LAKE_BED - 1}
		_, wet := game.water_at(s, q)
		if !wet && !inside_solid(s, q) {
			testing.expectf(t, false, "air in the lake at %v", q)
			return
		}
	}
}

// The breather and the checkpoint: a plain swim gets through (Shocking
// the basin's Nibblies), and the lake post is a checkpoint you touch.
@(test)
zone3_basin_and_post :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "lake basin")
	ok, _ := z3_swim(s, x0, y0, {{2, 3}, {8, 4}, {30, 4}, {33, 1}}, true)
	testing.expectf(t, ok, "the basin (at %v)", s.ball.pos - {x0, y0})
	x0, y0 = teach_with(s, "lake post")
	ok, _ = z3_swim(s, x0, y0, {{2, 2}, {5, 1}, {7.5, -0.45}, {13, -0.45}, {17, 2}, {19, 1}}, false)
	testing.expectf(t, ok && s.life.checkpoint > 0, "the post: touched, and on (ok %v, cp %v, at %v)", ok, s.life.checkpoint, s.ball.pos - {x0, y0})
}

// Shock crystals: a stroke into them does nothing; they glow while a Shock
// charges; a Shock breaks them (other attacks never do).
@(test)
zone3_crystals :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "sealed grotto")
	n := 0
	for q in s.room.blocks[:s.room.block_n] do if q.kind == .Crystal do n += 1
	testing.expect(t, n > 0, "crystals placed")
	s.ball.pos, s.ball.vel = {x0 + 25.3, y0 + 24}, {}
	for _ in 0 ..< 3 {
		game.handle_gesture(s, {kind = .Swipe, dir = {1, 0}, len = 1000})
		run(s, 0.4)
	}
	broken := 0
	for q in s.room.blocks[:s.room.block_n] do if q.kind == .Crystal && q.gone do broken += 1
	testing.expect(t, broken == 0, "strokes bounce off")
	testing.expect(t, game.crystal_glow(s) == 0, "dark at rest")
	s.ball.shock_finger = 99
	testing.expect(t, game.crystal_glow(s) > 0.3, "a Shock charging lights them")
	s.ball.shock_finger = 0
	s.ball.pos = {x0 + 25.3, y0 + 24}
	game.shock(s)
	for q in s.room.blocks[:s.room.block_n] do if q.kind == .Crystal && q.gone do broken += 1
	testing.expect(t, broken == n, "a Shock breaks them all")
}

// Mark swam straight through the vortex (2026-12-17): darting with chained
// strokes as fast as they come, along the middle or hugging either wall,
// it still catches you, and once it has you strokes do nothing.
@(test)
zone3_vortex_no_darting_past :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	for y in ([]f32{game.DOOR_TOP + 0.6, game.DOOR_TOP + game.DOOR_H * 0.5, game.DOOR_TOP + game.DOOR_H - 0.6}) {
		x0, y0 := teach_with(s, "vortex door")
		s.ball.pos, s.ball.vel = {x0 + 5, y0 + y}, {}
		caught := false
		for _ in 0 ..< 480 {
			if s.life.dying do break
			s.key_move = 1
			if s.ball.stroke_cd == 0 do game.handle_gesture(s, {kind = .Swipe, dir = {1, 0}, len = 1000})
			game.tick(s, DT)
			if s.ball.vortex > 0 do caught = true
			if s.ball.pos.x > x0 + 24 do break
		}
		s.key_move = 0
		testing.expectf(t, caught && s.ball.pos.x < x0 + 21, "darting along y %v: caught, not through (at %v)", y, s.ball.pos - {x0, y0})
	}
}

// Caught, a Shock blasts you out the way you came in: on through the door.
@(test)
zone3_vortex_shock_shoots_through :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "vortex door")
	s.ball.pos, s.ball.vel = {x0 + 7, y0 + game.DOOR_TOP + game.DOOR_H * 0.5}, {4, 0}
	for _ in 0 ..< 120 {
		game.tick(s, DT)
		if s.ball.vortex > 0 do break
	}
	if !testing.expect(t, s.ball.vortex > 0, "caught") do return
	for _ in 0 ..< 30 do game.tick(s, DT)
	testing.expect(t, game.shock(s), "a Shock")
	through := false
	s.key_move = 1 // (and on: swimming)
	defer s.key_move = 0
	for _ in 0 ..< 120 {
		game.tick(s, DT)
		if s.ball.pos.x > x0 + 23.5 do through = true
	}
	testing.expectf(t, through && !s.life.dying && s.ball.vortex == 0, "shot out through the door (at %v)", s.ball.pos - {x0, y0})
}
