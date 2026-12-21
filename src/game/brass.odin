package game

import "core:math"

/*
Charts (Brass Attacks, draft 3, 2026-12-21): a song that doesn't go round a
form of parts but through a list of sections, one a loop, in order, then
from the top again (Song.chart_id). Each section is written out whole: its
tune, its brass, its bass, its drums. Its steps are eighths (a loop: 4 bars),
swung by the song (Song.swing). The voices are the song's own (the lead, the
stabs, the bass, the ride, the congas); the section only says what they play.
*/

CUT :: -100 // a note let go (in a lead or brass line; R holds on)

Section :: struct {
	shift:    i8,        // the whole section this many semitones up
	chords:   [4][4]i8,  // a chord a bar: the stabs' voicing, the brass line's chord tones, the pad (its first three)
	lead:     [32]i8,    // the sax (R: holds on; CUT: let go)
	brass:    [32]i8,    // the brass section's line, in block chords (each note over the bar's chord tones under it)
	stab:     [32]u8,    // stabs on the bar's chord (1 short, 2 held, 3 falling off, 4 the blast)
	bass:     [32]i8,
	bass_lvl: f32,       // (0: as usual)
	kick:     u32,       // on these steps (bit n: step n)
	snare:    [32]u8,    // 1 a ghost, 2 a hit, 3 an accent, 4 a roll (two sixteenths), 5 an accented roll
	crash:    u32,       // a crash on these steps
	ride:     bool,      // the swung ride
	chick:    bool,      // the hat's foot on 2 and 4
	pad:      bool,      // the low reed pad (the chords)
	double:   bool,      // a trumpet an octave over the sax (the echo voice)
	congas:   u8,        // the song's conga pattern (Song.bongo): 1 soft, 2 loud (0: none)
	glock:    [32]i8,    // a glockenspiel's own line, apart from the lead (R holds; CUT damps)...
	glock_lvl: f32,      // ...this loud (0: as usual; the leitmotif's hints are quieter)
	mroll:    [32]i8,    // a marimba rolling this note, swelling across the section (R: on; CUT: stop)
	boing:    u32,       // the goo boing (Squish Anthem's) on these steps
	clap:     u32,       // hand claps (two people) on these steps
	lap:      u8,        // 1: only the 1st, 3rd... time round; 2: only the 2nd, 4th... (0: every lap); a lap's variants pair up, so every lap is as long
	hush:     u8,        // from this step on, silence: everything let go (a breath before what comes next; 0: none)
}

chart_of :: proc(id: u8) -> []Section {
	switch id {
	case 1: return BRASS_CHART[:]
	case 2: return BRASS_SWAP[:]
	case 3: return BRASS_SOFT_BRIDGE[:]
	case 4: return BRASS_BOTH[:]
	}
	return nil
}

