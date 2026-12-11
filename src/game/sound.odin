package game

import "core:math/linalg"

/*
The sound vocabulary (juice pass 3). Every event that has a feel (Buzz,
haptics.odin) also has a sound, made from scratch by the synth (synth.odin):
no audio files, so every sound is Squishy's own. buzz() queues the event; the
app plays the frame's events and keeps the beds (Sound_Bed) following the
game.

Squishy is goo, so his own sounds are soft and round: sine "bloops" that
glide up for jumps and down for landings, with a little wobble. The world's
are harder: noise thwacks, crunches and clicks; the level logic's are clean
triangle and square blips.
*/

MAX_SFX :: 32

Sfx :: struct {
	kind:  Buzz,
	scale: f32,
}

// Queues an event's sound (buzz does this).
sfx :: proc(s: ^State, kind: Buzz, scale: f32 = 1) {
	if !s.tuning.sounds || s.sfx_n >= MAX_SFX do return
	s.sfx[s.sfx_n] = {kind, clamp(scale, 0, 1)}
	s.sfx_n += 1
}

take_sfx :: proc(s: ^State) -> []Sfx {
	n := s.sfx_n
	s.sfx_n = 0
	return s.sfx[:n]
}

// The beds, from the game (each real-time tick).
sound_tick :: proc(s: ^State) {
	b := &s.ball
	bed := &s.bed
	bed^ = {}
	if !s.tuning.sounds do return
	if s.life.dying {
		// The splat's own sounds only (the fly back is a whoosh).
		if s.life.flying do bed.air = 0.5
		return
	}
	roll_max := max(s.tuning.ball.roll_max, 1)
	if b.grounded && b.form == .Ball && !b.in_water {
		k := clamp(abs(b.vel.x) / roll_max, 0, 1)
		if b.on_ice do bed.roll_ice = k
		else do bed.roll = k
	}
	if !b.grounded && !b.in_water {
		rel := linalg.length(b.vel - wind_at(s, b.pos))
		bed.air = clamp((rel - 6) / 22, 0, 1)
		if b.form == .Disc do bed.air = min(bed.air * 1.4 + 0.1, 1)
	}
	if b.in_water do bed.water = 1
	if b.hang_t > 0 do bed.hang = 1
	for k in s.room.blocks[:s.room.block_n] {
		if k.kind == .Gate && (k.gate == .Opening && k.at < 1 || k.gate == .Closing) do bed.rumble = 1
	}
}

