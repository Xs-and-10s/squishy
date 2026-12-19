/*
Writes every event's sound, one after another, to a WAV file, to listen to
the vocabulary without the game (16-bit mono, game.SYNTH_RATE).

	odin run tools/sfx -- <out.wav> [crush] [music]

With "music": the zone tunes instead, each for 9 s, changing tune as a
level does (fading through silence).

	odin run tools/sfx -- <out.wav> [crush] form <zone> <parts> <secs>

	odin run tools/sfx -- <out.wav> [crush] title <n> <secs>

	odin run tools/sfx -- <out.wav> [crush] boss

	odin run tools/sfx -- <out.wav> [crush] quit [cliffs|lake|storm]

	odin run tools/sfx -- <out.wav> [crush] hatch

With "hatch": zone 1's hatch as the game plays it (no music): standing
under it (its hum), a jump and a double jump bonking it, then a jump, a
Hang Tap (the count-in, the pop) and up through it.

With "quit": a zone's tune (the Meadow's), paused, then quit to the
title: its chord, a quick fade, the title theme.

With "boss": Saggy's fight as the music plays it: the Storm song fading
to silence at the arena's door, a hush, then Blue Signal at full as he
drops into view (his landing: thunder) at 1.00, a split, 1.06, two
merging back, another split, 1.12, the last pop and the win chord, and
the ring stems springing up.

With "title": title theme n (1 ..; the last is Dew) for secs, its own form.

With "form": one zone's tune for secs, through the form given as parts and
loops, e.g. "A4,B4,C2" (P: B'; or "-" for the song's own form). BP_SHIFT=n
sets B''s key change.
*/
package sfx

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

import game "../../src/game"

