package game

import "core:math"

/*
Music (slice PR 7): a short looping tune per zone, played by the synth (no
files): a lead, a bass and a soft hat, two bars of sixteenths.

Between zones the buffer stretch (the checkpoint) fades the music out; past
it the next zone's tune starts and fades in (Mark's plan). The synth changes
tune only once the old one has faded to silence, so they never overlap.
The title plays the Meadow's tune; the sandbox plays none.
*/

R :: 99 // a rest

Song :: struct {
	bpm:        f32,
	root:       f32, // Hz of semitone 0
	lead:       Wave,
	lead_decay: f32, // s a lead note takes to fade
	lead_lp:    f32, // Hz (0: none)
	bass:       Wave,
	bass_decay: f32,
	hat:        bool,
	melody:     [32]i8, // semitones from the root, a sixteenth each (R: rest)
	bass_line:  [32]i8,
}

TUNES := [Zone]Song {
	.Any = Song{},
	// A bright pentatonic skip.
	.Meadow = Song{bpm = 132, root = 523.25, lead = .Triangle, lead_decay = 0.22, bass = .Triangle, bass_decay = 0.3, hat = true,
		melody = {0, R, 4, R, 7, R, 9, 7, 12, R, 9, R, 7, R, 4, R, 2, R, 4, R, 7, R, 4, 2, 0, R, R, R, -3, R, -5, R},
		bass_line = {-24, R, R, R, -17, R, R, R, -24, R, R, R, -17, R, -19, R, -27, R, R, R, -20, R, R, R, -22, R, R, R, -17, R, R, R}},
	// Dorian, a little heroic, a pulse lead.
	.Cliffs = Song{bpm = 118, root = 293.66, lead = .Square, lead_decay = 0.2, lead_lp = 2200, bass = .Triangle, bass_decay = 0.22, hat = true,
		melody = {0, R, 3, 5, 7, R, 5, 3, 0, R, R, -2, 0, R, 3, R, 5, R, 7, R, 10, R, 7, 5, 3, R, 5, R, 0, R, R, R},
		bass_line = {-12, R, -12, R, -9, R, -9, R, -7, R, -7, R, -5, R, -7, R, -12, R, -12, R, -14, R, -14, R, -10, R, -10, R, -7, R, -5, R}},
	// Slow and wet: a soft sine lead with long tails, no hat.
	.Lake = Song{bpm = 84, root = 440, lead = .Sine, lead_decay = 0.6, bass = .Sine, bass_decay = 0.9,
		melody = {0, R, R, 3, R, R, 7, R, 5, R, R, 3, R, R, R, R, 0, R, R, -2, R, R, 3, R, 2, R, R, R, -5, R, R, R},
		bass_line = {-24, R, R, R, R, R, R, R, -28, R, R, R, R, R, R, R, -26, R, R, R, R, R, R, R, -24, R, R, R, -19, R, R, R}},
	// Phrygian, driving eighths, a dark saw.
	.Storm = Song{bpm = 144, root = 329.63, lead = .Saw, lead_decay = 0.15, lead_lp = 1500, bass = .Square, bass_decay = 0.12, hat = true,
		melody = {0, 0, R, 1, R, 0, R, R, 3, R, 1, R, 0, R, -2, R, 0, 0, R, 1, R, 3, R, 5, 7, R, 5, R, 3, R, 1, R},
		bass_line = {-24, R, -24, R, -24, R, -23, R, -24, R, -24, R, -21, R, -23, R, -24, R, -24, R, -24, R, -23, R, -20, R, -21, R, -23, R, -23, R}},
}

// Candidates for the Meadow's (and the title's) tune (Mark: the first one
// got cloying; it's the first music you hear, so it should be iconic).
// sound.song1 picks one; the SNG debug button cycles them.
// 0: the first, a bright pentatonic skip (TUNES.Meadow).
// 1: "Sunrise run": mixolydian, a hook that rises and answers itself over
//    I - bVII - IV - I, a filtered pulse lead (adventurous, a little heroic).
// 2: "Dew": lydian, unhurried, a soft triangle with long tails over C - D
//    (the raised fourth: wonder, not sweetness).
// 3: "Goo groove": minor pentatonic, syncopated, a short plucky saw over a
//    bouncing octave bass (cheeky, Squishy's own swagger).
MEADOW_SONGS := [4]Song {
	{}, // (TUNES.Meadow)
	{bpm = 120, root = 523.25, lead = .Square, lead_decay = 0.18, lead_lp = 2000, bass = .Triangle, bass_decay = 0.2, hat = true,
		melody = {0, R, 0, 2, 4, R, 7, R, 5, 4, 2, R, 0, R, R, R, 7, R, 7, 9, 10, R, 9, 7, 5, R, 4, R, 2, R, R, R},
		bass_line = {-24, R, -12, R, -24, R, -12, R, -26, R, -14, R, -26, R, -14, R, -31, R, -19, R, -31, R, -19, R, -24, R, -12, R, -29, R, -17, R}},
	{bpm = 96, root = 523.25, lead = .Triangle, lead_decay = 0.5, bass = .Sine, bass_decay = 0.8,
		melody = {0, R, 4, R, 6, R, 7, R, 11, R, R, 9, 7, R, R, R, 4, R, 6, R, 7, R, 9, R, 7, R, R, R, 2, R, 4, R},
		bass_line = {-24, R, R, R, -17, R, R, R, -24, R, R, R, -17, R, R, R, -22, R, R, R, -15, R, R, R, -22, R, R, R, -15, R, R, R}},
	{bpm = 104, root = 523.25, lead = .Saw, lead_decay = 0.1, lead_lp = 1500, bass = .Square, bass_decay = 0.1, hat = true,
		melody = {0, R, R, 3, R, 5, R, R, 7, R, 5, 3, R, 0, R, R, 10, R, R, 7, R, 5, R, 3, 5, R, R, R, R, R, -2, R},
		bass_line = {-24, R, -12, R, R, -24, R, -21, -19, R, -7, R, R, -19, R, -17, -24, R, -12, R, R, -24, R, -21, -22, R, -10, R, -19, R, -17, R}},
}

