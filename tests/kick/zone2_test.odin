// Zone 2, the Cliffs' lessons (level.odin, the playtest plan): the disc
// and the dashes. Like zone 1's: where the basic bot could skip a lesson,
// it must fail there, and the move's own route must pass.
package kick_test

import "core:math"
import "core:testing"

import game "../../src/game"

// [zone 2] The main run's zone 2 is the lessons, in order.
@(test)
zone2_is_the_lessons :: proc(t: ^testing.T) {
	a, n := game.level_plan(game.MAIN_RUN)
	want := []string{"shrine well", "crawl wall", "cliff post", "low roof canyon", "cliff post", "canyon glide", "cliff post", "dash wall", "smoothie drop", "cliff post", "wind bridge", "checkpoint"}
	first := -1
	for p, i in a[:n] do if game.CHUNKS[p.chunk].name == "shrine well" {
		first = i
		break
	}
	testing.expect(t, first > 0, "the shrine well is in the run")
	if first < 0 do return
	for w, i in want do testing.expectf(t, game.CHUNKS[a[first + i].chunk].name == w, "zone 2 step %v: %v (got %v)", i, w, game.CHUNKS[a[first + i].chunk].name)
}

// [15 disc] Up the shrine's well: only the flat disc in its updraft.
@(test)
zone2_shrine_well :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "shrine well")
	testing.expect(t, !basic_bot(s, x0, y0, 15), "the basic bot can't climb out")
	x0, y0 = teach_with(s, "shrine well")
	testing.expect(t, disc_up_bot(s, x0, y0, 11, -17, 20), "the disc rides the updraft out")
}

// The disc's show: taking it stops you, rolls a step east, jumps, goes
// flat disc (slow motion) and back, lands, and gives the controls back.
// Touches and the clock wait meanwhile.
@(test)
zone2_disc_show :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	ids := []int{game.chunk_index("start"), game.chunk_index("shrine well"), game.chunk_index("goal")}
	game.start_level_with(s, ids, {false, false, false})
	p := s.level.placed[1]
	x0, y0 := p.x, p.y
	s.ball.pos = {x0 + 6, y0 - 0.45}
	s.key_move = 1
	for i := 0; i < 240 && !s.level.has_disc; i += 1 do game.tick(s, DT)
	testing.expect(t, s.level.has_disc && s.level.show.on, "the pickup starts the show")
	clock := s.level.time
	was_disc, slowed := false, false
	ticks := 0
	for ; ticks < 1200 && s.level.show.on; ticks += 1 {
		game.handle_gesture(s, {kind = .None}) // (nothing)
		s.key_move = -1 // held west: ignored
		game.touch(s, {id = 77, phase = .Down, pos = {10, 10}})
		was_disc ||= s.ball.form == .Disc
		slowed ||= game.world_scale(s) < 0.5 && s.ball.hang_t <= 0
		game.tick(s, DT)
	}
	s.key_move = 0
	testing.expect(t, !s.level.show.on && ticks < 6 * 120, "it ends, in under 6 s")
	testing.expect(t, was_disc && slowed, "a flat disc, in slow motion")
	testing.expect(t, s.ball.form == .Ball && s.ball.pos.x > x0 + 10 && s.ball.pos.x < x0 + 14 && s.ball.pos.y > y0 - 2, "back down by the shrine, a ball")
	testing.expect(t, s.level.time - clock <= DT * 1.5, "the clock stopped meanwhile (but its last tick)")
	testing.expect(t, s.level.time < 1.5, "(it ran before)")
}

// [16 duck] The crawl wall: a duck slides under; the basic bot climbs over.
@(test)
zone2_crawl_wall :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "crawl wall")
	ok := false
	ducked := false
	s.key_move = 1
	for tt := f32(0); tt < 6 && !ok; tt += DT {
		ok = past_chunk(s, x0, y0)
		if !ducked && s.ball.grounded && s.ball.pos.x > x0 + 7 {
			game.spin(s, 0)
			ducked = true
		}
		game.tick(s, DT)
	}
	s.key_move = 0
	testing.expect(t, ok, "ducking slides through the crawlway")
	x0, y0 = teach_with(s, "crawl wall")
	testing.expect(t, z1_roll(s, x0, y0, 14, 3) == false, "a roll doesn't fit under")
}

