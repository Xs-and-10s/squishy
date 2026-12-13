// Zone 3, the Lake, and Nibbly, its fish (enemy.odin fish_tick, level.odin).
package kick_test

import "core:math"
import "core:math/linalg"
import "core:testing"

import game "../../src/game"

Vec2 :: game.Vec2

// A level of the lake shore, one lake room (which way round), the lake
// exit and the goal; the room's world left edge and entry floor.
lake_with :: proc(s: ^game.State, room: string, flip := false) -> (x0, y0: f32) {
	ids := []int{game.chunk_index("start"), game.chunk_index("lake shore"), game.chunk_index(room), game.chunk_index("lake exit"), game.chunk_index("goal")}
	game.start_level_with(s, ids, {false, false, flip, false, false})
	p := s.level.placed[2]
	return p.x, p.y
}

// The Nibbly nearest p.
fish_near :: proc(s: ^game.State, p: Vec2) -> ^game.Enemy {
	best: ^game.Enemy
	for &e in s.enemies do if e.alive && e.fish && (best == nil || linalg.length(e.pos - p) < linalg.length(best.pos - p)) do best = &e
	return best
}

// A direction snapped to the 8 a swipe makes.
snap8 :: proc(d: Vec2) -> Vec2 {
	a := math.round(math.atan2(d.y, d.x) / (math.PI / 4)) * (math.PI / 4)
	v := Vec2{math.cos(a), math.sin(a)}
	if abs(v.x) < 0.01 do v.x = 0
	if abs(v.y) < 0.01 do v.y = 0
	return v
}

// A swim bot: follows waypoints (world), then holds right to the goal.
// In water it holds toward the next point and strokes that way every
// 0.3 s (at the surface, toward a point above it: a hop); it Shocks a
// Nibbly that comes near, and breakable blocks in reach. In the air,
// toward a point well above, it double jumps. Returns whether it reached
// the goal.
swim_bot :: proc(s: ^game.State, route: []Vec2, secs: f32) -> bool {
	k := 0
	stroke_t: f32
	for t := f32(0); t < secs; t += DT {
		b := &s.ball
		if s.level.done || b.pos.x > s.level.goal.x do return true
		if s.life.dying {
			game.tick(s, DT)
			continue
		}
		for k < len(route) && linalg.length(route[k] - b.pos) < 1.3 do k += 1
		if k >= len(route) {
			s.key_move = 1
			if b.grounded && inside_solid(s, {b.pos.x + 1.2, b.pos.y}) do game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
			game.tick(s, DT)
			continue
		}
		d := route[k] - b.pos
		s.key_move = abs(d.x) > 0.4 ? math.sign(d.x) : 0
		stroke_t += DT
		if b.in_water {
			if stroke_t > 0.3 {
				stroke_t = 0
				game.handle_gesture(s, {kind = .Swipe, dir = snap8(d), len = 1000})
			}
			shock := false
			for e in s.enemies do if e.alive && e.fish && e.stun == 0 && linalg.length(e.pos - b.pos) < 2.8 do shock = true
			for q in s.room.blocks[:s.room.block_n] {
				if !q.gone && q.kind == .Breakable && linalg.length(game.closest_point(q.rect, b.pos) - b.pos) < 2 do shock = true
			}
			if game.vortex_eye(s) do shock = true // (held in a vortex's eye: blow out)
			if shock do game.shock(s)
		} else if !b.grounded && d.y < -1.5 && !b.used_double && b.vel.y > -4 && stroke_t > 0.15 {
			stroke_t = 0
			dir := snap8(d)
			if dir.y >= 0 do dir = {math.sign(d.x) * 0.7071, -0.7071}
			game.handle_gesture(s, {kind = .Swipe, dir = dir, len = 1000})
		}
		game.tick(s, DT)
	}
	return false
}

// A route through a lake room (points from its left edge and entry floor),
// for each way round.
lake_route :: proc(room: string, flip: bool) -> (out: [8]Vec2, n: int) {
	pts: []Vec2
	switch room {
	case "rock gate":
		pts = flip ? {{14, 24}, {16.5, 24}, {30, 8}} : {{8, 17}, {17.5, 23}, {30, 8}}
	case "river tunnel":
		pts = flip ? {{2, 5}, {38, 5}} : {{3, 18}, {36, 20}, {39, 6}}
	case "vortex garden":
		pts = flip ? {{3, 21}, {12, 21}, {20, 3}, {38, 2}} : {{4, 16}, {9, 20}, {28, 21}, {33, 22}, {38, 8}}
	case "whirlpool drop":
		pts = flip ? {{3, 24}, {14.5, 24.5}, {20, 23}, {34, 3}} : {{10, 3}, {21.5, 24.5}, {28, 10}, {35, 3}}
	case "shock gate":
		pts = {{14, 24}, {17.5, 24.5}, {24, 22}, {30, 5}}
	case "diving bell":
		pts = flip ? {{5, 11.5}, {9, 11.2}, {13, 11.2}, {20, 22}, {27, 22}, {34, 8}} : {{6, 22}, {13, 22}, {20, 19}, {29, 11.5}, {35, 8}}
	}
	for p in pts {
		out[n] = p
		n += 1
	}
	return
}

