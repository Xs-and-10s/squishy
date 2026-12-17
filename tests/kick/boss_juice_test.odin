// Saggy's music and juice (boss PR 3): Blue Signal steps up per split and
// ends on a chord; the last pop's goo slick carries you to the triple.
package kick_test

import "core:testing"

import game "../../src/game"

// Hurts piece i till it splits (or pops).
boss_break :: proc(s: ^game.State, i: int) {
	for s.boss.pieces[i].alive {
		p := &s.boss.pieces[i]
		size := p.size
		game.boss_hurt(s, p, {0, 1})
		if !s.boss.pieces[i].alive || s.boss.pieces[i].size != size do break
	}
}

// The song now: its tune, and the tempo the synth's asked for (1: as written).
boss_song :: proc(s: ^game.State) -> (tune: int, tempo: f32) {
	game.sound_tick(s)
	tempo = s.bed.tempo > 0 ? s.bed.tempo : 1
	return int(s.bed.tune), tempo
}

// [boss music] The Storm song till the arena's door; silence there, and
// while he falls; Blue Signal at full when he lands, a step faster for each
// size down; beaten, it ends (the chord); a splat in the fight silences it,
// so it starts over at his next landing.
@(test)
boss_song_steps :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.tuning.sounds = true
	teach_with(s, "storm arena")
	run(s, 0.5)
	tune, tempo := boss_song(s)
	testing.expectf(t, tune != game.BOSS_TUNE, "before the gate: the zone's song (%v)", tune)
	s.ball.pos = {s.boss.door + 1, s.boss.floor - 0.6}
	tune, _ = boss_song(s)
	testing.expectf(t, tune == 0 && s.bed.music == 0, "at the door: silence (%v)", tune)
	boss_arena(s)
	tune, _ = boss_song(s)
	testing.expectf(t, tune == 0, "he's falling: still silent (%v)", tune)
	_, i := boss_alive(s, .Big)
	boss_wait_rest(s, i)
	tune, tempo = boss_song(s)
	testing.expectf(t, tune == game.BOSS_TUNE && tempo == 1 && s.bed.music_cut, "he lands: Blue Signal, all at once, as written (%v, %v)", tune, tempo)
	boss_break(s, i)
	_, tempo = boss_song(s)
	testing.expectf(t, abs(tempo - 1.06) < 1e-4, "Medium: 1.06 (%v)", tempo)
	for _ in 0 ..< 2 {
		_, m := boss_alive(s, .Medium)
		boss_break(s, m)
	}
	_, tempo = boss_song(s)
	testing.expectf(t, abs(tempo - 1.12) < 1e-4, "Small: 1.12 (%v)", tempo)
	testing.expect(t, !s.bed.music_end, "not over yet")
	for _ in 0 ..< 4 {
		_, j := boss_alive(s, .Small)
		if j >= 0 do boss_break(s, j)
	}
	run(s, 0.3) // (past the hit-stop)
	tune, _ = boss_song(s)
	testing.expect(t, s.boss.cleared && tune == game.BOSS_TUNE && s.bed.music_end, "beaten: the song ends on its chord")

	// A splat mid-fight: silence (and the song starts over when he lands).
	boss_arena(s)
	run(s, 1.5)
	tune, _ = boss_song(s)
	testing.expect(t, tune == game.BOSS_TUNE, "in again: playing")
	game.splat(s)
	run(s, 0.1)
	tune, _ = boss_song(s)
	testing.expectf(t, tune == 0, "splatted: silent (%v)", tune)
}

