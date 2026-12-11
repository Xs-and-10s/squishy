/*
Writes every event's sound, one after another, to a WAV file, to listen to
the vocabulary without the game (16-bit mono, game.SYNTH_RATE).

	odin run tools/sfx -- <out.wav> [crush] [music | song1]

With "music": the zone tunes instead, each for 9 s, changing tune as a
level does (fading through silence). With "song1": the Meadow / title
tune's candidates, 12 s each.
*/
package sfx

import "core:fmt"
import "core:os"
import "core:strconv"

import game "../../src/game"

main :: proc() {
	out := len(os.args) > 1 ? os.args[1] : "sounds.wav"
	t := game.DEFAULT_TUNING.sound
	if len(os.args) > 2 do t.crush, _ = strconv.parse_f32(os.args[2])
	sy := new(game.Synth)
	game.synth_init(sy, t)
	gap := game.SYNTH_RATE * 9 / 10
	samples: [dynamic]i16
	if len(os.args) > 3 && os.args[3] == "song1" {
		// The Meadow / title tune's candidates (sound.song1), 12 s each.
		sec := make([]f32, game.SYNTH_RATE)
		names := []string{"0 the first", "1 Sunrise run", "2 Dew", "3 Goo groove"}
		for name, i in names {
			fmt.printfln("%5.1f s  %s", f32(len(samples)) / game.SYNTH_RATE, name)
			sy.tuning.song1 = f32(i)
			sy.music = {}
			sy.now.music = 0
			sy.bed = {tune = f32(game.Zone.Meadow), music = 1}
			for _ in 0 ..< 12 {
				game.synth_render(sy, sec)
				for x in sec do append(&samples, i16(clamp(x, -1, 1) * 32767))
			}
		}
		write_wav(out, samples[:])
		return
	}
	if len(os.args) > 3 && os.args[3] == "music" {
		sec := make([]f32, game.SYNTH_RATE)
		for z in ([]game.Zone{.Meadow, .Cliffs, .Lake, .Storm}) {
			fmt.printfln("%5.1f s  %v", f32(len(samples)) / game.SYNTH_RATE, z)
			sy.bed = {tune = f32(z), music = 1}
			for _ in 0 ..< 9 {
				game.synth_render(sy, sec)
				for x in sec do append(&samples, i16(clamp(x, -1, 1) * 32767))
			}
		}
		write_wav(out, samples[:])
		return
	}
	buf := make([]f32, gap)
	for k in game.Buzz {
		game.synth_event(sy, k)
		game.synth_render(sy, buf)
		for x in buf do append(&samples, i16(clamp(x, -1, 1) * 32767))
		fmt.printfln("%5.1f s  %v", f32(len(samples) - gap) / game.SYNTH_RATE, k)
	}
	// The beds, a second each: roll, ice, air, water, hang, rumble, rain.
	beds := []game.Sound_Bed{{roll = 0.8}, {roll_ice = 0.8}, {air = 0.8}, {water = 1}, {hang = 1}, {rumble = 1}, {rain = 1}}
	names := []string{"roll", "ice", "air", "water", "hang drone", "gate rumble", "rain"}
	one := make([]f32, game.SYNTH_RATE)
	for b, i in beds {
		fmt.printfln("%5.1f s  bed: %s", f32(len(samples)) / game.SYNTH_RATE, names[i])
		sy.bed = b
		game.synth_render(sy, one)
		for x in one do append(&samples, i16(clamp(x, -1, 1) * 32767))
	}
	sy.bed = {}
	game.synth_render(sy, buf)
	for x in buf do append(&samples, i16(clamp(x, -1, 1) * 32767))

	write_wav(out, samples[:])
}

write_wav :: proc(out: string, samples: []i16) {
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