// A step of a chart song: what the section says plays now (music_sample).
chart_step :: proc(sy: ^Synth, tune: ^Song, s: int, step_len: f32) {
	m := &sy.music
	chart := chart_of(tune.chart_id)
	if len(chart) == 0 do return
	// This lap's sections: those for every lap and those for its parity.
	n := 0
	for c in chart do if c.lap <= 1 do n += 1
	lap, pos := m.loop / n, m.loop % n
	sec := &chart[0]
	for &c in chart {
		if c.lap != 0 && int(c.lap) != 1 + lap % 2 do continue
		if pos == 0 {
			sec = &c
			break
		}
		pos -= 1
	}
	sh := sec.shift
	m.stopped = false
	m.pad_mute = !sec.pad
	if sec.hush > 0 && s >= int(sec.hush) {
		// A breath: everything let go, nothing new.
		m.stopped, m.pad_mute, m.stab_rel = true, true, true
		m.lead_env, m.echo_env, m.bass_env = min(m.lead_env, 0.02), min(m.echo_env, 0.02), min(m.bass_env, 0.02)
		m.stab_env, m.crash_env, m.ride_env = min(m.stab_env, 0.02), min(m.crash_env, 0.05), 0
		return
	}
	m.echo_dim = 1
	ch := sec.chords[s / 8]
	if n := sec.lead[s]; n == CUT {
		m.lead_env = min(m.lead_env, 0.04)
		m.echo_env = min(m.echo_env, 0.04)
	} else if n != R {
		m.lead_f, m.lead_env, m.lead_age = semi(tune.root, n + sh), 1, 0
		if sec.double do m.echo_f, m.echo_env, m.echo_lvl, m.landing = semi(tune.root, n + sh + 12), 1, 0.85, false
	}
	if n := sec.brass[s]; n == CUT {
		m.stab_rel = true
	} else if n != R {
		// Block chords: the line on top, the bar's chord tones under it.
		pcs: bit_set[0 ..< 12]
		for c in ch do pcs += {((int(c) % 12) + 12) % 12}
		v := [4]i8{n, 0, 0, 0}
		k := n - 1
		for i in 1 ..< 4 {
			for k > n - 24 {
				pc := ((int(k) % 12) + 12) % 12
				if pc in pcs && pc != ((int(n) % 12) + 12) % 12 do break
				k -= 1
			}
			v[i] = k
			k -= 1
		}
		for x, i in v do m.stab_f[i] = semi(tune.root, x + sh)
		m.stab_env, m.stab_t, m.stab_kind, m.stab_rel = 1, 0, 5, false
	}
	if k := sec.stab[s]; k != 0 {
		for n, i in ch do m.stab_f[i] = semi(tune.root, n + sh)
		m.stab_env, m.stab_t, m.stab_kind, m.stab_rel = 1, 0, k, false
		if k == 4 do m.crash_env, m.boom_env = 1, 1
	}
	if n := sec.bass[s]; n != R do m.bass_f, m.bass_env = semi(tune.root, n + sh), 1
	if tune.mallet_bass && s % 4 == 0 && m.bass_env > 0.1 {
		// A marimba doubles the bass on 1 and 3, an octave up (Mark's blend).
		m.mar_f, m.mar_age, m.mar_env = m.bass_f * 2, 0, 1
	}
	m.bass_lvl = sec.bass_lvl > 0 ? sec.bass_lvl : 1
	if sec.kick & (1 << u32(s)) != 0 {
		m.kick_env = 1
		if m.kick_g < 0.05 do m.kick_ph = 0
	}
	if v := sec.snare[s]; v != 0 {
		LVL := [6]f32{0, 0.3, 0.7, 1, 0.6, 0.95}
		m.snare_env, m.snare_lvl = 1, LVL[min(v, 5)]
		if v >= 4 do m.roll_wait, m.roll_lvl = step_len / 2, LVL[v] * 0.8
	}
	if sec.crash & (1 << u32(s)) != 0 do m.crash_env = 1
	if n := sec.glock[s]; n == CUT do m.glk_env = min(m.glk_env, 0.03)
	else if n != R do m.glk_f, m.glk_age, m.glk_env = semi(tune.root, n + sh), 0, sec.glock_lvl > 0 ? sec.glock_lvl : 1
	if n := sec.mroll[s]; n == CUT do m.mroll_on = false
	else if n != R do m.mroll_f, m.mroll_on, m.mroll_wait = semi(tune.root, n + sh), true, 0
	if m.mroll_on do m.mroll_lvl = 0.25 + 0.75 * f32(s) / 31 // (swelling across the section)
	if sec.boing & (1 << u32(s)) != 0 do m.boing_f, m.boing_t, m.boing_env, m.boing_ph = semi(tune.root, -12 + sh), 0, 1, 0
	if sec.clap & (1 << u32(s)) != 0 do m.clap_env, m.clap_t = 1, 0
	if sec.ride {
		RIDE := [8]f32{0.75, 0, 1, 0.5, 0.75, 0, 1, 0.5}
		if r := RIDE[s % 8]; r > 0 do m.ride_env = r
	}
	if sec.chick && s % 4 == 2 do m.chick_env = 1
	if sec.congas > 0 && tune.bongo[s] != 0 {
		BONGO := [6]f32{0, 640, 430, 215, 330, 300}
		m.bng_f, m.bng_env, m.bng_slap = BONGO[min(tune.bongo[s], 5)], sec.congas >= 2 ? 1 : 0.55, tune.bongo[s] == 5
		if m.bng_g < 0.05 do m.bng_ph = 0
	}
	if sec.pad && s % 8 == 0 {
		f: [3]f32
		for i in 0 ..< 3 do f[i] = semi(tune.root, ch[i] + sh)
		if f != m.pad_f[m.pad_on] {
			m.pad_on = 1 - m.pad_on
			m.pad_f[m.pad_on] = f
		}
	}
}

