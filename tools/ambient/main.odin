/*
Preview renders (not the game): Lantern, Deep and Squish Anthem, each as on main ("full")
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
	s.form = {{.A, 1}, {}, {}, {}, {}, {}, {}, {}}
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
		// Glimmer trials (Mark, 2026-12-20: the merged glimmer-in-every-B sounded off-key).
		g := full
		g.b2_all = true
		write_wav(fmt.tprintf("%s/deep-glimmer-every-B.wav", dir), render(t, g, 74))
		g.b2_all_answers = true
		write_wav(fmt.tprintf("%s/deep-glimmer-every-B-answers-only.wav", dir), render(t, g, 74))
		long := full
		long.form = {{.A, 4}, {.B, 4}, {.E, 2}, {.B, 2}, {.C, 2}, {}, {}, {}}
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

	if which == "brass" {
		// Brass Attacks (RESERVE_SONGS[5]): the song (once round, then back
		// into the hook), the intro alone, its bed alone (part A's: the bass,
		// ride, congas, kick, pad), and the layered handoff: four loops of A,
		// the first two on the bed alone, then the rest fades in over loop 3.
		// (A loop: 5.45 s.)
		BL :: 60.0 / 176 * 16
		full := game.RESERVE_SONGS[5]
		write_wav(fmt.tprintf("%s/brass-full.wav", dir), render(t, full, 90))
		intro := full
		intro.form = {{.Blast, 1}, {.Riff, 1}, {.Scramble, 1}, {.A, 2}, {}, {}, {}, {}}
		write_wav(fmt.tprintf("%s/brass-intro-and-A.wav", dir), render(t, intro, 28))
		// Faster (Mark: what about ~200 bpm?): the same, at 200.
		fast := full
		fast.bpm = 100
		write_wav(fmt.tprintf("%s/brass-200bpm-full.wav", dir), render(t, fast, 80))
		fast.form = intro.form
		write_wav(fmt.tprintf("%s/brass-200bpm-intro-and-A.wav", dir), render(t, fast, 25))
		amb := full
		amb.form = {{.A, 1}, {}, {}, {}, {}, {}, {}, {}}
		amb.form_restart = 0
		amb.stem = 1
		write_wav(fmt.tprintf("%s/brass-ambient.wav", dir), render(t, amb, 33))
		long := full
		long.form = {{.A, 4}, {.B, 4}, {.E, 2}, {.Bp, 2}, {.C, 1}, {}, {}, {}}
		long.form_restart = 0
		bed := long; bed.stem = 1
		rest := long; rest.stem = 2
		a := render(t, bed, 75)
		b := render(t, rest, 75)
		for i in 0 ..< len(a) do a[i] += b[i] * ramp(i, 2 * BL, BL)
		write_wav(fmt.tprintf("%s/brass-ambient-into-full-layered.wav", dir), a)
		return
	}

	if which == "anthem" {
		// Squish Anthem, developed (RESERVE_SONGS[4]): the song, the title
		// candidate as it was (to compare), its bed alone (part A's: pad,
		// bass, bells, kick on 1 and 3), and the layered handoff: two more
		// loops of A up front on the bed alone, then the rest fades in over
		// loop 3. (A loop: 3.429 s.)
		AL :: 60.0 / 140 * 8
		full := game.RESERVE_SONGS[4]
		write_wav(fmt.tprintf("%s/anthem-full.wav", dir), render(t, full, 46))
		write_wav(fmt.tprintf("%s/anthem-title-as-it-was.wav", dir), render(t, game.TITLE_SONGS[5], 38))
		amb := full
		amb.form = {{.A, 1}, {}, {}, {}, {}, {}, {}, {}}
		amb.stem = 1
		write_wav(fmt.tprintf("%s/anthem-ambient.wav", dir), render(t, amb, 28))
		long := full
		long.form = {{.A, 4}, {.B, 4}, {.Bp, 2}, {.B, 2}, {.C, 2}, {}, {}, {}}
		bed := long; bed.stem = 1
		rest := long; rest.stem = 2
		a := render(t, bed, 53)
		b := render(t, rest, 53)
		for i in 0 ..< len(a) do a[i] += b[i] * ramp(i, 2 * AL, AL)
		write_wav(fmt.tprintf("%s/anthem-ambient-into-full-layered.wav", dir), a)
		// Twice round (the fill waits for the second A).
		write_wav(fmt.tprintf("%s/anthem-twice-round.wav", dir), render(t, full, 84))
		return
	}

	// Lantern, developed (RESERVE_SONGS[3]): the song, its bed alone (part
	// A's: pad, bass, bells, clock, heartbeat), and the layered handoff: the
	// song with two more loops of A up front, the bed alone for those two,
	// then the rest fades in over loop 3. (A loop: 3.636 s.)
	LL :: 60.0 / 132 * 8
	full := game.RESERVE_SONGS[3]
	write_wav(fmt.tprintf("%s/lantern-full.wav", dir), render(t, full, 48))
	write_wav(fmt.tprintf("%s/lantern-twice-round.wav", dir), render(t, full, 92))


	amb := full
	amb.form = {{.A, 1}, {}, {}, {}, {}, {}, {}, {}}
	amb.stem = 1
	write_wav(fmt.tprintf("%s/lantern-ambient.wav", dir), render(t, amb, 30))
	long := full
	long.form = {{.A, 4}, {.B, 4}, {.E, 2}, {.Bp, 2}, {.C, 2}, {}, {}, {}}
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