CANYON_TAKEOFFS := []f32{10.5, 11, 11.5, 12, 12.5, 13, 13.5} // (3 u of runway to hop from)

// [11 air dash] The low roof canyon: a hop and a Hang Tap dash E fly under
// the spikes; rolling, a critical hop and the basic bot don't get across.
@(test)
zone2_low_roof_canyon :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	for cap in ([]f32{9, 14}) {
		x0, y0 := teach_with(s, "low roof canyon")
		testing.expectf(t, !z1_roll(s, x0, y0, cap, 6), "rolling at %v: no way across", cap)
		x0, y0 = teach_with(s, "low roof canyon")
		testing.expectf(t, !z1_roll(s, x0, y0, cap, 6, 13, 0), "a hop at %v: no way across", cap)
	}
	x0, y0 := teach_with(s, "low roof canyon")
	testing.expect(t, !basic_bot(s, x0, y0, 10), "the basic bot can't get across")
	for to in CANYON_TAKEOFFS {
		x0, y0 = teach_with(s, "low roof canyon")
		hopped, dashed, ok := false, false, false
		for tt := f32(0); tt < 6 && !ok; tt += DT {
			b := &s.ball
			ok = past_chunk(s, x0, y0)
			s.key_move = b.vel.x < 9 ? 1 : 0
			if !hopped && b.grounded && b.pos.x > x0 + to {
				game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 0})
				hopped = true
			} else if hopped && !dashed && !b.grounded && b.vel.y > -1 {
				game.start_hang(s)
				for _ in 0 ..< 6 do game.tick(s, DT)
				game.swipe(s, {1, 0})
				dashed = true
			}
			game.tick(s, DT)
		}
		s.key_move = 0
		testing.expectf(t, ok, "hop from %v, Hang Tap, dash E: across (at %v)", to, s.ball.pos - {x0, y0})
	}
}

// [17 disc glide] The canyon glide: 60 u over, 12 down. The flat disc
// glides it; the ball's best (a critical jump) doesn't.
@(test)
zone2_canyon_glide :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "canyon glide")
	testing.expect(t, !basic_bot(s, x0, y0, 10), "the basic bot falls in")
	x0, y0 = teach_with(s, "canyon glide")
	testing.expect(t, !z1_roll(s, x0, y0, 14, 8, 9, 1000), "a running jump falls in")
	x0, y0 = teach_with(s, "canyon glide")
	jumped, disc, ok := false, false, false
	s.key_move = 1
	for tt := f32(0); tt < 15 && !ok; tt += DT {
		b := &s.ball
		ok = past_chunk(s, x0, y0)
		if !jumped && b.grounded && b.pos.x > x0 + 8 {
			game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
			jumped = true
		} else if jumped && !disc && b.vel.y > 0 {
			game.spin(s, 0)
			disc = true
		}
		game.tick(s, DT)
	}
	s.key_move = 0
	testing.expect(t, ok, "jump, flat disc on the way down: it glides over")
}

// [13 ground dash, twist] The dash wall: the charged dash flies the pit and
// plows through the breakables; nothing else gets past.
@(test)
zone2_dash_wall :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	for cap in ([]f32{5, 9, 14}) {
		x0, y0 := teach_with(s, "dash wall")
		testing.expectf(t, !z1_roll(s, x0, y0, cap, 6), "rolling at %v: no way past", cap)
	}
	x0, y0 := teach_with(s, "dash wall")
	testing.expect(t, !basic_bot(s, x0, y0, 10), "the basic bot can't get past")
	for x in ([]f32{9, 9.5}) {
		x0, y0 = teach_with(s, "dash wall")
		testing.expect(t, z1_stop_at(s, x0, x), "at the lip")
		broken := s.stats.broken
		game.swipe(s, {1, 0}, {hold = 0.3, charge = true})
		testing.expectf(t, z1_roll(s, x0, y0, 99, 4), "the dash from %v flies across and through (at %v)", x, s.ball.pos - {x0, y0})
		testing.expect(t, s.stats.broken - broken == 2, "both blocks broken")
	}
}

