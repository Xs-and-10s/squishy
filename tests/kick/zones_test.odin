// Zone looks and music (zones.odin, music.odin).
package kick_test

import "core:testing"

import game "../../src/game"

// The checkpoint chunk between two zones (its left edge and width) in s's level.
buffer_between :: proc(s: ^game.State, a, b: game.Zone) -> (x, w: f32) {
	lv := &s.level
	for p, i in lv.placed[:lv.n] {
		c := game.CHUNKS[p.chunk]
		if c.kind == .Checkpoint && i + 1 < lv.n && game.CHUNKS[lv.placed[i + 1].chunk].zone == b do return p.x, c.w
	}
	return
}

// [zones] Each zone has its own sky and rock; across the checkpoint
// between two zones the look blends from one to the next; the sandbox
// keeps the plain look.
@(test)
zone_looks_blend_across_the_buffer :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	testing.expect(t, game.look_now(s) == game.zone_look(.Any), "the sandbox: the plain look")
	game.start_level(s, 5)
	for z in ([]game.Zone{.Meadow, .Cliffs, .Lake, .Storm}) {
		for y in ([]game.Zone{.Meadow, .Cliffs, .Lake, .Storm}) do if y != z do testing.expectf(t, game.zone_look(z) != game.zone_look(y), "%v and %v differ", z, y)
	}
	x, w := buffer_between(s, .Lake, .Storm)
	if !testing.expect(t, w > 0, "a buffer before the Storm works") do return
	a, b, k := game.zone_blend(s, x + w * 0.25)
	testing.expectf(t, a == .Lake && b == .Storm && abs(k - 0.25) < 0.01, "a quarter across (%v %v %v)", a, b, k)
	s.camera.x = x - 1
	testing.expect(t, game.look_now(s) == game.zone_look(.Lake), "before it: the Lake")
	s.camera.x = x + w * 0.5
	mid := game.look_now(s)
	testing.expect(t, mid != game.zone_look(.Lake) && mid != game.zone_look(.Storm), "halfway: a blend")
	s.camera.x = x + w + 1
	testing.expect(t, game.look_now(s) == game.zone_look(.Storm), "after it: the Storm works")
	testing.expect(t, game.zone_weight(s, .Storm) == 1 && game.zone_weight(s, .Lake) == 0, "its air")
}

// [music] Each zone plays its tune; in the buffer between zones the music
// is silent; the title plays its theme (Dew the last pick); the sandbox none.
@(test)
music_follows_the_zones :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	tune, level := game.music_bed(s)
	testing.expect(t, tune == int(game.Zone.Any) && level == 0, "the sandbox: none")
	game.start_level(s, 5)
	tune, level = game.music_bed(s)
	testing.expect(t, tune == int(game.Zone.Meadow) && level == 1, "the Meadow's")
	x, w := buffer_between(s, .Cliffs, .Lake)
	s.ball.pos.x = x + w * 0.5
	tune, level = game.music_bed(s)
	testing.expect(t, level == 0, "the buffer: silence")
	s.ball.pos.x = x + w + 2
	tune, level = game.music_bed(s)
	testing.expect(t, tune == int(game.Zone.Lake) && level == 1, "past it: the Lake's")
	game.open_title(s)
	tune, level = game.music_bed(s)
	testing.expect(t, tune == int(game.Zone.Lake) && level > 0 && game.quitting(s), "quit to the title: the run's tune ends (its chord)")
	s.run.hush = game.QUIT_RING + 0.01
	tune, level = game.music_bed(s)
	testing.expect(t, tune == 0 && level == 0, "...then a moment's quiet")
	testing.expect(t, game.music_fade(s) == game.QUIT_FADE, "...a quick fade, not the old slow one")
	s.run.hush = game.LAUNCH_HUSH + 0.01
	tune, level = game.music_bed(s)
	testing.expect(t, tune == game.title_tune(0) && tune >= len(game.Zone) && level > 0, "the title: its own theme")
	for _ in 0 ..< game.TITLE_PICKS - 1 do game.next_title_song(s)
	tune, level = game.music_bed(s)
	testing.expect(t, tune == int(game.Zone.Meadow), "the title's last pick: Dew, the Meadow's")
	game.next_title_song(s)
	testing.expect(t, s.run.title_song == 0, "then round to the first")
}

// [music] The synth plays the tune it's given and fades it in; told a new
// tune, it fades the old one to silence first, then starts the new one
// from its top and fades it in: never two at once.
@(test)
music_crossfades_through_silence :: proc(t: ^testing.T) {
	sy := new(game.Synth)
	defer free(sy)
	game.synth_init(sy, game.DEFAULT_TUNING.sound)
	buf := make([]f32, game.SYNTH_RATE / 10)
	defer delete(buf)
	sy.bed = {tune = f32(game.Zone.Meadow), music = 1}
	loud: f32
	for _ in 0 ..< 40 {
		game.synth_render(sy, buf)
		for x in buf do loud = max(loud, abs(x))
	}
	testing.expect(t, sy.music.playing == int(game.Zone.Meadow) && sy.now.music > 0.9, "the Meadow's, faded in")
	testing.expectf(t, loud > 0.05, "it sounds (%v)", loud)
	sy.bed.tune = f32(game.Zone.Cliffs)
	switched := false
	for _ in 0 ..< 60 {
		was := sy.music.playing
		game.synth_render(sy, buf)
		if sy.music.playing != was {
			switched = true
			testing.expectf(t, sy.now.music < 0.05, "it changes tune only in silence (%v, 0.1 s after)", sy.now.music)
		}
	}
	testing.expect(t, switched && sy.music.playing == int(game.Zone.Cliffs) && sy.now.music > 0.9, "the Cliffs', faded in")
}