main :: proc() {
	out := len(os.args) > 1 ? os.args[1] : "sounds.wav"
	t := game.DEFAULT_TUNING.sound
	if len(os.args) > 2 do t.crush, _ = strconv.parse_f32(os.args[2])
	sy := new(game.Synth)
	game.synth_init(sy, t)
	gap := game.SYNTH_RATE * 9 / 10
	samples: [dynamic]i16
	if len(os.args) > 3 && os.args[3] == "handoff" {
		// The title theme 8 s, a tap (his 1.5 s way out), then the run's
		// first 8 s: the music's handoff as the game plays it.
		tenth := make([]f32, game.SYNTH_RATE / 10)
		title := f32(game.title_tune(0))
		run :: proc(sy: ^game.Synth, buf: []f32, samples: ^[dynamic]i16, n: int) {
			for _ in 0 ..< n {
				game.synth_render(sy, buf)
				for x in buf do append(samples, i16(clamp(x, -1, 1) * 32767))
			}
		}
		sy.bed = {tune = title, music = 0.7}
		run(sy, tenth, &samples, 80)
		sy.bed = {tune = title, music = 0.7, music_end = true}
		run(sy, tenth, &samples, int(game.DEMO_EXIT_T * 10))
		sy.bed = {tune = f32(game.Zone.Meadow), music = 1, music_fade = game.RUN_FADE}
		run(sy, tenth, &samples, 12)
		sy.bed = {tune = f32(game.Zone.Meadow), music = 1}
		run(sy, tenth, &samples, 68)
		write_wav(out, samples[:])
		return
	}
	if len(os.args) > 3 && os.args[3] == "hatch" {
		g := new(game.State)
		game.init(g, game.DEFAULT_TUNING)
		game.start_level(g, 0)
		g.tuning.logic.ghost = false
		for p in g.level.placed[:g.level.n] do if game.CHUNKS[p.chunk].name == "hatch" {
			g.ball.pos, g.ball.vel = {p.x + 6.5, p.y - game.ball_radius(g)}, {}
		}
		DT :: f32(1.0 / 120)
		buf := make([]f32, game.SYNTH_RATE / 120)
		step :: proc(g: ^game.State, sy: ^game.Synth, buf: []f32, samples: ^[dynamic]i16, secs: f32) {
			for t := f32(0); t < secs; t += DT {
				game.tick(g, DT)
				for e in game.take_sfx(g) do game.synth_event(sy, e.kind, e.scale)
				sy.bed = g.bed
				sy.bed.music = 0
				game.synth_render(sy, buf)
				for x in buf do append(samples, i16(clamp(x, -1, 1) * 32767))
			}
		}
		up :: proc(g: ^game.State) {game.handle_gesture(g, {kind = .Swipe, dir = {0, -1}, len = 1000})}
		step(g, sy, buf, &samples, 2) // under it: the hum
		up(g) // a jump: bonk
		step(g, sy, buf, &samples, 0.3)
		up(g) // a double jump: bonk
		step(g, sy, buf, &samples, 1.5)
		up(g)
		for i := 0; i < 120 && g.ball.vel.y < -0.5; i += 1 do step(g, sy, buf, &samples, DT)
		game.start_hang(g)
		h := -1
		for k, i in g.room.blocks[:g.room.block_n] do if game.is_hatch(k) && game.hatch_under(g, k) do h = i
		for i := 0; i < 120 && !g.room.blocks[h].gone; i += 1 do step(g, sy, buf, &samples, DT)
		step(g, sy, buf, &samples, 0.12) // (a human's beat)
		up(g)
		step(g, sy, buf, &samples, 0.15)
		g.key_move = 1 // (out onto the shelf)
		step(g, sy, buf, &samples, 2.3)
		write_wav(out, samples[:])
		return
	}
	if len(os.args) > 3 && os.args[3] == "quit" {
		// A run quit to the title: the Meadow 6 s, paused 1 s, QUIT: its
		// chord rings, a quick fade, then the title theme 6 s.
		tenth := make([]f32, game.SYNTH_RATE / 10)
		play :: proc(sy: ^game.Synth, buf: []f32, samples: ^[dynamic]i16, tenths: int) {
			for _ in 0 ..< tenths {
				game.synth_render(sy, buf)
				for x in buf do append(samples, i16(clamp(x, -1, 1) * 32767))
			}
		}
		z := f32(game.Zone.Meadow)
		if len(os.args) > 4 do switch os.args[4] {
		case "cliffs": z = f32(game.Zone.Cliffs)
		case "lake":   z = f32(game.Zone.Lake)
		case "storm":  z = f32(game.Zone.Storm)
		}
		sy.bed = {tune = z, music = 1}
		play(sy, tenth, &samples, 60)
		sy.bed = {tune = z, music = 0.4}
		play(sy, tenth, &samples, 10)
		sy.bed = {tune = z, music = 0.7, music_end = true, music_fade = game.QUIT_FADE}
		play(sy, tenth, &samples, int(game.QUIT_RING * 10))
		sy.bed = {music_fade = game.QUIT_FADE}
		play(sy, tenth, &samples, 3)
		sy.bed = {tune = f32(game.title_tune(0)), music = 0.7, music_cut = true}
		play(sy, tenth, &samples, 60)
		write_wav(out, samples[:])
		return
	}
	if len(os.args) > 3 && os.args[3] == "boss" {
		tenth := make([]f32, game.SYNTH_RATE / 10)
		play :: proc(sy: ^game.Synth, buf: []f32, samples: ^[dynamic]i16, tenths: int) {
			for _ in 0 ..< tenths {
				game.synth_render(sy, buf)
				for x in buf do append(samples, i16(clamp(x, -1, 1) * 32767))
			}
		}
		bt := game.DEFAULT_BOSS
		sy.bed = {tune = f32(game.Zone.Storm), music = 1}
		play(sy, tenth, &samples, 50)
		sy.bed = {} // (the door: hush)
		play(sy, tenth, &samples, 40)
		sy.bed = {tune = f32(game.BOSS_TUNE), music = 1, music_cut = true} // (he drops into view)
		play(sy, tenth, &samples, 7)
		game.synth_event(sy, .Rain_Start, 1)
		game.synth_event(sy, .Boss_Land, 1)
		play(sy, tenth, &samples, 103)
		game.synth_event(sy, .Boss_Split, 1)
		sy.bed.tempo = bt.tempo[.Medium]
		play(sy, tenth, &samples, 6)
		game.synth_event(sy, .Boss_Land, 0.5)
		play(sy, tenth, &samples, 60)
		game.synth_event(sy, .Boss_Merge, 1)
		play(sy, tenth, &samples, 30)
		game.synth_event(sy, .Boss_Split, 1)
		sy.bed.tempo = bt.tempo[.Small]
		play(sy, tenth, &samples, 90)
		game.synth_event(sy, .Fruit_Pop, 1)
		game.synth_event(sy, .Fanfare, 1)
		sy.bed.music_end = true
		play(sy, tenth, &samples, 6)
		for i in 0 ..< 3 {
			game.synth_event(sy, .Stem_Up, f32(i + 1) / 3)
			play(sy, tenth, &samples, 3)
		}
		play(sy, tenth, &samples, 30)
		write_wav(out, samples[:])
		return
	}
	if len(os.args) > 5 && os.args[3] == "title" {
		n, _ := strconv.parse_int(os.args[4])
		secs, _ := strconv.parse_int(os.args[5])
		sec := make([]f32, game.SYNTH_RATE)
		// FORM="A2,B4,C2" sets its form (P: B'); BP_SHIFT its B' key.
		song := game.tune_song(game.title_tune(n - 1))
		if f := os.get_env("FORM", context.temp_allocator); f != "" {
			song.form = {}
			for part, i in strings.split(f, ",") {
				p: game.Part
				switch part[0] {
				case 'B': p = .B
				case 'P': p = .Bp
				case 'C': p = .C
				}
				k, _ := strconv.parse_int(part[1:])
				song.form[i] = {p, u8(k)}
			}
		}
		if v, ok := strconv.parse_int(os.get_env("BP_SHIFT", context.temp_allocator)); ok do song.bp_shift = i8(v)
		if os.get_env("BP_MIXO", context.temp_allocator) != "" do song.bp_melody = game.ANTHEM_MIXO_BRIDGE
		sy.bed = {tune = f32(game.title_tune(n - 1)), music = 1}
		for _ in 0 ..< secs {
			game.synth_render(sy, sec)
			for x in sec do append(&samples, i16(clamp(x, -1, 1) * 32767))
		}
		write_wav(out, samples[:])
		return
	}
	if len(os.args) > 6 && os.args[3] == "form" {
		z := game.Zone.Meadow
		switch os.args[4] {
		case "cliffs": z = .Cliffs
		case "lake":   z = .Lake
		case "storm":  z = .Storm
		}
		if os.args[5] != "-" {
			game.TUNES[z].form = {}
			for part, i in strings.split(os.args[5], ",") {
				p: game.Part = part[0] == 'B' ? .B : part[0] == 'P' ? .Bp : part[0] == 'Q' ? .Bpp : part[0] == 'E' ? .E : part[0] == 'C' ? .C : part[0] == 'D' ? .D : .A // (P: B'; Q: B''; E: the bridge; D: the mode turn)
				n, _ := strconv.parse_int(part[1:])
				game.TUNES[z].form[i] = {p, u8(n)}
			}
		}
		// (trials: MELODY / BASS / HARMONY = 32 sixteenths, comma separated, R = rest; B_SHIFT, BPM)
		for name in ([]string{"MELODY", "BASS", "HARMONY", "B_BASS", "ALT_MELODY", "BP_MELODY"}) {
			a := os.get_env(name, context.temp_allocator)
			if a == "" do continue
			tu := &game.TUNES[z]
			line := name == "MELODY" ? &tu.melody : name == "BASS" ? &tu.bass_line : name == "B_BASS" ? &tu.b_bass : name == "ALT_MELODY" ? &tu.alt_melody : name == "BP_MELODY" ? &tu.bp_melody : &tu.harmony
			for f, i in strings.split(a, ",") {
				t := strings.trim_space(f)
				if t == "R" { line[i] = game.R; continue }
				v, _ := strconv.parse_int(t)
				line[i] = i8(v)
			}
		}
		if v, ok := strconv.parse_int(os.get_env("B_SHIFT", context.temp_allocator)); ok do game.TUNES[z].b_shift = i8(v)
		if os.get_env("KICK", context.temp_allocator) != "" do game.TUNES[z].kick = true
		if os.get_env("STOP", context.temp_allocator) != "" do game.TUNES[z].stop = true
		if os.get_env("CLAP", context.temp_allocator) != "" do game.TUNES[z].clap = true
		for name in ([]string{"KICK_PAT_IN", "KICK_OFF", "CLAP_IN"}) {
			// (trials: parts, "A,B,E,P,C")
			a := os.get_env(name, context.temp_allocator)
			if a == "" do continue
			ps: bit_set[game.Part]
			for p in strings.split(a, ",") do ps += {p == "A" ? .A : p == "B" ? .B : p == "E" ? .E : p == "P" ? .Bp : .C}
			tu := &game.TUNES[z]
			switch name {
			case "KICK_PAT_IN": tu.kick_pat_in = ps
			case "KICK_OFF":    tu.kick_off = ps
			case:               tu.clap_in = ps
			}
		}
		if a := os.get_env("KICK_AT", context.temp_allocator); a != "" {
			// (trial: the kick on these sixteenths of the bar, "0,6,8,14")
			for f in strings.split(a, ",") {
				v, _ := strconv.parse_int(f)
				game.TUNES[z].kick_pat |= 1 << u16(v)
			}
		}
		if os.get_env("BP_BRIGHT", context.temp_allocator) != "" do game.TUNES[z].bp_bright = true
		if v, ok := strconv.parse_f32(os.get_env("C_LEAD", context.temp_allocator)); ok do game.TUNES[z].c_lead = v
		if v, ok := strconv.parse_f32(os.get_env("C_HARM", context.temp_allocator)); ok do game.TUNES[z].c_harm = v
		if a := os.get_env("CLOSE_IN", context.temp_allocator); a != "" {
			for p in strings.split(a, ",") do game.TUNES[z].close_in += {p == "A" ? .A : p == "B" ? .B : .Bp}
		}
		if a := os.get_env("C_ARP", context.temp_allocator); a != "" {
			tu := &game.TUNES[z]
			for f, i in strings.split(a, ",") {
				t := strings.trim_space(f)
				if t == "R" { tu.c_arp[i] = game.R; continue }
				v, _ := strconv.parse_int(t)
				tu.c_arp[i] = i8(v)
			}
		}
		if v, ok := strconv.parse_f32(os.get_env("FILL_LVL", context.temp_allocator)); ok do game.TUNES[z].fill_lvl = v
		for name in ([]string{"CLOSE_MELODY", "CLOSE_BASS", "CLOSE_HARM", "FILL"}) {
			a := os.get_env(name, context.temp_allocator)
			if a == "" do continue
			tu := &game.TUNES[z]
			line := name == "CLOSE_MELODY" ? &tu.close_melody : name == "CLOSE_BASS" ? &tu.close_bass : name == "CLOSE_HARM" ? &tu.close_harm : &tu.fill
			for f, i in strings.split(a, ",") {
				t := strings.trim_space(f)
				if t == "R" { line[i] = game.R; continue }
				v, _ := strconv.parse_int(t)
				line[i] = i8(v)
			}
		}
		if v, ok := strconv.parse_f32(os.get_env("E_ECHO", context.temp_allocator)); ok do game.TUNES[z].e_echo = v
		for name in ([]string{"E_MELODY", "E_BASS", "E_HARM", "E_MELODY2", "E_BASS2", "E_HARM2"}) {
			// (trials: a bridge, part E, in the root's key)
			a := os.get_env(name, context.temp_allocator)
			if a == "" do continue
			tu := &game.TUNES[z]
			line := name == "E_MELODY" ? &tu.e_melody : name == "E_BASS" ? &tu.e_bass : name == "E_HARM" ? &tu.e_harm : name == "E_MELODY2" ? &tu.e_melody2 : name == "E_BASS2" ? &tu.e_bass2 : &tu.e_harm2
			for f, i in strings.split(a, ",") {
				t := strings.trim_space(f)
				if t == "R" { line[i] = game.R; continue }
				v, _ := strconv.parse_int(t)
				line[i] = i8(v)
			}
		}
		if v, ok := strconv.parse_f32(os.get_env("BPM", context.temp_allocator)); ok do game.TUNES[z].bpm = v
		// (trials: the lead's voice; HARM_DECAY keeps the harmony as it was when LEAD_DECAY moves; B_ECHO/B_ECHO_LAG: B's echo voice, "0" for none)
		// (trials: industrial: CLANK / CLANK_GHOST / PISTON = sixteenths of the bar "4,12"; CLANK_OFF parts "A"; GRIT=1)
		for name in ([]string{"CLANK", "CLANK_GHOST", "PISTON"}) {
			a := os.get_env(name, context.temp_allocator)
			if a == "" do continue
			bits: u16
			for f in strings.split(a, ",") { v, _ := strconv.parse_int(f); bits |= 1 << u16(v) }
			tu := &game.TUNES[z]
			switch name {
			case "CLANK":       tu.clank = bits
			case "CLANK_GHOST": tu.clank_ghost = bits
			case:               tu.piston = bits
			}
		}
		if a := os.get_env("CLANK_OFF", context.temp_allocator); a != "" {
			for p in strings.split(a, ",") do game.TUNES[z].clank_off += {p == "A" ? .A : p == "B" ? .B : p == "P" ? .Bp : .E}
		}
		if os.get_env("GRIT", context.temp_allocator) != "" do game.TUNES[z].bass_grit = true
		for name in ([]string{"C_BASS", "C_BASS2"}) {
			// (trials: the quiet part's four half-bar bass notes, "a,b,c,d"; C_BASS2: C''s)
			a := os.get_env(name, context.temp_allocator)
			if a == "" do continue
			line := name == "C_BASS" ? &game.TUNES[z].c_bass : &game.TUNES[z].c_bass2
			for f, i in strings.split(a, ",") { v, _ := strconv.parse_int(strings.trim_space(f)); line[i] = i8(v) }
		}
		if v, ok := strconv.parse_f32(os.get_env("LEAD_DECAY", context.temp_allocator)); ok do game.TUNES[z].lead_decay = v
		if v, ok := strconv.parse_f32(os.get_env("LEAD_LP", context.temp_allocator)); ok do game.TUNES[z].lead_lp = v
		if v, ok := strconv.parse_f32(os.get_env("LEAD_LVL", context.temp_allocator)); ok do game.TUNES[z].lead_lvl = v
		if v, ok := strconv.parse_f32(os.get_env("HARM_DECAY", context.temp_allocator)); ok do game.TUNES[z].harm_decay = v
		if v, ok := strconv.parse_int(os.get_env("B_ECHO", context.temp_allocator)); ok do game.TUNES[z].b_echo = i8(v)
		if v, ok := strconv.parse_int(os.get_env("B_ECHO_LAG", context.temp_allocator)); ok do game.TUNES[z].b_echo_lag = i8(v)
		if v, ok := strconv.parse_int(os.get_env("BP_SHIFT", context.temp_allocator)); ok do game.TUNES[z].bp_shift = i8(v) // (B''s key change)
		if v, ok := strconv.parse_int(os.get_env("BPP_SHIFT", context.temp_allocator)); ok do game.TUNES[z].bpp_shift = i8(v) // (B'''s)
		if v, ok := strconv.parse_int(os.get_env("TURN_FROM", context.temp_allocator)); ok do game.TUNES[z].turn_from = u8(v) // (part D's turn, in sixteenths)
		if v, ok := strconv.parse_int(os.get_env("TURN_TO", context.temp_allocator)); ok do game.TUNES[z].turn_to = u8(v)
		if v, ok := strconv.parse_int(os.get_env("TURN_HARM30", context.temp_allocator)); ok {
			// (part D's harmony: the turned harmony with sixteenth 30 changed)
			tu := &game.TUNES[z]
			for n, i in tu.harmony do tu.turn_harm[i] = n == game.R ? n : n + tu.turn[((int(n) % 12) + 12) % 12]
			tu.turn_harm[30] = i8(v)
		}
		if v, ok := strconv.parse_int(os.get_env("TURN_BASS28", context.temp_allocator)); ok do game.TUNES[z].turn_bass[28] = i8(v) // (part D's bass, sixteenth 28)
		if a := os.get_env("C_ANSWER2", context.temp_allocator); a != "" {
			// (trial: the quiet C's second-half answers, "s:n s:n ..." sixteenth:note)
			tu := &game.TUNES[z]
			for i in 0 ..< 32 do tu.c_answer2[i] = game.R
			for pair in strings.fields(a) {
				kv := strings.split(pair, ":")
				k, _ := strconv.parse_int(kv[0])
				v, _ := strconv.parse_int(kv[1])
				tu.c_answer2[k] = i8(v)
			}
			tu.c_answer2_from = 2
		}
		if a := os.get_env("C_ANSWER3", context.temp_allocator); a != "" {
			tu := &game.TUNES[z]
			for i in 0 ..< 32 do tu.c_answer3[i] = game.R
			for pair in strings.fields(a) {
				kv := strings.split(pair, ":")
				k, _ := strconv.parse_int(kv[0])
				v, _ := strconv.parse_int(kv[1])
				tu.c_answer3[k] = i8(v)
			}
			tu.c_answer3_from = 3
		}
		if v, ok := strconv.parse_int(os.get_env("C_RESOLVE", context.temp_allocator)); ok do game.TUNES[z].c_resolve = i8(v)
		if v, ok := strconv.parse_f32(os.get_env("RING", context.temp_allocator)); ok do game.TUNES[z].lift_ring, game.TUNES[z].lift_ring_s = 6, v // (the F# after the lift rings v s)
		if v, ok := strconv.parse_int(os.get_env("LIFT_ECHO", context.temp_allocator)); ok do game.TUNES[z].lift_echo = i8(v)
		if v, ok := strconv.parse_int(os.get_env("LIFT_LAG", context.temp_allocator)); ok do game.TUNES[z].lift_lag = i8(v)
		if os.get_env("LIFT_BELLS", context.temp_allocator) != "" do game.TUNES[z].lift_bells = true
		if v, ok := strconv.parse_f32(os.get_env("LIFT_LAND", context.temp_allocator)); ok do game.TUNES[z].lift_land = v
		if os.get_env("LAND_EARLY", context.temp_allocator) != "" do game.TUNES[z].land_early = true // (the last bell itself rings out)
		if os.get_env("COMP", context.temp_allocator) != "" do game.TUNES[z].comp = {{-9, -5, -2}, {-7, -4, 0}, {-9, -5, -2}, {-10, -7, -2}} // (trial: Cm7 Fm Cm7 Bb/D strums)
		if os.get_env("B_KICK", context.temp_allocator) != "" do game.TUNES[z].b_kick = true
		if v, ok := strconv.parse_int(os.get_env("B_LIFT", context.temp_allocator)); ok do game.TUNES[z].b_lift = u8(v) // (the strums/kick/counter from this loop of B)
		if os.get_env("COUNTER", context.temp_allocator) != "" {
			// (trial: a tenor pan's rolled counter-melody, G Ab G Eb D F)
			R :: game.R
			game.TUNES[z].counter = {19, R, R, R, R, R, R, R, 20, R, R, R, R, R, 19, R, 15, R, R, R, R, R, R, R, 14, R, R, R, 17, R, R, R}
		}
		if os.get_env("BRIDGE", context.temp_allocator) != "" {
			// (trial: an Eb major bridge, Eb Ab | Bb Eb)
			R :: game.R
			tu := &game.TUNES[z]
			tu.e_melody = {7, R, R, 10, R, 12, 10, R, 8, R, 12, 10, R, 8, R, 7, 5, R, R, 10, R, 14, R, 12, 10, R, R, 7, R, R, 3, R}
			tu.e_bass = {-21, R, -9, R, R, -21, R, -17, -28, R, -16, R, R, -28, R, -26, -26, R, -14, R, R, -26, R, -24, -21, R, -9, R, -17, R, -14, R}
			for i in 0 ..< 32 do tu.e_harm[i] = R
			tu.e_comp = {{-5, -2, 3}, {-4, 0, 3}, {-7, -2, 2}, {-5, -2, 3}}
		}
		secs, _ := strconv.parse_int(os.args[6])
		sec := make([]f32, game.SYNTH_RATE)
		sy.bed = {tune = f32(z), music = 1}
		for _ in 0 ..< secs {
			game.synth_render(sy, sec)
			for x in sec do append(&samples, i16(clamp(x, -1, 1) * 32767))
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
	// The beds, a second each: roll (slow, fast), ice, air, water, hang, rumble, rain, shock charge.
	beds := []game.Sound_Bed{{roll = 0.3}, {roll = 0.8}, {roll_ice = 0.8}, {air = 0.8}, {water = 1}, {hang = 1}, {rumble = 1}, {rain = 1}, {shock = 1}}
	names := []string{"roll slow", "roll fast", "ice", "air", "water", "hang drone", "gate rumble", "rain", "shock charge"}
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
