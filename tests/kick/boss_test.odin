// Saggy, the boss (boss.odin; the boss fight plan): middle thumps hurt him,
// everything else bounces off; he splits Big -> 2 Medium -> 4 Small; a
// kick pops a Small; the Lollipops stay folded down till he's beaten.
package kick_test

import "core:strings"
import "core:testing"

import game "../../src/game"

// Into the arena, past the gate: he drops in. Then off to the runway's
// far end, out of his way (he hops after you).
boss_arena :: proc(s: ^game.State) -> (x0, y0: f32) {
	x0, y0 = teach_with(s, "storm arena")
	s.ball.pos, s.ball.vel = {s.boss.trigger + 1, y0 - 0.6}, {}
	run(s, 0.05)
	s.ball.pos = {s.boss.x1 + 8, y0 - 0.6}
	return
}

// Runs till piece i sits on the floor (resting; open sky over it, not
// under a plank), up to 8 s.
boss_wait_rest :: proc(s: ^game.State, i: int) -> bool {
	for t := f32(0); t < 8; t += DT {
		p := s.boss.pieces[i]
		if !p.alive do return false
		under := false
		r := game.boss_radius(s, p)
		for q in s.room.semis[:s.room.semi_n] do if q.x < p.pos.x + r && q.x + q.w > p.pos.x - r && q.y < p.pos.y do under = true
		if !under && p.ground && p.phase == .Rest && p.t > min(0.4, s.tuning.boss.rest[p.size] * 0.6) do return true
		game.tick(s, DT)
	}
	return false
}

// A thump from high over piece i's top (Big: 6 u; under the planks, the
// smaller ones from just over it), dx off its middle; then 0.6 s.
boss_thump :: proc(s: ^game.State, i: int, dx: f32, safe := false) {
	p := s.boss.pieces[i]
	r := game.boss_radius(s, p)
	high: f32 = p.size == .Big ? 6 : 0.05
	s.ball = {pos = {p.pos.x + dx, p.pos.y - r - 0.5 - high}, shock_fx = -1}
	if safe do s.life.mercy_t = 1 // (the others hop about: this is about the thumps)
	game.tick(s, DT)
	game.start_hang(s)
	game.handle_gesture(s, {kind = .Swipe, dir = {0, 1}, len = 1000})
	run(s, 0.6)
}

boss_alive :: proc(s: ^game.State, size: game.Boss_Size) -> (n: int, first: int) {
	first = -1
	for p, i in s.boss.pieces do if p.alive && p.size == size {
		n += 1
		if first < 0 do first = i
	}
	return
}

// [boss 1] He waits till you're through the gate, then drops in as Big.
@(test)
boss_drops_in :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	teach_with(s, "storm arena")
	testing.expect(t, s.boss.on && !s.boss.started, "the arena: Saggy waits")
	run(s, 1)
	testing.expect(t, !s.boss.started, "not yet, at the start")
	boss_arena(s)
	n, i := boss_alive(s, .Big)
	testing.expect(t, s.boss.started && n == 1, "through the gate: Big drops in")
	testing.expect(t, boss_wait_rest(s, i), "and lands")
	testing.expectf(t, abs(s.boss.pieces[i].pos.y + game.boss_radius(s, s.boss.pieces[i]) - s.boss.floor) < 0.1, "on the floor (%v vs %v)", s.boss.pieces[i].pos, s.boss.floor)
}

