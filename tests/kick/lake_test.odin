// Zone 3, the Lake, and its fish (enemy.odin fish_tick, level.odin).
package kick_test

import "core:math/linalg"
import "core:testing"

import game "../../src/game"

// A level of just the fish pond (start, pond, goal), its fish found.
pond :: proc(s: ^game.State) -> ^game.Enemy {
	game.start_level_with(s, {game.chunk_index("start"), game.chunk_index("fish pond"), game.chunk_index("goal")}, {false, false, false})
	for &e in s.enemies do if e.alive && e.fish do return &e
	return nil
}

// [fish] In its water the fish swims after Squishy, and touching it hurts;
// out of its water it drifts home and never leaves the water.
@(test)
fish_chases_and_hurts :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	f := pond(s)
	if !testing.expect(t, f != nil, "a fish in the pond") do return
	w, _ := game.water_at(s, f.home)
	s.ball.pos, s.ball.vel, s.ball.grounded = f.home + {-5, 0.5}, {}, false
	d0 := linalg.length(f.pos - s.ball.pos)
	run(s, 1)
	testing.expectf(t, linalg.length(f.pos - s.ball.pos) < d0 - 1.5, "it swims at you (%v → %v)", d0, linalg.length(f.pos - s.ball.pos))
	run(s, 2)
	testing.expect(t, s.life.wounds >= 1, "touching it hurts")
	// Out on the bank: it goes home, and stays in its water all along.
	f = pond(s)
	f.pos = f.home + {-3, 0.7}
	for _ in 0 ..< 300 {
		game.tick(s, DT)
		testing.expect(t, game.in_rect(w, f.pos), "in its water")
	}
	testing.expectf(t, linalg.length(f.pos - f.home) < 0.5, "home again (%v, home %v)", f.pos, f.home)
	testing.expect_value(t, s.life.wounds, 0)
}

// [fish] A thumb Shock in the water freezes the fish for enemy.fish_stun s:
// it doesn't move, and you swim through it unhurt. It thaws and chases
// again. Nothing defeats it: not the Shock, not a hit.
@(test)
phone_shock_freezes_a_fish :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	f := pond(s)
	if !testing.expect(t, f != nil, "a fish in the pond") do return
	s.ball.pos, s.ball.vel, s.ball.grounded = f.pos + {-1.8, 0}, {}, false
	for _ in 0 ..< 3 do thumb_frame(s)
	testing.expect(t, s.ball.in_water, "in the water")
	col := thumb_down(s, 1, ball_pt(s))
	thumb_up(&col)
	testing.expect_value(t, s.stats.kicks[.Shock], 1)
	testing.expect(t, f.alive && f.stun > 6, "frozen, not defeated")
	for _ in 0 ..< 20 do thumb_frame(s)
	at := f.pos
	// Swim right through it.
	s.ball.pos, s.ball.vel = f.pos + {-0.3, 0}, {}
	for _ in 0 ..< 60 do thumb_frame(s)
	testing.expectf(t, linalg.length(f.pos - at) < 0.3, "it stays put (moved %v)", linalg.length(f.pos - at))
	testing.expect_value(t, s.life.wounds, 0)
	idx := 0
	for &e, i in s.enemies do if &e == f do idx = i
	game.hit_enemy(s, idx, {1, 0})
	testing.expect(t, f.alive, "a hit doesn't defeat it")
	// It thaws and comes after you again.
	s.ball.pos = f.pos + {-4, 0}
	for _ in 0 ..< int(s.tuning.enemy.fish_stun * 60) do thumb_frame(s)
	testing.expect(t, f.stun == 0, "thawed")
	d0 := linalg.length(f.pos - s.ball.pos)
	for _ in 0 ..< 30 do thumb_frame(s)
	testing.expectf(t, linalg.length(f.pos - s.ball.pos) < d0, "chasing again")
}

// [fish] Kicks never target a fish (a swipe in water is a stroke anyway;
// a swipe from the bank at one in the water isn't a kick at it).
@(test)
kicks_skip_fish :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	f := pond(s)
	if !testing.expect(t, f != nil, "a fish in the pond") do return
	s.ball.pos = f.pos + {-1.2, 0}
	testing.expect_value(t, game.find_enemy(s, {1, 0}), -1)
}

