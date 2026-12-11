// Zone 2, the Cliffs, and the disc pickup (level.odin).
package kick_test

import "core:testing"

import game "../../src/game"

// [level] A level is the Meadow (4 chunks, a checkpoint), then the Cliffs:
// the disc shrine at its door, its chunks, the goal. Never another zone's
// chunks in a zone.
@(test)
level_zones_in_order :: proc(t: ^testing.T) {
	shrine := game.chunk_index("disc shrine")
	for seed in u32(1) ..= 200 {
		placed, n := game.level_plan(seed)
		zone := game.Zone.Meadow
		shrines, checkpoints := 0, 0
		for p, k in placed[:n] {
			c := game.CHUNKS[p.chunk]
			switch c.kind {
			case .Checkpoint:
				checkpoints += 1
				testing.expectf(t, game.CHUNKS[placed[k + 1].chunk].kind == .Intro, "seed %v: the shrine right after the checkpoint", seed)
			case .Intro:
				shrines += 1
				testing.expect(t, p.chunk == shrine, "the disc shrine")
				zone = .Cliffs
			case .Plain:
				testing.expectf(t, c.zone == .Any || c.zone == zone, "seed %v: %v in the %v", seed, c.name, zone)
			case .Start, .Goal:
			}
		}
		testing.expectf(t, shrines == 1 && checkpoints == 1, "seed %v: one shrine, one checkpoint", seed)
		testing.expect(t, game.CHUNKS[placed[n - 1].chunk].kind == .Goal, "ends at the goal")
	}
}

// [disc] In a level the wiggle makes no disc until the pickup's taken
// (a duck on the ground still works); after it, it does. A new run takes
// it away again.
@(test)
phone_disc_pickup :: proc(t: ^testing.T) {
	s := phone({50, 29.5})
	defer free(s)
	st, gl, sh := game.chunk_index("start"), game.chunk_index("goal"), game.chunk_index("disc shrine")
	game.start_level_with(s, {st, sh, gl}, {false, false, false})
	testing.expect(t, s.level.disc_at != {} && !s.level.has_disc, "a pickup, not taken")
	for _ in 0 ..< 30 do thumb_frame(s)
	game.spin(s, 0)
	testing.expect(t, s.ball.form == .Duck, "a duck on the ground still")
	game.handle_gesture(s, {kind = .Tap})
	game.swipe(s, dir_deg(270), {len = 1000})
	for _ in 0 ..< 12 do thumb_frame(s)
	game.spin(s, 0)
	testing.expect(t, s.ball.form == .Ball, "no disc in the air yet")
	for _ in 0 ..< 60 do thumb_frame(s)
	s.key_move = 1 // roll on through it
	for _ in 0 ..< 240 do thumb_frame(s)
	testing.expectf(t, s.level.has_disc, "rolled over to it and picked it up (%v, disc at %v)", s.ball.pos, s.level.disc_at)
	game.start_level_with(s, {st, sh, gl}, {false, false, false})
	s.level.has_disc = true
	game.swipe(s, dir_deg(270), {len = 1000})
	for _ in 0 ..< 12 do thumb_frame(s)
	game.spin(s, 0)
	testing.expect(t, s.ball.form == .Disc, "with it: the disc")
	game.begin_run(s, 4242)
	testing.expect(t, !s.level.has_disc && s.level.disc_at != {}, "a new run: find it again")
}

// [cliffs] The updraft cliff: too tall for a jump; a flat disc in the
// updraft sails up past the top, and steering east lands you on it.
@(test)
updraft_cliff_sails :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	st, gl := game.chunk_index("start"), game.chunk_index("goal")
	game.start_level_with(s, {st, game.chunk_index("updraft cliff"), gl}, {false, false, false})
	s.ball.pos, s.ball.vel, s.ball.grounded, s.ball.coyote_t = {14 + 10.5, -2}, {}, false, 0
	game.spin(s, 0)
	for _ in 0 ..< 600 {
		game.tick(s, DT)
		if s.ball.pos.y < -14 do s.key_move = 1
	}
	testing.expectf(t, s.ball.grounded && s.ball.pos.y < -13 && s.ball.pos.x > 14 + 13, "up on the cliff (%v)", s.ball.pos)
}

// [cliffs] The wall chimney climbs with wall jumps (as the Meadow's wall
// climb does), but the glow and arrows are the Meadow's only.
@(test)
wall_aids_in_the_meadow_only :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	st, gl := game.chunk_index("start"), game.chunk_index("goal")
	game.start_level_with(s, {st, game.chunk_index("wall climb"), game.chunk_index("disc shrine"), game.chunk_index("wall chimney"), gl}, {false, false, false, false, false})
	on_wall :: proc(s: ^game.State, k: int) -> int {
		p := s.level.placed[k]
		s.ball.pos, s.ball.vel, s.ball.coyote_t, s.ball.grounded = {p.x + 16.5 - 0.5, p.y - 2}, {}, 0, false
		s.key_move = 1
		run(s, 0.1)
		return game.wall_aid_side(s)
	}
	testing.expect(t, on_wall(s, 1) != 0, "the Meadow's wall: aids")
	testing.expect(t, on_wall(s, 3) == 0, "the Cliffs' wall: none")
	chimney, floor := s.level.placed[3].x, s.level.placed[3].y
	testing.expect(t, game.current_zone(s) == .Cliffs && string(game.zone_name(.Cliffs)) == "2 CLIFFS", "zone 2")
	// The chimney climbs.
	s.ball.pos, s.ball.vel, s.ball.coyote_t, s.ball.grounded = {chimney + 16.5 - 0.5, floor - 1.5}, {}, 0, false
	s.key_move = 1
	run(s, 0.1)
	for _ in 0 ..< 16 {
		if s.ball.pos.y < floor - 12.6 do break
		game.swipe(s, dir_deg(92))
		s.key_move = 1
		run(s, 0.45)
	}
	run(s, 0.6)
	testing.expectf(t, s.ball.grounded && s.ball.pos.y < floor - 12 && s.ball.pos.x > chimney + 16.5, "up the chimney (%v)", s.ball.pos)
}
