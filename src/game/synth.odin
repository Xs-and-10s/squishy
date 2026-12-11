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
bit-crusher (sound.crush, for the pixel look later) and a soft limiter.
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
	wobble:    f32, // vibrato depth (fraction of the pitch)...
	wobble_hz: f32, // ...this fast
	// Running.
	t, phase, lp_y: f32,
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
}

Synth :: struct {
	voices:   [MAX_VOICES]Voice,
	bed:      Sound_Bed, // the target...
	now:      Sound_Bed, // ...and where it is (eased, so beds never click)
	tuning:   Sound_Tuning,
	rng:      u32,
	// Beds' own state.
	roll_y, roll_y2, air_y, water_y, rumble_y: f32,
	drone_ph, drone_ph2, rumble_ph: f32,
	// Master.
	master_y: f32,
	hold:     f32, // the crusher's held sample...
	hold_n:   int, // ...for this many more samples
}

synth_init :: proc(sy: ^Synth, t: Sound_Tuning) {
	sy^ = {}
	sy.tuning = t
	sy.rng = 0x9E3779B9
}

// A voice, if there's room (the oldest one goes if not).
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
	free, oldest := -1, 0
	for v, i in sy.voices {
		if !v.on {free = i; break}
		if v.t > sy.voices[oldest].t do oldest = i
	}
	sy.voices[free >= 0 ? free : oldest] = nv
}

@(private = "file")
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

		mix: f32
		for &v in sy.voices do if v.on do mix += voice_sample(sy, &v, dt)

		// Rolling: soft grit, brighter the faster you go.
		if n.roll > 0.001 {
			sy.roll_y += lp_k(250 + 900 * n.roll) * (noise(sy) - sy.roll_y)
			mix += sy.roll_y * t.roll * n.roll * 0.5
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
		// The Hang Tap: a low drone (a fifth) under the slow motion.
		if n.hang > 0.001 {
			sy.drone_ph += 55 * dt
			sy.drone_ph2 += 82.5 * dt
			sy.drone_ph -= math.floor(sy.drone_ph)
			sy.drone_ph2 -= math.floor(sy.drone_ph2)
			mix += (math.sin(math.TAU * sy.drone_ph) + 0.5 * math.sin(math.TAU * sy.drone_ph2)) * t.drone * n.hang
		}
		// A gate on the move: a low grinding rumble.
		if n.rumble > 0.001 {
			sy.rumble_ph += 38 * dt
			sy.rumble_ph -= math.floor(sy.rumble_ph)
			sy.rumble_y += lp_k(140) * (noise(sy) - sy.rumble_y)
			mix += (sy.rumble_y * 1.2 + (2 * sy.rumble_ph - 1) * 0.08) * n.rumble * 0.4
		}

		// The master: muffled, crushed, limited.
		muffle = 20000
		if n.hang > 0.001 do muffle = min(muffle, t.slow_muffle + (20000 - t.slow_muffle) * (1 - n.hang))
		if n.water > 0.001 do muffle = min(muffle, t.water_muffle + (20000 - t.water_muffle) * (1 - n.water))
		if muffle < 19000 {
			sy.master_y += lp_k(muffle) * (mix - sy.master_y)
			mix = sy.master_y
		} else {
			sy.master_y = mix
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
		out[out_i] = math.tanh(mix * t.volume)
	}
}

// Voices still sounding.
synth_busy :: proc(sy: ^Synth) -> int {
	n := 0
	for v in sy.voices do if v.on do n += 1
	return n
}