// [fish] Outswimming it: holding right and stroking, a thumb crosses the
// pond (no Shock) and climbs out the far bank, at most one hit taken.
@(test)
phone_outswim_the_fish :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	f := pond(s)
	if !testing.expect(t, f != nil, "a fish in the pond") do return
	w, _ := game.water_at(s, f.home)
	run_x := w.x + w.w + 1
	move := thumb_down(s, 1, ball_pt(s) + {150, 0})
	defer thumb_up(&move)
	sw := u64(10)
	for i in 0 ..< 600 {
		if s.ball.pos.x > run_x && s.ball.grounded do break
		if s.ball.in_water && i % 18 == 0 {
			th := thumb_down(s, sw, ball_pt(s) + {-30, 40})
			sw += 1
			thumb_stroke(&th, {80, -80}, 0)
			thumb_up(&th)
		} else if !s.ball.in_water && s.ball.grounded && s.ball.pos.x < w.x && s.ball.pos.x > w.x - 1.5 {
			th := thumb_down(s, sw, ball_pt(s) + {-30, 40})
			sw += 1
			thumb_stroke(&th, {0, -110}, 0)
			thumb_up(&th)
		}
		thumb_frame(s)
	}
	testing.expectf(t, s.ball.pos.x > run_x, "out on the far bank (%v, bank at %v)", s.ball.pos, run_x)
	testing.expectf(t, s.life.wounds <= 1 && !s.life.dying, "%v hits", s.life.wounds)
}

// [lake] The fountain step: swim into the upwelling, ride the fountain,
// drift onto the high bank (a held thumb only, and a stroke or two).
@(test)
phone_fountain_step :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	game.start_level_with(s, {game.chunk_index("start"), game.chunk_index("fountain step"), game.chunk_index("goal")}, {false, false, false})
	ci := game.CHUNKS[game.chunk_index("fountain step")]
	top := ci.rise
	x1 := s.level.placed[1].x + 18
	move := thumb_down(s, 1, ball_pt(s) + {150, 0})
	defer thumb_up(&move)
	sw := u64(10)
	for i in 0 ..< 900 {
		if s.ball.pos.x > x1 + 1 && s.ball.grounded do break
		if s.ball.in_water && i % 24 == 0 {
			th := thumb_down(s, sw, ball_pt(s) + {-30, 40})
			sw += 1
			thumb_stroke(&th, {100, 0}, 0) // dart E toward the upwelling
			thumb_up(&th)
		}
		thumb_frame(s)
	}
	testing.expectf(t, s.ball.pos.x > x1 + 1 && s.ball.grounded && abs(s.ball.pos.y + s.tuning.ball.radius - top) < 0.2, "up on the high bank (%v)", s.ball.pos)
}

// [lake] The deep dive: a wall hangs into the water too tall to jump.
// A thumb dives (S strokes) by the wall, darts E under it, and strokes up
// and out on the far side.
@(test)
phone_deep_dive :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	game.start_level_with(s, {game.chunk_index("start"), game.chunk_index("deep dive"), game.chunk_index("goal")}, {false, false, false})
	x0 := s.level.placed[1].x
	wall := x0 + 12
	move := thumb_down(s, 1, ball_pt(s) + {150, 0})
	defer thumb_up(&move)
	sw := u64(10)
	swipe :: proc(s: ^game.State, sw: ^u64, d: game.Vec2) {
		th := thumb_down(s, sw^, ball_pt(s) + {-30, 40})
		sw^ += 1
		thumb_stroke(&th, d, 0)
		thumb_up(&th)
	}
	under := false
	for i in 0 ..< 1200 {
		b := &s.ball
		if b.pos.x > x0 + 22 && b.grounded do break
		if b.pos.x > wall + 1.5 do under = true
		if b.in_water && i % 15 == 0 {
			if !under && b.pos.x > wall - 3 && b.pos.y < s.level.placed[1].y + 5.5 {
				swipe(s, &sw, {0, 100}) // dive
			} else if !under {
				swipe(s, &sw, {100, 0}) // dart on
			} else {
				swipe(s, &sw, {80, -80}) // up and out
			}
		}
		thumb_frame(s)
	}
	testing.expect(t, under, "under the wall")
	testing.expectf(t, s.ball.pos.x > x0 + 22 && s.ball.grounded, "out on the far bank (%v)", s.ball.pos)
}

// [lake] The level bot (hold right, stroke NE now and then, Shock a fish
// that comes near) crosses every Lake chunk both ways round, the hard ones
// too, except the deep dive (that one takes a dive: phone_deep_dive).
@(test)
level_bot_swims_the_lake :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	st, gl := game.chunk_index("start"), game.chunk_index("goal")
	for c, i in game.CHUNKS {
		if c.zone != .Lake || c.name == "deep dive" do continue
		for flip in ([]bool{false, true}) {
			if flip && !c.flippable do continue
			game.start_level_with(s, {st, i, gl}, {false, flip, false})
			testing.expectf(t, level_bot(s, 30), "%v (flip %v): the bot stuck at %v", c.name, flip, s.ball.pos)
		}
	}
}