// [boss 2] A thump on his middle hurts him; off his middle, or a plain
// landing on top, just bounces you off: nobody hurt.
@(test)
boss_only_middle_thumps :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	boss_arena(s)
	_, i := boss_alive(s, .Big)
	testing.expect(t, boss_wait_rest(s, i), "he rests")
	magnet := s.tuning.boss.thump_magnet
	s.tuning.boss.thump_magnet = 0
	boss_thump(s, i, 1.4)
	s.tuning.boss.thump_magnet = magnet
	testing.expectf(t, s.boss.pieces[i].hp == 3, "no aim assist, off the middle: unhurt (hp %v)", s.boss.pieces[i].hp)
	testing.expect(t, s.life.wounds == 0, "and so are you")
	testing.expect(t, boss_wait_rest(s, i), "he rests")
	p := s.boss.pieces[i]
	s.ball = {pos = {p.pos.x, p.pos.y - 2 - 3}, shock_fx = -1}
	run(s, 0.6)
	testing.expect(t, s.boss.pieces[i].hp == 3 && s.life.wounds == 0, "a plain landing on top: off again, unhurt")
	testing.expect(t, boss_wait_rest(s, i), "he rests")
	boss_thump(s, i, 2.5)
	testing.expectf(t, s.boss.pieces[i].hp == 2, "started 2.5 u off: the aim assist draws it onto his middle (hp %v)", s.boss.pieces[i].hp)
	testing.expect(t, s.life.wounds == 0, "and you pop off unhurt")
	testing.expect(t, s.ball.vel.y < 0 || !s.ball.grounded, "up off him")
	// Kicks just wobble him.
	testing.expect(t, boss_wait_rest(s, i), "he rests")
	p = s.boss.pieces[i]
	s.ball = {pos = {p.pos.x - 2 - 0.5 - 0.3, p.pos.y + 2 - 0.5}, shock_fx = -1}
	game.tick(s, DT)
	game.handle_gesture(s, {kind = .Swipe, dir = {1, 0}, len = 1000})
	game.tick(s, DT)
	testing.expect(t, s.boss.pieces[i].hp == 2, "a kick: no harm")
	testing.expect(t, s.ball.vel.x < 0, "and you're pushed back")
}

// [boss 3] Three middle thumps: 2 Medium; two each: 4 Small; a kick each
// pops them, and the arena's clear.
@(test)
boss_splits_to_the_end :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	boss_arena(s)
	defeated0 := s.stats.defeated
	_, i := boss_alive(s, .Big)
	for k in 0 ..< 3 {
		testing.expectf(t, boss_wait_rest(s, i), "Big rests (%v)", k)
		boss_thump(s, i, 0)
	}
	n, _ := boss_alive(s, .Medium)
	testing.expectf(t, n == 2, "Big split in 2 Medium (%v)", n)
	for _ in 0 ..< 2 {
		_, m := boss_alive(s, .Medium)
		for k in 0 ..< 2 {
			testing.expectf(t, boss_wait_rest(s, m), "Medium rests (%v)", k)
			boss_thump(s, m, 0, safe = true)
		}
	}
	n, _ = boss_alive(s, .Medium)
	small, _ := boss_alive(s, .Small)
	popped := s.stats.defeated - defeated0 // (popping up off a Medium can land you on a Small: a stomp)
	testing.expectf(t, n == 0 && small + popped == 4, "4 Small (%v Medium, %v Small, %v popped)", n, small, popped)
	testing.expect(t, !s.boss.cleared && !game.goal_open(s), "not yet clear: the Lollipops are down")
	for k in 0 ..< 8 {
		_, j := boss_alive(s, .Small)
		if j < 0 do break
		if !boss_wait_rest(s, j) do continue
		p := s.boss.pieces[j]
		r := game.boss_radius(s, p)
		s.ball = {pos = {p.pos.x - r - 0.5 - 0.3, p.pos.y + r - 0.5}, shock_fx = -1}
		s.life.mercy_t = 1 // (the other Smalls are hopping about: this is about the kick)
		game.tick(s, DT)
		game.handle_gesture(s, {kind = .Swipe, dir = {1, 0}, len = 1000})
		run(s, 0.1)
		testing.expectf(t, !s.boss.pieces[j].alive, "a kick pops a Small (%v)", k)
	}
	run(s, 0.1)
	testing.expect(t, s.boss.cleared && game.goal_open(s), "all gone: clear, the Lollipops up")
	testing.expectf(t, !s.life.dying, "and you're still in one piece (%v wounds)", s.life.wounds)
}

