package game

import "core:math"

/*
The synth (juice pass 3): every sound is made here, from oscillators and
noise, with no audio files. It runs on the main thread: each frame the app
renders just enough samples to keep the audio device a few ms ahead
(platform.odin audio_pump), so there is nothing to lock.

A sound is a few voices (sound.odin's recipes): a wave gliding from one pitch
to another (exponentially, so a glide sounds even), a quick attack and a
decay, an optional low-pass (noise through a low-pass is a thud, a hiss, a
swish or a splash, depending on the cutoff) and an optional wobble (the goo's
squishy vibrato).

Under the events run the beds, continuous sounds that follow the game
(Sound_Bed): rolling, air rushing past, being underwater, the Hang Tap's slow
motion drone, a moving gate's rumble. The whole mix then goes through a
master low-pass (muffled underwater and in slow motion), an optional
bit-crusher (sound.crush, for the pixel look; the sound effects only, not
the beds or the music) and a soft limiter.
*/

SYNTH_RATE :: 48000
MAX_VOICES :: 40

Wave :: enum u8 {
	Sine,
	Triangle,
	Square,
	Saw,
	Noise,
}

Voice :: struct {
	wave:      Wave,
	f0, f1:    f32, // Hz, gliding from f0 to f1 over dur
	dur:       f32, // s, attack included
	attack:    f32, // s
	curve:     f32, // the decay: (1 - x)^curve
	gain:      f32,
	delay:     f32, // s before it starts
	lp:        f32, // Hz: low-pass cutoff (0 = none)
	hp:        f32, // Hz: high-pass cutoff (0 = none): bright, thin, glassy
	wobble:    f32, // vibrato depth (fraction of the pitch)...
	wobble_hz: f32, // ...this fast
	// Running.
	t, phase, lp_y, hp_y: f32,
	on:        bool,
}

// What the beds should be doing (the game sets it each tick, sound.odin).
Sound_Bed :: struct {
	roll:     f32, // 0..1: rolling speed on a hard floor
	roll_ice: f32, // 0..1: sliding on ice (a thin hiss, no grit)
	air:      f32, // 0..1: air rushing past
	water:    f32, // 1 underwater
	hang:     f32, // 1 during the Hang Tap's slow motion
	rumble:   f32, // 1 while a gate moves
	rain:     f32, // 0..1: rain (1 in it, less the farther away)
	shock:    f32, // 0..1: the shock charging (a rising electric buzz)
	crystal:  f32, // 0..1: shock crystals nearby humming with it (a glassy ring)
	vortex:   f32, // 0..1: a vortex close by (a churning swirl; 1 caught in its eye)
	hatch:    f32, // 0..1: a hatch close by (its hum: voo-voo-voom, pushing with its leaves)...
	hatch_rate: f32, // ...its cycles a s (as the world runs: slow in a Hang Tap)...
	hatch_frac: f32, // ...where it is in its cycle now...
	hatch_on:   f32, // ...and how much of it it's shut
	music:    f32, // 0..1: the music's level (it fades slowly: music.odin)...
	tune:     f32, // ...and which tune (an id: tune_song; changes only once faded out)
	tempo:    f32, // the music's speed, times (0: 1; the hurry-up)
	music_end:  bool, // the title's tapped: its tune ends (end_chord)
	music_fade: f32, // s the music takes to fade all the way, in a straight line (0: the usual slow ease)
	music_cut:  bool, // a tune coming in starts at full level at once (no fade in: its start heard whole)
}

Synth :: struct {
	voices:   [MAX_VOICES]Voice,
	bed:      Sound_Bed, // the target...
	now:      Sound_Bed, // ...and where it is (eased, so beds never click)
	tuning:   Sound_Tuning,
	rng:      u32,
	// Beds' own state.
	roll_y, roll_y2, air_y, water_y, rumble_y: f32,
	roll_env, roll_hp, roll_amp: f32, // the rolling patter's grain
	drone_ph, drone_ph2, drone_ph3, drone_y, rumble_ph: f32,
	shock_ph, shock_am, shock_y, shock_hp, shock_sz: f32,
	crystal_ph, crystal_ph2, crystal_beat: f32,
	vortex_ph, vortex_y, vortex_y2: f32,
	hatch_ph, hatch_env, hatch_s1, hatch_s2, hatch_y, hatch_arc, hatch_hp: f32,
	rain_y, rain_y2, drop_env, drop_f, drop_ph: f32,
	music:    Music,
	// Master.
	master_y: f32,
	music_y:  f32, // the music's own muffle (it skips the crusher)
	beds_y:   f32, // the beds' (they skip it too)
	hold:     f32, // the crusher's held sample...
	hold_n:   int, // ...for this many more samples
}

