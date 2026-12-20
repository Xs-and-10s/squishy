/*
Preview renders (not the game): Lantern and Deep, each as on main ("full")
and as an ambient bed on the same chords, tempo and loop ("ambient"), plus a
demo crossfading ambient into full.

	odin build tools/ambient -out:/tmp/ambient -collection:sq=src
	/tmp/ambient <out_dir> [crush]
*/
package ambient

import "core:fmt"
import "core:os"
import "core:strconv"

import game "../../src/game"

R :: game.R
KICK :: 1.4 // Lantern's heartbeat, ~3 dB up (Mark: slightly louder)

lantern_ambient :: proc() -> game.Song {
	s := game.TITLE_SONGS[4] // Lantern, as on main
	// The music box stops; a bell tolls each chord's root instead (Em C Am B).
	s.melody = {0, R, R, R, R, R, R, R, -4, R, R, R, R, R, R, R, 5, R, R, R, R, R, R, R, 7, R, R, R, R, R, R, R}
	s.lead_decay, s.lead_lp, s.lead_lvl = 1.4, 1500, 0.55
	// B's slow sine tune stays, as a held pad.
	s.harm_decay = 2.6
	s.bass_decay = 0.9
	s.hat = false
	// A heartbeat: lub-dub once a bar.
	s.kick, s.kick_pat, s.kick_lvl = true, 1 << 0 | 1 << 3, KICK
	s.form = {{.B, 1}, {}, {}, {}, {}, {}}
	s.b_echo, s.bp_shift = 0, 0
	return s
}

deep_ambient :: proc() -> game.Song {
	s := game.RESERVE_SONGS[2] // Deep, developed: its bed (pad, bass) is the ambient
	// The tune's four anchor notes only, long and soft.
	s.melody = {0, R, R, R, R, R, 7, R, R, R, R, R, R, R, R, R, 0, R, R, R, R, R, 3, R, R, R, R, R, R, R, R, R}
	s.lead_decay, s.lead_lvl = 1.8, 0.55
	s.form = {{.A, 1}, {}, {}, {}, {}, {}}
	return s
}

render :: proc(t: game.Sound_Tuning, song: game.Song, secs: int) -> []f32 {
	game.TUNES[.Lake] = song
	sy := new(game.Synth)
	game.synth_init(sy, t)
	sy.bed = {tune = f32(game.Zone.Lake), music = 1}
	out := make([]f32, secs * game.SYNTH_RATE)
	sec := make([]f32, game.SYNTH_RATE)
	for i in 0 ..< secs {
		game.synth_render(sy, sec)
		copy(out[i * game.SYNTH_RATE:], sec)
	}
	return out
}

ramp :: proc(i: int, from, length: f32) -> f32 {
	return clamp((f32(i) / game.SYNTH_RATE - from) / length, 0, 1)
}

