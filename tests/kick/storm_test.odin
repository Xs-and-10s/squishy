// Zone 4, the Storm works (level.odin): tall rooms of machinery.
package kick_test

import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:testing"

import game "../../src/game"

// A level of the storm gate, one Storm room (which way round) and the goal,
// with the disc (the Cliffs gave it); the room's left edge and entry floor.
storm_with :: proc(s: ^game.State, room: string, flip := false) -> (x0, y0: f32) {
	ids := []int{game.chunk_index("start"), game.chunk_index("storm gate"), game.chunk_index(room), game.chunk_index("storm lift"), game.chunk_index("goal")}
	game.start_level_with(s, ids, {false, false, flip, false, false})
	s.level.has_disc = true
	p := s.level.placed[2]
	return p.x, p.y
}

// A kick at the nearest enemy close by (snapped to the 8 swipe
// directions, like a thumb), if there's one; true if it kicked.
fend_off :: proc(s: ^game.State) -> bool {
	b := &s.ball
	best: Vec2
	best_d := f32(2.2)
	for e in s.enemies {
		if !e.alive || e.fish do continue
		d := linalg.length(e.pos - b.pos)
		if d < best_d do best, best_d = e.pos - b.pos, d
	}
	if best == {} do return false
	a := math.round(math.atan2(best.y, best.x) / (math.PI / 4)) * (math.PI / 4)
	game.handle_gesture(s, {kind = .Swipe, dir = {math.cos(a), math.sin(a)}, len = 60})
	return true
}

// A route step: a point to reach (from the room's left edge and entry
// floor), and what to do there.
Step :: struct {
	p:   Vec2,
	act: u8, // 0: go on; 'T' thump (Hang Tap + S); 'S' swipe up (a spring's boost); 'D' the disc (flat); 'W' wait t s (still); 'P' down through a plank; 'J' jump straight up; 'H' Hang Tap N
	t:   f32,
}

// A land bot: heads for each step in turn (holding toward it; on the
// ground, a full jump toward it when it's above; near the top of a jump, a
// double jump toward it), does its act there, then holds right to the goal.
route_bot :: proc(s: ^game.State, x0, y0: f32, steps: []Step, secs: f32, trace := false) -> bool {
	k := 0
	wait: f32
	cool: f32
	for t := f32(0); t < secs; t += DT {
		b := &s.ball
		if s.level.done || b.pos.x > s.level.goal.x do return true
		cool = max(cool - DT, 0)
		if trace && int(t / DT + 0.5) % 8 == 0 do fmt.println("#", k, b.pos - {x0, y0}, b.vel, b.grounded, s.room.channel[.Red])
		if s.life.dying {
			game.tick(s, DT)
			continue
		}
		if wait > 0 {
			// Waiting (a ride): still, wherever it takes you, kicking any
			// enemy that comes close (the lift's red Flits).
			wait -= DT
			s.key_move = abs(b.vel.x) > 0.5 && b.ride != 0 ? -math.sign(b.vel.x) : 0 // (braking: came on at a run)
			if cool == 0 && fend_off(s) do cool = 0.25
			game.tick(s, DT)
			continue
		}
		if k < len(steps) {
			st := steps[k]
			target := Vec2{x0, y0} + st.p
			d := target - b.pos
			if abs(d.x) < 0.7 && abs(d.y) < 1.0 && (st.act != 'J' || b.grounded) {
				switch st.act {
				case 'T':
					game.start_hang(s)
					game.handle_gesture(s, {kind = .Swipe, dir = {0, 1}, len = 1000})
				case 'S':
					game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
				case 'D':
					game.spin(s, 0)
				case 'H':
					game.start_hang(s)
					for _ in 0 ..< 6 do game.tick(s, DT)
					game.swipe(s, {0, -1}) // Hang Tap N
				case 'J':
					game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000}) // straight up (then drift to the next)
					cool = 0.2
				case 'P':
					game.handle_gesture(s, {kind = .Swipe, dir = {0, 1}, len = 1000}) // down through a plank
				case 'W':
					wait = st.t
				}
				k += 1
				game.tick(s, DT)
				continue
			}
			s.key_move = abs(d.x) > 0.3 ? math.sign(d.x) : 0
			if b.form == .Disc {
				// Riding up: hold still till over the target, then steer.
				s.key_move = b.pos.y < target.y + 0.5 ? math.sign(d.x) : 0
			} else if b.grounded && d.y < -0.8 && cool == 0 {
				cool = 0.2
				dir := abs(d.x) < 1.5 ? Vec2{0, -1} : Vec2{math.sign(d.x) * 0.7071, -0.7071}
				game.handle_gesture(s, {kind = .Swipe, dir = dir, len = 1000})
			} else if !b.grounded && d.y < -1 && !b.used_double && b.vel.y > -3 && cool == 0 {
				cool = 0.2
				dir := abs(d.x) < 1.5 ? Vec2{0, -1} : Vec2{math.sign(d.x) * 0.7071, -0.7071}
				game.handle_gesture(s, {kind = .Swipe, dir = dir, len = 1000})
			}
		} else {
			s.key_move = 1
			if b.grounded && inside_solid(s, {b.pos.x + 1.2, b.pos.y}) do game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
		}
		game.tick(s, DT)
	}
	return false
}