// [boss 6] Rolling through ring 3 doesn't end the run till he's beaten;
// once he is, it does.
@(test)
boss_holds_the_lollipops :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	boss_arena(s)
	roll_ring3 :: proc(s: ^game.State) {
		f := s.level.ring_feet[2]
		s.ball = {pos = {f.x - 3, f.y - 0.6}, shock_fx = -1}
		s.key_move = 1
		run(s, 1.2)
		s.key_move = 0
	}
	roll_ring3(s)
	testing.expect(t, !s.level.done, "folded down: no finish")
	s.boss.cleared = true
	roll_ring3(s)
	testing.expect(t, s.level.done, "up: rolling through finishes")
}

// [boss 5] A splat resets him to Big, waiting past the gate.
@(test)
boss_resets_on_splat :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	boss_arena(s)
	_, i := boss_alive(s, .Big)
	testing.expect(t, boss_wait_rest(s, i), "he rests")
	boss_thump(s, i, 0)
	testing.expect(t, s.boss.pieces[i].hp == 2, "hurt once")
	game.splat(s)
	run(s, 0.2)
	testing.expect(t, !s.boss.started, "the splat: he's gone, waiting")
	run(s, 4)
	testing.expect(t, s.ball.pos.x < s.boss.trigger, "you're back before the gate")
	s.ball.pos, s.ball.vel = {s.boss.trigger + 1, s.boss.floor - 0.6}, {}
	run(s, 0.05)
	n, j := boss_alive(s, .Big)
	testing.expect(t, n == 1 && s.boss.pieces[j].hp == 3, "in again: Big, fresh")
}

// [boss assists] A split heals a wound; with boss.keep_stage (off by
// default: Mark wants the full reset) a splat brings him back at the stage
// you'd reached: 2 Medium, not Big.
@(test)
boss_keeps_stage_and_heals :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	boss_arena(s)
	s.tuning.boss.keep_stage = true
	_, i := boss_alive(s, .Big)
	for k in 0 ..< 3 {
		testing.expectf(t, boss_wait_rest(s, i), "Big rests (%v)", k)
		if k == 2 do s.life.wounds = 1
		boss_thump(s, i, 0)
	}
	n, _ := boss_alive(s, .Medium)
	testing.expect(t, n == 2, "split: 2 Medium")
	testing.expectf(t, s.life.wounds == 0, "and the split healed you (%v)", s.life.wounds)
	game.splat(s)
	run(s, 4)
	s.ball.pos, s.ball.vel = {s.boss.trigger + 1, s.boss.floor - 0.6}, {}
	run(s, 0.05)
	n, _ = boss_alive(s, .Medium)
	big, _ := boss_alive(s, .Big)
	testing.expectf(t, n == 2 && big == 0, "back in: the 2 Medium again (%v Medium, %v Big)", n, big)
}

// [boss assists] Smalls hop away from you, and a thump on the floor next
// to one pops it.
@(test)
boss_smalls_flee_and_thump_pops :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	_, y0 := teach_with(s, "storm arena")
	s.boss.stage = .Small
	s.tuning.boss.keep_stage = true // (straight to the 4 Small)
	s.ball.pos, s.ball.vel = {s.boss.trigger + 1, y0 - 0.6}, {}
	run(s, 0.05)
	s.ball.pos = {s.boss.x1 + 8, y0 - 0.6}
	n, j := boss_alive(s, .Small)
	testing.expect(t, n == 4, "the stage: 4 Small")
	testing.expect(t, boss_wait_rest(s, j), "one rests")
	for k := 0; k < 600 && s.boss.pieces[j].phase != .Windup; k += 1 do game.tick(s, DT)
	p := s.boss.pieces[j]
	testing.expectf(t, (p.face > 0) == (p.pos.x > s.ball.pos.x), "it hops away from you (face %v)", p.face)
	testing.expect(t, boss_wait_rest(s, j), "rests again")
	p = s.boss.pieces[j]
	s.ball = {pos = {p.pos.x - 1.8, p.pos.y + game.boss_radius(s, p) - 0.5 - 3}, shock_fx = -1}
	game.tick(s, DT)
	game.start_hang(s)
	game.handle_gesture(s, {kind = .Swipe, dir = {0, 1}, len = 1000})
	run(s, 0.4)
	testing.expect(t, !s.boss.pieces[j].alive, "a thump beside it pops it")
}