// A state-variable band (Chamberlin): the band-pass of x at fc, resonance 1/q.
svf_band :: proc(st: ^[2]f32, x, fc, q, dt: f32) -> f32 {
	g := 2 * math.sin(math.PI * min(fc * dt, 0.24))
	st[0] += g * st[1]
	hi := x - st[0] - st[1] / q
	st[1] += g * hi
	return st[1]
}

// The lead as an instrument (Song.lead_voice; Mark, 2026-12-21: the chip
// lead sounded cartoony): the note's phase is m.lead_ph, f its pitch now.
lead_voice :: proc(sy: ^Synth, tune: ^Song, f, dt: f32) -> f32 {
	m := &sy.music
	ph := m.lead_ph
	age := m.lead_age
	switch tune.lead_voice {
	case 1:
		// A tenor sax: a saw and a slowly wobbling pulse, a breath at the
		// start of each note, through two formants (the body, ~500 Hz, and
		// the reed's honk, ~1.5 kHz), a little of the raw sound kept.
		m.lead_pw += 0.6 * dt
		m.lead_pw -= math.floor(m.lead_pw)
		pw := 0.42 + 0.08 * math.sin(math.TAU * m.lead_pw)
		src := 0.65 * (2 * ph - 1) + 0.35 * (ph < pw ? f32(1) : -1)
		src += noise(sy) * (0.05 + 0.35 * math.exp(-age * 25))
		a := svf_band(&m.lead_sv[0], src, 520, 1.6, dt)
		b := svf_band(&m.lead_sv[1], src, 1450, 2.6, dt)
		c := svf_band(&m.lead_sv[2], src, 2600, 3, dt)
		return (a * 1.1 + b * 0.9 + c * 0.35 + src * 0.12) * 0.9 * min(age / 0.018, 1)
	case 2:
		// A muted trumpet (a Harmon mute, the cool sound): a bright saw
		// squeezed through a narrow buzz around 1.6 kHz; the lows thin.
		src := 2 * ph - 1 + noise(sy) * 0.06
		a := svf_band(&m.lead_sv[0], src, 1600, 4.5, dt)
		b := svf_band(&m.lead_sv[1], src, 800, 1.5, dt)
		return (a * 1.0 + b * 0.45) * 0.75 * min(age / 0.012, 1)
	case 3:
		// An FM reed: a sine whose phase another sine (the same pitch) bends,
		// hard at the attack (a bright bite), easing to a warm hollow tone.
		m.lead_mph += f * dt
		m.lead_mph -= math.floor(m.lead_mph)
		idx := 0.9 + 1.6 * math.exp(-age * 9)
		return math.sin(math.TAU * ph + idx * math.sin(math.TAU * m.lead_mph)) * 0.95 * min(age / 0.015, 1)
	case 4, 5, 6:
		// Mallets (Mark: let the band be the brass, and the lead something
		// of its own): 4 a glockenspiel (an octave up), 5 a vibraphone, 6 a
		// marimba.
		v := int(tune.lead_voice) - 4
		return mallet(sy, &m.lead_pp, v, v == 0 ? f * 2 : f, age, dt)
	case 7:
		// Mark's blend: the vibes lead, a glockenspiel doubling them an octave up.
		return mallet(sy, &m.lead_pp, 1, f, age, dt) + 0.55 * mallet(sy, &m.lead_pp2, 0, f * 2, age, dt)
	}
	return 0
}