// Hops off; for the Smoothie: a Hang Tap once it's near and down-right,
// then (in the slow motion) a dash SE once it's at 45°; then, popped up,
// a Hang Tap up (up: N or NE).
drop_bot :: proc(s: ^game.State, x0, y0: f32, cap: f32, up: game.Vec2) -> bool {
	phase := 0
	defer s.key_move = 0
	for t := f32(0); t < 12; t += DT {
		b := &s.ball
		if past_chunk(s, x0, y0) do return true
		if s.life.dying do return false
		s.key_move = b.vel.x < cap ? 1 : 0
		switch phase {
		case 0:
			for e in s.enemies do if e.alive {
				d := e.pos - b.pos
				dist := math.sqrt(d.x * d.x + d.y * d.y)
				ang := math.atan2(d.y, d.x) * 180 / math.PI
				if !b.grounded && !b.used_hang && dist < 6 && abs(ang - 45) < 15 {
					game.start_hang(s)
					for _ in 0 ..< 6 do game.tick(s, DT)
				} else if b.hang_t > 0 && ((abs(ang - 45) < 8 && dist < 4.3) || b.hang_t < 0.1) {
					game.swipe(s, {0.7071, 0.7071})
					phase = 1
				}
				break
			}
		case 1:
			if b.burst_t <= 0 && b.vel.y > -1 && !b.used_hang && !b.grounded {
				game.start_hang(s)
				for _ in 0 ..< 6 do game.tick(s, DT)
				game.swipe(s, up)
				phase = 2
			}
		}
		game.tick(s, DT)
	}
	return false
}

// [12 down dash] The smoothie drop: the basic bot (it stomps the Smoothie
// and double jumps) and one Hang Tap off the lip (unless it lands on the
// Smoothie) fall short; a dash SE
// into the Smoothie, then Hang Tap up, gets out.
@(test)
zone2_smoothie_drop :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "smoothie drop")
	testing.expect(t, !basic_bot(s, x0, y0, 12), "the basic bot can't get out")
	for cap in ([]f32{6, 9, 14}) do for ax in ([]f32{11, 11.5, 12, 13}) do for d in ([]game.Vec2{{0, -1}, {0.7071, -0.7071}, {1, 0}}) {
		x0, y0 = teach_with(s, "smoothie drop")
		ok, done, used := false, false, false
		for tt := f32(0); tt < 6 && !ok; tt += DT {
			b := &s.ball
			ok = past_chunk(s, x0, y0)
			for &e in s.enemies do if e.hp < game.enemy_max_hp(s, &e) || !e.alive do used = true
			s.key_move = b.vel.x < cap ? 1 : 0
			if !done && b.pos.x > x0 + ax {
				game.start_hang(s)
				for _ in 0 ..< 6 do game.tick(s, DT)
				game.swipe(s, d)
				done = true
			}
			game.tick(s, DT)
		}
		s.key_move = 0
		// (A full-speed roll off the lip can land on the Smoothie: a stomp,
		// then Hang Tap N, gets out. It uses the Smoothie, so it counts.)
		testing.expectf(t, !ok || used, "one Hang Tap move (%v off at %v u/s, at %v) doesn't get out without the Smoothie", d, cap, ax)
	}
	for cap in ([]f32{6, 9}) do for up in ([]game.Vec2{{0, -1}, {0.7071, -0.7071}}) {
		x0, y0 = teach_with(s, "smoothie drop")
		testing.expectf(t, drop_bot(s, x0, y0, cap, up), "dash SE into the Smoothie, Hang Tap %v: out (off at %v u/s; at %v)", up, cap, s.ball.pos - {x0, y0})
	}
}