synth_init :: proc(sy: ^Synth, t: Sound_Tuning) {
	sy^ = {}
	sy.tuning = t
	sy.rng = 0x9E3779B9
}

// A voice, if there's room (the quietest one goes if not).
synth_voice :: proc(sy: ^Synth, v: Voice) {
	nv := v
	if nv.curve == 0 do nv.curve = 2
	if nv.attack == 0 do nv.attack = 0.003
	nv.dur = max(nv.dur, nv.attack + 0.005)
	nv.on = true
	// Slow motion (and water) drops every new sound's pitch a little.
	k := 1 - (1 - sy.tuning.slow_pitch) * sy.bed.hang
	nv.f0 *= k
	nv.f1 *= k
	// Full: the quietest one goes (it was the oldest, which could still be
	// loud: cut off mid-wave, a click).
	free, quiet, least := -1, 0, f32(max(f32))
	for v, i in sy.voices {
		if !v.on {free = i; break}
		left := v.gain * (v.delay > 0 ? 1 : math.pow(max(1 - v.t / v.dur, 0), v.curve))
		if left < least do quiet, least = i, left
	}
	sy.voices[free >= 0 ? free : quiet] = nv
}

noise :: proc(sy: ^Synth) -> f32 {
	x := sy.rng
	x ~= x << 13
	x ~= x >> 17
	x ~= x << 5
	sy.rng = x
	return f32(x) / f32(max(u32)) * 2 - 1
}

// How much of the way a one-pole low-pass at fc Hz moves each sample.
lp_k :: proc(fc: f32) -> f32 {
	return 1 - math.exp(-math.TAU * fc / SYNTH_RATE)
}

@(private = "file")
voice_sample :: proc(sy: ^Synth, v: ^Voice, dt: f32) -> f32 {
	if v.delay > 0 {
		v.delay -= dt
		return 0
	}
	v.t += dt
	if v.t >= v.dur {
		v.on = false
		return 0
	}
	x := v.t / v.dur
	f := v.f0 * math.pow(max(v.f1, 1) / max(v.f0, 1), x)
	if v.wobble > 0 do f *= 1 + v.wobble * math.sin(math.TAU * v.wobble_hz * v.t)
	v.phase += f * dt
	v.phase -= math.floor(v.phase)
	p := v.phase
	o: f32
	switch v.wave {
	case .Sine:     o = math.sin(math.TAU * p)
	case .Triangle: o = 4 * abs(p - 0.5) - 1
	case .Square:   o = p < 0.5 ? 0.7 : -0.7
	case .Saw:      o = (2 * p - 1) * 0.7
	case .Noise:    o = noise(sy)
	}
	if v.lp > 0 {
		v.lp_y += lp_k(v.lp) * (o - v.lp_y)
		o = v.lp_y
	}
	if v.hp > 0 {
		v.hp_y += lp_k(v.hp) * (o - v.hp_y)
		o -= v.hp_y
	}
	env: f32
	if v.t < v.attack {
		env = v.t / v.attack
	} else {
		d := (v.t - v.attack) / max(v.dur - v.attack, 1e-4)
		env = math.pow(1 - d, v.curve)
	}
	return o * env * v.gain
}