main :: proc() {
	dir := len(os.args) > 1 ? os.args[1] : "."
	t := game.DEFAULT_TUNING.sound
	if len(os.args) > 2 do t.crush, _ = strconv.parse_f32(os.args[2])

	// Deep: the developed song, its ambient bed, and the layered handoff:
	// the song with two more loops of A up front, its bed alone plus the
	// anchor notes for those two, then the rest fades in over loop 3 as
	// the anchors fade out. (A loop: 5.714 s.)
	LOOP :: 60.0 / 84 * 8
	full := game.RESERVE_SONGS[2]
	write_wav(fmt.tprintf("%s/deep-full.wav", dir), render(t, full, 74))
	{
		// The forest-swamp, twice through: the creatures' polyrhythm, then
		// none (Mark). Frog: a 12-sixteenth cycle (3 beats: across the bar),
		// "jug-o-rum" long-short. Cicadas: 3+3+2 each half bar. Bubbles: every
		// 6 (a dotted quarter). Birds: a 16 cycle, off the beat. All four
		// line up again every 3 bars.
		song := full
		song.swamp = true
		song.frog_cyc = {12, {-24, R, R, -29, R, R, R, R, R, R, R, R, R, R, R, R}}
		song.cic_cyc = {8, {1, R, R, 2, R, R, 2, R, R, R, R, R, R, R, R, R}}
		song.bub_cyc = {6, {R, R, R, R, 15, R, R, R, R, R, R, R, R, R, R, R}}
		song.bird_cyc = {16, {R, R, R, R, R, 19, R, 24, R, R, R, R, R, 22, R, R}}
		game.TUNES[.Lake] = song
		sy := new(game.Synth)
		game.synth_init(sy, t)
		sy.bed = {tune = f32(game.Zone.Lake), music = 1}
		lp: f64 = 12 * LOOP * game.SYNTH_RATE
		once := int(lp)
		w := make([]f32, 2 * once + 6 * game.SYNTH_RATE)
		game.synth_render(sy, w[:once])
		game.TUNES[.Lake] = full
		game.synth_render(sy, w[once:])
		write_wav(fmt.tprintf("%s/deep-swamp-polyrhythm-then-none.wav", dir), w)
		// The other way: a droning swamp bed (creatures at random, cicadas
		// swelling slowly) with Deep on top, once through.
		bed := full
		bed.swamp_bed = true
		write_wav(fmt.tprintf("%s/deep-over-swamp-bed.wav", dir), render(t, bed, 74))
	}
	write_wav(fmt.tprintf("%s/deep-ambient.wav", dir), render(t, deep_ambient(), 40))
	{
		long := full
		long.form = {{.A, 4}, {.B, 4}, {.E, 2}, {.B, 2}, {.C, 2}, {}}
		bed := long; bed.stem = 1
		rest := long; rest.stem = 2
		anchors := deep_ambient(); anchors.stem = 2
		a := render(t, bed, 86)
		b := render(t, rest, 86)
		c := render(t, anchors, 86)
		for i in 0 ..< len(a) {
			x := ramp(i, 2 * LOOP, LOOP)
			a[i] += b[i] * x + c[i] * (1 - x)
		}
		write_wav(fmt.tprintf("%s/deep-ambient-into-full-layered.wav", dir), a)
	}
	// Lantern: its ambient bed stays in; the music box and hat (the full
	// version's A, its bass left to the bed) fade in over loop 5.
	{
		LL :: 60.0 / 132 * 8
		amb := render(t, lantern_ambient(), 40)
		top := game.TITLE_SONGS[4]
		top.form = {{.A, 1}, {}, {}, {}, {}, {}}
		top.stem = 2
		box := render(t, top, 40)
		for i in 0 ..< len(amb) do amb[i] = amb[i] * 0.75 + box[i] * ramp(i, 4 * LL, LL)
		write_wav(fmt.tprintf("%s/lantern-ambient-into-full-layered.wav", dir), amb)
		solo := render(t, lantern_ambient(), 40)
		for &x in solo do x *= 0.75
		write_wav(fmt.tprintf("%s/lantern-ambient.wav", dir), solo)
	}
}

write_wav :: proc(out: string, f: []f32) {
	samples := make([]i16, len(f))
	for x, i in f do samples[i] = i16(clamp(x, -1, 1) * 32767)
	data := len(samples) * 2
	h: [dynamic]u8
	put :: proc(h: ^[dynamic]u8, v: u32, n: int) {for i in 0 ..< n do append(h, u8(v >> uint(8 * i)))}
	append(&h, "RIFF")
	put(&h, u32(36 + data), 4)
	append(&h, "WAVEfmt ")
	put(&h, 16, 4); put(&h, 1, 2); put(&h, 1, 2)
	put(&h, game.SYNTH_RATE, 4); put(&h, game.SYNTH_RATE * 2, 4)
	put(&h, 2, 2); put(&h, 16, 2)
	append(&h, "data")
	put(&h, u32(data), 4)
	append(&h, ..([^]u8)(raw_data(samples))[:data])
	if err := os.write_entire_file(out, h[:]); err != nil {
		fmt.eprintln("can't write", out, err)
		os.exit(1)
	}
	fmt.println("wrote", out)
}