// [lake] Every lake room, both ways round, between the shore and the exit:
// the swim bot follows its route through, Shocking what's in the way,
// rides the exit's fountain up and reaches the goal.
@(test)
swim_bot_crosses_each_lake_room :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	for c in game.CHUNKS {
		if !c.wet || c.kind == .Lesson do continue // (the main run's lessons: zone3_test.odin)
		for flip in ([]bool{false, true}) {
			if flip && !c.flippable do continue
			x0, y0 := lake_with(s, c.name, flip)
			shore, exit := s.level.placed[1], s.level.placed[3]
			route: [24]Vec2
			n := 0
			add :: proc(r: ^[24]Vec2, n: ^int, p: Vec2) {r[n^] = p; n^ += 1}
			add(&route, &n, {shore.x + 20, shore.y + 21})
			pts, m := lake_route(c.name, flip)
			for p in pts[:m] do add(&route, &n, Vec2{x0, y0} + p)
			add(&route, &n, {exit.x + 6, exit.y + 18}) // into the upwelling
			add(&route, &n, {exit.x + 11.5, exit.y - 4}) // up the fountain
			add(&route, &n, {exit.x + 18, exit.y - 6.5}) // onto the bank
			testing.expectf(t, swim_bot(s, route[:n], 90), "%v (flip %v): the bot stuck at %v (room at %v)", c.name, flip, s.ball.pos, Vec2{x0, y0})
		}
	}
}

// [lake] The Lake is one body of water: from the shore's water to the
// exit's (four rooms, never one twice), every point just under the surface and just over the seabed is
// water or rock, never air (no seams between rooms).
@(test)
lake_is_one_body :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	for seed in u32(1) ..= 60 {
		game.start_level(s, seed)
		lv := &s.level
		x0, x1, y: f32
		rooms: bit_set[0 ..< 128]
		n := 0
		for p in lv.placed[:lv.n] {
			c := game.CHUNKS[p.chunk]
			if c.wet {
				testing.expectf(t, p.chunk not_in rooms, "seed %v: %v twice", seed, c.name)
				rooms += {p.chunk}
				n += 1
			}
			if c.name == "lake shore" do x0, y = p.x + 11, p.y + 6
			if c.name == "lake exit" do x1 = p.x + 13
		}
		testing.expectf(t, n == game.LEVEL_PLAIN_PER_ZONE, "seed %v: %v lake rooms", seed, n)
		if !testing.expectf(t, x1 > x0 + 100, "seed %v: a lake (%v..%v)", seed, x0, x1) do return
		for x := x0; x < x1; x += 0.5 {
			for dy in ([]f32{1.5, game.LAKE_BED - 1}) {
				q := Vec2{x, y + dy}
				_, wet := game.water_at(s, q)
				if !wet && !inside_solid(s, q) {
					testing.expectf(t, false, "seed %v: air in the lake at %v", seed, q)
					return
				}
			}
		}
	}
}

// [fish] In its water Nibbly swims after Squishy, and touching it hurts;
// when he's out of the water it drifts home, and it never leaves the water.
@(test)
fish_chases_and_hurts :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := lake_with(s, "rock gate")
	f := fish_near(s, {x0 + 25, y0 + 20})
	if !testing.expect(t, f != nil, "a Nibbly") do return
	s.ball.pos, s.ball.vel, s.ball.grounded = f.home + {5, -1}, {}, false
	d0 := linalg.length(f.pos - s.ball.pos)
	run(s, 1)
	testing.expectf(t, linalg.length(f.pos - s.ball.pos) < d0 - 1.5, "it swims at you (%v → %v)", d0, linalg.length(f.pos - s.ball.pos))
	run(s, 2)
	testing.expect(t, s.life.wounds >= 1, "touching it hurts")
	x0, y0 = lake_with(s, "rock gate")
	f = fish_near(s, {x0 + 25, y0 + 20})
	f.pos = f.home + {-3, 0.7}
	for _ in 0 ..< 300 {
		game.tick(s, DT)
		_, wet := game.water_at(s, f.pos)
		testing.expect(t, wet, "in the water")
	}
	testing.expectf(t, linalg.length(f.pos - f.home) < 0.5, "home again (%v, home %v)", f.pos, f.home)
	testing.expect_value(t, s.life.wounds, 0)
}