// Each Storm room's route (unflipped; the flippable ones are mirror-even:
// the flipped route is mirrored).
storm_route :: proc(room: string) -> (out: [12]Step, n: int) {
	steps: []Step
	switch room {
	case "switch tower":
		// Onto the blue step, jump into the switch (blue goes, red comes),
		// double jump to the red step, up to the ledge.
		steps = {{p = {8, -3.5}}, {p = {8, -6.6}}, {p = {14, -9.5}}, {p = {21, -14.5}}}
	case "button sprint":
		steps = {{p = {4, -0.5}}, {p = {9, -3.5}}, {p = {13, -6.5}}, {p = {17, -9.5}}, {p = {23, -12.5}}}
	case "thump door":
		steps = {{p = {6, -0.5}}, {p = {6, -3}, act = 'T'}, {p = {11.5, -2.5}}, {p = {17.5, -1}, act = 'S'}, {p = {17.5, -8}, act = 'H'}, {p = {24, -game.THUMP_UP - 0.5}}}
	case "wind shaft":
		steps = {{p = {10.5, -3}, act = 'D'}, {p = {18, -14.5}}}
	case "belt works":
		steps = {{p = {4, -0.5}}, {p = {10, -1.5}}, {p = {17.5, -2.5}}, {p = {23, -1.8}}, {p = {31, -0.5}}}
	case "ghost stairs":
		steps = {{p = {7.25, -3}}, {p = {11.25, -5.5}}, {p = {15.25, -8}}, {p = {21, -10.5}}}
	case "storm deck":
		// (Over the yellow Flit by the last cloud: a jump up off the middle
		// one, drifting on, lands on it or past it.)
		steps = {{p = {8.5, -2.5}}, {p = {15, -4.5}}, {p = {16.2, -4.5}, act = 'J'}, {p = {21.5, -2.5}}, {p = {27, -0.5}}}
	}
	for st in steps {
		out[n] = st
		n += 1
	}
	return
}

// [storm] Every Storm room, both ways round where it turns: the route bot
// works its machinery (the switch, the button, the thump plate and the
// spring, the disc in the updraft, belts, ghost blocks, dark clouds) and
// reaches the goal.
@(test)
route_bot_climbs_each_storm_room :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	for c in game.CHUNKS {
		if c.zone != .Storm || c.kind != .Plain do continue
		for flip in ([]bool{false, true}) {
			if flip && !c.flippable do continue
			x0, y0 := storm_with(s, c.name, flip)
			steps, n := storm_route(c.name)
			if flip {
				// Mirrored, and taken the other way along.
				for &st in steps[:n] do st.p.x = c.w - st.p.x
				for i in 0 ..< n / 2 do steps[i], steps[n - 1 - i] = steps[n - 1 - i], steps[i]
			}
			// Then the lift: on, wait, off at the top.
			lift := Vec2{s.level.placed[3].x, s.level.placed[3].y} - {x0, y0}
			steps[n] = {p = lift + {10.5, -1}, act = 'W', t = 6.6} // (the whole ride, kicking the red Flits off)
			steps[n + 1] = {p = lift + {16, -12.5}}
			n += 2
			testing.expectf(t, route_bot(s, x0, y0, steps[:n], 40), "%v (flip %v): the bot stuck at %v (room at %v)", c.name, flip, s.ball.pos - {x0, y0}, Vec2{x0, y0})
		}
	}
}

