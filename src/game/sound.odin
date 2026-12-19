package game

import "core:math"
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
	tune, level := music_bed(s)
	bed.tune, bed.music = f32(tune), level
	bed.music_fade = music_fade(s)
	bed.music_end = s.run.mode == .Title && (s.run.demo.exiting || quitting(s))
	bed.music_cut = s.run.mode == .Title && !quitting(s) // (after its hush: from the top, full)
	if hurrying(s) do bed.tempo = s.tuning.logic.hurry_tempo
	if on, tempo, end, _ := boss_music(s); on {
		// The fight's steps (they multiply with the hurry-up), and its end;
		// it starts at full, on his landing.
		bed.tempo = (bed.tempo > 0 ? bed.tempo : 1) * tempo
		bed.music_end = end
		bed.music_cut = true
	}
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
		bed.air = clamp((rel - 14) / 18, 0, 1) // (not on a plain jump: only real speed)
		if b.form == .Disc do bed.air = min(bed.air * 1.4 + 0.1, 1)
	}
	if b.in_water do bed.water = 1
	if b.in_water && !s.life.dying {
		for f in s.room.flows[:s.room.flow_n] do if f.kind == .Vortex && f.blow <= 0 {
			rim := f.area.w * 0.5 + 2
			bed.vortex = max(bed.vortex, clamp(1 - linalg.length(b.pos - vortex_center(f)) / rim, 0, 1) * 0.7)
		}
		if b.vortex > 0 do bed.vortex = 1
	}
	// A hatch's hum: loudest under it.
	for k in s.room.blocks[:s.room.block_n] {
		if !is_hatch(k) do continue
		d := linalg.length(closest_point(k.rect, b.pos) - b.pos)
		lv := clamp(1 - d / HATCH_HEAR, 0, 1)
		if lv <= bed.hatch do continue
		bed.hatch = lv
		bed.hatch_rate = world_scale(s) / max(k.mover.period, 0.1)
		bed.hatch_frac = ghost_frac(k, f32(s.world_time))
		bed.hatch_on = k.on_frac
	}
	// Rain: loudest in it, fading out with distance (from where you are).
	for k in s.room.blocks[:s.room.block_n] {
		if k.kind != .Storm || k.t <= 0 do continue
		a := rain_area(s, k)
		d := linalg.length(closest_point(a, b.pos) - b.pos)
		near := max(s.tuning.sound.rain_near, 0.1)
		bed.rain = max(bed.rain, clamp(1 - d / near, 0, 1) * min(k.t / 0.5, 1)) // (dies away at the end)
	}
	if b.hang_t > 0 do bed.hang = 1
	bed.shock = shock_build(s)
	if g := crystal_glow(s); g > 0 {
		for k in s.room.blocks[:s.room.block_n] {
			if k.kind != .Crystal || k.gone do continue
			d := linalg.length(closest_point(k.rect, b.pos) - b.pos)
			bed.crystal = max(bed.crystal, g * clamp(1 - d / CRYSTAL_HEAR, 0, 1))
		}
	}
	for k in s.room.blocks[:s.room.block_n] {
		if k.kind == .Gate && (k.gate == .Opening && k.at < 1 || k.gate == .Closing) do bed.rumble = 1
	}
}

