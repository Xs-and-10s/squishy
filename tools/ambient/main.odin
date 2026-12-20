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

// Lantern round 4 (Mark, 2026-12-20), each on its own: 4 the darkest
// chord (F major, the Neapolitan, in place of Am before C's last B7), 5 a
// low E drone under the pressure section, 6 the clock as a character
// (quarter ticks under pressure and at the climax; frozen for the half bar
// into each stop, restarting hard with the hook).
lantern_round4 :: proc(s: ^game.Song, what: string) {
	switch what {
	case "4":
		s.close_in = {.C}
		s.close_melody = s.melody
		for n, i in ([8]i8{1, 8, 13, 17, 20, 17, 13, 8}) do s.close_melody[16 + i] = n
		s.close_bass = s.bass_line
		s.close_bass[16], s.close_bass[22] = -23, -23
		for i in 0 ..< 32 do s.close_harm[i] = R
		s.close_pad = s.pad
		s.close_pad[4], s.close_pad[5] = {-11, -7, -4}, {}
		s.close_bell = s.bell
		s.close_bell[16] = -11
	case "5":
		s.drone, s.drone_in = -36, {.E}
	case "6":
		s.tick_fast, s.tick_freeze, s.tick_lvl = {.E, .Bp}, true, 2 // (and twice as loud, so it reads as a character)
	}
}

main :: proc() {
	dir := len(os.args) > 1 ? os.args[1] : "."
	t := game.DEFAULT_TUNING.sound
	if len(os.args) > 2 do t.crush, _ = strconv.parse_f32(os.args[2])
	which := len(os.args) > 3 ? os.args[3] : "lantern"

	if which == "deep" {
		// Deep: the song, its ambient bed, and the layered handoff: the song
		// with two more loops of A up front, its bed alone plus the anchor
		// notes for those two, then the rest fades in over loop 3 as the
		// anchors fade out. (A loop: 5.714 s.)
		LOOP :: 60.0 / 84 * 8
		full := game.RESERVE_SONGS[2]
		write_wav(fmt.tprintf("%s/deep-full.wav", dir), render(t, full, 74))
		write_wav(fmt.tprintf("%s/deep-ambient.wav", dir), render(t, deep_ambient(), 40))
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
		return
	}

	// Lantern, developed (RESERVE_SONGS[3]): the song, its bed alone (part
	// A's: pad, bass, bells, clock, heartbeat), and the layered handoff: the
	// song with two more loops of A up front, the bed alone for those two,
	// then the rest fades in over loop 3. (A loop: 3.636 s.)
	LL :: 60.0 / 132 * 8
	full := game.RESERVE_SONGS[3]
	write_wav(fmt.tprintf("%s/lantern-full.wav", dir), render(t, full, 48))
	for tr in ([]struct {name, what: string}{{"4-darkest-chord", "4"}, {"5-pedal-drone", "5"}, {"6-clock-as-character", "6"}}) {
		song := full
		lantern_round4(&song, tr.what)
		write_wav(fmt.tprintf("%s/lantern-r4-%s.wav", dir, tr.name), render(t, song, 52))
	}


	amb := full
	amb.form = {{.A, 1}, {}, {}, {}, {}, {}}
	amb.stem = 1
	write_wav(fmt.tprintf("%s/lantern-ambient.wav", dir), render(t, amb, 30))
	long := full
	long.form = {{.A, 4}, {.B, 4}, {.E, 2}, {.Bp, 2}, {.C, 2}, {}}
	bed := long; bed.stem = 1
	rest := long; rest.stem = 2
	a := render(t, bed, 56)
	b := render(t, rest, 56)
	for i in 0 ..< len(a) do a[i] += b[i] * ramp(i, 2 * LL, LL)
	write_wav(fmt.tprintf("%s/lantern-ambient-into-full-layered.wav", dir), a)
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