// The tune for zone z (the Meadow's is sound.song1's pick).
song_for :: proc(sy: ^Synth, z: Zone) -> ^Song {
	if z == .Meadow {
		i := clamp(int(sy.tuning.song1 + 0.5), 0, len(MEADOW_SONGS) - 1)
		if i > 0 do return &MEADOW_SONGS[i]
	}
	return &TUNES[z]
}

Music :: struct {
	playing:    Zone, // (.Any: none)
	clock:      f32, // s into the tune
	step:       int,
	lead_f, lead_ph, lead_env, lead_y: f32,
	bass_f, bass_ph, bass_env: f32,
	hat_env, hat_y: f32,
}

osc :: proc(w: Wave, ph: f32, sy: ^Synth) -> f32 {
	switch w {
	case .Sine:     return math.sin(math.TAU * ph)
	case .Triangle: return 4 * abs(ph - 0.5) - 1
	case .Square:   return ph < 0.5 ? 1 : -1
	case .Saw:      return 2 * ph - 1
	case .Noise:    return noise(sy)
	}
	return 0
}

semi :: proc(root: f32, n: i8) -> f32 {return root * math.pow(2, f32(n) / 12)}

// The next music sample (before its fade).
music_sample :: proc(sy: ^Synth, dt: f32) -> f32 {
	m := &sy.music
	want := Zone(clamp(int(sy.bed.tune), 0, len(Zone) - 1))
	if want != m.playing && sy.now.music < 0.01 {
		// Faded out: on to the new tune, from its start.
		m^ = {playing = want, step = -1}
	}
	if m.playing == .Any do return 0
	tune := song_for(sy, m.playing)
	step_len := 60 / tune.bpm / 4
	m.clock += dt
	if s := int(m.clock / step_len) % 32; s != m.step {
		m.step = s
		if n := tune.melody[s]; n != R {
			m.lead_f, m.lead_env = semi(tune.root, n), 1
		}
		if n := tune.bass_line[s]; n != R {
			m.bass_f, m.bass_env = semi(tune.root, n), 1
		}
		if tune.hat && s % 2 == 0 do m.hat_env = s % 4 == 2 ? 1 : 0.5
	}
	out: f32
	if m.lead_env > 0.001 {
		m.lead_ph += m.lead_f * dt
		m.lead_ph -= math.floor(m.lead_ph)
		x := osc(tune.lead, m.lead_ph, sy)
		if tune.lead_lp > 0 {
			m.lead_y += lp_k(tune.lead_lp) * (x - m.lead_y)
			x = m.lead_y
		}
		out += x * m.lead_env * 0.22
		m.lead_env *= 1 - dt / max(tune.lead_decay, 0.01) * 2.5
	}
	if m.bass_env > 0.001 {
		m.bass_ph += m.bass_f * dt
		m.bass_ph -= math.floor(m.bass_ph)
		out += osc(tune.bass, m.bass_ph, sy) * m.bass_env * 0.25
		m.bass_env *= 1 - dt / max(tune.bass_decay, 0.01) * 2.5
	}
	if m.hat_env > 0.001 {
		x := noise(sy)
		m.hat_y += lp_k(7000) * (x - m.hat_y)
		out += (x - m.hat_y) * m.hat_env * 0.06
		m.hat_env *= 1 - 60 * dt
	}
	return out
}

// What the music should play now (sound_tick): the zone's tune, faded out
// over a buffer between zones.
music_bed :: proc(s: ^State) -> (tune: Zone, level: f32) {
	switch {
	case s.run.mode == .Title:
		return .Meadow, 0.7
	case !s.level.on:
		return .Any, 0
	}
	a, b, t := zone_blend(s, s.ball.pos.x)
	if a != b && t > 0 do return a, 0 // (the buffer: silence)
	if a == .Any do a = .Meadow
	level = 1
	if s.run.mode == .Paused || s.run.mode == .End do level = 0.4
	return a, level
}