// [zones] In the Storm works lightning strikes now and then, with far
// thunder; elsewhere, never.
@(test)
storm_lightning :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.start_level(s, 5)
	strikes := 0
	for _ in 0 ..< 60 * 12 {
		game.tick(s, DT)
		if s.flash == 1 do strikes += 1
	}
	testing.expect_value(t, strikes, 0)
	for p in s.level.placed[:s.level.n] do if game.CHUNKS[p.chunk].name == "storm gate" {
		s.ball.pos, s.camera = {p.x + 5, p.y - 0.5}, {p.x + 5, p.y - 0.5}
	}
	thunder := 0
	for _ in 0 ..< 60 * 25 {
		game.tick(s, DT)
		if s.flash == 1 do strikes += 1
		for e in game.take_sfx(s) do if e.kind == .Rain_Start do thunder += 1
	}
	testing.expectf(t, strikes >= 2 && thunder >= 2, "strikes %v, thunder %v", strikes, thunder)
}

// [music] The hurry-up doesn't jump the tempo mid-bar: it waits for the
// next bar line, then eases up to the hurry tempo over about a bar; and
// eases back down after.
@(test)
music_hurry_eases_from_a_bar_line :: proc(t: ^testing.T) {
	sy := new(game.Synth)
	defer free(sy)
	game.synth_init(sy, game.DEFAULT_TUNING.sound)
	buf := make([]f32, 64) // (~1.3 ms a render: step-exact enough)
	defer delete(buf)
	sy.bed = {tune = f32(game.Zone.Meadow), music = 1}
	for sy.music.step != 4 do game.synth_render(sy, buf) // mid-bar
	sy.bed.tempo = 1.25
	for sy.music.step != 16 {
		game.synth_render(sy, buf)
		if sy.music.step != 16 do testing.expectf(t, sy.music.tempo == 1, "no change till the bar line (step %v: %v)", sy.music.step, sy.music.tempo)
	}
	prev := sy.music.tempo
	steps := 0
	last := sy.music.step
	for sy.music.tempo < 1.25 && steps < 64 {
		game.synth_render(sy, buf)
		testing.expect(t, sy.music.tempo >= prev, "only up")
		prev = sy.music.tempo
		if sy.music.step != last do steps, last = steps + 1, sy.music.step
	}
	testing.expectf(t, sy.music.tempo == 1.25 && steps >= 12 && steps <= 20, "up over about a bar (%v steps)", steps)
	sy.bed.tempo = 0 // (the goal: back to 1)
	for _ in 0 ..< 200 do game.synth_render(sy, buf)
	testing.expect(t, sy.music.tempo < 1.25, "eased back down")
	for _ in 0 ..< 3000 do game.synth_render(sy, buf)
	testing.expect_value(t, sy.music.tempo, 1)
}

// [music] Tapped to play, the title theme ends: a chord rings out over his
// way out, and nothing after it; as the run starts the Meadow's tune comes
// up within a moment (Mark, 2026-12-16: the old handoff took ~4 s, a
// plain quick fade was too abrupt).
@(test)
music_title_to_run_is_tight :: proc(t: ^testing.T) {
	sy := new(game.Synth)
	defer free(sy)
	game.synth_init(sy, game.DEFAULT_TUNING.sound)
	buf := make([]f32, game.SYNTH_RATE / 20)
	defer delete(buf)
	title := game.title_tune(0)
	sy.bed = {tune = f32(title), music = 0.7}
	for _ in 0 ..< 80 do game.synth_render(sy, buf) // 4 s: up
	testing.expectf(t, sy.music.playing == title && sy.now.music > 0.65, "the title theme (%v)", sy.now.music)
	sy.bed = {tune = f32(title), music = 0.7, music_end = true} // tapped: his way out
	game.synth_render(sy, buf)
	testing.expect(t, sy.music.ending, "its ending, at once")
	early, late: f32
	for i in 0 ..< int(game.DEMO_EXIT_T * 20) - 1 {
		game.synth_render(sy, buf)
		for x in buf do if i < 5 {early = max(early, abs(x))} else if i >= 22 {late = max(late, abs(x))}
	}
	testing.expectf(t, early > 0.05 && late < early * 0.3, "it rings, then dies away (%v, then %v)", early, late)
	sy.bed = {tune = f32(game.Zone.Meadow), music = 1, music_fade = game.RUN_FADE} // the run
	for _ in 0 ..< 24 do game.synth_render(sy, buf) // 1.2 s
	testing.expectf(t, sy.music.playing == int(game.Zone.Meadow) && !sy.music.ending && sy.now.music > 0.99, "the Meadow's, up (%v)", sy.now.music)
}
