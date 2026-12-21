package game

import "core:math"

/*
Charts (Brass Attacks, 2026-12-21): a song that doesn't go round a form of
parts but through a list of sections, one a loop, in order, then from the top
again (Song.chart_id). Each section is written out whole: its tune, its
section's line and hits, its bass, its drums. Its steps are eighths (a loop: 4
bars), swung by the song (Song.swing). The band is mallets (Mark): the lead on
vibes doubled by a glockenspiel (Song.lead_voice), the section on vibes,
glockenspiel and marimba, ringing through its own reverb (section_voice,
Song.section_verb), a marimba doubling the bass (Song.mallet_bass).
*/

CUT :: -100 // a note let go (in a lead or brass line; R holds on)

Section :: struct {
	shift:    i8,        // the whole section this many semitones up
	chords:   [4][4]i8,  // a chord a bar: the stabs' voicing, the section line's chord tones, the pad (its first three)
	lead:     [32]i8,    // the lead (R: holds on; CUT: let go)
	brass:    [32]i8,    // the section's line, in block chords (each note over the bar's chord tones under it)
	stab:     [32]u8,    // the section hits the bar's chord (1 short, 2 held, 3 a little longer, 4 the big hit, with a crash and thunder)
	bass:     [32]i8,
	bass_lvl: f32,       // (0: as usual)
	kick:     u32,       // on these steps (bit n: step n)
	snare:    [32]u8,    // 1 a ghost, 2 a hit, 3 an accent, 4 a roll (two sixteenths), 5 an accented roll
	crash:    u32,       // a crash on these steps
	ride:     bool,      // the swung ride
	chick:    bool,      // the hat's foot on 2 and 4
	pad:      bool,      // the pad (the chords)
	double:   bool,      // the echo voice an octave over the lead
	congas:   u8,        // the song's conga pattern (Song.bongo): 1 soft, 2 loud (0: none)
	glock:    [32]i8,    // a glockenspiel's own line, apart from the lead (R holds; CUT damps)...
	glock_lvl: f32,      // ...this loud (0: as usual; the leitmotif's hints are quieter)
	mroll:    [32]i8,    // a marimba rolling this note, swelling across the section (R: on; CUT: stop)
	boing:    u32,       // the goo boing (Squish Anthem's) on these steps
	clap:     u32,       // hand claps (two people) on these steps
	lap:      u8,        // 1: only the 1st, 3rd... time round; 2: only the 2nd, 4th... (0: every lap); a lap's variants pair up, so every lap is as long
}

chart_of :: proc(id: u8) -> []Section {
	switch id {
	case 1: return BRASS_CHART[:]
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

// The lead as a mallet instrument (Song.lead_voice; Mark, 2026-12-21: the chip
// lead sounded cartoony; let the band be the brass and the lead something of
// its own): f its pitch now.
lead_voice :: proc(sy: ^Synth, tune: ^Song, f, dt: f32) -> f32 {
	m := &sy.music
	age := m.lead_age
	switch tune.lead_voice {
	case 1, 2, 3:
		// 1 a glockenspiel (an octave up), 2 a vibraphone, 3 a marimba.
		v := int(tune.lead_voice) - 1
		return mallet(sy, &m.lead_pp, v, v == 0 ? f * 2 : f, age, dt)
	case 4:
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

// The section on mallets (Mark's pick, 2026-12-21): every note of its chord
// (m.stab_f) on the vibes, the top one doubled an octave up on the
// glockenspiel, the bottom one an octave down on the marimba; t s into the hit.
// Staccato (Mark): a hit is damped quickly; only a held note (a held stab, the
// big hit, a long line note) rolls, all three re-striking; the ring comes from
// the reverb (section_verb).
section_voice :: proc(sy: ^Synth, t, dt: f32) -> f32 {
	m := &sy.music
	x: f32
	for f, i in m.stab_f {
		if f == 0 do continue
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
	}
	return x
}

// The section's long reverb (Song.section_verb; a hall): four combs, fed back
// hard and damped, into two allpasses. x: the section's sample now.
section_verb :: proc(m: ^Music, x: f32) -> f32 {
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
}