// A struck bar: its partials (inharmonic, as a bar rings) each fading at its
// own pace, a soft knock at the strike. v: 0 a glockenspiel (bright,
// ringing), 1 a vibraphone (warm, its motor's tremolo), 2 a marimba (wooden,
// short). pp: the partials' phases.
mallet :: proc(sy: ^Synth, pp: ^[4]f32, v: int, f, age, dt: f32) -> f32 {
	P := [3][4]f32{{1, 2.76, 5.4, 8.93}, {1, 4, 10, 0}, {1, 3.93, 9.2, 0}}
	A := [3][4]f32{{1, 0.45, 0.22, 0.1}, {1, 0.18, 0.05, 0}, {1, 0.3, 0.08, 0}}
	D := [3][4]f32{{0.8, 6, 14, 30}, {0.5, 5, 18, 0}, {3, 14, 30, 0}}
	GAIN := [3]f32{0.55, 0.7, 0.8}
	x: f32
	for i in 0 ..< 4 {
		if P[v][i] == 0 do continue
		pp[i] += f * P[v][i] * dt
		pp[i] -= math.floor(pp[i])
		x += math.sin(math.TAU * pp[i]) * A[v][i] * math.exp(-age * D[v][i])
	}
	x += noise(sy) * 0.25 * math.exp(-age * 300) // (the mallet)
	if v == 1 do x *= 1 - 0.3 * (0.5 + 0.5 * math.sin(math.TAU * 5.2 * sy.music.clock)) // (the motor)
	return x * GAIN[v] * min(age / 0.002, 1)
}

// The section on another instrument (Song.section_voice; Mark, 2026-12-21:
// not the saw-chip horns): the chord's notes (m.stab_f, the blast's bottom an
// octave down too), bent by k, t s into the hit.
section_voice :: proc(sy: ^Synth, tune: ^Song, k, t, dt: f32) -> f32 {
	m := &sy.music
	lo: f32 = 1e9
	for f in m.stab_f do if f > 0 do lo = min(lo, f)
	x: f32
	for i in 0 ..< 5 {
		f := i < 4 ? m.stab_f[i] : (m.stab_kind == 4 && lo < 1e9 ? lo / 2 : 0)
		if f == 0 do continue
		ph := &m.blast_ph[i]
		switch tune.section_voice {
		case 1:
			// An organ: drawbars (16', 8', 5 1/3', 4', 2 2/3'), a rotating
			// speaker's wobble, a key click.
			ph[0] += f * k * dt * (1 + 0.0015 * math.sin(math.TAU * 6.4 * m.clock))
			ph[0] -= math.floor(ph[0])
			ph[1] += f * k * 0.5 * dt
			ph[1] -= math.floor(ph[1])
			p := ph[0]
			y := math.sin(math.TAU * ph[1]) * 0.6 + math.sin(math.TAU * p) + 0.55 * math.sin(math.TAU * p * 2) + 0.45 * math.sin(math.TAU * p * 3) + 0.2 * math.sin(math.TAU * p * 4)
			x += y * (1 - 0.18 * (0.5 + 0.5 * math.sin(math.TAU * 6.4 * m.clock + f32(i))))
		case 2:
			// Strings (a spy film's section): three soft detuned saws and a
			// triangle, bowed in (a quick swell), a slow vibrato.
			DET := [3]f32{0.991, 1.0, 1.009}
			vib := math.pow(2, 0.12 * math.sin(math.TAU * 5.3 * t + f32(i)) * min(t / 0.25, 1) / 12)
			for d in 0 ..< 3 {
				ph[d] += f * k * DET[d] * vib * dt
				ph[d] -= math.floor(ph[d])
				x += (d == 1 ? (4 * abs(ph[d] - 0.5) - 1) * 1.2 : (2 * ph[d] - 1) * 0.45) * min(t / 0.03, 1)
			}
		case 3:
			// A clavinet: a narrow pulse, plucked, its brightness snapping shut.
			ph[0] += f * k * dt
			ph[0] -= math.floor(ph[0])
			y := ph[0] < 0.2 ? f32(1) : -0.25
			ph[1] += (1 - math.exp(-dt * (900 + 5000 * math.exp(-t * 14)) * math.TAU)) * (y - ph[1]) // (ph[1] here: a one-pole, the bright edge closing)
			x += ph[1] * math.exp(-t * 6) * 1.8
		case 5:
			// Mallets (Mark's pick of a section): every note on the vibes, the
			// top one doubled an octave up on the glockenspiel, the bottom one
			// an octave down on the marimba, which rolls (re-strikes) a held note.
			// Staccato (Mark): a hit is damped quickly; only a held note (a
			// held stab, the big hit, a long line note) rolls, all three
			// re-striking; the ring comes from the effect (section_fx).
			if i == 4 do continue
			top, bot := true, true
			for g, j in m.stab_f do if g > 0 && j != i {
				if g > f do top = false
				if g < f do bot = false
			}
			held := (m.stab_kind == 2 || m.stab_kind == 4 || (m.stab_kind == 5 && !m.stab_rel)) && t > 0.15
			ta := held ? math.mod(t - 0.15, 0.075) : t
			damp: f32 = held ? 0.6 : math.exp(-max(0, t - 0.07) * 28)
			y := mallet(sy, &m.sec_pp[i][0], 1, f, ta, dt)
			if top do y += 0.6 * mallet(sy, &m.sec_pp[i][1], 0, f * 2, ta, dt)
			if bot do y += 0.9 * mallet(sy, &m.sec_pp[i][2], 2, f / 2, ta, dt)
			x += y * damp
		case 4:
			// An electric piano: a tine struck (FM, bright at the strike,
			// mellowing), a bell-like ping on top.
			ph[0] += f * k * dt
			ph[0] -= math.floor(ph[0])
			ph[1] += f * k * 14 * dt
			ph[1] -= math.floor(ph[1])
			idx := 0.4 + 1.8 * math.exp(-t * 7)
			x += math.sin(math.TAU * ph[0] + idx * math.sin(math.TAU * ph[0])) * math.exp(-t * 1.6) + 0.15 * math.sin(math.TAU * ph[1]) * math.exp(-t * 30)
		}
	}
	if tune.section_voice == 1 do x += noise(sy) * 0.6 * math.exp(-t * 400) // (the key click)
	return x
}