// Mixes the next len(out) samples (mono, SYNTH_RATE).
synth_render :: proc(sy: ^Synth, out: []f32) {
	t := &sy.tuning
	dt: f32 = 1.0 / SYNTH_RATE
	ease := lp_k(12) // beds follow the game over ~15 ms
	// Muffled underwater and in slow motion.
	muffle := f32(20000)
	for out_i in 0 ..< len(out) {
		n := &sy.now
		b := &sy.bed
		n.roll += (b.roll - n.roll) * ease
		n.roll_ice += (b.roll_ice - n.roll_ice) * ease
		n.air += (b.air - n.air) * ease
		n.water += (b.water - n.water) * ease
		n.hang += (b.hang - n.hang) * ease
		n.rumble += (b.rumble - n.rumble) * ease
		n.rain += (b.rain - n.rain) * ease
		n.shock += (b.shock - n.shock) * min(ease * 4, 1) // (snappy: it stops when you let go)
		n.crystal += (b.crystal - n.crystal) * ease
		n.vortex += (b.vortex - n.vortex) * ease
		n.hatch += (b.hatch - n.hatch) * ease
		// The music fades over ~1.5 s, and to silence first when the tune changes.
		want_music := int(b.tune) == sy.music.playing ? b.music : 0
		if b.music_fade > 0 {
			// Tight (the title to the run): a straight line, to silence
			// exactly, so the next tune starts on time.
			d := dt / b.music_fade
			n.music = want_music > n.music ? min(n.music + d, want_music) : max(n.music - d, want_music)
		} else do n.music += (want_music - n.music) * lp_k(0.35)
		if b.music_cut && int(b.tune) == sy.music.playing && want_music > n.music do n.music = want_music

		mix: f32
		for &v in sy.voices do if v.on do mix += voice_sample(sy, &v, dt)
		// The beds go in their own mix: they skip the bit-crusher. Quiet,
		// continuous noise crushed to a few levels was a sparse crackle (a
		// slow roll, the water's wash; Mark heard crackling "somewhere").
		sfx := mix
		mix = 0
		// The music skips the bit-crusher (it's chiptune already; crushed, its
		// soft sustained notes kept only ~30 levels and buzzed: Mark).
		mus: f32
		if t.music > 0 && (n.music > 0.0005 || b.music > 0) do mus = music_sample(sy, dt) * n.music * t.music

		// Rolling: a quiet, wobbly mid-range noise (Mark's ask): noise
		// band-passed round ~400-1100 Hz, its level and its band wobbling
		// with the roll (faster as you speed up). (No whoosh, no patter.)
		if n.roll > 0.001 {
			sy.roll_env += (3 + 9 * n.roll) * dt // the wobble's phase
			sy.roll_env -= math.floor(sy.roll_env)
			w := math.sin(math.TAU * sy.roll_env)
			x := noise(sy)
			sy.roll_y += lp_k(900 + 250 * w + 400 * n.roll) * (x - sy.roll_y)
			sy.roll_y2 += lp_k(900 + 250 * w + 400 * n.roll) * (sy.roll_y - sy.roll_y2) // (2 poles: softer top)
			sy.roll_hp += lp_k(380) * (sy.roll_y2 - sy.roll_hp)
			amp := 0.6 + 0.4 * w
			mix += (sy.roll_y2 - sy.roll_hp) * amp * 0.5 * t.roll * n.roll
		}
		// Ice: a thin, high hiss.
		if n.roll_ice > 0.001 {
			x := noise(sy)
			sy.roll_y2 += lp_k(4000) * (x - sy.roll_y2)
			mix += (x - sy.roll_y2) * t.roll * n.roll_ice * 0.05
		}
		// Air rushing past: a wide whoosh that opens up with speed.
		if n.air > 0.001 {
			sy.air_y += lp_k(300 + 1800 * n.air) * (noise(sy) - sy.air_y)
			mix += sy.air_y * t.air * n.air * 0.35
		}
		// Underwater: a deep, slow wash.
		if n.water > 0.001 {
			sy.water_y += lp_k(160) * (noise(sy) - sy.water_y)
			mix += sy.water_y * n.water * 0.5
		}
		// The Hang Tap: a deep drone under the slow motion. Two saws a hair
		// apart (a slow beat) at 41 Hz, low-passed: their overtones carry the
		// depth on a phone speaker, which can't play 41 Hz itself. A fifth
		// above, softly.
		if n.hang > 0.001 {
			sy.drone_ph += 41.2 * dt
			sy.drone_ph2 += 41.7 * dt
			sy.drone_ph3 += 61.8 * dt
			sy.drone_ph -= math.floor(sy.drone_ph)
			sy.drone_ph2 -= math.floor(sy.drone_ph2)
			sy.drone_ph3 -= math.floor(sy.drone_ph3)
			raw := (2 * sy.drone_ph - 1) + (2 * sy.drone_ph2 - 1) + 0.4 * math.sin(math.TAU * sy.drone_ph3)
			sy.drone_y += lp_k(260) * (raw - sy.drone_y)
			mix += sy.drone_y * t.drone * n.hang
		}
		// The shock charging: an electric buzz, a square at mains-hum
		// rates rising with the charge, chopped at 60 Hz, with crackles.
		if n.shock > 0.001 {
			sy.shock_ph += (95 + 70 * n.shock) * dt
			sy.shock_ph -= math.floor(sy.shock_ph)
			sy.shock_am += 60 * dt
			sy.shock_am -= math.floor(sy.shock_am)
			sq: f32 = sy.shock_ph < 0.5 ? 1 : -1
			chop: f32 = sy.shock_am < 0.55 ? 1 : 0.35
			sy.shock_y += lp_k(1400 + 1600 * n.shock) * (sq * chop - sy.shock_y)
			crackle := noise(sy)
			crackle = abs(crackle) > 0.985 - 0.02 * n.shock ? crackle : 0
			// ...and a sizzle: bright hiss that fizzes in bursts (Mark).
			// (High-passed noise, gated by random little bursts, ~50 a s.)
			sz := noise(sy)
			sy.shock_hp += lp_k(4500) * (sz - sy.shock_hp)
			if (noise(sy) * 0.5 + 0.5) < 50 * dt do sy.shock_sz = 1
			sy.shock_sz *= 1 - lp_k(40)
			mix += (sy.shock_y * 0.12 + crackle * 0.35) * n.shock
			mix += (sz - sy.shock_hp) * (0.25 + 0.75 * sy.shock_sz) * 0.1 * n.shock
		}

		// Shock crystals humming along: a glassy ring, two sines a fifth
		// apart, beating slowly.
		if n.crystal > 0.001 {
			sy.crystal_ph += 880 * dt
			sy.crystal_ph -= math.floor(sy.crystal_ph)
			sy.crystal_ph2 += 1323 * dt
			sy.crystal_ph2 -= math.floor(sy.crystal_ph2)
			sy.crystal_beat += 3 * dt
			sy.crystal_beat -= math.floor(sy.crystal_beat)
			ring := math.sin(math.TAU * sy.crystal_ph) + 0.6 * math.sin(math.TAU * sy.crystal_ph2)
			mix += ring * (0.75 + 0.25 * math.sin(math.TAU * sy.crystal_beat)) * 0.06 * n.crystal
		}

		// A vortex: churning water, a low band of noise swelling round
		// and round (faster close in), with a low hum under it.
		if n.vortex > 0.001 {
			sy.vortex_ph += (1.2 + 3 * n.vortex) * dt
			sy.vortex_ph -= math.floor(sy.vortex_ph)
			w := math.sin(math.TAU * sy.vortex_ph)
			sy.vortex_y += lp_k(220 + 260 * n.vortex + 120 * w) * (noise(sy) - sy.vortex_y)
			sy.vortex_y2 += lp_k(90) * (sy.vortex_y - sy.vortex_y2)
			mix += ((sy.vortex_y - sy.vortex_y2) * 1.6 * (0.55 + 0.45 * w) + sy.vortex_y2 * 0.8) * n.vortex * 0.5
		}

		// A hatch: a deep hum that swells with each push of its leaves and
		// drops away while it's open (voo-voo-voo-voom), the voice opening up
		// as it pushes, and an electric crackle at each push's peak. It
		// runs on the hatch's own clock: a fast thrum in real time, one
		// slow voom per opening in a Hang Tap.
		if n.hatch > 0.001 {
			was := sy.hatch_ph
			sy.hatch_ph += b.hatch_rate * dt
			d := b.hatch_frac - sy.hatch_ph
			d -= math.floor(d + 0.5)
			sy.hatch_ph += d * lp_k(6) // (kept on the game's clock)
			sy.hatch_ph -= math.floor(sy.hatch_ph)
			on := max(b.hatch_on, 0.01)
			e: f32 = 0
			if sy.hatch_ph < on {
				q := math.sin(math.PI * sy.hatch_ph / on)
				e = q * q
			}
			sy.hatch_env += (e - sy.hatch_env) * lp_k(40)
			env := sy.hatch_env
			f0 := 52 * (1 + 0.12 * env)
			sy.hatch_s1 += f0 * dt
			sy.hatch_s1 -= math.floor(sy.hatch_s1)
			sy.hatch_s2 += f0 * 1.5 * dt
			sy.hatch_s2 -= math.floor(sy.hatch_s2)
			raw := (2 * sy.hatch_s1 - 1) + 0.6 * (2 * sy.hatch_s2 - 1)
			sy.hatch_y += lp_k(160 + 640 * env) * (raw - sy.hatch_y)
			mix += sy.hatch_y * (0.12 + 0.88 * env) * 0.4 * n.hatch
			if was < on * 0.5 && sy.hatch_ph >= on * 0.5 do sy.hatch_arc = 1
			sy.hatch_arc *= 1 - lp_k(18)
			z := noise(sy)
			sy.hatch_hp += lp_k(2500) * (z - sy.hatch_hp)
			gate: f32 = abs(noise(sy)) > 0.75 ? 1 : 0.15
			mix += (z - sy.hatch_hp) * sy.hatch_arc * gate * 0.2 * n.hatch
		}

		// A gate on the move: a low grinding rumble.
		if n.rumble > 0.001 {
			sy.rumble_ph += 38 * dt
			sy.rumble_ph -= math.floor(sy.rumble_ph)
			sy.rumble_y += lp_k(140) * (noise(sy) - sy.rumble_y)
			mix += (sy.rumble_y * 1.2 + (2 * sy.rumble_ph - 1) * 0.08) * n.rumble * 0.4
		}

		// Rain: a soft hiss, and drops pattering (each a tiny falling blip).
		if n.rain > 0.001 {
			x := noise(sy)
			sy.rain_y += lp_k(5000) * (x - sy.rain_y)
			sy.rain_y2 += lp_k(700) * (sy.rain_y - sy.rain_y2)
			mix += (sy.rain_y - sy.rain_y2) * t.rain * n.rain * 0.3
			if noise(sy) > 1 - 2 * t.rain_drops * n.rain * dt {
				sy.drop_env = 0.5 + 0.5 * abs(noise(sy))
				sy.drop_f = 1800 + 1700 * abs(noise(sy))
			}
			if sy.drop_env > 0.001 {
				sy.drop_f *= 1 - 6 * dt // each drop falls in pitch
				sy.drop_ph += sy.drop_f * dt
				sy.drop_ph -= math.floor(sy.drop_ph)
				mix += math.sin(math.TAU * sy.drop_ph) * sy.drop_env * t.rain * n.rain * 0.06
				sy.drop_env *= 1 - 180 * dt
			}
		}

		beds := mix
		mix = sfx

		// The master: muffled, crushed (the sound effects only), limited.
		muffle = 20000
		if n.hang > 0.001 do muffle = min(muffle, t.slow_muffle + (20000 - t.slow_muffle) * (1 - n.hang))
		if n.water > 0.001 do muffle = min(muffle, t.water_muffle + (20000 - t.water_muffle) * (1 - n.water))
		if muffle < 19000 {
			sy.master_y += lp_k(muffle) * (mix - sy.master_y)
			mix = sy.master_y
			sy.music_y += lp_k(muffle) * (mus - sy.music_y)
			mus = sy.music_y
			sy.beds_y += lp_k(muffle) * (beds - sy.beds_y)
			beds = sy.beds_y
		} else {
			sy.master_y, sy.music_y, sy.beds_y = mix, mus, beds
		}
		if t.crush > 0 {
			// Fewer samples a second and fewer levels: the 8-bit ear.
			if sy.hold_n <= 0 {
				levels := math.pow(2, 12 - 8 * min(t.crush, 1))
				sy.hold = math.round(mix * levels) / levels
				sy.hold_n = 1 + int(t.crush * 5)
			}
			sy.hold_n -= 1
			mix = sy.hold
		}
		out[out_i] = math.tanh((mix + beds + mus) * t.volume)
	}
}

// Voices still sounding.
synth_busy :: proc(sy: ^Synth) -> int {
	n := 0
	for v in sy.voices do if v.on do n += 1
	return n
}
