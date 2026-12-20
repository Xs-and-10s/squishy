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

// The bridge's first half ends on E7, held, then the second half starts on C
// (Mark: the riskiest chord, hung, then no tension). Its fixes:
// a: E7 a beat, then Am (G# up to A; Am to C shares two notes)
// b: G7 instead (V of C; E7 is saved for the turn home)
// c: E7 a beat, then F (deceptive, then F to C: an amen)
bridge :: proc(s: ^game.Song, v: u8) {
	for i in 24 ..< 32 do s.e_melody[i], s.e_harm[i], s.e_bass[i] = R, R, R
	switch v {
	case 'a':
		s.e_melody[24], s.e_melody[28] = 11, 12
		s.e_harm[24], s.e_harm[28] = 7, 3
		s.e_bass[24], s.e_bass[28] = -29, -24
		s.e_pad[7] = {-12, -9, -5}
	case 'b':
		s.e_melody[24] = 14
		s.e_harm[24], s.e_harm[28] = 5, 8
		s.e_bass[24], s.e_bass[30] = -26, -19
		s.e_pad[6] = {-14, -10, -4}
	case 'c':
		s.e_melody[24], s.e_melody[28] = 11, 12
		s.e_harm[24], s.e_harm[28] = 7, 3
		s.e_bass[24], s.e_bass[28] = -29, -28
		s.e_pad[7] = {-16, -12, -9}
	}
}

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
	for v in ([]u8{'a', 'b', 'c'}) {
		song := full
		bridge(&song, v)
		w := render(t, song, 74)
		write_wav(fmt.tprintf("%s/deep-full-bridge-%c.wav", dir, v), w)
		write_wav(fmt.tprintf("%s/clip-deep-bridge-%c.wav", dir, v), w[28 * game.SYNTH_RATE:50 * game.SYNTH_RATE])
	}
	write_wav(fmt.tprintf("%s/clip-deep-bridge-0-current.wav", dir), render(t, full, 50)[28 * game.SYNTH_RATE:])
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
