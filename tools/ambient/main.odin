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
	if song.chart_id > 0 do sy.bed.music_fade = 0.01 // (a chart starts on a hit: no fade in, as the boss song cuts in)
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
		// Brass Attacks (RESERVE_SONGS[5], a chart): once round and back into
		// the blast, and its bed alone (the bass, kick, pad, ride, congas).
		full := game.RESERVE_SONGS[5]
		write_wav(fmt.tprintf("%s/brass-full.wav", dir), render(t, full, 100))
		bed := full
		bed.stem = 1
		write_wav(fmt.tprintf("%s/brass-bed.wav", dir), render(t, bed, 100))
		// Mark's blend: vibes lead, glockenspiel an octave over them, a
		// marimba doubling the bass on 1 and 3; the whole song, and with
		// the marimba alone left out (to compare).
		bl := full
		bl.lead_voice, bl.lead_decay, bl.lead_lp, bl.vib, bl.scoop, bl.mallet_bass = 7, 1.8, 0, 0, 0, true
		write_wav(fmt.tprintf("%s/brass-blend-full.wav", dir), render(t, bl, 100))
		// The section on mallets (Mark's pick), over the blend; no blast.
		bl.mallet_bass, bl.section_voice, bl.section_gain = true, 5, 2
		write_wav(fmt.tprintf("%s/brass-mallet-section-full.wav", dir), render(t, bl, 96))
		// Staccato, rolling only where it held (Mark), ringing through an effect.
		for fx in 0 ..= 2 {
			bl.section_fx = u8(fx)
			write_wav(fmt.tprintf("%s/brass-staccato-fx%d.wav", dir, fx), render(t, bl, 96))
		}
		bl.section_fx = 0
		if len(os.args) > 4 {
			bl.stab_lvl = 0.0001
			write_wav(fmt.tprintf("%s/nosection.wav", dir), render(t, bl, 96))
		}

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
