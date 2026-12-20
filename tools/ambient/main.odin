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
		amb.form = {{.A, 1}, {}, {}, {}, {}, {}}
		amb.stem = 1
		write_wav(fmt.tprintf("%s/anthem-ambient.wav", dir), render(t, amb, 28))
		long := full
		long.form = {{.A, 4}, {.B, 4}, {.Bp, 2}, {.B, 2}, {.C, 2}, {}}
		bed := long; bed.stem = 1
		rest := long; rest.stem = 2
		a := render(t, bed, 53)
		b := render(t, rest, 53)
		for i in 0 ..< len(a) do a[i] += b[i] * ramp(i, 2 * AL, AL)
		write_wav(fmt.tprintf("%s/anthem-ambient-into-full-layered.wav", dir), a)
		// Round 2 (Mark, 2026-12-20: try them all), each alone, then all four.
		trial :: proc(s: ^game.Song, k: int) {
			switch k {
			case 1: // Vibrato on the long notes (the lead held a little longer, so they can sing)
				s.vib, s.vib_delay, s.vib_ramp, s.vib_hz, s.lead_decay = 0.3, 0.06, 0.12, 6, 0.28
			case 2: // The echo builds: from B's second loop, louder each loop; all along in the B after the bridge
				s.b_echo_from, s.bp_bridge = 1, true
			case 3: // A singing voice under the bridge: a slow chromatic climb (C Db D E in F)
				s.sing = {-5, R, R, R, R, R, R, R, -4, R, R, R, R, R, R, R, -3, R, R, R, R, R, R, R, -1, R, R, R, R, R, R, R}
				s.sing_in, s.sing_decay, s.sing_vib = {.Bp}, 1.1, 0.25
				if s.vib == 0 do s.vib_delay, s.vib_ramp, s.vib_hz = 0.15, 0.3, 5.5
			case 4: // A second ending: the last loop of A and B closes on C (F, G, C)
				s.close_in = {.A, .B}
				s.close_melody = {0, R, 4, 7, R, 12, R, 11, R, 12, R, R, 8, R, 7, R, 9, R, 5, R, 7, R, 2, R, 0, R, R, R, R, R, -5, R}
				s.close_bass = {-24, R, -12, R, -24, R, -12, -24, -28, R, -16, R, -28, R, -16, -28, -31, R, -19, R, -29, R, -17, R, -24, R, -12, R, -24, R, -17, -25}
				s.close_harm = {4, R, R, R, 7, R, R, R, 3, R, R, R, 0, R, R, R, 0, R, R, R, -1, R, R, R, -5, R, R, R, R, R, R, R}
				s.close_pad = {{-12, -8, -5}, {}, {-12, -9, -4}, {}, {-12, -7, -3}, {-13, -10, -5}, {-12, -8, -5}, {}}
			}
		}
		NAMES := [5]string{"", "1-vibrato", "2-building-echo", "3-bridge-singer", "4-second-ending"}
		all := full
		for k in 1 ..= 4 {
			x := full
			trial(&x, k)
			trial(&all, k)
			write_wav(fmt.tprintf("%s/anthem-r2-%s.wav", dir, NAMES[k]), render(t, x, 46))
		}
		write_wav(fmt.tprintf("%s/anthem-r2-5-all-four.wav", dir), render(t, all, 46))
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