// An event's sound: a few voices.
synth_event :: proc(sy: ^Synth, kind: Buzz, scale: f32 = 1) {
	k := clamp(scale, 0, 1)
	v :: synth_voice
	switch kind {
	case .Land:
		// A soft goo thud; a hard one splats a little too.
		v(sy, {wave = .Sine, f0 = 150, f1 = 55, dur = 0.07 + 0.1 * k, gain = 0.25 + 0.45 * k})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.04 + 0.05 * k, gain = 0.35 * k, lp = 700})
	case .Jump:
		// A bloop, up.
		v(sy, {wave = .Sine, f0 = 240, f1 = 560, dur = 0.13, gain = 0.35, wobble = 0.04, wobble_hz = 30})
	case .Double_Jump:
		v(sy, {wave = .Sine, f0 = 320, f1 = 640, dur = 0.09, gain = 0.3})
		v(sy, {wave = .Sine, f0 = 440, f1 = 900, dur = 0.12, gain = 0.3, delay = 0.05, wobble = 0.04, wobble_hz = 30})
	case .Wall_Jump:
		// The goo grips (a squelch), then springs off.
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.05, gain = 0.3, lp = 1400})
		v(sy, {wave = .Sine, f0 = 280, f1 = 720, dur = 0.12, gain = 0.32, delay = 0.035})
	case .Kick:
		// A thwack.
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.035, gain = 0.4, lp = 2600})
		v(sy, {wave = .Sine, f0 = 190, f1 = 90, dur = 0.07, gain = 0.4})
	case .Enemy_Hit:
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.07, gain = 0.45, lp = 4500})
		v(sy, {wave = .Square, f0 = 240, f1 = 110, dur = 0.09, gain = 0.2, lp = 2200})
		v(sy, {wave = .Sine, f0 = 100, f1 = 45, dur = 0.14, gain = 0.45})
	case .Enemy_Bounce:
		// Boing.
		v(sy, {wave = .Sine, f0 = 190, f1 = 600, dur = 0.16, gain = 0.38, wobble = 0.09, wobble_hz = 18})
	case .Ledge_Pop:
		v(sy, {wave = .Sine, f0 = 380, f1 = 700, dur = 0.05, gain = 0.22})
	case .Skid:
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.13, gain = 0.2, lp = 3200, attack = 0.02, curve = 1})
	case .Hang:
		// The world drops into slow motion: a falling swell.
		v(sy, {wave = .Sine, f0 = 620, f1 = 140, dur = 0.38, gain = 0.3, attack = 0.02})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.3, gain = 0.18, lp = 700, attack = 0.05})
	case .Hang_Move:
		// The launch: a zip.
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.14, gain = 0.4, lp = 6000})
		v(sy, {wave = .Sine, f0 = 160, f1 = 950, dur = 0.16, gain = 0.35})
	case .Dash:
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.16, gain = 0.35, lp = 5000, attack = 0.01})
		v(sy, {wave = .Saw, f0 = 130, f1 = 60, dur = 0.11, gain = 0.15, lp = 900})
	case .Thump_Land:
		v(sy, {wave = .Sine, f0 = 95, f1 = 32, dur = 0.32, gain = 0.7})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.22, gain = 0.45, lp = 450})
	case .Disc:
		// Shing.
		v(sy, {wave = .Triangle, f0 = 500, f1 = 1200, dur = 0.1, gain = 0.2})
		v(sy, {wave = .Sine, f0 = 820, f1 = 1000, dur = 0.14, gain = 0.15, delay = 0.07, wobble = 0.02, wobble_hz = 40})
	case .Duck:
		v(sy, {wave = .Sine, f0 = 300, f1 = 170, dur = 0.08, gain = 0.25})
	case .Back_To_Ball:
		v(sy, {wave = .Sine, f0 = 520, f1 = 340, dur = 0.08, gain = 0.25, wobble = 0.06, wobble_hz = 25})
	case .Hurt:
		v(sy, {wave = .Square, f0 = 320, f1 = 150, dur = 0.16, gain = 0.18, lp = 1800})
		v(sy, {wave = .Sine, f0 = 210, f1 = 80, dur = 0.22, gain = 0.4, wobble = 0.08, wobble_hz = 14})
	case .Splat:
		// Big and wet: a splash, a sinking blorp, and drops landing.
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.45, gain = 0.5, lp = 1600, curve = 3})
		v(sy, {wave = .Sine, f0 = 190, f1 = 38, dur = 0.5, gain = 0.5, wobble = 0.1, wobble_hz = 12})
		for i in 0 ..< 5 {
			fi := f32(i)
			v(sy, {wave = .Sine, f0 = 700 - 70 * fi, f1 = 300 - 30 * fi, dur = 0.04, gain = 0.14, delay = 0.12 + 0.09 * fi + 0.02 * f32(i % 2)})
		}
	case .Checkpoint:
		// Three notes, up (also the reform after a splat).
		v(sy, {wave = .Triangle, f0 = 523, f1 = 523, dur = 0.12, gain = 0.22})
		v(sy, {wave = .Triangle, f0 = 659, f1 = 659, dur = 0.12, gain = 0.22, delay = 0.08})
		v(sy, {wave = .Triangle, f0 = 784, f1 = 790, dur = 0.25, gain = 0.22, delay = 0.16, wobble = 0.01, wobble_hz = 6})
	case .Water_In:
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.28, gain = 0.25 + 0.3 * k, lp = 1800, curve = 3})
		v(sy, {wave = .Sine, f0 = 420, f1 = 140, dur = 0.16, gain = 0.25})
	case .Stroke:
		// A swish through the water.
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.12, gain = 0.15, lp = 900, attack = 0.03})
		v(sy, {wave = .Sine, f0 = 240, f1 = 380, dur = 0.1, gain = 0.15})
	case .Shock_Ready:
		v(sy, {wave = .Square, f0 = 1200, f1 = 1600, dur = 0.04, gain = 0.08, lp = 4000})
	case .Shock:
		// A zap.
		v(sy, {wave = .Saw, f0 = 90, f1 = 60, dur = 0.25, gain = 0.25, wobble = 0.3, wobble_hz = 50})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.16, gain = 0.35, lp = 8000})
	case .Spring:
		// A big boing.
		v(sy, {wave = .Sine, f0 = 150, f1 = 900, dur = 0.26, gain = 0.45, wobble = 0.12, wobble_hz = 24})
	case .Bumper:
		// A bonk with a ring.
		v(sy, {wave = .Sine, f0 = 720, f1 = 480, dur = 0.12, gain = 0.4})
		v(sy, {wave = .Triangle, f0 = 1440, f1 = 1440, dur = 0.18, gain = 0.12, curve = 3})
	case .Crack:
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.03, gain = 0.35, lp = 7000})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.02, gain = 0.25, lp = 7000, delay = 0.03})
	case .Break:
		// A crunch, and the bits.
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.13, gain = 0.5, lp = 3200})
		v(sy, {wave = .Square, f0 = 140, f1 = 60, dur = 0.1, gain = 0.2, lp = 1000})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.05, gain = 0.3, lp = 5000, delay = 0.06})
	case .Crumble_Wake:
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.25, gain = 0.2, lp = 500, attack = 0.05, curve = 1})
	case .Switch:
		// The level logic: clean blips.
		v(sy, {wave = .Square, f0 = 880, f1 = 880, dur = 0.05, gain = 0.14, lp = 3000})
		v(sy, {wave = .Square, f0 = 1320, f1 = 1320, dur = 0.07, gain = 0.14, lp = 3000, delay = 0.05})
	case .Button:
		v(sy, {wave = .Triangle, f0 = 660, f1 = 600, dur = 0.06, gain = 0.25})
	case .Plate:
		v(sy, {wave = .Sine, f0 = 120, f1 = 60, dur = 0.2, gain = 0.5})
		v(sy, {wave = .Triangle, f0 = 440, f1 = 440, dur = 0.12, gain = 0.2, delay = 0.08})
	case .Gate_Opens:
		v(sy, {wave = .Triangle, f0 = 330, f1 = 495, dur = 0.15, gain = 0.18})
	case .Gate_Locks:
		v(sy, {wave = .Saw, f0 = 120, f1 = 60, dur = 0.25, gain = 0.3, lp = 600})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.1, gain = 0.3, lp = 1000})
	case .Timer_Tick:
		v(sy, {wave = .Triangle, f0 = 1800, f1 = 1700, dur = 0.025, gain = 0.12})
	case .Heartbeat:
		v(sy, {wave = .Sine, f0 = 62, f1 = 45, dur = 0.1, gain = 0.4})
		v(sy, {wave = .Sine, f0 = 58, f1 = 42, dur = 0.1, gain = 0.28, delay = 0.13})
	case .Roll_Tick:
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.015, gain = 0.05 + 0.05 * k, lp = 1600})
	}
}
