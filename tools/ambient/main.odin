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

// Round 4 trials (Mark, 2026-12-20; round 3's keeps are in the song):
// g1/g2 the first glimmer (the B after the bridge, the tune's first phrase:
// its E clashed with the D major's F#); r1/r2 a run at the bridge's first
// half end (E7, then F, into C); d drips (kept for later).
round4 :: proc(s: ^game.Song, what: string) {
	for c in what do switch c {
	case 'g':
		// g1: the tune sings the F# itself (B ... F#), the second voice under it on D, the ripple in D.
		s.b2_melody = s.melody
		s.b2_melody[28] = -3
		s.b2_harm_q = s.b2_harm
		s.b2_harm_q[28] = -7
		s.b2_ripple = s.ripple
		s.b2_ripple[29], s.b2_ripple[30], s.b2_ripple[31] = 21, 17, 21
	case 'h':
		// g2: the tune keeps its E (a 9th over D), the second voice on D, the ripple in D.
		s.b2_harm_q = s.b2_harm
		s.b2_harm_q[28] = -7
		s.b2_ripple = s.ripple
		s.b2_ripple[29], s.b2_ripple[30], s.b2_ripple[31] = 21, 17, 21
	case 'r':
		// r1: up E7's arpeggio (G# B D), down from C (C A G F) into the E on C.
		s.e_melody[24], s.e_melody[25], s.e_melody[26], s.e_melody[27] = 11, R, 14, 17
		s.e_melody[28], s.e_melody[29], s.e_melody[30], s.e_melody[31] = 15, 12, 10, 8
	case 's':
		// r2: up by step (G# A B C), down (A G F) into the E on C.
		s.e_melody[24], s.e_melody[25], s.e_melody[26], s.e_melody[27] = 11, R, 12, 14
		s.e_melody[28], s.e_melody[29], s.e_melody[30], s.e_melody[31] = 15, 12, 10, 8
	case 'd':
		s.drip = {R, R, R, R, R, 19, R, R, R, R, R, R, R, R, 24, R, R, R, R, R, R, R, R, 15, R, R, R, R, R, R, 22, R}
		s.drip_in = {.B, .C}
	}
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
	clip :: proc(w: []f32, a, b: int) -> []f32 {return w[a * game.SYNTH_RATE:b * game.SYNTH_RATE]}
	trials := []struct {name, what: string, a, b: int} {
		{"clip-glimmer-0-current", "", 44, 58}, {"clip-glimmer-g1-tune-sings-F-sharp", "g", 44, 58}, {"clip-glimmer-g2-tune-keeps-E", "h", 44, 58},
		{"clip-bridge-run-0-current", "", 32, 48}, {"clip-bridge-run-r1-arpeggio-up-scale-down", "r", 32, 48}, {"clip-bridge-run-r2-scale-up-and-down", "s", 32, 48},
	}
	for tr in trials {
		song := full
		round4(&song, tr.what)
		write_wav(fmt.tprintf("%s/deep-r4-%s.wav", dir, tr.name), clip(render(t, song, 60), tr.a, tr.b))
	}
	{
		song := full
		round4(&song, "d")
		write_wav(fmt.tprintf("%s/deep-r4-full-plus-drips.wav", dir), render(t, song, 74))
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