// The wind bridge's route: hop, disc at 45° (its right side down) to ride
// the sidewind across; in the updraft at its end, flat; over the top.
bridge_bot :: proc(s: ^game.State, x0, y0: f32, takeoff, tilt: f32, len: f32 = 0) -> bool {
	phase := 0
	defer s.key_move = 0
	for t := f32(0); t < 20; t += DT {
		b := &s.ball
		if past_chunk(s, x0, y0) do return true
		if s.life.dying do return false
		switch phase {
		case 0:
			s.key_move = b.vel.x < 9 ? 1 : 0
			if b.grounded && b.pos.x > x0 + takeoff {
				game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = len})
				phase = 1
			}
		case 1:
			if b.vel.y > -1 {
				game.spin(s, tilt)
				phase = 2
			}
		case 2:
			s.key_move = 0
			if b.pos.x > x0 + 41 {
				game.spin(s, 0)
				phase = 3
			}
		case 3:
			s.key_move = b.pos.x < x0 + 42.5 ? 1 : (b.pos.x > x0 + 43.5 ? -1 : 0)
			if b.pos.y < y0 - 19 do phase = 4
		case 4:
			s.key_move = 1
		}
		game.tick(s, DT)
	}
	return false
}

// [19 sidewind ride] The wind bridge: only the ride (disc 45, downwind
// side down) crosses; flat, upright or the other 45 sink into the spikes.
@(test)
zone2_wind_bridge :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "wind bridge")
	testing.expect(t, !basic_bot(s, x0, y0, 15), "the basic bot can't cross")
	for to in ([]f32{5, 6, 7}) {
		x0, y0 = teach_with(s, "wind bridge")
		testing.expectf(t, bridge_bot(s, x0, y0, to, 45), "the ride from %v crosses and the updraft lifts you out (at %v)", to, s.ball.pos - {x0, y0})
	}
	for tilt in ([]f32{0, 90, -45}) {
		x0, y0 = teach_with(s, "wind bridge")
		testing.expectf(t, !bridge_bot(s, x0, y0, 6, tilt), "the disc at %v doesn't cross", tilt)
	}
}

// Mark's skip (2026-12-13): roll off the near end, fall a little, double
// jump partway across and land on the far lip under the spikes. The far
// wall's spikes under its lip close it.
@(test)
zone2_canyon_no_double_jump_skip :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	for cap in ([]f32{6, 9, 14}) do for wait in ([]f32{0.05, 0.1, 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45, 0.5}) do for len in ([]f32{0, 300, 1000}) {
		x0, y0 := teach_with(s, "low roof canyon")
		ok := false
		off := f32(-1)
		jumped := false
		for tt := f32(0); tt < 6 && !ok && !s.life.dying; tt += DT {
			b := &s.ball
			ok = past_chunk(s, x0, y0)
			s.key_move = b.vel.x < cap ? 1 : 0
			if off < 0 && !b.grounded && b.pos.x > x0 + 13 do off = tt
			if off >= 0 && !jumped && tt - off >= wait {
				game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = len})
				jumped = true
			}
			game.tick(s, DT)
		}
		s.key_move = 0
		testing.expectf(t, !ok, "off at %v u/s, a double jump (%v pt) %v s later doesn't get across", cap, len, wait)
	}
}

// ZON (testing): each press puts you at the next zone's checkpoint, as
// your respawn, with the clock started over; the disc's in hand past its
// shrine.
@(test)
zone_skip_button :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.start_level(s, game.MAIN_RUN)
	run(s, 1)
	x := s.ball.pos.x
	for i in 0 ..< 3 {
		game.skip_zone(s)
		testing.expectf(t, s.ball.pos.x > x + 10 && s.life.checkpoint > 0 && s.level.time == 0, "press %v: on to the next zone's checkpoint", i + 1)
		x = s.ball.pos.x
		run(s, 0.5)
		testing.expectf(t, !s.life.dying, "press %v: standing there", i + 1)
		if i >= 1 do testing.expect(t, s.level.has_disc, "past the shrine: the disc")
	}
	game.skip_zone(s)
	testing.expect(t, s.ball.pos.x <= x + 1, "past the last zone: nowhere further")
}