// [boss 7] The whole fight with the moves (thumps on the middles, kicks on
// the Smalls) under a minute; his last pop leaves the goo slick, which gets
// you up to the triple's speed in a short run.
@(test)
boss_fight_then_triple :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	boss_arena(s)
	_, i := boss_alive(s, .Big)
	for k in 0 ..< 3 {
		testing.expectf(t, boss_wait_rest(s, i), "Big rests (%v)", k)
		boss_thump(s, i, 0)
	}
	for _ in 0 ..< 2 {
		_, m := boss_alive(s, .Medium)
		for _ in 0 ..< 2 do if boss_wait_rest(s, m) do boss_thump(s, m, 0, safe = true)
	}
	for _ in 0 ..< 8 {
		_, j := boss_alive(s, .Small)
		if j < 0 do break
		if !boss_wait_rest(s, j) do continue
		p := s.boss.pieces[j]
		r := game.boss_radius(s, p)
		s.ball = {pos = {p.pos.x - r - 0.8, p.pos.y + r - 0.5}, shock_fx = -1}
		s.life.mercy_t = 1
		game.tick(s, DT)
		game.handle_gesture(s, {kind = .Swipe, dir = {1, 0}, len = 1000})
		run(s, 0.1)
	}
	run(s, 0.1)
	testing.expectf(t, s.boss.cleared && s.run.boss_time < 60, "beaten in under a minute (%v s)", s.run.boss_time)
	testing.expect(t, s.boss.slick, "the last pop: a goo slick")
	run(s, 2.5)
	bs := s.boss
	testing.expectf(t, bs.slick_l <= bs.x0 + 0.01 && bs.slick_r >= bs.x1 + 0.49, "it's run out over the whole floor (%v .. %v of %v .. %v)", bs.slick_l, bs.slick_r, bs.x0, bs.x1)
	testing.expect(t, bs.stems == 3, "the three stems sprang up")

	// From 10 u before the mark, holding right: without the slick you're
	// not up to speed yet; on it you are, and a full jump on the mark makes
	// the triple.
	arc := game.GOAL_ARC
	mark := s.level.ring_feet[0].x - arc[0].x
	s.boss.slick = false
	top, _ := boss_approach(s, mark, false)
	testing.expectf(t, top < 13, "no slick: only %v u/s on the mark", top)
	s.boss.slick = true
	rings: int
	top, rings = boss_approach(s, mark, true)
	testing.expectf(t, top >= 13.3, "the slick: %v u/s on the mark", top)
	testing.expectf(t, rings == 3, "a triple (%v)", rings)
}

// Rolls (holding right) from 10 u before the mark to it; jump: a full jump
// there. Returns the speed on the mark, and the Lollipops passed.
boss_approach :: proc(s: ^game.State, mark: f32, jump: bool) -> (top: f32, rings: int) {
	s.ball = {pos = {mark - 10, s.boss.floor - 0.6}, shock_fx = -1}
	s.level.prev_x = s.ball.pos.x
	s.key_move = 1
	defer s.key_move = 0
	for _ in 0 ..< 1200 {
		if s.level.rings == 3 do break
		if top == 0 && s.ball.pos.x >= mark - 0.05 {
			top = s.ball.vel.x
			if !jump do return
			game.swipe(s, {0, -1}, {len = 1000})
		}
		game.tick(s, DT)
	}
	return top, s.level.rings
}

// [boss slick] Its speed lasts slick_hold s after you roll off it; with no
// slick, holding right only builds the usual way.
@(test)
boss_slick_holds :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	boss_arena(s)
	for &p in s.boss.pieces do p.alive = false
	s.boss.last_pop = {(s.boss.x0 + s.boss.x1) * 0.5, s.boss.floor}
	run(s, 2)
	s.ball = {pos = {s.boss.x0 + 1, s.boss.floor - 0.6}, shock_fx = -1}
	s.key_move = 1
	run(s, 1.5)
	testing.expectf(t, s.boss.slick_t > 1.9 && s.ball.vel.x > 13, "on it: fast (%v u/s)", s.ball.vel.x)
	s.tuning.boss.slick_spread = 0
	s.boss.slick_l, s.boss.slick_r = s.boss.x0 - 9, s.boss.x0 - 8 // (as if you'd rolled off it)
	run(s, 1)
	testing.expectf(t, s.boss.slick_t > 0 && s.boss.slick_t < 1.1, "off it: it runs down (%v s)", s.boss.slick_t)
	run(s, 1.2)
	testing.expect(t, s.boss.slick_t == 0, "then gone")
	s.key_move = 0
}

// [title music] The title opens in silence for TITLE_HUSH s, then its
// theme comes in from the top at full level (Mark: hear its start whole).
@(test)
title_music_hush_then_full :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.tuning.sounds = true
	game.open_title(s)
	game.sound_tick(s)
	testing.expectf(t, s.bed.tune == 0 && s.bed.music == 0, "the hush (%v)", s.bed.tune)
	s.frame_time += game.TITLE_HUSH + 0.01
	game.sound_tick(s)
	testing.expect(t, int(s.bed.tune) == game.title_tune(s.run.title_song) && s.bed.music_cut, "then the theme, cut in")
	// The synth: silent, then full at once (no fade in).
	sy := new(game.Synth)
	defer free(sy)
	game.synth_init(sy, s.tuning.sound)
	buf := make([]f32, 64)
	defer delete(buf)
	sy.bed = s.bed
	game.synth_render(sy, buf)
	game.synth_render(sy, buf)
	testing.expectf(t, sy.now.music >= 0.69, "at full level from its start (%v)", sy.now.music)
}