// [storm] The switch tower: bonking the switch from the blue step takes
// the blue step away and brings the red one (it starts the other way).
@(test)
switch_tower_flips :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := storm_with(s, "switch tower")
	testing.expect(t, inside_solid(s, {x0 + 8, y0 - 2.5}) && !inside_solid(s, {x0 + 14, y0 - 8.5}), "blue there, red not")
	s.ball.pos, s.ball.vel, s.ball.grounded = {x0 + 8, y0 - 3.5}, {}, true
	run(s, 0.1)
	game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
	run(s, 0.4)
	testing.expect(t, !inside_solid(s, {x0 + 8, y0 - 2.5}) && inside_solid(s, {x0 + 14, y0 - 8.5}), "red there, blue gone")
}

// [storm] The thump door: a plain landing on the plate does nothing; a
// thump takes the lid off the spring for good.
@(test)
thump_door_opens :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := storm_with(s, "thump door")
	lid := Vec2{x0 + 17.5, y0 - 1}
	s.ball.pos, s.ball.vel, s.ball.grounded = {x0 + 6, y0 - 3}, {}, false
	run(s, 0.6)
	testing.expect(t, inside_solid(s, lid), "a plain landing: the lid stays")
	s.ball.pos, s.ball.vel, s.ball.grounded = {x0 + 6, y0 - 3}, {}, false
	game.start_hang(s)
	game.handle_gesture(s, {kind = .Swipe, dir = {0, 1}, len = 1000})
	run(s, 1.5)
	testing.expect(t, !inside_solid(s, lid), "the thump: the lid is gone")
}

// [storm] The Storm works is the fourth zone, behind its gate, and it
// climbs: its rooms end well above its door, never one twice.
@(test)
storm_works_climbs :: proc(t: ^testing.T) {
	climbed := 0
	for seed in u32(1) ..= 100 {
		placed, n := game.level_plan(seed)
		gate_y, end_y: f32
		seen: bit_set[0 ..< 128]
		rooms := 0
		for p in placed[:n] {
			c := game.CHUNKS[p.chunk]
			if c.name == "storm gate" do gate_y = p.y
			if c.zone == .Storm && c.kind == .Plain {
				testing.expectf(t, p.chunk not_in seen, "seed %v: %v twice", seed, c.name)
				seen += {p.chunk}
				rooms += 1
				end_y = p.y + (p.flip ? -c.rise : c.rise)
			}
		}
		testing.expectf(t, rooms == game.LEVEL_PLAIN_PER_ZONE, "seed %v: %v Storm rooms", seed, rooms)
		if gate_y - end_y >= 20 do climbed += 1
	}
	testing.expectf(t, climbed > 60, "most Storm works climb 20 u or more (%v of 100)", climbed)
}

_ :: linalg

// [storm] The thump door with a thumb: jump over the plate, tap the column
// (the Hang Tap), swipe S: the thump lands on the plate and the lid over
// the spring is gone.
@(test)
phone_thump_door :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	x0, y0 := storm_with(s, "thump door")
	lid := Vec2{x0 + 17.5, y0 - 1}
	s.ball.pos, s.ball.vel, s.ball.grounded = {x0 + 6, y0 - 0.5}, {}, true
	for _ in 0 ..< 10 do thumb_frame(s)
	j := thumb_down(s, 1, ball_pt(s) + {60, 140})
	thumb_move(&j, {0, -120}, 6)
	thumb_up(&j)
	for i := 0; i < 60 && s.ball.vel.y < 0; i += 1 do thumb_frame(s)
	tap := thumb_down(s, 2, ball_pt(s) + {0, 140})
	for _ in 0 ..< 3 do thumb_frame(s)
	thumb_up(&tap)
	for _ in 0 ..< 8 do thumb_frame(s)
	sw := thumb_down(s, 3, ball_pt(s) + {0, 140})
	thumb_move(&sw, {0, 90}, 5)
	thumb_up(&sw)
	for _ in 0 ..< 90 do thumb_frame(s)
	testing.expect_value(t, s.stats.kicks[.Thump], 1)
	testing.expect(t, !inside_solid(s, lid), "the lid is gone")
}