// [boss assists] A SE air dash down onto his middle counts as a thump.
@(test)
boss_down_dash_thumps :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	boss_arena(s)
	_, i := boss_alive(s, .Big)
	testing.expect(t, boss_wait_rest(s, i), "he rests")
	p := s.boss.pieces[i]
	s.ball = {pos = {p.pos.x - 3, p.pos.y - 2 - 0.5 - 3}, shock_fx = -1}
	game.tick(s, DT)
	game.start_hang(s)
	game.handle_gesture(s, {kind = .Swipe, dir = {0.7071, 0.7071}, len = 1000})
	run(s, 0.6)
	testing.expectf(t, s.boss.pieces[i].hp == 2, "a SE dash down onto him: hurt (hp %v)", s.boss.pieces[i].hp)
	testing.expect(t, s.life.wounds == 0, "and you pop off unhurt")
}

// [boss 3] A landing sends a shockwave each way along the floor: on the
// floor in its path you're hurt; up on a plank you're not.
@(test)
boss_landing_ripples :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	boss_arena(s)
	_, i := boss_alive(s, .Big)
	testing.expect(t, boss_wait_rest(s, i), "he lands")
	n := 0
	for w in s.boss.ripples do if w.alive do n += 1
	testing.expectf(t, n == 2, "two shockwaves (%v)", n)
	// One running at you on the floor.
	s.boss.ripples = {}
	f := s.boss.floor
	s.boss.ripples[0] = {alive = true, x = s.boss.x0 + 3, y = f, dir = 1, reach = 6}
	s.ball = {pos = {s.boss.x0 + 5, f - 0.5}, shock_fx = -1}
	run(s, 0.4)
	testing.expectf(t, s.life.wounds == 1, "on the floor: hurt (%v)", s.life.wounds)
	// Up on a plank: it runs under you.
	s.life = {}
	plank := s.room.semis[0]
	s.boss.ripples[0] = {alive = true, x = plank.x - 1, y = f, dir = 1, reach = 6}
	s.ball = {pos = {plank.x + 1, plank.y - 0.5}, shock_fx = -1}
	run(s, 0.4)
	testing.expect(t, s.life.wounds == 0, "on a plank: safe")
}

// [boss 4] Two pieces of one size left alone 8 s hop together and merge
// into the next size up, whole.
@(test)
boss_pieces_merge_back :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	_, y0 := teach_with(s, "storm arena")
	s.boss.stage = .Medium
	s.tuning.boss.keep_stage = true // (straight to the 2 Medium)
	s.ball.pos, s.ball.vel = {s.boss.trigger + 1, y0 - 0.6}, {}
	run(s, 0.05)
	s.ball.pos = {s.boss.x1 + 8, y0 - 0.6}
	n, _ := boss_alive(s, .Medium)
	testing.expect(t, n == 2, "2 Medium")
	run(s, 7)
	big, _ := boss_alive(s, .Big)
	testing.expect(t, big == 0, "not before 8 s")
	for k := 0; k < 120 * 12 && big == 0; k += 1 {
		game.tick(s, DT)
		big, _ = boss_alive(s, .Big)
	}
	_, j := boss_alive(s, .Big)
	testing.expect(t, big == 1 && s.boss.pieces[j].hp == s.tuning.boss.hp[.Big], "merged back into a whole Big")
	n, _ = boss_alive(s, .Medium)
	testing.expect(t, n == 0, "no Medium left")
}

// [boss report] The end screen's report: Saggy's tries, and the winning
// fight's time.
@(test)
boss_in_the_report :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	boss_arena(s)
	testing.expect(t, s.run.boss_tries == 1, "one try")
	run(s, 1)
	for &p in s.boss.pieces do p.alive = false
	run(s, 0.1)
	testing.expect(t, s.boss.cleared && s.run.boss_time > 0.9, "beaten: its time")
	zones, _ := game.report_lines(s)
	found := false
	for z in zones do if strings.has_prefix(string(z), "SAGGY") do found = true
	testing.expect(t, found, "a SAGGY line")
}
