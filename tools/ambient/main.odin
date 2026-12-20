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
	s.kick, s.kick_pat = true, 1 << 0 | 1 << 3
	s.form = {{.B, 1}, {}, {}, {}, {}, {}}
	s.b_echo, s.bp_shift = 0, 0
	return s
}

deep_ambient :: proc() -> game.Song {
	s := game.RESERVE_SONGS[2] // Deep, as on main
	// The tune's four anchor notes only, long and soft.
	s.melody = {0, R, R, R, R, R, 7, R, R, R, R, R, R, R, R, R, 0, R, R, R, R, R, 3, R, R, R, R, R, R, R, R, R}
	s.lead_decay, s.lead_lvl = 1.8, 0.55
	// A low pad under it on the same chords (Am F G Am-D).
	s.harmony = {-5, R, R, R, R, R, R, R, -4, R, R, R, R, R, R, R, -10, R, R, R, R, R, R, R, -9, R, R, R, -7, R, R, R}
	s.harm_decay = 3
	s.bass_decay = 1.4
	s.form = {{.B, 1}, {}, {}, {}, {}, {}}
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

main :: proc() {
	dir := len(os.args) > 1 ? os.args[1] : "."
	t := game.DEFAULT_TUNING.sound
	if len(os.args) > 2 do t.crush, _ = strconv.parse_f32(os.args[2])

	Job :: struct {name: string, full, amb: game.Song, secs: int, fade_from, fade_len: f32}
	jobs := []Job{
		{"lantern", game.TITLE_SONGS[4], lantern_ambient(), 40, 14.545, 3.636}, // (a loop: 3.636 s)
		{"deep", game.RESERVE_SONGS[2], deep_ambient(), 46, 22.857, 5.714},     // (a loop: 5.714 s)
	}
	for j in jobs {
		full := render(t, j.full, j.secs)
		amb := render(t, j.amb, j.secs)
		for &x in amb do x *= 0.6 // (a bed: it sits under the scene, ~4 dB below the full song)
		write_wav(fmt.tprintf("%s/%s-full.wav", dir, j.name), full)
		write_wav(fmt.tprintf("%s/%s-ambient.wav", dir, j.name), amb)
		// Both from the same downbeat, so the crossfade lines up.
		mix := make([]f32, len(full))
		for i in 0 ..< len(full) {
			x := clamp((f32(i) / game.SYNTH_RATE - j.fade_from) / j.fade_len, 0, 1)
			mix[i] = amb[i] * (1 - x) + full[i] * x
		}
		write_wav(fmt.tprintf("%s/%s-ambient-into-full.wav", dir, j.name), mix)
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