// Mark's two ways in (2026-12-13): a jump off the ledge straight into
// disc\ (the roof's first tile has no spikes), or drop in, Hang Tap, disc\.
@(test)
zone2_wind_bridge_ways_in :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	for len in ([]f32{300, 1000}) {
		x0, y0 := teach_with(s, "wind bridge")
		testing.expectf(t, bridge_bot(s, x0, y0, 6.5, 45, len), "a jump (%v pt) off the ledge, disc\\ at its top: across (at %v)", len, s.ball.pos - {x0, y0})
	}
	for cap in ([]f32{4, 9}) {
		x0, y0 := teach_with(s, "wind bridge")
		hung, ok := false, false
		phase := 0
		for tt := f32(0); tt < 20 && !ok && !s.life.dying; tt += DT {
			b := &s.ball
			ok = past_chunk(s, x0, y0)
			switch phase {
			case 0:
				s.key_move = b.vel.x < cap ? 1 : 0
				if !b.grounded && b.pos.x > x0 + 8.5 {
					game.start_hang(s)
					for _ in 0 ..< 12 do game.tick(s, DT)
					game.spin(s, 45)
					hung = true
					phase = 1
				}
			case 1:
				s.key_move = 0
				if b.pos.x > x0 + 41 {
					game.spin(s, 0)
					phase = 2
				}
			case 2:
				s.key_move = b.pos.x < x0 + 42.5 ? 1 : (b.pos.x > x0 + 43.5 ? -1 : 0)
				if b.pos.y < y0 - 19 do phase = 3
			case 3:
				s.key_move = 1
			}
			game.tick(s, DT)
		}
		s.key_move = 0
		testing.expectf(t, hung && ok, "off the ledge at %v u/s, Hang Tap, disc\\: across (at %v)", cap, s.ball.pos - {x0, y0})
	}
}

// Mark (2026-12-13): the wind breathes out over the ledge, so a disc\ at
// the lip (even from a standstill, even rising) rides in under the roof's
// face instead of hitting it. A ball standing there isn't blown in.
@(test)
zone2_wind_bridge_lip_breath :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "wind bridge")
	z1_stop_at(s, x0, 6.5)
	x := s.ball.pos.x
	run(s, 2)
	testing.expectf(t, abs(s.ball.pos.x - x) < 0.1 && !s.life.dying, "a ball resting in the breath stays put (moved %v)", s.ball.pos.x - x)
	for at in ([]f32{4.8, 5.5, 6.5, 7.3}) do for len in ([]f32{0, 300, 1000}) do for wait in ([]f32{0.05, 0.2}) {
		x0, y0 = teach_with(s, "wind bridge")
		z1_stop_at(s, x0, at)
		game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = len})
		run(s, wait)
		game.spin(s, 45)
		ok := false
		phase := 0
		for tt := f32(0); tt < 20 && !ok && !s.life.dying; tt += DT {
			b := &s.ball
			ok = past_chunk(s, x0, y0)
			switch phase {
			case 0:
				if b.pos.x > x0 + 41 {
					game.spin(s, 0)
					phase = 1
				}
			case 1:
				s.key_move = b.pos.x < x0 + 42.5 ? 1 : (b.pos.x > x0 + 43.5 ? -1 : 0)
				if b.pos.y < y0 - 19 do phase = 2
			case 2:
				s.key_move = 1
			}
			game.tick(s, DT)
		}
		s.key_move = 0
		testing.expectf(t, ok, "standing at %v, a hop (%v pt), disc\\ %v s later: across (at %v)", at, len, wait, s.ball.pos - {x0, y0})
	}
}