HATCH_HEAR :: 12 // u: a hatch's hum carries this far
CRYSTAL_HEAR :: 14 // u: shock crystals this near hum along with a charging Shock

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
		// A soft push off the ground, then a bouncy bloop up (a wobble that
		// settles, like a rubber ball leaving the floor).
		v(sy, {wave = .Sine, f0 = 170, f1 = 110, dur = 0.05, gain = 0.3})
		v(sy, {wave = .Sine, f0 = 210, f1 = 470, dur = 0.12, gain = 0.32, attack = 0.008, delay = 0.012, wobble = 0.07, wobble_hz = 22, curve = 2.5})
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
		// Kept light (the dust is the show): a sandy scrape, two grainy
		// noise layers a beat apart, and a faint, short rubbery screech
		// sliding down.
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.16, gain = 0.14, lp = 4200, hp = 900, attack = 0.01, curve = 1.6})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.1, gain = 0.08, lp = 2400, hp = 500, attack = 0.005, curve = 2, delay = 0.035})
		v(sy, {wave = .Triangle, f0 = 1900, f1 = 1350, dur = 0.11, gain = 0.045, hp = 1200, attack = 0.008, curve = 1.4, wobble = 0.025, wobble_hz = 38})
	case .Hang:
		// The world drops into slow motion: a falling swell, and a deep boom
		// that the drone (a bed) then holds.
		v(sy, {wave = .Sine, f0 = 620, f1 = 140, dur = 0.38, gain = 0.3, attack = 0.02})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.3, gain = 0.18, lp = 700, attack = 0.05})
		v(sy, {wave = .Saw, f0 = 82, f1 = 41, dur = 0.6, gain = 0.35, lp = 320, attack = 0.03, curve = 1.5})
		v(sy, {wave = .Sine, f0 = 70, f1 = 40, dur = 0.5, gain = 0.4, attack = 0.02})
	case .Hang_Move:
		// The launch: a pop (a punchy burst of air and a low kick), then the
		// zip away.
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.06, gain = 0.6, lp = 3500, attack = 0.001, curve = 3})
		v(sy, {wave = .Sine, f0 = 180, f1 = 48, dur = 0.14, gain = 0.6, attack = 0.001})
		v(sy, {wave = .Square, f0 = 120, f1 = 50, dur = 0.08, gain = 0.2, lp = 900, attack = 0.001})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.16, gain = 0.3, lp = 6000, delay = 0.03})
		v(sy, {wave = .Sine, f0 = 200, f1 = 950, dur = 0.16, gain = 0.28, delay = 0.03})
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
		// The charge takes hold: a click and a little crackle (the buzz bed
		// carries it from here).
		v(sy, {wave = .Square, f0 = 1200, f1 = 1600, dur = 0.04, gain = 0.08, lp = 4000})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.06, gain = 0.15, lp = 6000})
	case .Shock:
		// The release: a crack, then a fat buzzing discharge dying down.
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.08, gain = 0.5, lp = 9000, curve = 4})
		v(sy, {wave = .Square, f0 = 130, f1 = 55, dur = 0.45, gain = 0.3, lp = 2400, wobble = 0.35, wobble_hz = 60})
		v(sy, {wave = .Saw, f0 = 65, f1 = 45, dur = 0.4, gain = 0.25, lp = 900, wobble = 0.2, wobble_hz = 30})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.35, gain = 0.2, lp = 3000, attack = 0.02})
		// ...and a sizzle trailing off (Mark): bright fizzing hiss in bursts.
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.7, gain = 0.14, hp = 4500, attack = 0.03, curve = 1.5})
		for k in 0 ..< 5 {
			v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.06, gain = 0.12, hp = 3500, delay = 0.05 + 0.11 * f32(k), curve = 3})
		}
	case .Spring:
		// A big boing.
		v(sy, {wave = .Sine, f0 = 150, f1 = 900, dur = 0.26, gain = 0.45, wobble = 0.12, wobble_hz = 24})
	case .Bumper:
		// A bonk with a ring.
		v(sy, {wave = .Sine, f0 = 720, f1 = 480, dur = 0.12, gain = 0.4})
		v(sy, {wave = .Triangle, f0 = 1440, f1 = 1440, dur = 0.18, gain = 0.12, curve = 3})
	case .Crack:
		// Ice cracking: a bright tick and a short crystal ring.
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.025, gain = 0.4, hp = 3000})
		v(sy, {wave = .Sine, f0 = 2637, f1 = 2630, dur = 0.25, gain = 0.07, curve = 3})
		v(sy, {wave = .Sine, f0 = 4180, f1 = 4170, dur = 0.18, gain = 0.05, curve = 3, delay = 0.01})
	case .Break:
		// Stone: a heavy crunch, grit after it, and a low rumble.
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.16, gain = 0.55, lp = 2600, attack = 0.001})
		v(sy, {wave = .Sine, f0 = 95, f1 = 38, dur = 0.3, gain = 0.55, attack = 0.002})
		v(sy, {wave = .Square, f0 = 110, f1 = 45, dur = 0.18, gain = 0.22, lp = 700})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.45, gain = 0.3, lp = 300, attack = 0.02, curve = 1.5})
		for i in 0 ..< 4 {
			fi := f32(i)
			v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.035, gain = 0.3 - 0.05 * fi, lp = 2000 + 600 * fi, delay = 0.05 + 0.04 * fi + 0.01 * f32(i % 2)})
		}
	case .Break_Ice:
		// Crystal shattering: a bright crack, then a shower of ringing
		// shards. Pure, high, inharmonic partials that ring a moment (crystal);
		// little of glass's harsh noise.
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.05, gain = 0.45, hp = 2500, attack = 0.001})
		v(sy, {wave = .Sine, f0 = 140, f1 = 70, dur = 0.08, gain = 0.25})
		partials := [?]f32{2093, 2794, 3520, 4186, 5274, 3136, 2349, 4699, 3951, 2637}
		for f, i in partials {
			fi := f32(i)
			v(sy, {wave = .Sine, f0 = f, f1 = f * 0.995, dur = 0.25 + 0.05 * f32(i % 3), gain = 0.09 - 0.004 * fi, curve = 3, delay = 0.01 + 0.028 * fi + 0.008 * f32(i % 2)})
		}
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.3, gain = 0.08, hp = 6000, delay = 0.03, curve = 2})
	case .Crumble_Wake:
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.25, gain = 0.2, lp = 500, attack = 0.05, curve = 1})
	case .Switch:
		// The level logic: clean blips.
		v(sy, {wave = .Square, f0 = 880, f1 = 880, dur = 0.05, gain = 0.14, lp = 3000})
		v(sy, {wave = .Square, f0 = 1320, f1 = 1320, dur = 0.07, gain = 0.14, lp = 3000, delay = 0.05})
	case .Button:
		// A chunky press (a click and a clunk as it goes down), then the
		// timer starting: two notes, up.
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.015, gain = 0.35, hp = 2000})
		v(sy, {wave = .Square, f0 = 160, f1 = 90, dur = 0.07, gain = 0.25, lp = 900})
		v(sy, {wave = .Sine, f0 = 140, f1 = 80, dur = 0.09, gain = 0.4})
		v(sy, {wave = .Triangle, f0 = 392, f1 = 392, dur = 0.09, gain = 0.2, delay = 0.08})
		v(sy, {wave = .Triangle, f0 = 587, f1 = 590, dur = 0.18, gain = 0.2, delay = 0.15})
	case .Plate:
		// A heavy iron plate slammed down: a deep boom, the plate ringing
		// (inharmonic, metallic), and the latch catching.
		v(sy, {wave = .Sine, f0 = 85, f1 = 34, dur = 0.4, gain = 0.65, attack = 0.002})
		v(sy, {wave = .Saw, f0 = 90, f1 = 40, dur = 0.3, gain = 0.3, lp = 380, attack = 0.002})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.08, gain = 0.4, lp = 1200, attack = 0.001})
		v(sy, {wave = .Triangle, f0 = 233, f1 = 231, dur = 0.7, gain = 0.12, curve = 2.5})
		v(sy, {wave = .Sine, f0 = 371, f1 = 369, dur = 0.55, gain = 0.08, curve = 2.5})
		v(sy, {wave = .Sine, f0 = 587, f1 = 585, dur = 0.4, gain = 0.05, curve = 3})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.02, gain = 0.3, hp = 1500, delay = 0.16})
		v(sy, {wave = .Square, f0 = 300, f1 = 200, dur = 0.04, gain = 0.12, lp = 1500, delay = 0.16})
	case .Gate_Opens:
		v(sy, {wave = .Triangle, f0 = 330, f1 = 495, dur = 0.15, gain = 0.18})
	case .Gate_Locks:
		v(sy, {wave = .Saw, f0 = 120, f1 = 60, dur = 0.25, gain = 0.3, lp = 600})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.1, gain = 0.3, lp = 1000})
	case .Timer_Tick:
		v(sy, {wave = .Triangle, f0 = 1800, f1 = 1700, dur = 0.025, gain = 0.12})
	case .Cue_Tick:
		// tick, tick, TOCK: rising, the last a woodblock knock.
		if k >= 0.99 {
			v(sy, {wave = .Triangle, f0 = 1320, f1 = 1250, dur = 0.06, gain = 0.25})
			v(sy, {wave = .Sine, f0 = 660, f1 = 620, dur = 0.08, gain = 0.2})
		} else {
			v(sy, {wave = .Triangle, f0 = 880 + 220 * k, f1 = 860 + 220 * k, dur = 0.03, gain = 0.14})
		}
	case .Heartbeat:
		v(sy, {wave = .Sine, f0 = 62, f1 = 45, dur = 0.1, gain = 0.4})
		v(sy, {wave = .Sine, f0 = 58, f1 = 42, dur = 0.1, gain = 0.28, delay = 0.13})
	case .Rain_Start:
		// Far thunder: a low roll that swells and fades.
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 1.4, gain = 0.45, lp = 180, attack = 0.25, curve = 2})
		v(sy, {wave = .Saw, f0 = 48, f1 = 36, dur = 1.1, gain = 0.15, lp = 220, attack = 0.2, delay = 0.1})
	case .Roll_Tick:
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.015, gain = 0.05 + 0.05 * k, lp = 1600})
	case .Fanfare:
		// A trumpet trill (a low-passed saw with a little vibrato, and an
		// octave-up square for the bell's bite): ta-ta-ta-TAAA up a major
		// chord, a third higher for each Lollipop in the run.
		n := max(int(scale * 3 + 0.5), 1)
		root := 392 * math.pow(f32(2), f32(n - 1) * 4 / 12) // G4, then B4, D#5
		notes := [4]f32{1, 1.26, 1.5, 2}
		for m, i in notes {
			last := i == 3
			d := f32(i) * 0.075
			dur: f32 = last ? 0.45 + 0.1 * f32(n) : 0.07
			v(sy, {wave = .Saw, f0 = root * m, f1 = root * m, dur = dur, gain = 0.2, lp = 2400, attack = 0.012, delay = d, curve = last ? 1.2 : 2, wobble = last ? 0.012 : 0, wobble_hz = 6})
			v(sy, {wave = .Square, f0 = root * m * 2, f1 = root * m * 2, dur = dur * 0.8, gain = 0.05, lp = 3500, attack = 0.01, delay = d})
		}
		if n >= 3 {
			// The triple: a trill on top.
			for i in 0 ..< 6 do v(sy, {wave = .Saw, f0 = root * (i % 2 == 0 ? 2.52 : 3), f1 = root * (i % 2 == 0 ? 2.52 : 3), dur = 0.06, gain = 0.1, lp = 3000, delay = 0.35 + f32(i) * 0.055})
		}
	case .Chain:
		// The chain's note: a bright square blip and its sine, a step up
		// the major scale per link (flair.odin chain_hz).
		hz := chain_hz(chain_link(scale))
		v(sy, {wave = .Square, f0 = hz, f1 = hz, dur = 0.09, gain = 0.16, lp = 4000, attack = 0.002})
		v(sy, {wave = .Sine, f0 = hz * 2, f1 = hz * 2, dur = 0.12, gain = 0.12, delay = 0.03})
	case .Fruit_Pop:
		// A wet pop: a squelchy burst and a cork-like blip, then a splatter.
		v(sy, {wave = .Sine, f0 = 900, f1 = 260, dur = 0.06, gain = 0.3, attack = 0.001})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.12, gain = 0.35, lp = 2200, delay = 0.01, curve = 2.5})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.18, gain = 0.15, lp = 1200, delay = 0.08, curve = 3})
	case .Boss_Land:
		// Saggy landing: a deep wet thud (Big's lower and longer), a squelch.
		v(sy, {wave = .Sine, f0 = 70 + 40 * (1 - k), f1 = 28, dur = 0.25 + 0.2 * k, gain = 0.6})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.18, gain = 0.3, lp = 600 + 400 * (1 - k), curve = 2.5})
		v(sy, {wave = .Sine, f0 = 160, f1 = 90, dur = 0.12, gain = 0.2, delay = 0.03, wobble = 0.1, wobble_hz = 14})
	case .Boss_Split:
		// Goo stretching (a rising, wobbling groan), then the snap and splat.
		v(sy, {wave = .Saw, f0 = 90, f1 = 180, dur = 0.16, gain = 0.25, lp = 700, wobble = 0.15, wobble_hz = 20, attack = 0.02})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.06, gain = 0.55, lp = 5000, delay = 0.15, attack = 0.001, curve = 3})
		v(sy, {wave = .Sine, f0 = 800, f1 = 200, dur = 0.08, gain = 0.35, delay = 0.15})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.3, gain = 0.25, lp = 1400, delay = 0.2, curve = 2.5})
	case .Boss_Merge:
		// A slurp: a falling-then-rising gulp through goo.
		v(sy, {wave = .Sine, f0 = 420, f1 = 140, dur = 0.14, gain = 0.35, wobble = 0.12, wobble_hz = 18})
		v(sy, {wave = .Sine, f0 = 150, f1 = 520, dur = 0.16, gain = 0.3, delay = 0.12, wobble = 0.08, wobble_hz = 24})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.25, gain = 0.15, lp = 900, attack = 0.03, curve = 1.5})
	case .Stem_Up:
		// A stem springing up: a boing, a step higher each (A, C#, E: the
		// win chord's notes).
		n := max(int(k * 3 + 0.5), 1)
		steps := [3]f32{0, 4, 7}
		hz := 440 * math.pow(f32(2), steps[min(n, 3) - 1] / 12)
		v(sy, {wave = .Sine, f0 = hz * 0.5, f1 = hz, dur = 0.2, gain = 0.32, wobble = 0.1, wobble_hz = 22})
		v(sy, {wave = .Triangle, f0 = hz, f1 = hz, dur = 0.25, gain = 0.1, delay = 0.08, curve = 2.5})
	case .Boss_Thump:
		// Into him: a deep, wet punch (low-passed saw harmonics for a phone
		// speaker), a squelch, and his groan.
		v(sy, {wave = .Sine, f0 = 120, f1 = 35, dur = 0.3 + 0.15 * k, gain = 0.65})
		v(sy, {wave = .Saw, f0 = 85, f1 = 45, dur = 0.25, gain = 0.3, lp = 600, wobble = 0.1, wobble_hz = 12})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.14, gain = 0.45, lp = 1800, attack = 0.001, curve = 2.5})
		v(sy, {wave = .Saw, f0 = 140, f1 = 95, dur = 0.35, gain = 0.15, lp = 900, delay = 0.12, wobble = 0.06, wobble_hz = 7})
	case .Boss_Wave:
		// The shockwave rushing by: a muddy whoosh.
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.3, gain = 0.3, lp = 900, attack = 0.08, curve = 1.5})
		v(sy, {wave = .Sine, f0 = 65, f1 = 45, dur = 0.25, gain = 0.3, attack = 0.04})
	case .Hatch_Tick:
		// tick, tick, tick: a lamp lighting behind the falls, a drip a step
		// higher each; the last one rustles too (the leaves start to part).
		v(sy, {wave = .Triangle, f0 = 760 + 240 * k, f1 = 720 + 240 * k, dur = 0.035, gain = 0.14})
		v(sy, {wave = .Sine, f0 = 1500 + 300 * k, f1 = 1900 + 300 * k, dur = 0.025, gain = 0.06, delay = 0.01})
		if k >= 0.99 do v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.16, gain = 0.12, lp = 2500, hp = 500, attack = 0.03, delay = 0.02})
	case .Hatch_Open:
		// ...pop: the leaves spring apart, a bright bloop up.
		v(sy, {wave = .Sine, f0 = 420, f1 = 1100, dur = 0.09, gain = 0.3, attack = 0.002})
		v(sy, {wave = .Triangle, f0 = 1320, f1 = 1250, dur = 0.07, gain = 0.12, delay = 0.03})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.04, gain = 0.2, lp = 3000, attack = 0.001})
	case .Hatch_Bonk:
		// thwup: a soft, springy slap, the air shoved back down.
		v(sy, {wave = .Sine, f0 = 190, f1 = 70, dur = 0.12, gain = 0.3 + 0.25 * k, attack = 0.002})
		v(sy, {wave = .Saw, f0 = 140, f1 = 60, dur = 0.1, gain = 0.15, lp = 700})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.12, gain = 0.25, lp = 900, attack = 0.004, curve = 2})
	case .Vortex_Caught:
		// Swallowed: a deep gulp sliding down and a rush of churning water.
		v(sy, {wave = .Sine, f0 = 300, f1 = 70, dur = 0.3, gain = 0.4, wobble = 0.15, wobble_hz = 9})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.5, gain = 0.3, lp = 700, attack = 0.05, curve = 1.6})
		v(sy, {wave = .Sine, f0 = 140, f1 = 520, dur = 0.12, gain = 0.15, delay = 0.22, wobble = 0.1, wobble_hz = 20})
	case .Pierce:
		// Tearing through: a ripping growl (low-passed saw harmonics, so a
		// phone speaker hears it) and a torn-air hiss.
		v(sy, {wave = .Saw, f0 = 110, f1 = 55, dur = 0.22, gain = 0.3, lp = 700, wobble = 0.12, wobble_hz = 35})
		v(sy, {wave = .Noise, f0 = 1, f1 = 1, dur = 0.18, gain = 0.3, lp = 2500, delay = 0.02, curve = 2})
	}
}