// [fish] A thumb Shock in the water freezes Nibbly for enemy.fish_stun s:
// it doesn't move, and you swim through it unhurt. It thaws and chases
// again. Nothing defeats it: not the Shock, not a hit.
@(test)
phone_shock_freezes_a_fish :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	x0, y0 := lake_with(s, "rock gate")
	f := fish_near(s, {x0 + 25, y0 + 20})
	if !testing.expect(t, f != nil, "a Nibbly") do return
	s.ball.pos, s.ball.vel, s.ball.grounded = f.pos + {-1.8, 0}, {}, false
	for _ in 0 ..< 3 do thumb_frame(s)
	testing.expect(t, s.ball.in_water, "in the water")
	col := thumb_down(s, 1, ball_pt(s))
	thumb_up(&col)
	testing.expect_value(t, s.stats.kicks[.Shock], 1)
	testing.expect(t, f.alive && f.stun > 6, "frozen, not defeated")
	for _ in 0 ..< 20 do thumb_frame(s)
	at := f.pos
	s.ball.pos, s.ball.vel = f.pos + {-0.3, 0}, {}
	for _ in 0 ..< 60 do thumb_frame(s)
	testing.expectf(t, abs(f.pos.x - at.x) < 0.3, "it stays put sideways (moved %v)", f.pos - at)
	testing.expectf(t, f.pos.y <= at.y + 0.01, "it only floats up, belly-up (juice.fish_float; %v)", f.pos - at)
	testing.expect_value(t, s.life.wounds, 0)
	idx := 0
	for &e, i in s.enemies do if &e == f do idx = i
	game.hit_enemy(s, idx, {1, 0})
	testing.expect(t, f.alive, "a hit doesn't defeat it")
	s.ball.pos = f.pos + {4, 0}
	for _ in 0 ..< int(s.tuning.enemy.fish_stun * 60) do thumb_frame(s)
	testing.expect(t, f.stun == 0, "thawed")
	d0 := linalg.length(f.pos - s.ball.pos)
	for _ in 0 ..< 30 do thumb_frame(s)
	testing.expectf(t, linalg.length(f.pos - s.ball.pos) < d0, "chasing again")
}

// [fish] Kicks never target Nibbly.
@(test)
kicks_skip_fish :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := lake_with(s, "rock gate")
	f := fish_near(s, {x0 + 25, y0 + 20})
	s.ball.pos = f.pos + {-1.2, 0}
	testing.expect_value(t, game.find_enemy(s, {1, 0}), -1)
}

// [lake] The shock gate: a thumb Shock by the plug breaks it and freezes
// the Nibbly guarding it, and the way under the wall is open.
@(test)
phone_shock_gate_opens :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	x0, y0 := lake_with(s, "shock gate")
	f := fish_near(s, {x0 + 12, y0 + 21})
	s.ball.pos, s.ball.vel, s.ball.grounded = {x0 + 14.6, y0 + 24.5}, {}, false
	f.pos = {x0 + 13, y0 + 22.5}
	for _ in 0 ..< 3 do thumb_frame(s)
	testing.expect(t, inside_solid(s, {x0 + 17.5, y0 + 24.5}), "plugged")
	col := thumb_down(s, 1, ball_pt(s))
	thumb_up(&col)
	testing.expect(t, !inside_solid(s, {x0 + 17.5, y0 + 24.5}), "the plug is broken")
	testing.expect(t, f.stun > 0, "the Nibbly is frozen")
}

// [lake] The diving bell: inside it there's air over its water line, and
// the doorway in the rock wall is open.
@(test)
diving_bell_has_air :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := lake_with(s, "diving bell")
	_, wet := game.water_at(s, {x0 + 20, y0 + 12})
	testing.expect(t, !wet && !inside_solid(s, {x0 + 20, y0 + 12}), "air in the bell")
	_, wet = game.water_at(s, {x0 + 20, y0 + 20})
	testing.expect(t, wet, "water under its line")
	testing.expect(t, !inside_solid(s, {x0 + 29, y0 + 11.5}), "the doorway")
}