// The section's effect (Song.section_fx): what it adds to the mix for this sample of the section's sound.
section_fx :: proc(m: ^Music, tune: ^Song, x, step_len: f32) -> f32 {
	switch tune.section_fx {
	case 1:
		// A long reverb (a hall): four combs, fed back hard and damped, into two allpasses.
		COMB := [4]int{1116, 1188, 1277, 1356}
		AP := [2]int{556, 441}
		wet: f32
		for k in 0 ..< 4 {
			i := m.sfx_ci[k]
			y := m.sfx_comb[k][i]
			m.sfx_lp[k] = y * 0.55 + m.sfx_lp[k] * 0.45
			m.sfx_comb[k][i] = x * 0.3 + m.sfx_lp[k] * 0.86
			m.sfx_ci[k] = (i + 1) % COMB[k]
			wet += y
		}
		for k in 0 ..< 2 {
			i := m.sfx_ai[k]
			b := m.sfx_ap[k][i]
			m.sfx_ap[k][i] = wet + b * 0.5
			m.sfx_ai[k] = (i + 1) % AP[k]
			wet = b - wet
		}
		return wet * 0.55
	case 2:
		// An echo a beat late, fed back, each repeat duller.
		n := min(int(2 * step_len * SYNTH_RATE), len(m.sfx_echo))
		i := m.sfx_ei % n
		y := m.sfx_echo[i]
		m.sfx_ey += lp_k(2800) * (y - m.sfx_ey)
		m.sfx_echo[i] = x + m.sfx_ey * 0.42
		m.sfx_ei = (i + 1) % n
		return m.sfx_ey * 0.7
	}
	return 0
}
