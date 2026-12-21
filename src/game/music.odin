package game

import "core:math"

/*
Music (slice PR 7): a short looping tune per zone, played by the synth (no
files): a lead, a bass and a soft hat, two bars of sixteenths.

Between zones the buffer stretch (the checkpoint) fades the music out; past
it the next zone's tune starts and fades in (Mark's plan). The synth changes
tune only once the old one has faded to silence, so they never overlap.
The title plays its own theme (TITLE_SONGS, Mark's pick); the sandbox plays
none.
*/

R :: 99 // a rest

// A song's form (Mark, 2026-12-13: a 2-bar loop gets old): parts of a few
// loops each, round and round. A: the tune. B: with its harmony. C: the
// tune much quieter, alone (a breather before A comes back).
Part :: enum u8 {A, B, Bp, Bpp, C, Cp, Cpp, D, E, Blast, Riff, Scramble} // (Blast, Riff, Scramble: an intro (Brass Attacks): the horns alone (x_stab), the bass alone, the bass and congas); (D: the tune turned into another mode on the same root (turn), with B's harmony, for part of its run (turn_from .. turn_to)); (Bp: B', part B in another key; Bpp: B'', another again; Cp: C', part C in B'''s key, with B's harmony; Cpp: C'', C' whose last two arpeggios step down a half step each, home)

// A creature's rhythm: these hits (R: none) round a cycle this many sixteenths long.
Cycle :: struct {
	len:  u8,
	hits: [16]i8,
}

Form_Part :: struct {
	part:  Part,
	loops: u8, // (0: the form ends here)
}


Song :: struct {
	bpm:        f32,
	root:       f32, // Hz of semitone 0
	lead:       Wave,
	lead_decay: f32, // s a lead note takes to fade
	lead_lp:    f32, // Hz (0: none)
	lead_lvl:   f32, // the lead's level (0: as usual)
	harm_decay: f32, // s a harmony note takes to fade (0: lead_decay * 1.4)
	pan:        bool, // the lead rings like a steel pan (bright overtones that fade first)
	bass:       Wave,
	bass_decay: f32,
	hat:        bool,
	calypso:    bool, // bongos, conga and a shaker (CALYPSO) instead of the hat
	melody:     [32]i8, // semitones from the root, a sixteenth each (R: rest)
	bass_line:  [32]i8,
	b_bass:     [32]i8, // parts B, B' and B'': a bass line of their own (if set; a variation as the song builds)
	harmony:    [32]i8, // part B's second voice (a soft sine; a pan's ring if the lead's a pan)
	form:       [8]Form_Part, // (all zero: plain A, looped)
	form_restart: u8,  // round the form, back to this part (0: the top; past an intro)
	b_shift:    i8,  // part B: the tune and bass up this many semitones (a key change)
	b_echo:     i8,  // part B: an echo voice plays the tune this many semitones off (0: none)...
	b_echo_lag: i8,  // ...this many sixteenths late
	bp_shift:   i8,  // part B': part B, this many more semitones up (a key change)
	bpp_shift:  i8,  // part B'' (and C'): this many up from B
	c_lead:     f32, // part C: the lead's level (0: out)
	c_harm:     f32,  // part C: the harmony's level (0: out)
	c_arp:      [32]i8, // part C: the harmony voice plays this (an arpeggio) instead, at c_harm
	c_answer:   [32]i8, // part C: high notes on the echo voice answering the tune, ringing...
	c_answer_lvl: f32,  // ...this loud (of the echo's usual)
	c_answer_from: u8,  // ...from this loop of C on
	c_answer2:  [32]i8, // part C: from loop c_answer2_from on, these answers instead (if set)
	c_answer2_from: u8,
	c_answer3:  [32]i8, // part C: from loop c_answer3_from on, these instead (if set)
	c_answer3_from: u8,
	c_resolve:  i8,     // the answers' last word: this note on the echo voice on the downbeat after C (the tune's restart), ringing lift_land (0: none)
	c_half:     bool, // part C: half time (the bass on the half bar only)...
	c_bass:     [4]i8, // ...these notes, if set (else the bass line's)
	c_bass2:    [4]i8, // part C'': its own half-bar bass notes, if set (else c_bass)
	c_boom:     bool, // part C: a low thunder drum on the downbeats
	alt_melody: [32]i8, // parts A, B, B' and B'': the tune's answer, on every second loop (if set), so the 2-bar hook becomes a 4-bar tune
	bp_melody:  [32]i8, // part B': a bridge tune of its own (in B''s key), if set; else the tune's
	kick:       bool, // a soft kick on the beats (none in a half-time C)
	kick_lvl:   f32,  // its level (0: as usual)
	turn:       [12]i8, // part D: each pitch class (from the root) moved this many semitones (lydian to dorian: the 3rd, #4th and 7th down one)
	turn_bass:  [32]i8, // part D: the bass line while turned (else the bass line's)
	turn_harm:  [32]i8, // part D: the harmony while turned, as written (else the harmony's, turned)
	turn_from:  u8,     // part D: turned from this sixteenth of the part (counting through its loops)...
	turn_to:    u8,     // ...up to this one (0: to its end); outside it, D plays like B
	lift_ring:  i8,     // part D: the first note of this pitch class (from the root) after the lift rings on its own voice...
	lift_ring_s: f32,   // ...this long (s; 0: none)
	lift_echo:  i8,     // an echo voice this many semitones off, once lifted: D's last bars and any B after D in the form (0: none)...
	lift_lag:   i8,     // ...this many sixteenths late...
	lift_bells: bool,   // ...on the half-bar notes only, ringing long
	lift_land:  f32,    // the echo's last note: on the downbeat of the part after the lifted B (the resolution), ringing out this long (s; 0: none)...
	land_early: bool,   // ...or, instead, the lifted B's own last bell rings out that long (no note after it)
	comp:       [4][3]i8, // the lifted B parts (b_lift): offbeat strummed chords (a cuatro), one a half bar (all 0: none)
	b_kick:     bool,   // the lifted B parts: a soca kick on every beat
	b_lift:     u8,     // part B: the strums, kick and counter come in from this loop of it (B' and B'' and E: all along)
	counter:    [32]i8, // a tenor pan's counter-melody over the lifted B parts, rolled (all 0: none)
	e_melody:   [32]i8, // part E: a bridge, its own tune, bass, harmony and strums (in the root's key)
	e_bass:     [32]i8,
	e_harm:     [32]i8,
	e_comp:     [4][3]i8,
	e_echo:     f32,    // part E: the echo voice's level (of its usual; 0: as usual), so the counter-line stays under the bridge's tune
	e_melody2:  [32]i8, // part E from its second loop on: a tune, bass and harmony of its own (if set), heading into the next part
	e_bass2:    [32]i8,
	e_harm2:    [32]i8,
	close_melody: [32]i8, // a second ending: the last loop of A, B and B' plays this tune, bass and harmony instead (if set), so the hook closes the second time round
	close_bass:   [32]i8,
	close_in:     bit_set[Part], // the parts that take the second ending (empty: A, B and B')
	close_harm:   [32]i8,
	fill:       [32]i8, // part A: a short answering riff in the tune's gaps, on the ring voice (the lead's wave, unfiltered)...
	fill_lvl:   f32,    // ...this loud (of the ring's usual)
	clap:       bool,
	clap_hand:  u8,     // the clap as hands, not a snare-like clap: 1 one person (dry, bright, a few quick snaps), 2 two people a hair apart (0: the old clap)
	kick_pat:   u16,    // the kick on these sixteenths of each bar (bit n: sixteenth n; 0: on the beats)...
	kick_pat_in: bit_set[Part], // ...in these parts (empty: all); the rest keep it on the beats
	kick_off:   bit_set[Part], // no kick in these parts
	clap_in:    bit_set[Part], // the clap only in these parts (empty: all)
	bp_bright:  bool,   // part B': the lead thins to a 25% pulse and its filter opens (the peak)   // a clap on beats 2 and 4 (a backbeat)
	clank:      u16,    // industrial: a struck metal pipe on these sixteenths of each bar (bit n: sixteenth n)...
	clank_ghost: u16,   // ...and softer on these...
	clank_off:  bit_set[Part], // ...not in these parts, nor the piston (neither ever plays in the quiet C parts)
	piston:     u16,    // industrial: a steam chuff (a band of noise) on these sixteenths (never in the quiet C parts)
	bass_grit:  bool,   // industrial: the bass a narrow pulse that opens as it fades, driven hard (a grinding motor)
	stop:       bool,  // the last beat before the form comes round: everything drops out but the tune's pickup, at full level (a stop-time break into the hook)
	pad:        [8][3]i8, // a held pad (the bed): three soft detuned sines, a chord a beat (R: no note; all 0: hold the last), in every part; a new chord swells in as the old one fades (all 0: none)...
	e_pad:      [8][3]i8, // ...the bridge's chords (part E; else pad's)
	pad_lvl:    f32,      // ...this loud (0: as usual)
	ripple:     [32]i8,   // a ripple: quiet plucked sines, a sixteenth each (light on water), in these parts...
	ripple_in:  bit_set[Part],
	e_ripple:   [32]i8,   // ...and in the bridge, this (if set)
	ripple_lvl: f32,      // ...this loud (0: as usual)
	alt_off:    bit_set[Part], // the parts that keep the tune's first phrase on every loop (no alt_melody)
	vib:        f32,      // the lead's vibrato: this deep (semitones), creeping into a note after...
	vib_delay:  f32,      // ...this long (s), over vib_ramp...
	vib_ramp:   f32,
	vib_hz:     f32,      // ...this fast
	tide:       f32,      // the pad swells and ebbs once a loop (0..1: how far it ebbs, lowest on the downbeat)
	b2_pad:     [8][3]i8, // the B after the bridge: these pad chords instead, where set (a glimmer)
	b2_harm:    [32]i8,   // ...and this harmony (if set)...
	b2_harm_q:  [32]i8,   // ...but this one on its loops with the tune's first phrase (if set; no alt_melody)...
	b2_melody:  [32]i8,   // ...and this tune on those loops (if set)...
	b2_ripple:  [32]i8,   // ...and this ripple (if set)
	b2_all:     bool,
	b2_all_answers: bool, // ...but only on its answer loops (alt_melody), where the tune holds A over the D     // the b2_ pad, harmony, tune and ripple in every B, not just the one after the bridge
	b_echo_from: u8,      // part B: the echo (b_echo) from this loop on, louder each loop, and all along in the B after the bridge (0: all along, as usual)
	bp_bridge:  bool,     // a B' counts as the bridge for the B after it (as E does: the echo all along there)
	drip:       [32]i8,   // drips: high plinks that fall in pitch, in these parts...
	drip_in:    bit_set[Part],
	drip_lvl:   f32,
	// Creatures (layers the game turns on and off, like the drips; off while their _in is empty):
	frog:       [32]i8,   // a bullfrog's croak on these sixteenths, at this pitch...
	frog_in:    bit_set[Part],
	bubble:     [32]u8,   // a fish's bubbles: a cluster of this many rising blips...
	bubble_in:  bit_set[Part],
	cicada_in:  bit_set[Part], // cicadas: a buzzing chorus that swells and ebbs each loop (with the tide)
	// The forest-swamp (Mark, 2026-12-20): each creature on its own cycle of
	// sixteenths, counted from the song's start (not the loop), so they
	// interlock across the bar lines: a polyrhythm...
	swamp:      bool,
	frog_cyc:   Cycle, // (hits: pitch)
	bub_cyc:    Cycle, // (hits: pitch of a 2-bubble cluster)
	cic_cyc:    Cycle, // (hits: 1 a buzz, 2 a softer one)
	bird_cyc:   Cycle, // (hits: pitch, on the drip voice)
	// ...or a bed of them, at random, droning (cicadas swelling slowly)
	swamp_bed:  bool,
	// Lantern's voices (2026-12-20):
	sing:       [32]i8,   // a singing tune over the lead (its own voice: a soft sine with a little edge, vibrato sing_vib), in these parts...
	sing_alt:   [32]i8,   // ...its answer on every second loop (if set)...
	sing_in:    bit_set[Part],
	sing_decay: f32,
	sing_vib:   f32,      // ...semitones deep, creeping in (vib_delay, vib_ramp, vib_hz)
	bell:       [32]i8,   // bells (the bed): a struck sine with fading overtones, in every part...
	e_bell:     [32]i8,   // ...the bridge's (part E), and its second loop's
	e_bell2:    [32]i8,
	e_pad2:     [8][3]i8, // the bridge's second loop: its own pad chords (if set)
	e_harm_off: bool,     // the bridge: no harmony voice
	tick:       bool,     // a clock (the bed): tick on the bar, tock on the half bar
	kick_part:  [Part]u16, // the kick's sixteenths in each part (bit n: sixteenth n of a bar; 0: kick_pat)
	stop_in:    bit_set[Part], // a stop also at the end of these parts (their last loop's last beat)
	sing2:      [32]i8,   // a second singing voice, answering and cutting in (a conversation), in these parts...
	sing2_alt:  [32]i8,   // ...its answer on every second loop
	sing2_in:   bit_set[Part],
	wind_down:  bit_set[Part], // the last loop of these parts slows like a music box running out of spring, the lead sagging in pitch (back to speed after)...
	wind_every: u8,       // ...only every this many times round the form, from the second (0, 1: every time)
	close_pad:  [8][3]i8, // the second ending's pad (close_in's last loop; if set)...
	close_bell: [32]i8,   // ...and bells (if set)
	drone:      i8,       // a low held drone on this note (from the root)...
	drone_in:   bit_set[Part], // ...in these parts (it swells in and out)
	tick_lvl:   f32,      // the clock's level (0: as usual)
	tick_fast:  bit_set[Part], // the clock ticks every beat in these parts
	tick_freeze: bool,    // the clock stops dead for the half bar into a stop, and restarts hard on the downbeat after
	verb:       f32,      // a reverb on the song (its wet level; 0: dry)
	boing:      i8,       // the stop: a goo spring's boing on this note (from the root) as it drops out (0: none)
	walk:       [Part][4]i8, // the bass walks into a part: these notes on the last four sixteenths of the part before it (R: none; all 0: none), in the stop too
	resolve_cut: u8,      // c_resolve's ring is damped quickly on this sixteenth (0: it rings out)
	b_echo_lvl: f32,      // part B's echo (b_echo_from) this loud of its usual (0: as usual)
	fill_later: bool,     // the fill only from the second time round (not the first A)
	b2_bright:  bool,     // the B after the bridge: the lead thins and opens like bp_bright (the peak)
	// Brass Attacks (2026-12-21, a big-band nod): its steps are eighths (a loop: 4 bars), swung.
	swing:      f32,      // each pair of steps' second one starts this far through the pair (0: straight; 0.667: triplets)
	scoop:      f32,      // the lead bends up into each note from this many semitones under (a sax's scoop)
	harm_lead:  bool,     // the harmony on the lead's wave, filtered like it (a section, not a sine)
	alt_harm:   [32]i8,   // the harmony under alt_melody's loops (if set)
	stab:       [32]u8,   // brass stabs (a section of detuned saws and pulses, a filter that blats open): 1 short, 2 held, 3 falling off...
	stab_chord: [4][4]i8, // ...these chords, one a bar (4 bars a loop)...
	e_stab:     [32]u8,   // ...and the bridge's (part E), its chords, its second loop's chords
	e_stab_chord:  [4][4]i8,
	e_stab_chord2: [4][4]i8,
	stab_off:   bit_set[Part], // no stabs in these parts (nor the quiet C parts), but always in the stop
	stab_lvl:   f32,      // (0: as usual)
	stab_snare: bool,     // the drummer catches every stab (the old clap, a snare)
	ride:       bool,     // a swung ride (ding, ding-a ding) and a hi-hat chick on 2 and 4, in the bed
	bongo:      [32]u8,   // bongos in the bed: 1 high, 2 low, 3 a conga...
	bongo_lvl:  f32,
	bongo_loud: bit_set[Part], // ...louder in these parts (a break)
	x_stab:     [32]u8,   // the Blast (an intro): its stabs (4: a long blast that shakes and falls off, with a crash and thunder)...
	x_stab_chord: [4][4]i8,
	x_bass:     [32]i8,   // ...and its bass, answering
	lead_off:   bit_set[Part], // no tune in these parts
	pad_off:    bit_set[Part], // no pad in these parts
	ride_off:   bit_set[Part], // no ride in these parts
	bongo_off:  bit_set[Part], // no bongos or congas in these parts
	bass_up:    bit_set[Part], // the bass louder in these parts (it leads, alone)...
	bass_down:  bit_set[Part], // ...and a touch softer in these (it follows, the room crowded)
	bass_bite:  f32,      // a dulled square under the bass's triangle, this much (it cuts through on a phone)
	lead_voice: u8,       // the lead as an instrument, not a chip wave: 1 a tenor sax, 2 a muted (Harmon) trumpet, 3 an FM reed, 4 a glockenspiel, 5 a vibraphone, 6 a marimba, 7 vibes doubled an octave up by a glockenspiel (0: the plain wave)
	mallet_bass: bool,
	section_voice: u8,    // the stabs, the blast and the brass lines on another instrument: 1 an organ, 2 strings, 3 a clavinet, 4 an electric piano, 5 mallets (vibes, the top doubled by a glockenspiel, the bottom by a marimba that rolls held notes) (0: the brass)
	section_gain: f32,
	section_fx: u8,       // the section rings through an effect: 1 a long reverb, 2 an echo a beat late (0: dry)    // (previews: its level, 0: as usual)    // a marimba doubles the bass on 1 and 3, an octave up (charts)
	chart_id:   u8,       // a chart (brass.odin: chart_of): the song plays its sections in order, one a loop, round and round, instead of a form (0: none)
	stem:       u8,       // previews only (tools): 1 the bed alone (pad, bass, kick, thunder), 2 the rest alone (0: all)
	end_chord:  [4]i8, // the ending when the title is tapped (or a run quit to the title): lead, harmony, echo, bass (all 0: none, it just fades)
}

// Mark's picks (2026-12-11): the Meadow (and the title) plays "Dew", the
// Lake plays "Goo groove" as calypso. The rest wait in RESERVE_SONGS.
TUNES := [Zone]Song {
	.Any = Song{},
	// "Dew": lydian, unhurried, a soft triangle with long tails over C - D
	// (the raised fourth: wonder, not sweetness).
	.Meadow = Song{bpm = 96, root = 523.25, lead = .Triangle, lead_decay = 0.5, bass = .Sine, bass_decay = 0.8,
		melody = {0, R, 4, R, 6, R, 7, R, 11, R, R, 9, 7, R, R, R, 4, R, 6, R, 7, R, 9, R, 7, R, R, R, 2, R, 4, R},
		bass_line = {-24, R, R, R, -17, R, R, R, -24, R, R, R, -17, R, R, R, -22, R, R, R, -15, R, R, R, -22, R, R, R, -15, R, R, R},
		// Diatonic thirds under the tune (C lydian), the last one let ring.
		harmony = {-3, R, 0, R, 2, R, 4, R, 7, R, R, 6, 4, R, R, R, 0, R, 2, R, 4, R, 6, R, 4, R, R, R, -1, R, 2, R},
		// Mark's form (2026-12-18, "3i"; C doubled 2026-12-19): A2 B2 D2 B2 C4. D: B's second bar
		// drops into C dorian (the same tune with E, F# and B down a half
		// step: Eb, F, Bb) over C minor - F major (dorian's i - IV), then
		// lifts back into lydian for the last bar, the same notes raised; the
		// first F# back rings on. From the lift, octave-up bells on the
		// half-bar notes, through the next B; the last (a G) rings out over
		// the quiet C.
		form = {{.A, 2}, {.B, 2}, {.D, 2}, {.B, 2}, {.C, 4}, {}, {}, {}}, c_lead = 0.3,
		turn = {4 = -1, 6 = -1, 11 = -1}, turn_from = 16, turn_to = 48,
		lift_ring = 6, lift_ring_s = 2, lift_echo = 12, lift_bells = true, lift_land = 4, land_early = true,
		// The dip's harmony (Mark's pick 2026-12-19): the turned thirds, but
		// C (not D) under the bar's last Eb, which ground a half step against
		// it; and the bass steps down to Bb there, up into C (bVII - i).
		turn_harm = {-3, R, 0, R, 2, R, 3, R, 7, R, R, 5, 3, R, R, R, 0, R, 2, R, 3, R, 5, R, 3, R, R, R, -2, R, 0, R},
		turn_bass = {-24, R, R, R, -17, R, R, R, -24, R, R, R, -17, R, R, R, -19, R, R, R, -12, R, R, R, -19, R, R, R, -26, R, R, R},
		// The quiet C (Mark's pick 2026-12-19): an arpeggio on the harmony's
		// sine (Cmaj9 shapes, then D7), and high, quiet answers that come in
		// as the tune's phrases end and overlap them (G F# D, then A G E).
		c_arp = {-12, R, -5, R, -1, R, 2, R, -1, R, -5, R, -8, R, -5, R, -10, R, -3, R, 0, R, 4, R, 0, R, -3, R, -6, R, -3, R}, c_harm = 0.6,
		c_answer = {R, R, R, R, R, R, R, R, R, R, R, R, 19, R, 18, R, 14, R, R, R, R, R, R, R, 21, R, 19, R, 16, R, R, R}, c_answer_lvl = 0.6,
		// The quiet C doubled (Mark, 2026-12-19): its third loop's answers
		// quote the tune (a quick C E F# G, then B A G, high); its fourth's
		// are long, held (B, A, G), and the answers end on a high E as the
		// tune starts again (its next note, a third over its C).
		c_answer2 = {R, R, R, R, R, R, R, R, R, R, R, R, 12, 16, 18, 19, R, R, R, R, R, R, R, R, 23, R, 21, R, 19, R, R, R}, c_answer2_from = 2,
		c_answer3 = {R, R, R, R, R, R, R, R, R, R, R, R, 23, R, R, R, R, R, R, R, R, R, R, R, 21, R, R, R, 19, R, R, R}, c_answer3_from = 3,
		c_resolve = 16,
		end_chord = {12, 7, 4, -24}}, // (quit to the title: C major)
	// Dorian, a little heroic, a pulse lead. Mark's rework (2026-12-19, to
	// stick in the ear): a singable sequence hook (A G A B C B A, then the
	// same a step down, G F G A E, with an F G pickup) over Dm C | G Am in
	// octave-bounce bass, a kick on the beats.
	.Cliffs = Song{bpm = 118, root = 293.66, lead = .Square, lead_decay = 0.2, lead_lp = 2200, bass = .Triangle, bass_decay = 0.22, hat = true, kick = true,
		melody = {7, R, R, 5, 7, R, 9, R, 10, R, R, R, 9, R, 7, R, 5, R, R, 3, 5, R, 7, R, 2, R, R, R, R, R, 3, 5},
		bass_line = {-24, R, -12, R, -24, R, -12, R, -26, R, -14, R, -26, R, -14, R, -19, R, -7, R, -19, R, -7, R, -17, R, -5, R, -17, R, -5, R},
		// B: diatonic thirds under the tune.
		harmony = {3, R, R, 2, 3, R, 5, R, 7, R, R, R, 5, R, 3, R, 2, R, R, 0, 2, R, 3, R, -2, R, R, R, R, R, 0, 2},
		// Mark's form (2026-12-19, "5" + "6b"): A2 B2 E2 B'2 C2. B: up a
		// whole step, an echo an octave up a dotted eighth late. E: an F
		// major bridge (Bb C | F A), its echo at 70% so it takes over in the
		// tune's gaps and steps back when the tune comes in; its second half
		// climbs (F G A, Bb A G), holds an A over D major (B''s V), then
		// slides G# G and runs F# E D C# into B'. B': up a fourth more (G
		// dorian). C: the lead drops out, bass and drums carry it, then the
		// stop: one beat of only the F G pickup, and the hook's back. (Mark,
		// round 8: C cut to one loop; B' brighter, the lead a thin open
		// pulse, the peak; B and B' close the second time round, bar 2
		// landing on D over Dm, not E over Am.)
		form = {{.A, 2}, {.B, 2}, {.E, 2}, {.Bp, 2}, {.C, 1}, {}, {}, {}}, b_shift = 2, b_echo = 12, b_echo_lag = 3, bp_shift = 3, stop = true, bp_bright = true,
		close_in = {.B, .Bp},
		// The kick (Mark, round 10): on the beats where the tune needs room
		// (A, the bridge), on 1, the and of 2, 3 and the and of 4 where the
		// song climbs (B, B'), none in the quiet C.
		kick_pat = 1 << 0 | 1 << 6 | 1 << 8 | 1 << 14, kick_pat_in = {.B, .Bp}, kick_off = {.C},
		close_melody = {7, R, R, 5, 7, R, 9, R, 10, R, R, R, 9, R, 7, R, 5, R, R, 3, 5, R, 7, R, 0, R, R, R, R, R, 3, 5},
		close_bass = {-24, R, -12, R, -24, R, -12, R, -26, R, -14, R, -26, R, -14, R, -19, R, -7, R, -19, R, -7, R, -24, R, -12, R, -24, R, -12, R},
		close_harm = {3, R, R, 2, 3, R, 5, R, 7, R, R, R, 5, R, 3, R, 2, R, R, 0, 2, R, 3, R, -5, R, R, R, R, R, 0, 2},
		e_melody = {15, R, R, R, 14, R, 12, R, 14, R, R, R, 10, R, R, R, 15, R, R, R, 17, R, 19, R, 14, R, R, R, R, R, 11, R},
		e_bass = {-16, R, -4, R, -16, R, -4, R, -14, R, -2, R, -14, R, -2, R, -21, R, -9, R, -21, R, -9, R, -17, R, -5, R, -17, R, -5, R},
		e_harm = {12, R, R, R, 10, R, 8, R, 10, R, R, R, 5, R, R, R, 12, R, R, R, 14, R, 15, R, 11, R, R, R, R, R, 7, R},
		e_echo = 0.7,
		e_melody2 = {15, R, R, R, 17, R, 19, R, 20, R, R, R, 19, R, 17, R, 19, R, R, R, R, R, R, R, 18, R, 17, R, 16, 14, 12, 11},
		e_bass2 = {-16, R, -4, R, -16, R, -4, R, -14, R, -2, R, -14, R, -2, R, -24, R, -12, R, -24, R, -12, R, -24, R, -12, R, -24, R, -12, R},
		e_harm2 = {12, R, R, R, 14, R, 15, R, 17, R, R, R, 15, R, 14, R, 16, R, R, R, R, R, R, R, R, R, R, R, 12, R, R, 7},
		end_chord = {12, 7, 3, -24}}, // (D minor)
	// "Goo groove" as calypso: minor pentatonic, syncopated, a steel-pan
	// lead over a bouncing octave bass, bongos, conga and a shaker.
	.Lake = Song{bpm = 108, root = 523.25, lead = .Sine, lead_decay = 0.3, pan = true, bass = .Triangle, bass_decay = 0.16, calypso = true,
		melody = {0, R, R, 3, R, 5, R, R, 7, R, 5, 3, R, 0, R, R, 10, R, R, 7, R, 5, R, 3, 5, R, R, R, R, R, -2, R},
		bass_line = {-24, R, -12, R, R, -24, R, -21, -19, R, -7, R, R, -19, R, -17, -24, R, -12, R, R, -24, R, -21, -22, R, -10, R, -19, R, -17, R},
		// B: a second pan, an octave down, answers in the tune's gaps. C:
		// that answer alone, quieter (Mark), over the drums and bass.
		harmony = {R, R, -5, R, R, R, -2, -5, R, R, R, R, R, R, -7, -5, R, R, 0, R, R, R, R, R, R, R, -2, -5, -7, -9, R, R},
		// Mark's form (2026-12-19, "round 2 #6"): A2 B4 E2 B'2 C2. B's
		// second half lifts: offbeat cuatro strums (Cm7 Fm | Cm7 Bb/D), a
		// soca kick on every beat and a tenor pan's rolled counter-melody
		// (G Ab G Eb | D F). E: a bridge in Eb major, its own tune, bass and
		// strums (Eb Ab | Bb Eb). B': B up a fourth (F minor), still lifted.
		form = {{.A, 2}, {.B, 4}, {.E, 2}, {.Bp, 2}, {.C, 2}, {}, {}, {}}, c_harm = 0.5, bp_shift = 5,
		comp = {{-9, -5, -2}, {-7, -4, 0}, {-9, -5, -2}, {-10, -7, -2}}, b_kick = true, b_lift = 2,
		counter = {19, R, R, R, R, R, R, R, 20, R, R, R, R, R, 19, R, 15, R, R, R, R, R, R, R, 14, R, R, R, 17, R, R, R},
		e_melody = {7, R, R, 10, R, 12, 10, R, 8, R, 12, 10, R, 8, R, 7, 5, R, R, 10, R, 14, R, 12, 10, R, R, 7, R, R, 3, R},
		e_bass = {-21, R, -9, R, R, -21, R, -17, -28, R, -16, R, R, -28, R, -26, -26, R, -14, R, R, -26, R, -24, -21, R, -9, R, -17, R, -14, R},
		e_harm = {R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R},
		e_comp = {{-5, -2, 3}, {-4, 0, 3}, {-7, -2, 2}, {-5, -2, 3}},
		end_chord = {12, 7, 3, -24}}, // (C minor)
	// Phrygian. Mark's Storm pass (2026-12-19): a softer saw that sings long
	// notes over a driving bass; the hook answers itself every second loop (a
	// 4-bar tune), B' asks a fifth higher; a pushed 3+3+2 bass in A, a walk
	// down (E | D | C B | G# F) in B; from B on, the works: a struck pipe on
	// 2 and 4, steam on the offbeats, a grinding motor bass. The quiet part
	// keeps its arpeggio, its bass falling one long scale over both loops.
	.Storm = Song{bpm = 144, root = 329.63, lead = .Saw, lead_decay = 0.6, lead_lp = 1100, lead_lvl = 0.85, harm_decay = 0.21, bass = .Square, bass_decay = 0.12, hat = true,
		melody = {0, R, R, 0, R, R, 1, R, 0, R, R, R, -2, R, R, R, 0, R, R, 0, R, R, 1, R, 7, R, R, R, 5, R, 3, R},
		alt_melody = {0, R, R, 0, R, R, 1, R, 0, R, R, R, -2, R, R, R, 0, R, R, 0, R, R, 1, R, -2, R, R, R, -4, R, R, R},
		bp_melody = {7, R, R, 7, R, R, 8, R, 7, R, R, R, 5, R, R, R, 7, R, R, 7, R, R, 5, R, 12, R, R, R, 10, R, 8, R},
		bass_line = {-24, R, R, -12, R, R, -24, R, -24, R, R, -12, R, R, -26, R, -24, R, R, -12, R, R, -23, R, -20, R, R, -21, R, R, -23, R},
		b_bass = {-24, R, -12, R, -24, R, -12, R, -26, R, -14, R, -26, R, -14, R, -28, R, -16, R, -29, R, -17, R, -20, R, -8, R, -23, R, -11, R},
		// B: an arpeggio rising under the tune (tension). C: half time, the
		// bass on the half bar and a low thunder drum.
		harmony = {-12, -9, -5, 0, -12, -9, -5, 0, -12, -9, -5, 0, -12, -9, -5, 0, -11, -7, -4, 1, -9, -5, 0, 3, -7, -4, 1, 5, -5, 0, 3, 7},
		// Mark's form (2026-12-13): A2 B4 B'2 C'1 C''1. B' a half step up,
		// C' the half-time breakdown a whole step up (B''s key) with the
		// arpeggio, C'' the same but its last two arpeggios step down a half
		// step each (+2, +1, home): a chromatic slide back into A.
		form = {{.A, 2}, {.B, 4}, {.Bp, 2}, {.Cp, 1}, {.Cpp, 1}, {}, {}, {}}, bp_shift = 1, bpp_shift = 2, c_half = true, c_boom = true,
		// (the fall: F#3 E3 D3 C#3 | B2 A2 G2 F#2, then E2 as A comes round; C''s last note is written a step low for its slide)
		c_bass = {-12, -14, -16, -17}, c_bass2 = {-19, -21, -23, -23},
		clank = 1 << 4 | 1 << 12, clank_ghost = 1 << 10, piston = 1 << 2 | 1 << 6 | 1 << 10 | 1 << 14, clank_off = {.A}, bass_grit = true,
		end_chord = {12, 7, 4, -24}}, // (E major: the phrygian's dark turned bright, a way out)
}

// Tunes kept for later stages (not played yet; Mark, 2026-12-11).
RESERVE_SONGS := [?]Song {
	// "Skip": the first Meadow tune, a bright pentatonic skip.
	{bpm = 132, root = 523.25, lead = .Triangle, lead_decay = 0.22, bass = .Triangle, bass_decay = 0.3, hat = true,
		melody = {0, R, 4, R, 7, R, 9, 7, 12, R, 9, R, 7, R, 4, R, 2, R, 4, R, 7, R, 4, 2, 0, R, R, R, -3, R, -5, R},
		bass_line = {-24, R, R, R, -17, R, R, R, -24, R, R, R, -17, R, -19, R, -27, R, R, R, -20, R, R, R, -22, R, R, R, -17, R, R, R}},
	// "Sunrise run": mixolydian, a hook that rises and answers itself over
	// I - bVII - IV - I, a filtered pulse lead.
	{bpm = 120, root = 523.25, lead = .Square, lead_decay = 0.18, lead_lp = 2000, bass = .Triangle, bass_decay = 0.2, hat = true,
		melody = {0, R, 0, 2, 4, R, 7, R, 5, 4, 2, R, 0, R, R, R, 7, R, 7, 9, 10, R, 9, 7, 5, R, 4, R, 2, R, R, R},
		bass_line = {-24, R, -12, R, -24, R, -12, R, -26, R, -14, R, -26, R, -14, R, -31, R, -19, R, -31, R, -19, R, -24, R, -12, R, -29, R, -17, R}},
	// "Deep": the first Lake tune, slow and wet, a soft sine lead with long
	// tails. A natural minor over Am - F - G - Am: a hook that climbs A C E
	// and drifts back, ending on E (a question). Developed (Mark, 2026-12-20,
	// first draft) as a song built on its own ambient bed: the pad and bass
	// are always in, so a scene can start on the bed and let the rest come in.
	// A: the tune over the bed. B: the answer (every second loop lands on A),
	// a rocking bass, a second voice and a ripple. E: the warm memory, the
	// relative major (C - F - G - E7, the G# pulling home). C: the tune
	// faint, high bells answering, the last one landing on A.
	{bpm = 84, root = 440, lead = .Sine, lead_decay = 0.85, bass = .Sine, bass_decay = 0.9, harm_decay = 1,
		vib = 0.3, vib_delay = 0.12, vib_ramp = 0.3, vib_hz = 5.2, tide = 0.55, // (it sings; the bed breathes)
		melody = {0, R, R, 3, R, R, 7, R, 5, R, R, 3, R, R, R, R, 0, R, R, -2, R, R, 3, R, 2, R, R, R, -5, R, R, R},
		alt_melody = {0, R, R, 3, R, R, 7, R, 8, R, R, 7, R, R, R, R, 5, R, R, 3, R, R, 2, R, 0, R, R, R, R, R, R, R}, alt_off = {.A},
		bass_line = {-24, R, R, R, R, R, R, R, -28, R, R, R, R, R, R, R, -26, R, R, R, R, R, R, R, -24, R, R, R, -19, R, R, R},
		b_bass = {-24, R, R, R, R, R, -17, R, -28, R, R, R, R, R, -21, R, -26, R, R, R, R, R, -19, R, -24, R, R, R, -19, R, -17, R},
		harmony = {-9, R, R, 0, R, R, 3, R, 0, R, R, -4, R, R, R, R, -7, R, R, -5, R, R, -2, R, -5, R, R, R, -9, R, R, R},
		pad = {{-9, -5, 2}, {}, {-12, -9, -5}, {}, {-10, -7, 0}, {}, {-9, -5, 2}, {}}, // (Am9, Fmaj7, Gadd9, Am9)
		// The B after the bridge: the passing D turns major (dorian: A D F#), a glimmer of hope (Mark, 2026-12-20: glimmer in every B reverted, it sounded off-key there).
		b2_pad = {{}, {}, {}, {}, {}, {}, {}, {-12, -7, -3}},
		b2_harm = {-9, R, R, 0, R, R, 3, R, 0, R, R, -4, R, R, R, R, -7, R, R, -5, R, R, -2, R, -5, R, R, R, -3, R, R, R},
		// (its first loop, the tune's first phrase: its E a 9th over the D, the second voice on D, the ripple in D; Mark's pick g2)
		b2_harm_q = {-9, R, R, 0, R, R, 3, R, 0, R, R, -4, R, R, R, R, -7, R, R, -5, R, R, -2, R, -5, R, R, R, -7, R, R, R},
		b2_ripple = {12, 19, 24, 27, 24, 19, 15, 19, 8, 15, 20, 24, 20, 15, 12, 15, 10, 17, 22, 26, 22, 17, 14, 17, 12, 19, 24, 27, 24, 21, 17, 21},
		// Drips ("birds"): a layer the game turns on and off (drip_in; off here).
		drip = {R, R, R, R, R, 19, R, R, R, R, R, R, R, R, 24, R, R, R, R, R, R, R, R, 15, R, R, R, R, R, R, 22, R},
		// Creatures (Mark's idea, 2026-12-20; layers, off here): a bullfrog in the tune's gaps, bubbles, cicadas.
		frog = {R, R, R, R, R, R, R, R, R, R, R, R, R, -26, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, -29, R},
		bubble = {0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0},
		// An echo across the water: an octave up, from B's third loop, louder each loop; all through the B after the bridge.
		b_echo = 12, b_echo_lag = 3, b_echo_from = 2, e_echo = 0.001,
		ripple = {12, 19, 24, 27, 24, 19, 15, 19, 8, 15, 20, 24, 20, 15, 12, 15, 10, 17, 22, 26, 22, 17, 14, 17, 12, 19, 24, 27, 24, 19, 15, 19}, ripple_in = {.B},
		e_melody = {7, R, R, R, R, R, 10, R, 12, R, R, R, R, R, 8, R, 10, R, R, R, 7, R, 5, R, 11, R, 12, 14, 15, 12, 10, 8}, // (E7 a beat, then F: deceptive, then F to C, an amen, Mark's pick c; the tune runs through it, up G# A B C, down A G F into C's E, his pick r2)
		e_harm = {3, R, R, R, R, R, 7, R, 8, R, R, R, R, R, 5, R, 7, R, R, R, 2, R, R, R, 7, R, R, R, 3, R, R, R},
		e_bass = {-21, R, R, R, R, R, -14, R, -28, R, R, R, R, R, -21, R, -26, R, R, R, R, R, -19, R, -29, R, R, R, -28, R, R, R},
		e_melody2 = {7, R, R, R, R, R, 10, R, 12, R, R, R, 15, R, R, R, 14, R, R, R, R, R, 10, R, 5, R, R, 2, R, R, -1, R},
		e_harm2 = {3, R, R, R, R, R, 7, R, 8, R, R, R, 12, R, R, R, 10, R, R, R, R, R, 7, R, 2, R, R, -1, R, R, -5, R},
		e_bass2 = {-21, R, R, R, R, R, -14, R, -28, R, R, R, R, R, -21, R, -26, R, R, R, R, R, -19, R, -29, R, R, R, -22, R, -17, R},
		e_pad = {{-5, -2, 2}, {}, {-12, -9, -2}, {}, {-10, -7, 0}, {}, {-17, -13, -7}, {-12, -9, -5}}, // (Cmaj7, Fadd9, Gadd9, E7 then Fmaj7)
		e_ripple = {15, 22, 27, 31, 27, 22, 19, 22, 8, 15, 20, 24, 20, 15, 12, 15, 10, 17, 22, 26, 22, 17, 14, 17, 7, 14, 19, 23, 19, 14, 11, 14},
		form = {{.A, 2}, {.B, 4}, {.E, 2}, {.B, 2}, {.C, 2}, {}, {}, {}}, c_lead = 0.4,
		c_answer = {R, R, R, R, R, R, R, R, R, R, R, R, 19, R, 15, R, R, R, R, R, R, R, R, R, R, R, 14, R, R, R, 10, R}, c_answer_lvl = 0.6,
		c_resolve = 12, lift_land = 4},
	// "Lantern", developed (Mark, 2026-12-20, first draft): for tense moments
	// and conversations. E minor (the D# in B7 its one harmonic-minor note),
	// Em - C - Am - B7. Built on its own bed (pad, bass, bells, a ticking
	// clock and a heartbeat that quickens part by part), so a scene can start
	// on the bed and let the rest come in. A: the music box over the bed. B:
	// a singing tune leaning on C to B (the ache over Em), its answer climbing
	// to the D#. E: the pressure, a lament bass sinking a half step at a time
	// (E D# D C# C, B7) under the box, stopping dead before B'. B': the
	// climax, a whole step up, the box echoed an octave up, the pulse full.
	// C: the box faint over the bed; its last B7 stops and hangs, into the hook.
	{bpm = 132, root = 659.25, lead = .Triangle, lead_decay = 0.12, bass = .Triangle, bass_decay = 0.5, tick = true,
		melody = {0, 7, 12, 15, 14, 12, 7, 12, -4, 3, 8, 12, 15, 12, 8, 3, 5, 12, 17, 20, 19, 17, 12, 8, 7, 11, 14, 17, 19, 17, 14, 11},
		bass_line = {-24, R, R, R, R, R, -24, R, -28, R, R, R, R, R, -28, R, -19, R, R, R, R, R, -19, R, -17, R, R, R, -17, R, -13, R},
		harmony = {R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R},
		pad = {{-12, -9, -5}, {}, {-12, -9, -4}, {-12, -9, -5}, {-12, -7, -4}, {}, {-13, -7, -5}, {-10, -7, -1}}, // (Em, C to Cmaj7, Am, B7: the old slow line on top)
		bell = {0, R, R, R, R, R, R, R, -4, R, R, R, R, R, R, R, -7, R, R, R, R, R, R, R, -5, R, R, R, R, R, R, R},
		sing = {0, R, R, -5, R, R, -4, R, -5, R, R, R, -9, R, -7, R, -4, R, R, -5, R, R, -7, R, -10, R, R, R, R, R, R, R},
		sing_alt = {0, R, R, -5, R, R, -4, R, -5, R, R, R, R, R, R, R, -7, R, R, -4, R, R, 0, R, -1, R, R, R, R, R, R, R},
		sing_in = {.B, .Bp}, sing_decay = 1.1, sing_vib = 0.25, vib_delay = 0.15, vib_ramp = 0.3, vib_hz = 5.5,
		kick = true, kick_lvl = 1.4, kick_part = #partial {.A = 1 << 0 | 1 << 3, .B = 1 << 0 | 1 << 3 | 1 << 8 | 1 << 11, .E = 1 << 0 | 1 << 3 | 1 << 8 | 1 << 11, .Bp = 1 << 0 | 1 << 3 | 1 << 4 | 1 << 8 | 1 << 11 | 1 << 12, .C = 1 << 0 | 1 << 3},
		e_melody = {0, 7, 12, 15, 14, 12, 7, 12, 0, 7, 11, 15, 14, 11, 7, 11, 0, 7, 10, 15, 14, 10, 7, 10, 5, 9, 12, 17, 21, 17, 12, 9},
		e_melody2 = {-4, 3, 8, 12, 15, 12, 8, 3, 2, 5, 8, 12, 14, 12, 8, 5, 7, 11, 14, 17, 19, 17, 14, 11, 7, 11, 14, 17, 19, 17, 14, 11},
		e_bass = {-24, R, R, R, R, R, -24, R, -25, R, R, R, R, R, -25, R, -26, R, R, R, R, R, -26, R, -27, R, R, R, R, R, -27, R},
		e_bass2 = {-28, R, R, R, R, R, -28, R, -28, R, R, R, R, R, -28, R, -29, R, R, R, R, R, -29, R, -29, R, R, R, R, R, R, R},
		e_harm = {R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R},
		e_harm2 = {R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R},
		e_harm_off = true,
		e_pad = {{-12, -9, -5}, {}, {-9, -5, -1}, {}, {-9, -5, -2}, {}, {-7, -3, 0}, {}}, // (Em, Em/D#, Em7/D, A/C#)
		e_pad2 = {{-12, -9, -4}, {}, {-10, -7, -4}, {}, {-13, -7, -5}, {}, {-10, -7, -1}, {}}, // (C, F#m7b5/C, B7)
		e_bell = {0, R, R, R, R, R, R, R, -1, R, R, R, R, R, R, R, -2, R, R, R, R, R, R, R, -3, R, R, R, R, R, R, R},
		e_bell2 = {-4, R, R, R, R, R, R, R, -7, R, R, R, R, R, R, R, -5, R, R, R, R, R, R, R, -5, R, R, R, R, R, R, R},
		stop = true, stop_in = {.E},
		b_echo = 12, b_echo_lag = 3, b_echo_from = 99, e_echo = 0.001, // (the box's echo: B' only)
		// A room (a small hall); at the climax a second voice answers in the
		// tune's held notes, cutting in (a conversation); every second time
		// round, C's last loop winds down like a music box out of spring
		// before the hook snaps back (Mark's picks, round 2).
		verb = 0.3, wind_down = {.C}, wind_every = 2, sing2_in = {.Bp},
		// The darkest chord: C's last loop takes F major (the Neapolitan) for
		// its Am, a shadow before the final B7 (round 4).
		close_in = {.C},
		close_melody = {0, 7, 12, 15, 14, 12, 7, 12, -4, 3, 8, 12, 15, 12, 8, 3, 1, 8, 13, 17, 20, 17, 13, 8, 7, 11, 14, 17, 19, 17, 14, 11},
		close_bass = {-24, R, R, R, R, R, -24, R, -28, R, R, R, R, R, -28, R, -23, R, R, R, R, R, -23, R, -17, R, R, R, -17, R, -13, R},
		close_harm = {R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R, R},
		close_pad = {{-12, -9, -5}, {}, {-12, -9, -4}, {-12, -9, -5}, {-11, -7, -4}, {}, {-13, -7, -5}, {-10, -7, -1}},
		close_bell = {0, R, R, R, R, R, R, R, -4, R, R, R, R, R, R, R, -11, R, R, R, R, R, R, R, -5, R, R, R, R, R, R, R},
		// A low E drone under the pressure section; the clock a character:
		// every beat under pressure and at the climax, frozen into each stop,
		// restarting hard with the hook (round 4; Mark: a little louder).
		drone = -36, drone_in = {.E},
		tick_fast = {.E, .Bp}, tick_freeze = true, tick_lvl = 2.5,
		sing2 = {R, R, R, R, R, R, R, R, R, -2, R, -4, R, R, R, R, R, R, R, R, R, R, R, R, R, -7, R, -4, R, -5, R, R},
		sing2_alt = {R, R, R, R, R, R, R, R, R, R, -2, R, 0, R, -2, R, R, R, R, R, R, R, R, R, R, R, 2, R, 3, R, 2, R},
		form = {{.A, 2}, {.B, 4}, {.E, 2}, {.Bp, 2}, {.C, 2}, {}, {}, {}}, bp_shift = 2, c_lead = 0.25},
	// "Squish Anthem", developed (Mark, 2026-12-20, first draft; the title
	// candidate, TITLE_SONGS[5], stays as it was). C major over C - Ab - F - G,
	// built on its own bed (a pad, the bouncy bass, bells walking down E Eb C D,
	// a soft kick on 1 and 3), so a scene can start on the bed and let the
	// rest come in. A: the hook over the bed. B: the full band: every second
	// loop the hook's answer (it drops calmly to G instead of climbing), the
	// echo, chord tones, a goo-bubble ripple, a clap on 2 and 4, the kick on
	// every beat. B': the lydian bridge in F. B again, then C: half time, the
	// tune faint; its last beat stops dead but for the pickup into the hook.
	{bpm = 140, root = 523.25, lead = .Square, lead_decay = 0.18, lead_lp = 2600, bass = .Triangle, bass_decay = 0.2, hat = true,
		melody = {0, R, 4, 7, R, 12, R, 11, R, 12, R, R, 8, R, 7, R, 9, R, 5, R, R, 0, R, 2, R, 3, R, 4, R, 7, R, R},
		alt_melody = {0, R, 4, 7, R, 12, R, 11, R, 12, R, R, 8, R, 7, R, 9, R, 5, R, 9, R, 12, R, 14, R, 11, R, 7, R, R, R}, alt_off = {.A, .Bp},
		bass_line = {-24, R, -12, R, -24, R, -12, -24, -28, R, -16, R, -28, R, -16, -28, -31, R, -19, R, -31, R, -19, -31, -29, R, -17, R, -29, R, -17, -25},
		harmony = {4, R, R, R, 7, R, R, R, 3, R, R, R, 0, R, R, R, 0, R, R, R, -3, R, R, R, -1, R, R, R, 2, R, R, R},
		pad = {{-12, -8, -5}, {}, {-12, -9, -4}, {}, {-12, -7, -3}, {}, {-13, -10, -5}, {-13, -7, -5}}, // (C, Ab, F, G to G7)
		bell = {4, R, R, R, R, R, R, R, 3, R, R, R, R, R, R, R, 0, R, R, R, R, R, R, R, 2, R, R, R, R, R, R, R},
		ripple = {12, 16, 19, 24, 19, 16, 12, 16, 8, 12, 15, 20, 15, 12, 8, 12, 9, 12, 17, 21, 17, 12, 9, 12, 11, 14, 17, 19, 17, 14, 11, 14}, ripple_in = {.B, .Bp},
		kick = true, kick_part = #partial {.A = 1 << 0 | 1 << 8, .B = 1 << 0 | 1 << 4 | 1 << 8 | 1 << 12, .Bp = 1 << 0 | 1 << 6 | 1 << 8 | 1 << 14},
		clap = true, clap_hand = 2, clap_in = {.B, .Bp}, stop = true, // (two people clapping: Mark's pick)
		// Round 2 (Mark's picks): the echo builds, starry (from B's second
		// loop, louder each loop; all along in the B after the bridge); a
		// subtle voice under the bridge climbing C Db D E; and a second
		// ending, B's last loop landing on C, only on the way into the bridge
		// or C.
		b_echo_from = 1, bp_bridge = true,
		sing = {-5, R, R, R, R, R, R, R, -4, R, R, R, R, R, R, R, -3, R, R, R, R, R, R, R, -1, R, R, R, R, R, R, R},
		sing_in = {.Bp}, sing_decay = 1.1, sing_vib = 0.25, vib_delay = 0.15, vib_ramp = 0.3, vib_hz = 5.5,
		// Round 3 (Mark's picks): a goo boing as the stop drops out; the kick
		// pushed (1, &2, 3, &4) in the bridge, on the beats in B; bells
		// answering in C (falling the first loop, rising the second) and a
		// high E ringing as the hook comes back; a gap fill in A from the
		// second time round; the B after the bridge thin and bright (a nod to
		// the old consoles); the bass walking up G A B into the hook.
		boing = -12,
		c_answer = {R, R, R, R, R, R, R, R, R, R, 19, R, R, 15, R, R, R, R, R, R, 17, R, R, R, 14, R, 11, R, R, R, R, R},
		c_answer2 = {R, R, R, R, R, R, R, R, R, R, 12, R, R, 15, R, R, R, R, R, R, 17, R, R, R, 19, R, R, R, R, R, R, R}, c_answer2_from = 1,
		c_answer_lvl = 0.6, c_resolve = 16, lift_land = 3, resolve_cut = 4, // (round 4: back to 0.6; the high E stopped on beat 2 of the hook)
		fill = {R, R, R, R, R, R, R, R, R, R, 7, 4, R, R, R, R, R, R, R, 12, 9, R, R, R, R, R, R, R, R, R, 11, 12}, fill_lvl = 0.45, fill_later = true,
		b2_bright = true,
		walk = #partial {.A = {-29, -27, -25, R}, .Bp = {-24, -22, -20, R}, .B = {-34, -32, -30, R}, .C = {-29, -27, -25, R}}, // (round 4: up C D E into the bridge in F, G A B back into B (written in the bridge's key) and into C)
		b_echo_lvl = 0.6, // (round 4: the starry echo lighter, under the lead)
		close_in = {.B},
		close_melody = {0, R, 4, 7, R, 12, R, 11, R, 12, R, R, 8, R, 7, R, 9, R, 5, R, 7, R, 2, R, 0, R, R, R, R, R, -5, R},
		close_bass = {-24, R, -12, R, -24, R, -12, -24, -28, R, -16, R, -28, R, -16, -28, -31, R, -19, R, -29, R, -17, R, -24, R, -12, R, -24, R, -17, -25},
		close_harm = {4, R, R, R, 7, R, R, R, 3, R, R, R, 0, R, R, R, 0, R, R, R, -1, R, R, R, -5, R, R, R, R, R, R, R},
		close_pad = {{-12, -8, -5}, {}, {-12, -9, -4}, {}, {-12, -7, -3}, {-13, -10, -5}, {-12, -8, -5}, {}},
		form = {{.A, 2}, {.B, 4}, {.Bp, 2}, {.B, 2}, {.C, 2}, {}, {}, {}}, b_echo = 12, b_echo_lag = 3, bp_shift = 5, c_lead = 0.3, c_half = true,
		bp_melody = {4, R, 6, R, 7, R, R, R, 12, R, R, R, 10, R, 8, R, 9, R, R, 11, R, R, 12, R, 14, R, R, R, 11, R, R, R}},
	// "Brass Attacks" (Mark, 2026-12-21, draft 3: "carbon into a diamond"):
	// a wink at big-band TV jazz in chip clothes, its own tune, at 200 bpm.
	// It plays a chart (brass_chart.odin), not a form: the blast, the bass
	// alone, the congas, the head, the chase (sax and brass trading 4s, 2s,
	// 1s, half bars, a key higher each time), the clash, the bridge, the
	// breakdown and fill, the shout, and back to the blast. One idea runs
	// through it: the motif Eb D Ab (a b9 falling to the root, then a
	// tritone down), from the blast's top line to the hook to the shout.
	// Mark's sounds (2026-12-21): mallets, not horns. The lead: vibes, a
	// glockenspiel doubling them an octave up; the section: vibes, its top
	// doubled by the glockenspiel and its bottom by a marimba, staccato,
	// rolling only held notes, ringing through a long reverb; a marimba
	// doubling the bass on 1 and 3.
	{bpm = 100, root = 293.66, swing = 0.56, chart_id = 1, lead = .Saw, lead_voice = 7, lead_decay = 1.8, lead_lvl = 0.9,
		section_voice = 5, section_gain = 2, section_fx = 1, verb = 0.12, mallet_bass = true, clap_hand = 2, boing = -12,
		bass = .Triangle, bass_decay = 0.22, bass_bite = 0.35,
		stab_lvl = 1.5, pad_lvl = 0.8,
		bongo = {3, 4, 5, 4, 3, 4, 4, 4, 3, 4, 5, 4, 3, 3, 4, 4, 3, 4, 5, 4, 3, 4, 4, 4, 1, 2, 1, 2, 5, 1, 5, 4},
		end_chord = {12, 7, 3, -24}}, // (D minor)
}

// Title themes (Mark, 2026-12-16): Dew took too long to draw you in. Each of
// these hooks on its first note, then grows the longer you stay and watch
// Squishy's moves (B adds a second voice, B' lifts the key, C breathes
// before the hook comes round again). Iconic, a dash of adrenaline, a hint
// of mystery. The first plays; THEME (debug builds) and a tap on the name
// (not in tester builds) cycle them; the last pick is Dew, the old title
// tune, to compare. The numbers are the candidates' from Mark's thread.
// The rest wait for zones: Mark wants 5 (with the lydian bridge), 1 and 4
// as level music.
TITLE_NAMES := [?]cstring{"UNDERTOW II", "BLUE SIGNAL", "UNDERTOW", "GOO RUSH", "LANTERN", "SQUISH ANTHEM"}
TITLE_SONGS := [len(TITLE_NAMES)]Song {
	// "Undertow II", THE TITLE THEME (Mark, 2026-12-16, provisional: playtesters
	// will tell). Candidate 6 (a tester found Undertow missing something): the same
	// hook, with what it lacked: a pulse (a soft kick on the beats and a
	// driving, syncopated octave bass), a second voice answering in the
	// hook's gaps (B), a key lift (B' up a minor third) and a half-time C
	// with far thunder.
	{bpm = 120, root = 587.33, lead = .Triangle, lead_decay = 0.32, bass = .Triangle, bass_decay = 0.14, hat = true, kick = true,
		melody = {0, R, R, 6, 7, R, R, R, 12, R, 10, R, 7, R, 6, R, 0, R, R, 6, 7, R, R, R, 3, R, 5, R, 1, R, R, R},
		bass_line = {-24, R, -24, -12, R, -24, -12, R, -24, R, -24, -12, R, -24, -14, -12, -28, R, -28, -16, R, -28, -16, R, -26, R, -26, -14, R, -26, -25, R},
		harmony = {-5, R, R, R, R, R, -6, -5, 0, R, R, R, -2, R, R, R, -4, R, R, R, R, R, -6, -4, -9, R, R, R, -11, R, -12, R},
		form = {{.A, 2}, {.B, 4}, {.Bp, 2}, {.C, 2}, {}, {}, {}, {}}, b_echo = 7, b_echo_lag = 3, bp_shift = 3, c_lead = 0.35, c_half = true, c_boom = true,
		// Tapped: a C major chord (D's flat seventh, and the Meadow's key: a
		// pivot that opens the door to Dew) rings out with far thunder.
		end_chord = {10, 5, 2, -26}},
	// 1 "Blue Signal": A harmonic minor. A repeated-note pickup leaps an
	// octave and falls through the leading tone (G#, the mystery), over
	// Am - F - E. Filtered pulse lead, driving octave bass, hat. B: an echo
	// an octave up; B': up a minor third; C: half time with far thunder.
	// Also the boss song (Saggy, boss.odin: BOSS_TUNE): beaten, it ends on A
	// major (the harmonic minor's sting resolved bright), with thunder.
	{bpm = 138, root = 440, lead = .Square, lead_decay = 0.2, lead_lp = 2400, bass = .Triangle, bass_decay = 0.18, hat = true, end_chord = {12, 4, 7, -24},
		melody = {0, R, 0, R, 12, R, 11, 7, 8, R, 7, R, 3, R, 2, R, 0, R, 0, R, 12, R, 11, 7, 8, R, 11, R, 14, R, 12, R},
		bass_line = {-24, R, -12, R, -24, R, -12, R, -24, R, -12, R, -24, R, -12, R, -28, R, -16, R, -28, R, -16, R, -29, R, -17, R, -29, R, -17, R},
		harmony = {-9, R, R, R, -5, R, R, R, -4, R, R, R, -5, R, R, R, -4, R, R, R, -9, R, R, R, -1, R, R, R, -5, R, R, R},
		form = {{.A, 2}, {.B, 4}, {.Bp, 2}, {.C, 2}, {}, {}, {}, {}}, b_echo = 12, b_echo_lag = 3, bp_shift = 3, c_lead = 0.35, c_half = true, c_boom = true},
	// 2 "Undertow": D, a rising tritone hook (D - G# - A) and a flat
	// second (Eb) at the turn: the deep end. Bright triangle lead, a
	// syncopated bass. B: an eerie echo a fifth up; C: the lead faint.
	{bpm = 116, root = 587.33, lead = .Triangle, lead_decay = 0.35, bass = .Triangle, bass_decay = 0.2, hat = true,
		melody = {0, R, R, 6, 7, R, R, R, 12, R, 10, R, 7, R, 6, R, 0, R, R, 6, 7, R, R, R, 3, R, 5, R, 1, R, R, R},
		bass_line = {-24, R, R, -24, R, R, -12, R, -24, R, R, -24, R, R, -14, -12, -28, R, R, -28, R, R, -16, R, -26, R, R, -26, R, R, -25, R},
		harmony = {-5, R, R, R, R, R, R, R, -2, R, R, R, R, R, R, R, -4, R, R, R, R, R, R, R, -5, R, R, R, -11, R, R, R},
		form = {{.A, 4}, {.B, 4}, {.C, 2}, {}, {}, {}, {}, {}}, b_echo = 7, b_echo_lag = 3, c_lead = 0.3},
	// 3 "Goo Rush": G minor-mixolydian, a racing anthem over G - F - Eb - D
	// with sixteenth octave bass (the adrenaline). B: parallel fourths
	// (old and strange) and an echo; B': up a whole step; C: half time.
	{bpm = 152, root = 392, lead = .Saw, lead_decay = 0.16, lead_lp = 2400, bass = .Triangle, bass_decay = 0.1, hat = true,
		melody = {0, R, 0, R, 7, R, R, 5, R, 7, R, 10, R, 12, R, R, 12, R, 10, R, 7, R, R, 5, R, 3, R, 5, 7, R, R, R},
		bass_line = {-24, -12, -24, -12, -24, -12, -24, -12, -26, -14, -26, -14, -26, -14, -26, -14, -28, -16, -28, -16, -28, -16, -28, -16, -29, -17, -29, -17, -29, -17, -27, -25},
		harmony = {-5, R, -5, R, 2, R, R, 0, R, 2, R, 5, R, 7, R, R, 7, R, 5, R, 2, R, R, 0, R, -2, R, 0, 2, R, R, R},
		form = {{.A, 2}, {.B, 4}, {.Bp, 2}, {.C, 1}, {}, {}, {}, {}}, b_echo = 12, b_echo_lag = 2, bp_shift = 2, c_lead = 0.5, c_half = true, c_boom = true},
	// 4 "Lantern": E minor, a music-box arpeggio that never stops (the
	// hook is the pattern itself) over Em - C - Am - B7; the D# in B7 is the
	// mystery. B: a slow sine tune rises over it; B': a whole step up; C:
	// the arpeggio faint under that tune.
	{bpm = 132, root = 659.25, lead = .Triangle, lead_decay = 0.12, bass = .Triangle, bass_decay = 0.5, hat = true,
		melody = {0, 7, 12, 15, 14, 12, 7, 12, -4, 3, 8, 12, 15, 12, 8, 3, 5, 12, 17, 20, 19, 17, 12, 8, 7, 11, 14, 17, 19, 17, 14, 11},
		bass_line = {-24, R, R, R, R, R, -24, R, -28, R, R, R, R, R, -28, R, -19, R, R, R, R, R, -19, R, -17, R, R, R, -17, R, -13, R},
		harmony = {7, R, R, R, R, R, R, R, 8, R, R, R, R, R, 7, R, 5, R, R, R, R, R, R, R, -1, R, R, R, 2, R, R, R},
		form = {{.A, 2}, {.B, 4}, {.Bp, 2}, {.C, 2}, {}, {}, {}, {}}, bp_shift = 2, c_lead = 0.25, c_harm = 1},
	// 5 "Squish Anthem": C major with a sly chromatic turn (G#, D#) over
	// C - Ab - F - G: bright and cheeky, a mascot's tune. B: an echo an
	// octave up and chord tones; B': up a fourth, to F (the IV: a lift
	// that still sounds like home; Mark found the half step threw it off),
	// with a bridge tune of its own: longer notes, lydian (the raised
	// fourth over its I, and a #11 over its IV), floating, not busy.
	{bpm = 140, root = 523.25, lead = .Square, lead_decay = 0.18, lead_lp = 2600, bass = .Triangle, bass_decay = 0.2, hat = true,
		melody = {0, R, 4, 7, R, 12, R, 11, R, 12, R, R, 8, R, 7, R, 9, R, 5, R, R, 0, R, 2, R, 3, R, 4, R, 7, R, R},
		bass_line = {-24, R, -12, R, -24, R, -12, -24, -28, R, -16, R, -28, R, -16, -28, -31, R, -19, R, -31, R, -19, -31, -29, R, -17, R, -29, R, -17, -25},
		harmony = {4, R, R, R, 7, R, R, R, 3, R, R, R, 0, R, R, R, 0, R, R, R, -3, R, R, R, -1, R, R, R, 2, R, R, R},
		form = {{.A, 2}, {.B, 4}, {.Bp, 2}, {.C, 2}, {}, {}, {}, {}}, b_echo = 12, b_echo_lag = 3, bp_shift = 5, c_lead = 0.3, c_half = true,
		bp_melody = {4, R, 6, R, 7, R, R, R, 12, R, R, R, 10, R, 8, R, 9, R, R, 11, R, R, 12, R, 14, R, R, R, 11, R, R, R}},
}

// Squish Anthem's other bridge (Mark is comparing): B' down a whole step
// (B flat), mixolydian: syncopated, a flat seventh up front, swagger.
ANTHEM_MIXO_BRIDGE := [32]i8{7, R, 10, R, 12, R, 10, 7, R, 8, R, R, 7, R, 5, R, 5, R, R, 9, R, R, 12, R, 10, R, R, R, 7, R, R, R}

// A tune's id (the synth's bed.tune): a Zone's own tune, or past the zones,
// a title theme. 0 (.Any): none.
tune_song :: proc(id: int) -> ^Song {
	if id >= len(Zone) do return &TITLE_SONGS[clamp(id - len(Zone), 0, len(TITLE_SONGS) - 1)]
	return &TUNES[Zone(clamp(id, 0, len(Zone) - 1))]
}

// The title's pick (s.run.title_song): 0 .. the themes, then Dew.
TITLE_PICKS :: len(TITLE_SONGS) + 1

title_tune :: proc(pick: int) -> int {
	return pick >= len(TITLE_SONGS) ? int(Zone.Meadow) : len(Zone) + pick
}

title_tune_name :: proc(pick: int) -> cstring {
	return pick >= len(TITLE_SONGS) ? "DEW (OLD)" : TITLE_NAMES[pick]
}

// The calypso kit, a sixteenth each: 1 high bongo, 2 low bongo, 3 conga.
CALYPSO := [32]u8 {
	3, 0, 0, 1, 0, 0, 2, 0, 3, 0, 1, 0, 2, 0, 1, 1,
	3, 0, 0, 1, 0, 0, 2, 0, 3, 0, 1, 0, 2, 2, 1, 0,
}

Music :: struct {
	playing:    int, // a tune id (tune_song; 0: none)
	clock:      f32, // s into the tune
	step:       int,
	lead_f, lead_ph, lead_env, lead_y, lead_g: f32,
	bass_f, bass_ph, bass_env, bass_g: f32, // (_g: the env smoothed, so a note's start doesn't click)
	hat_env, hat_y: f32,
	harm_f, harm_ph, harm_env, harm_g: f32,
	echo_f, echo_ph, echo_env, echo_g, echo_y: f32,
	boom_ph, boom_env, boom_g: f32,
	kick_ph, kick_env, kick_g: f32,
	ending:     bool, // the ending's played (end_chord): nothing more
	loop:       int, // loops played of the current form part...
	part:       int, // ...which is this one (an index into the song's form)
	drum_f, drum_ph, drum_env, drum_g, shake_env, shake_y: f32,
	// The hurry-up: the tempo doesn't jump. A change waits for the next bar
	// line, then eases there over HURRY_RAMP bars.
	lifted:     bool, // the echo's on (lift_echo)
	echo_dim:   f32,  // the echo's level in the bridge (Song.e_echo; 1 elsewhere)
	stopped:    bool,
	ring_lvl:   f32,  // the ring voice's level (0: full)
	clap_env, clap_y, clap_z, clap_t: f32,
	hc_y, hc_z: [2]f32, // the hand clap's two clappers (clap_hand)
	bright:     bool, // the lead's thin and open (Song.bp_bright, in B') // in the stop before the hook (Song.stop)
	step_count: int, // sixteenths played (0: the very start: nothing to resolve)
	echo_lvl:   f32, // the echo voice's level now (0: 1)
	landing:    bool, // the echo voice is ringing the landing (lift_land)
	echo_damp:  bool, // ...damped now (resolve_cut)
	rang:       bool, // the lift's ring has played (lift_ring), this pass
	ring_f, ring_ph, ring_env, ring_g: f32,
	tempo:      f32, // now (0: 1)
	ramping:    bool, // under way (from a bar line)...
	ramp_rate:  f32,  // ...this much a second of tune time
	sub:        int,  // the 32nd now (the counter's roll)
	comp_f:     [3]f32,
	comp_ph:    [3]f32,
	comp_env, comp_g, comp_y: f32,
	ctr_f, ctr_ph, ctr_env, ctr_g: f32,
	ctr_roll:   int, // 32nds of roll left on the counter's note
	ctr_out:    f32,
	clank_env, clank_lvl, clank_y: f32,
	clank_ph:   [3]f32,
	pist_env, pist_y, pist_z: f32,
	pad_f:      [2][3]f32, // two banks: one swelling in, one fading out
	pad_ph:     [2][6]f32,
	pad_g:      [2]f32,
	pad_on:     int, // the bank now playing
	rip_f, rip_ph, rip_env, rip_g: f32,
	lead_age, vib_ph: f32,
	drip_f, drip_ph, drip_env, drip_g, drip_bend: f32,
	after_e:    bool, // in a B after the bridge
	sing_f, sing_ph, sing_env, sing_g, sing_age, sing_vph: f32,
	bell_f, bell_ph, bell_env, bell_g: f32,
	tick_f, tick_ph, tick_env: f32,
	sing2_f, sing2_ph, sing2_env, sing2_g, sing2_age: f32,
	sag:        f32, // the lead's pitch now, winding down (0: 1)
	pass:       int, // times round the whole form
	stop_loop:  bool, // this loop ends in a stop
	was_stopped: bool,
	drone_ph:   [3]f32,
	drone_g:    f32,
	drone_on:   bool,
	drone_f:    f32,
	comb:       [4][1500]f32, // the reverb: four combs...
	comb_i:     [4]int,
	comb_lp:    [4]f32,
	ap:         [2][620]f32, // ...two allpasses
	ap_i:       [2]int,
	frog_f, frog_ph, frog_env, frog_t, frog_y, frog_g: f32,
	bub_n:      int, // bubbles left in the cluster...
	bub_wait:   f32, // ...the next in this long (s)
	bub_f, bub_ph, bub_env, bub_rise, bub_g: f32,
	cic_g, cic_ph, cic_y, cic_z: f32,
	cic_on:     bool,
	cic_env:    f32, // a buzz (the swamp's cicadas)
	bub_base:   f32, // Hz: the cluster's pitch (0: at random)
	swamp_ph:   f32, // the swamp bed's slow cicada swell
	boing_t, boing_f, boing_ph, boing_env: f32,
	stab_f:     [4]f32,
	stab_ph:    [4][2]f32,
	blast_ph:   [5][3]f32, // the blast's section: three saws a note, and the bottom an octave down
	stab_env, stab_g, stab_t, stab_y, stab_z: f32,
	stab_kind:  u8,
	ride_env, ride_y, chick_env, chick_y: f32,
	ride_ph:    [3]f32,
	bng_f, bng_ph, bng_env, bng_g: f32,
	bng_slap:   bool,
	harm_y:     f32,
	crash_env, crash_y: f32,
	bass_y, bass_lvl: f32,
	pad_mute:   bool,
	snare_env, snare_y, snare_z, snare_ph, snare_lvl: f32,
	roll_wait:  f32,  // s to the roll's second hit (0: none)...
	roll_lvl:   f32,  // ...this loud
	stab_rel:   bool, // the brass line's note let go (a cut)
	lead_sv:    [3][2]f32, // the lead's formant filters (low, band)
	lead_pw, lead_mph: f32, // the sax's pulse width wobble; the FM reed's modulator
	lead_pp, lead_pp2: [4]f32, // the mallets' partials (2: the doubling glockenspiel)
	mar_f, mar_age, mar_env: f32, // the marimba doubling the bass
	mar_pp:     [4]f32,
	sec_pp:     [4][3][4]f32,
	glk_f, glk_age, glk_env: f32, // a chart's glockenspiel line
	glk_pp:     [4]f32,
	mroll_f, mroll_wait, mroll_lvl: f32, // a chart's marimba roll
	mroll_on:   bool,
	sec_send:   f32, // the section's sample now, into its effect
	sfx_comb:   [4][1500]f32, // its reverb...
	sfx_ci:     [4]int,
	sfx_lp:     [4]f32,
	sfx_ap:     [2][620]f32,
	sfx_ai:     [2]int,
	sfx_echo:   [24000]f32, // ...or its echo (a beat long, up to 0.5 s)
	sfx_ei:     int,
	sfx_ey:     f32, // the mallet section: a note's vibes, glockenspiel and marimba partials
}

HURRY_RAMP :: 1 // bars (16 steps)
// Hz: how quickly a note's level reaches a new hit (a one-pole on its
// envelope, ~1.3 ms). Every voice has one: a level jumping straight to a
// new hit, or a drum restarting mid-wave, clicked (Mark's crackle: the
// title's kick on every beat, the Storm's square bass on every eighth).
NOTE_EDGE :: 120
END_RING :: 0.9 // s: the ending chord's notes fade this slowly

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
	want := int(sy.bed.tune)
	if want != m.playing && sy.now.music < 0.01 {
		// Faded out: on to the new tune, from its start.
		m^ = {playing = want, step = -1}
	}
	if m.playing == 0 do return 0
	tune := tune_song(m.playing)
	step_len := 60 / tune.bpm / 4
	want_t := sy.bed.tempo > 0 ? sy.bed.tempo : 1
	if m.tempo <= 0 do m.tempo = 1
	if m.ramping {
		// In tune time, so the change spans the ramp's bars however fast.
		d := m.ramp_rate * dt * m.tempo
		m.tempo = want_t > m.tempo ? min(m.tempo + d, want_t) : max(m.tempo - d, want_t)
		if m.tempo == want_t do m.ramping = false
	}
	wind: f32 = 1
	m.sag = 1
	if fp := tune.form[m.part]; fp.loops > 0 && fp.part in tune.wind_down && m.loop == int(fp.loops) - 1 && !m.ending && (tune.wind_every <= 1 || m.pass % int(tune.wind_every) == int(tune.wind_every) - 1) {
		// Winding down: slower and flatter through the loop.
		w := m.clock / (32 * step_len)
		wind = 1 - 0.4 * w * w
		m.sag = math.pow(2, -1.2 * w * w / 12)
	}
	m.clock += dt * m.tempo * wind
	// Round the 2-bar loop, so the clock stays small: an f32 clock left
	// counting up (the title, left playing) lost the sample's dt to rounding,
	// so the tune drifted slow or fast and, after ~40 min, stopped (Mark).
	if loop_len := 32 * step_len; m.clock >= loop_len do m.clock -= loop_len
	pos := m.clock / step_len
	if tune.swing > 0 {
		// Swung: the second step of each pair comes late.
		pr := math.floor(pos / 2)
		f := pos / 2 - pr
		pos = 2 * pr + (f < tune.swing ? f / tune.swing : 1 + (f - tune.swing) / (1 - tune.swing))
	}
	if s := int(pos) % 32; s != m.step {
		if sy.bed.music_end && !m.ending && tune.end_chord != {} {
			// Tapped to play: the ending, on this sixteenth. A chord that
			// rings out over his way out (end_chord), with far thunder;
			// nothing after it.
			m.ending = true
			c := tune.end_chord
			m.lead_f, m.lead_env = semi(tune.root, c[0]), 1
			m.harm_f, m.harm_env = semi(tune.root, c[1]), 1
			m.echo_f, m.echo_env = semi(tune.root, c[2]), 1
			m.bass_f, m.bass_env = semi(tune.root, c[3]), 1
			m.boom_env = 1
		}
		if m.ending {
			m.step = s
		} else {
			if s % 16 == 0 && m.tempo != want_t && !m.ramping {
				// A bar line: off it goes.
				m.ramping, m.ramp_rate = true, abs(want_t - m.tempo) / (16 * HURRY_RAMP * step_len)
			}
			if s < m.step {
				// Round the loop: on through the form.
				m.loop += 1
				if tune.form[m.part].loops > 0 && m.loop >= int(tune.form[m.part].loops) {
					m.loop = 0
					m.part += 1
					if m.part >= len(tune.form) || tune.form[m.part].loops == 0 {
						m.part = int(tune.form_restart)
						m.pass += 1
					}
				}
			}
			m.step = s
			defer m.step_count += 1
			if tune.chart_id > 0 do chart_step(sy, tune, s, step_len)
			else {
			part := tune.form[m.part].loops > 0 ? tune.form[m.part].part : .A
			b := part == .B || part == .Bp || part == .Bpp || part == .E
			lift := (part == .B && m.loop >= int(tune.b_lift)) || part == .Bp || part == .Bpp || part == .E
			ep := part == .E
			e2 := ep && m.loop >= 1 && tune.e_melody2 != {} // (the bridge's second half)
			m.echo_dim = ep && tune.e_echo > 0 ? tune.e_echo : 1
			cc := part == .C || part == .Cp || part == .Cpp
			closing := false
			m.bright = tune.bp_bright && part == .Bp
			{
				// The stop: the form's last beat, before it comes round to the hook.
				fp := tune.form[m.part]
				last := fp.loops == 0 || (m.loop == int(fp.loops) - 1 && (m.part + 1 >= len(tune.form) || tune.form[m.part + 1].loops == 0))
				m.stop_loop = tune.stop && last || part in tune.stop_in && m.loop == int(fp.loops) - 1
				m.stopped = m.stop_loop && s >= 28
				closing = tune.close_melody != {} && (tune.close_in != {} ? part in tune.close_in : (part == .A || part == .B || part == .Bp)) && fp.loops >= 2 && m.loop == int(fp.loops) - 1
			}
			after_e := false
			if part == .B do for f, i in tune.form do if (f.part == .E || (tune.bp_bridge && f.part == .Bp)) && f.loops > 0 && i < m.part do after_e = true
			m.after_e = after_e
			if tune.b2_bright && after_e do m.bright = true
			glim := after_e || (part == .B && tune.b2_all && (!tune.b2_all_answers || m.loop % 2 == 1)) // (the glimmer: the b2_ pad, harmony, tune and ripple)
			turned := false
			m.lifted = false
			if part == .D {
				b = true
				ps := m.loop * 32 + s
				turned = ps >= int(tune.turn_from) && (tune.turn_to == 0 || ps < int(tune.turn_to))
				m.lifted = tune.turn_to > 0 && ps >= int(tune.turn_to)
				if turned do m.rang = false
			} else if part == .B {
				for f, i in tune.form do if f.part == .D && f.loops > 0 && i < m.part do m.lifted = true
			}
			m.lifted &&= tune.lift_echo != 0
			land := false
			if tune.lift_land > 0 && !tune.land_early && tune.lift_echo != 0 && s == 0 && m.loop == 0 && m.part > 0 && part != .B && part != .D && tune.form[m.part - 1].part == .B {
				for f, i in tune.form do if f.part == .D && f.loops > 0 && i < m.part - 1 do land = true
			}
			tn :: proc(tune: ^Song, n: i8, on: bool) -> i8 {
				if !on || n == R do return n
				return n + tune.turn[((int(n) % 12) + 12) % 12]
			}
			shift: i8 = b && !ep ? tune.b_shift : 0 // (the bridge is written in the root's key)
			if part == .Bp do shift += tune.bp_shift
			if part == .Bpp || part == .Cp || part == .Cpp do shift = tune.b_shift + tune.bpp_shift
			if part == .Cpp && s >= 24 do shift -= s >= 28 ? tune.bpp_shift : tune.bpp_shift / 2 // (the slide home)
			if m.stopped {
			} else if part == .C && tune.c_arp != {} {
				if n := tune.c_arp[s]; n != R do m.harm_f, m.harm_env = semi(tune.root, n + shift), 1
			} else if n := closing ? tune.close_harm[s] : e2 ? tune.e_harm2[s] : ep ? tune.e_harm[s] : turned && tune.turn_harm != {} ? tune.turn_harm[s] : glim && tune.b2_harm_q != {} && (tune.alt_melody == {} || m.loop % 2 == 0) ? tune.b2_harm_q[s] : glim && tune.b2_harm != {} ? tune.b2_harm[s] : tune.alt_harm != {} && tune.alt_melody != {} && part not_in tune.alt_off && m.loop % 2 == 1 ? tune.alt_harm[s] : tn(tune, tune.harmony[s], turned); n != R && (b || part == .Cp || part == .Cpp || (part == .C && tune.c_harm > 0)) && !(ep && tune.e_harm_off) {
				m.harm_f, m.harm_env = semi(tune.root, n + shift), 1
			}
			mel := part == .Bp && tune.bp_melody != {} ? &tune.bp_melody : &tune.melody
			if ep do mel = e2 ? &tune.e_melody2 : &tune.e_melody
			if tune.alt_melody != {} && (part == .A || part == .B || part == .Bp || part == .Bpp) && part not_in tune.alt_off && m.loop % 2 == 1 do mel = &tune.alt_melody
			if glim && tune.b2_melody != {} && mel == &tune.melody do mel = &tune.b2_melody
			if closing do mel = &tune.close_melody
			ans := tune.c_answer2 != {} && m.loop >= int(tune.c_answer2_from) ? &tune.c_answer2 : &tune.c_answer
			if tune.c_answer3 != {} && m.loop >= int(tune.c_answer3_from) do ans = &tune.c_answer3
			// (the part before this one, round the form: before A, its last)
			prev := m.part - 1
			if prev < 0 do for f, i in tune.form do if f.loops > 0 do prev = i
			after_c := tune.c_resolve != 0 && s == 0 && m.loop == 0 && m.step_count > 0 && part != .C && tune.form[prev].part == .C
			if tune.resolve_cut > 0 && s == int(tune.resolve_cut) && m.landing && m.loop == 0 do m.echo_damp = true // (the ring stopped, like a hand on a bell)
			if after_c {
				// The answers resolve as the tune starts again: one note, left to ring.
				m.echo_f, m.echo_env, m.landing, m.echo_lvl = semi(tune.root, tune.c_resolve + shift), 1, true, tune.c_answer_lvl
				m.echo_damp = false
			} else			if part == .C && ans^ != {} && m.loop >= int(tune.c_answer_from) && ans[s] != R {
				// The answers: high, quiet, overlapping the tune's phrase ends.
				m.echo_f, m.echo_env, m.landing, m.echo_lvl = semi(tune.root, ans[s] + shift), 1, false, tune.c_answer_lvl
			} else if land {
				// The landing: the tune's downbeat an octave up, as the quiet
				// part starts, left to die away slowly.
				if n := tune.melody[0]; n != R do m.echo_f, m.echo_env, m.landing, m.echo_lvl = semi(tune.root, n + shift + tune.lift_echo), 1, true, 1
			} else if m.lifted {
				if n := mel[(s - int(tune.lift_lag) + 32) % 32]; n != R && (!tune.lift_bells || (s - int(tune.lift_lag)) % 8 == 0) {
					last := tune.land_early && tune.lift_land > 0 && part == .B && m.loop == int(tune.form[m.part].loops) - 1 && s >= 24
					m.echo_f, m.echo_env, m.landing, m.echo_lvl = semi(tune.root, n + shift + tune.lift_echo), 1, last, 1
				}
			} else if b && tune.b_echo != 0 && (part != .B || after_e || m.loop >= int(tune.b_echo_from)) {
				if n := mel[(s - int(tune.b_echo_lag) + 32) % 32]; n != R {
					m.echo_f, m.echo_env = semi(tune.root, n + shift + tune.b_echo), 1
					if tune.b_echo_from > 0 && part == .B do m.echo_lvl, m.landing = (after_e ? 0.85 : 0.6 + 0.25 * f32(m.loop - int(tune.b_echo_from))) * (tune.b_echo_lvl > 0 ? tune.b_echo_lvl : 1), false
				}
			}
			if n := tn(tune, mel[s], turned); n != R && (part not_in tune.lead_off || m.stopped) {
				if part == .D && !turned && !m.rang && tune.lift_ring_s > 0 && tune.turn_to > 0 && m.loop * 32 + s >= int(tune.turn_to) && ((int(n) % 12) + 12) % 12 == int(tune.lift_ring) {
					// The lift's note, let ring on its own voice (the lead
					// moves on over it).
					m.rang = true
					m.ring_f, m.ring_env, m.ring_lvl = semi(tune.root, n + shift), 1, 1
					m.lead_env = 0
				} else {
					m.lead_f, m.lead_env = semi(tune.root, n + shift), 1
					m.lead_age = 0
				}
			}
			if part == .A && tune.fill != {} && tune.fill[s] != R && !m.stopped && !(tune.fill_later && m.pass == 0) {
				// The fill: an answer in the hook's gaps.
				m.ring_f, m.ring_env, m.ring_lvl = semi(tune.root, tune.fill[s] + shift), 1, tune.fill_lvl
			}
			if tune.clap && (tune.clap_in == {} || part in tune.clap_in) && s % 8 == 4 && !m.stopped do m.clap_env, m.clap_t = 1, 0
			xp := part == .Blast && tune.x_stab != {}
			if st := xp ? &tune.x_stab : ep && tune.e_stab != {} ? &tune.e_stab : &tune.stab; st[s] != 0 && (m.stopped || xp || (!cc && part not_in tune.stab_off)) {
				// The brass: a stab (the section hits the chord).
				ch := xp ? tune.x_stab_chord[s / 8] : ep ? (e2 && tune.e_stab_chord2 != {} ? tune.e_stab_chord2 : tune.e_stab_chord)[s / 8] : tune.stab_chord[s / 8]
				if st[s] == 4 do m.crash_env, m.boom_env = 1, 1
				for n, i in ch do m.stab_f[i] = n == R ? 0 : semi(tune.root, n + shift)
				m.stab_env, m.stab_t, m.stab_kind = 1, 0, st[s]
				if tune.stab_snare do m.clap_env, m.clap_t = 1, 0
			}
			m.pad_mute = part in tune.pad_off
			m.bass_lvl = part in tune.bass_up ? 1.35 : part in tune.bass_down ? 0.88 : 1
			if tune.ride && !m.stopped && part not_in tune.ride_off {
				// Ding, ding-a ding: the ride on the beats and the swung skip
				// notes, the hat's foot on 2 and 4.
				RIDE := [8]f32{0.75, 0, 1, 0.5, 0.75, 0, 1, 0.5}
				if r := RIDE[s % 8]; r > 0 do m.ride_env = r
				if s % 4 == 2 do m.chick_env = 1
			}
			if tune.bongo[s] != 0 && !m.stopped && part not_in tune.bongo_off {
				BONGO := [6]f32{0, 640, 430, 215, 330, 300} // (high and low bongo; low and high conga; a slap)
				m.bng_f, m.bng_env = BONGO[min(tune.bongo[s], 5)], part in tune.bongo_loud ? 1 : 0.55
				m.bng_slap = tune.bongo[s] == 5
				if m.bng_g < 0.05 do m.bng_ph = 0
			}
			if tune.comp != {} && lift {
				if s % 4 == 2 || s % 8 == 7 {
					for n, i in (ep ? tune.e_comp : tune.comp)[s / 8] do m.comp_f[i] = semi(tune.root, n + shift)
					m.comp_env = s % 4 == 2 ? 1 : 0.5
				}
			}
			if tune.counter != {} && lift && !ep && tune.counter[s] != R {
				m.ctr_f, m.ctr_env = semi(tune.root, tune.counter[s] + shift), 1
				d := 1
				for d < 32 && tune.counter[(s + d) % 32] == R do d += 1
				m.ctr_roll = 2 * d - 1
				m.sub = int(m.clock / (step_len / 2)) % 64
			} else if !lift do m.ctr_roll = 0
			if ch := closing && tune.close_pad != {} ? tune.close_pad[s / 4] : glim && tune.b2_pad[s / 4] != {} ? tune.b2_pad[s / 4] : e2 && tune.e_pad2 != {} ? tune.e_pad2[s / 4] : ep && tune.e_pad != {} ? tune.e_pad[s / 4] : tune.pad[s / 4]; tune.pad != {} && s % 4 == 0 && ch != {} && !m.pad_mute {
				// The pad: a new chord swells in on its own bank.
				f: [3]f32
				for n, i in ch do f[i] = n == R ? 0 : semi(tune.root, n + shift)
				if f != m.pad_f[m.pad_on] {
					m.pad_on = 1 - m.pad_on
					m.pad_f[m.pad_on] = f
				}
			}
			if rp := ep && tune.e_ripple != {} ? &tune.e_ripple : glim && tune.b2_ripple != {} ? &tune.b2_ripple : part in tune.ripple_in ? &tune.ripple : nil; rp != nil && rp[s] != R && !m.stopped {
				m.rip_f, m.rip_env = semi(tune.root, rp[s] + shift), 1
				if m.rip_g < 0.05 do m.rip_ph = 0
			}
			if part in tune.drip_in && tune.drip[s] != R && !m.stopped {
				m.drip_f, m.drip_env, m.drip_bend = semi(tune.root, tune.drip[s] + shift), 1, 1
				if m.drip_g < 0.05 do m.drip_ph = 0
			}
			if part in tune.frog_in && tune.frog[s] != R && !m.stopped do m.frog_f, m.frog_env, m.frog_t = semi(tune.root, tune.frog[s]), 1, 0
			if part in tune.bubble_in && tune.bubble[s] > 0 && !m.stopped do m.bub_n, m.bub_wait = int(tune.bubble[s]), 0
			m.cic_on = part in tune.cicada_in
			if tune.swamp && !m.stopped {
				n := m.step_count
				hit :: proc(c: Cycle, n: int) -> i8 {return c.len > 0 ? c.hits[n % int(c.len)] : R}
				if h := hit(tune.frog_cyc, n); h != R do m.frog_f, m.frog_env, m.frog_t = semi(tune.root, h), 1, 0
				if h := hit(tune.bub_cyc, n); h != R do m.bub_n, m.bub_wait, m.bub_base = 2, 0, semi(tune.root, h)
				if h := hit(tune.cic_cyc, n); h != R do m.cic_env = h == 1 ? 1 : 0.5
				if h := hit(tune.bird_cyc, n); h != R {
					m.drip_f, m.drip_env, m.drip_bend = semi(tune.root, h), 1, 1
					if m.drip_g < 0.05 do m.drip_ph = 0
				}
			}
			if tune.swamp_bed && !m.stopped {
				// At random: now a frog, now bubbles, now a bird.
				BIRDS := [5]i8{19, 22, 24, 27, 31}
				FROGS := [3]i8{-24, -29, -26}
				if abs(noise(sy)) < 0.035 do m.frog_f, m.frog_env, m.frog_t = semi(tune.root, FROGS[int(abs(noise(sy)) * 2.99)]), 1, 0
				if abs(noise(sy)) < 0.05 do m.bub_n, m.bub_wait, m.bub_base = 2 + int(abs(noise(sy)) * 3), 0, 0
				if abs(noise(sy)) < 0.04 {
					m.drip_f, m.drip_env, m.drip_bend = semi(tune.root, BIRDS[int(abs(noise(sy)) * 4.99)]), 1, 1
					if m.drip_g < 0.05 do m.drip_ph = 0
				}
			}
			half := cc && tune.c_half
			wk: [4]i8
			if fp := tune.form[m.part]; s >= 28 && fp.loops > 0 && m.loop == int(fp.loops) - 1 {
				ni := m.part + 1
				if ni >= len(tune.form) || tune.form[ni].loops == 0 do ni = 0
				wk = tune.walk[tune.form[ni].part]
			}
			if wk != {} {
				// The bass walks into the next part (in the stop too).
				if n := wk[s - 28]; n != R do m.bass_f, m.bass_env = semi(tune.root, n + shift), 1
			} else if part == .Blast && tune.x_bass != {} {
				if n := tune.x_bass[s]; n != R do m.bass_f, m.bass_env = semi(tune.root, n), 1
			} else if half && s % 8 == 0 {
				// Half time: the bass on the half bar only (in the minor: the
				// bass line's passing G# held there sounded major, Mark).
				n := part == .Cpp && tune.c_bass2 != {} ? tune.c_bass2[s / 8] : tune.c_bass != {} ? tune.c_bass[s / 8] : tune.bass_line[s]
				if n != R do m.bass_f, m.bass_env = semi(tune.root, n + shift), 1
			} else if n := closing ? tune.close_bass[s] : e2 ? tune.e_bass2[s] : ep ? tune.e_bass[s] : (part == .B || part == .Bp || part == .Bpp) && tune.b_bass != {} ? tune.b_bass[s] : turned && tune.turn_bass != {} ? tune.turn_bass[s] : tn(tune, tune.bass_line[s], turned); n != R && !half && !m.stopped {
				m.bass_f, m.bass_env = semi(tune.root, n + shift), 1
			}
			if cc && tune.c_boom && s % 16 == 0 do m.boom_env = 1
			if (tune.kick || (tune.b_kick && lift)) && (tune.kick_part[part] != 0 ? tune.kick_part[part] & (1 << u16(s % 16)) != 0 : tune.kick_pat != 0 && (tune.kick_pat_in == {} || part in tune.kick_pat_in) ? tune.kick_pat & (1 << u16(s % 16)) != 0 : s % 4 == 0) && part not_in tune.kick_off && !(cc && tune.c_half) && !m.stopped {
				m.kick_env = 1
				if m.kick_g < 0.05 do m.kick_ph = 0 // (from the sine's zero)
			}
			if !cc && !m.stopped && part not_in tune.clank_off {
				if tune.clank & (1 << u16(s % 16)) != 0 do m.clank_env, m.clank_lvl = 1, 1
				else if tune.clank_ghost & (1 << u16(s % 16)) != 0 do m.clank_env, m.clank_lvl = 1, 0.4
			}
			if !cc && !m.stopped && part not_in tune.clank_off && tune.piston & (1 << u16(s % 16)) != 0 do m.pist_env = 1
			if tune.hat && s % 2 == 0 && !m.stopped do m.hat_env = s % 4 == 2 ? 1 : 0.5
			if tune.tick && s % (part in tune.tick_fast ? 4 : 8) == 0 && !m.stopped && !(tune.tick_freeze && m.stop_loop && s >= 24) {
				m.tick_f, m.tick_env, m.tick_ph = s % 16 == 0 ? 2300 : s % 8 == 0 ? 1650 : 1950, s % 8 == 0 ? 1 : 0.6, 0
				if tune.tick_freeze && m.was_stopped && s == 0 do m.tick_env = 1.8 // (time starts again)
			}
			if tune.boing != 0 && m.stopped && !m.was_stopped do m.boing_f, m.boing_t, m.boing_env, m.boing_ph = semi(tune.root, tune.boing + shift), 0, 1, 0
			m.was_stopped = m.stopped
			m.drone_on = part in tune.drone_in
			m.drone_f = semi(tune.root, tune.drone + shift)
			if part in tune.sing_in && !m.stopped {
				sg := tune.sing_alt != {} && m.loop % 2 == 1 ? &tune.sing_alt : &tune.sing
				if n := sg[s]; n != R do m.sing_f, m.sing_env, m.sing_age = semi(tune.root, n + shift), 1, 0
			}
			if part in tune.sing2_in && !m.stopped {
				sg := tune.sing2_alt != {} && m.loop % 2 == 1 ? &tune.sing2_alt : &tune.sing2
				if n := sg[s]; n != R do m.sing2_f, m.sing2_env, m.sing2_age = semi(tune.root, n + shift), 1, 0
			}
			if bl := closing && tune.close_bell != {} ? &tune.close_bell : e2 && tune.e_bell2 != {} ? &tune.e_bell2 : ep && tune.e_bell != {} ? &tune.e_bell : &tune.bell; tune.bell != {} && bl[s] != R && !m.stopped {
				m.bell_f, m.bell_env = semi(tune.root, bl[s] + shift), 1
				if m.bell_g < 0.05 do m.bell_ph = 0
			}
			if tune.calypso {
				switch CALYPSO[s] {
				case 1: m.drum_f, m.drum_env = 520, 1
				case 2: m.drum_f, m.drum_env = 340, 1
				case 3: m.drum_f, m.drum_env = 190, 1
				}
				if CALYPSO[s] != 0 && m.drum_g < 0.05 do m.drum_ph = 0 // (from the sine's zero)
				m.shake_env = s % 4 == 2 ? 1 : 0.45
			}
			} // (not a chart)
		}
	}
	if tune.counter != {} && !m.ending {
		if sub := int(m.clock / (step_len / 2)) % 64; sub != m.sub {
			m.sub = sub
			if m.ctr_roll > 0 {
				// The tenor pan rolls its long notes the whole way.
				m.ctr_roll -= 1
				m.ctr_env = max(m.ctr_env, 0.7)
			}
		}
	}
	if m.ctr_env > 0.001 {
		m.ctr_ph += m.ctr_f * dt
		m.ctr_ph -= math.floor(m.ctr_ph)
		m.ctr_g += (m.ctr_env - m.ctr_g) * lp_k(NOTE_EDGE)
		e := m.ctr_env
		x := math.sin(math.TAU * m.ctr_ph) + 0.4 * math.sin(math.TAU * m.ctr_ph * 2) * e * e
		m.ctr_out = x * m.ctr_g * 0.12
		m.ctr_env *= 1 - 25 * dt
	} else do m.ctr_out = 0
	out: f32 = m.ctr_out
	if m.comp_env > 0.001 {
		// The cuatro: three plucked triangles, dulled, quick.
		x: f32
		for i in 0 ..< 3 {
			m.comp_ph[i] += m.comp_f[i] * dt
			m.comp_ph[i] -= math.floor(m.comp_ph[i])
			x += 4 * abs(m.comp_ph[i] - 0.5) - 1
		}
		m.comp_y += lp_k(2400) * (x - m.comp_y)
		m.comp_g += (m.comp_env - m.comp_g) * lp_k(NOTE_EDGE)
		out += m.comp_y * m.comp_g * 0.13
		m.comp_env *= 1 - 22 * dt
	}
	if m.lead_env > 0.001 {
		f := m.lead_f * (m.sag > 0 ? m.sag : 1)
		if tune.vib > 0 {
			// The vibrato creeps in as the note holds (a voice, singing).
			m.lead_age += dt
			m.vib_ph += tune.vib_hz * dt
			m.vib_ph -= math.floor(m.vib_ph)
			d := clamp((m.lead_age - tune.vib_delay) / max(tune.vib_ramp, 0.01), 0, 1)
			f *= math.pow(2, tune.vib * d * math.sin(math.TAU * m.vib_ph) / 12)
		}
		if tune.scoop > 0 {
			// The scoop: up into the note from under it.
			if tune.vib <= 0 do m.lead_age += dt
			f *= math.pow(2, -tune.scoop * max(0, 1 - m.lead_age / 0.07) / 12)
		}
		m.lead_ph += f * dt
		m.lead_ph -= math.floor(m.lead_ph)
		x := osc(tune.lead, m.lead_ph, sy)
		if tune.lead_voice != 0 && tune.vib <= 0 && tune.scoop <= 0 do m.lead_age += dt // (the note's age: the voices' envelopes)
		if tune.lead_voice != 0 do x = lead_voice(sy, tune, f, dt)
		if m.bright do x = m.lead_ph < 0.25 ? 1 : -1
		if tune.pan {
			// Steel pan: the 2nd and 3rd partials ring bright, then fade first.
			e := m.lead_env
			x += 0.5 * math.sin(math.TAU * m.lead_ph * 2) * e * e + 0.3 * math.sin(math.TAU * m.lead_ph * 3) * e * e * e
		}
		if tune.lead_lp > 0 {
			m.lead_y += lp_k(m.bright ? 4500 : tune.lead_lp) * (x - m.lead_y)
			x = m.lead_y
		}
		m.lead_g += (m.lead_env - m.lead_g) * lp_k(NOTE_EDGE)
		lvl: f32 = 1
		end_decay: f32 = m.ending ? END_RING : 0
		if !m.ending && tune.form[m.part].loops > 0 && (tune.form[m.part].part == .C || tune.form[m.part].part == .Cp || tune.form[m.part].part == .Cpp) do lvl = tune.c_lead
		if m.stopped do lvl = 1
		out += x * m.lead_g * 0.22 * lvl * (tune.lead_lvl > 0 && !m.stopped ? tune.lead_lvl : 1)
		m.lead_env *= 1 - dt / max(tune.lead_decay, end_decay, 0.01) * 2.5
	}
	if m.harm_env > 0.001 {
		m.harm_ph += m.harm_f * dt
		m.harm_ph -= math.floor(m.harm_ph)
		m.harm_g += (m.harm_env - m.harm_g) * lp_k(NOTE_EDGE)
		x := math.sin(math.TAU * m.harm_ph)
		if tune.harm_lead {
			m.harm_y += lp_k(tune.lead_lp > 0 ? tune.lead_lp : 2000) * (osc(tune.lead, m.harm_ph, sy) * 0.8 - m.harm_y)
			x = m.harm_y
		}
		if tune.pan {
			e := m.harm_env
			x += 0.5 * math.sin(math.TAU * m.harm_ph * 2) * e * e + 0.3 * math.sin(math.TAU * m.harm_ph * 3) * e * e * e
		}
		hl: f32 = 1
		if !m.ending && tune.form[m.part].loops > 0 && tune.form[m.part].part == .C do hl = tune.c_harm
		out += x * m.harm_g * 0.16 * hl
		m.harm_env *= 1 - dt / max(tune.harm_decay > 0 ? tune.harm_decay : tune.lead_decay * 1.4, m.ending ? f32(END_RING) : 0, 0.01) * 2.5
	}
	if m.echo_env > 0.001 {
		// The echo: the lead's own wave, softer and duller.
		m.echo_ph += m.echo_f * dt
		m.echo_ph -= math.floor(m.echo_ph)
		m.echo_y += lp_k(1800) * (osc(tune.lead, m.echo_ph, sy) - m.echo_y)
		m.echo_g += (m.echo_env - m.echo_g) * lp_k(NOTE_EDGE)
		out += m.echo_y * m.echo_g * 0.12 * (m.echo_lvl > 0 ? m.echo_lvl : 1) * (m.echo_dim > 0 ? m.echo_dim : 1)
		if m.echo_damp do m.echo_env *= 1 - 30 * dt
		m.echo_env *= 1 - dt / max(m.landing ? tune.lift_land : tune.lead_decay * ((tune.lift_bells && m.lifted) || (m.echo_lvl > 0 && m.echo_lvl != 1) ? 3 : 1), m.ending ? f32(END_RING) : 0, 0.01) * 2.5
	}
	if m.ring_env > 0.001 {
		// The lift's ringing note: the lead's wave, a touch softer, long.
		m.ring_ph += m.ring_f * dt
		m.ring_ph -= math.floor(m.ring_ph)
		m.ring_g += (m.ring_env - m.ring_g) * lp_k(NOTE_EDGE)
		out += osc(tune.lead, m.ring_ph, sy) * m.ring_g * 0.19 * (m.ring_lvl > 0 ? m.ring_lvl : 1)
		m.ring_env *= 1 - dt / max(tune.lift_ring_s > 0 ? tune.lift_ring_s : tune.lead_decay, 0.01) * 2.5
	}
	top1 := out
	if m.boom_env > 0.001 {
		// Far thunder: a low sine that sinks as it fades.
		m.boom_ph += (45 + 30 * m.boom_env) * dt
		m.boom_ph -= math.floor(m.boom_ph)
		m.boom_g += (m.boom_env - m.boom_g) * lp_k(NOTE_EDGE)
		out += math.sin(math.TAU * m.boom_ph) * m.boom_g * 0.35
		m.boom_env *= 1 - 3.5 * dt
	}
	if m.kick_env > 0.001 {
		// A soft kick: a sine diving from ~190 Hz (so phone speakers still
		// hear its body) to ~55, quick.
		e := m.kick_env
		m.kick_ph += (55 + 135 * e * e) * dt
		m.kick_ph -= math.floor(m.kick_ph)
		m.kick_g += (e - m.kick_g) * lp_k(NOTE_EDGE)
		out += math.sin(math.TAU * m.kick_ph) * m.kick_g * 0.3 * (tune.kick_lvl > 0 ? tune.kick_lvl : 1)
		m.kick_env *= 1 - 16 * dt
	}
	if m.bass_env > 0.001 {
		m.bass_ph += m.bass_f * dt
		m.bass_ph -= math.floor(m.bass_ph)
		m.bass_g += (m.bass_env - m.bass_g) * lp_k(NOTE_EDGE)
		if tune.bass_grit {
			// The motor: a narrow pulse (nasal) that opens toward square as
			// the note fades, driven into a soft clip.
			w := 0.5 - 0.38 * m.bass_env
			x := (m.bass_ph < w ? f32(1) : -1) + 0.5 * (2 * math.mod(m.bass_ph * 2, 1) - 1)
			out += math.tanh(1.8 * x) * m.bass_g * 0.21
		} else if tune.bass_bite > 0 {
			// With bite: a dulled square under the triangle, louder or softer by part.
			m.bass_y += lp_k(700) * ((m.bass_ph < 0.5 ? f32(1) : -1) - m.bass_y)
			out += (osc(tune.bass, m.bass_ph, sy) + tune.bass_bite * m.bass_y) * m.bass_g * 0.25 * (m.bass_lvl > 0 ? m.bass_lvl : 1)
		} else do out += osc(tune.bass, m.bass_ph, sy) * m.bass_g * 0.25
		m.bass_env *= 1 - dt / max(tune.bass_decay, m.ending ? f32(END_RING) : 0, 0.01) * 2.5
	}
	bed := out - top1
	if tune.clap_hand > 0 {
		// Hands clapping: a brighter band of noise (~1.2 to 4 kHz), a few
		// quick ragged snaps (the palms don't meet at once) and almost no
		// tail; a second person a hair late, a little lower and softer.
		if m.clap_env > 0.001 {
			m.clap_t += dt
			x := noise(sy)
			SNAPS :: [4]f32{0, 0.006, 0.013, 0.021}
			for p in 0 ..< int(tune.clap_hand) {
				t := m.clap_t - f32(p) * 0.017
				if t < 0 do continue
				e: f32
				for o, i in SNAPS do if t >= o do e = max(e, (i == 3 ? 1 : 0.55) * math.exp(-(i == 3 ? 90 : 420) * (t - o)))
				y := p == 0 ? x : noise(sy)
				lo: f32 = p == 0 ? 4200 : 3300
				hi: f32 = p == 0 ? 1250 : 950
				m.hc_y[p] += lp_k(lo) * (y - m.hc_y[p])
				m.hc_z[p] += lp_k(hi) * (m.hc_y[p] - m.hc_z[p])
				out += (m.hc_y[p] - m.hc_z[p]) * e * (p == 0 ? 0.42 : 0.3)
			}
			if m.clap_t > 0.12 do m.clap_env = 0
		}
	} else if m.clap_env > 0.001 {
		// A hand clap: a band of noise (~1 to 2.5 kHz), three quick snaps
		// (hands don't meet all at once), then a short tail.
		x := noise(sy)
		m.clap_y += lp_k(2500) * (x - m.clap_y)
		m.clap_z += lp_k(1000) * (m.clap_y - m.clap_z)
		m.clap_t += dt
		e := m.clap_env
		if m.clap_t < 0.03 do e = math.exp(-400 * math.mod(m.clap_t, 0.01))
		else do m.clap_env *= 1 - 18 * dt
		out += (m.clap_y - m.clap_z) * e * 0.3
	}
	if m.hat_env > 0.001 {
		x := noise(sy)
		m.hat_y += lp_k(7000) * (x - m.hat_y)
		out += (x - m.hat_y) * m.hat_env * 0.06
		m.hat_env *= 1 - 60 * dt
	}
	if m.clank_env > 0.001 {
		// A struck pipe: three square partials at clashing (inharmonic)
		// ratios, the highs taken off, a sharp hit then a short ring.
		RATIOS :: [3]f32{1, 1.47, 2.09}
		x: f32
		for r, i in RATIOS {
			m.clank_ph[i] += 415 * r * dt
			m.clank_ph[i] -= math.floor(m.clank_ph[i])
			x += m.clank_ph[i] < 0.5 ? 1 : -1
		}
		m.clank_y += lp_k(3200) * (x - m.clank_y)
		e := m.clank_env
		out += m.clank_y * (e * e * 0.6 + e * 0.4) * 0.09 * m.clank_lvl
		m.clank_env *= 1 - 14 * dt
	}
	if m.pist_env > 0.001 {
		// Steam: a band of noise (~400 Hz to 1.6 kHz), quick in, hissing out.
		x := noise(sy)
		m.pist_y += lp_k(1600) * (x - m.pist_y)
		m.pist_z += lp_k(400) * (m.pist_y - m.pist_z)
		out += (m.pist_y - m.pist_z) * m.pist_env * 0.35
		m.pist_env *= 1 - 22 * dt
	}
	if m.drum_env > 0.001 {
		// A hand drum: a sine that drops a little in pitch as it fades.
		m.drum_ph += m.drum_f * (0.85 + 0.15 * m.drum_env) * dt
		m.drum_ph -= math.floor(m.drum_ph)
		m.drum_g += (m.drum_env - m.drum_g) * lp_k(NOTE_EDGE)
		out += math.sin(math.TAU * m.drum_ph) * m.drum_g * 0.2
		m.drum_env *= 1 - 28 * dt
	}
	if m.shake_env > 0.001 {
		x := noise(sy)
		m.shake_y += lp_k(5000) * (x - m.shake_y)
		out += (x - m.shake_y) * m.shake_env * 0.045
		m.shake_env *= 1 - 45 * dt
	}
	// (the pad, ripple and creatures: added apart, so a song without them plays exactly as before)
	xbed, xtop: f32
	if m.frog_env > 0.001 {
		// A bullfrog: a buzzy low pulse, growling (~28 pulses a second),
		// dulled, sagging a little in pitch: "rrr-um".
		m.frog_t += dt
		m.frog_ph += m.frog_f * (1 - 0.12 * min(m.frog_t / 0.4, 1)) * dt
		m.frog_ph -= math.floor(m.frog_ph)
		x := (m.frog_ph < 0.3 ? f32(1) : -0.4) * (0.55 + 0.45 * math.sin(math.TAU * 28 * m.frog_t))
		m.frog_y += lp_k(700) * (x - m.frog_y)
		want := m.frog_t < 0.04 ? m.frog_t / 0.04 : m.frog_env
		m.frog_g += (want - m.frog_g) * lp_k(NOTE_EDGE)
		xtop += m.frog_y * m.frog_g * 0.16
		if m.frog_t > 0.04 do m.frog_env *= 1 - (m.frog_t > 0.35 ? 9 : 1.2) * dt
	}
	if m.bub_n > 0 {
		m.bub_wait -= dt
		if m.bub_wait <= 0 {
			// The next bubble: a blip a little higher or lower, at random.
			m.bub_n -= 1
			m.bub_wait = 0.045 + 0.04 * abs(noise(sy))
			m.bub_f, m.bub_env, m.bub_rise = m.bub_base > 0 ? m.bub_base * (1 + 0.08 * noise(sy)) : 700 + 500 * abs(noise(sy)), 1, 0
		}
	}
	if m.bub_env > 0.001 {
		// A bubble: a sine sweeping up as it pops.
		m.bub_rise += dt
		m.bub_ph += m.bub_f * (1 + 25 * m.bub_rise) * dt
		m.bub_ph -= math.floor(m.bub_ph)
		m.bub_g += (m.bub_env - m.bub_g) * lp_k(NOTE_EDGE * 2)
		xtop += math.sin(math.TAU * m.bub_ph) * m.bub_g * 0.08
		m.bub_env *= 1 - 45 * dt
	}
	{
		// Cicadas: a band of high noise, buzzing (pulsed ~95 times a second),
		// swelling over each loop.
		want: f32 = m.cic_on && !m.ending ? 0.5 - 0.5 * math.cos(math.TAU * m.clock / (32 * step_len)) : 0
		if tune.swamp_bed {
			// The bed's chorus: swells and ebbs over ~9 s, never quite gone.
			m.swamp_ph += dt / 9
			m.swamp_ph -= math.floor(m.swamp_ph)
			want = 0.25 + 0.3 * (0.5 - 0.5 * math.cos(math.TAU * m.swamp_ph))
		}
		m.cic_env *= 1 - 9 * dt
		want = max(want, m.cic_env)
		m.cic_g += (want - m.cic_g) * lp_k(m.cic_env > 0.01 ? 60 : 1.5)
		if m.cic_g > 0.001 {
			x := noise(sy)
			m.cic_y += lp_k(7500) * (x - m.cic_y)
			m.cic_z += lp_k(3800) * (m.cic_y - m.cic_z)
			m.cic_ph += 95 * dt
			m.cic_ph -= math.floor(m.cic_ph)
			xtop += (m.cic_y - m.cic_z) * m.cic_g * (m.cic_ph < 0.35 ? 1 : 0.15) * 0.22
		}
	}
	if m.drip_env > 0.001 {
		// A drip: a sine that falls quickly to its note, plinked.
		m.drip_bend *= 1 - 40 * dt
		m.drip_ph += m.drip_f * (1 + 0.6 * m.drip_bend) * dt
		m.drip_ph -= math.floor(m.drip_ph)
		m.drip_g += (m.drip_env - m.drip_g) * lp_k(NOTE_EDGE)
		xtop += math.sin(math.TAU * m.drip_ph) * m.drip_g * 0.06 * (tune.drip_lvl > 0 ? tune.drip_lvl : 1)
		m.drip_env *= 1 - 10 * dt
	}
	if tune.pad != {} || tune.chart_id > 0 {
		// The pad: each bank's gain eases (in ~0.35 s, out ~0.6 s), two
		// sines a note, a few cents apart (a slow shimmer).
		for b in 0 ..< 2 {
			want: f32 = b == m.pad_on && !m.ending && !m.stopped && !m.pad_mute ? 1 : 0
			m.pad_g[b] += (want - m.pad_g[b]) * lp_k(want > m.pad_g[b] ? 0.45 : 0.27)
			if m.pad_g[b] < 0.0005 do continue
			x: f32
			for f, i in m.pad_f[b] {
				if f == 0 do continue
				for d in 0 ..< 2 {
					k := 2 * i + d
					m.pad_ph[b][k] += f * (d == 0 ? 0.9985 : 1.0015) * dt
					m.pad_ph[b][k] -= math.floor(m.pad_ph[b][k])
					x += math.sin(math.TAU * m.pad_ph[b][k])
				}
			}
			tide: f32 = 1
			if tune.tide > 0 do tide = 1 - tune.tide * 0.5 * (1 + math.cos(math.TAU * m.clock / (32 * step_len)))
			xbed += x * m.pad_g[b] * 0.028 * (tune.pad_lvl > 0 ? tune.pad_lvl : 1) * tide
		}
	}
	if m.rip_env > 0.001 {
		// The ripple: a sine with a soft octave, plucked, quick to fade.
		m.rip_ph += m.rip_f * dt
		m.rip_ph -= math.floor(m.rip_ph)
		m.rip_g += (m.rip_env - m.rip_g) * lp_k(NOTE_EDGE)
		e := m.rip_env
		x := math.sin(math.TAU * m.rip_ph) + 0.25 * math.sin(math.TAU * m.rip_ph * 2) * e
		xtop += x * m.rip_g * 0.05 * (tune.ripple_lvl > 0 ? tune.ripple_lvl : 1)
		m.rip_env *= 1 - 7 * dt
	}
	if m.sing_env > 0.001 {
		// The singing tune: a sine with a little edge (its 2nd and 3rd),
		// the vibrato creeping in as it holds.
		m.sing_age += dt
		m.sing_vph += tune.vib_hz * dt
		m.sing_vph -= math.floor(m.sing_vph)
		d := clamp((m.sing_age - tune.vib_delay) / max(tune.vib_ramp, 0.01), 0, 1)
		m.sing_ph += m.sing_f * math.pow(2, tune.sing_vib * d * math.sin(math.TAU * m.sing_vph) / 12) * dt
		m.sing_ph -= math.floor(m.sing_ph)
		m.sing_g += (m.sing_env - m.sing_g) * lp_k(NOTE_EDGE / 3)
		x := math.sin(math.TAU * m.sing_ph) + 0.22 * math.sin(math.TAU * m.sing_ph * 2) + 0.08 * math.sin(math.TAU * m.sing_ph * 3)
		xtop += x * m.sing_g * 0.17
		m.sing_env *= 1 - dt / max(tune.sing_decay, 0.01) * 2.5
	}
	if tune.drone_in != {} {
		// The drone: three slightly detuned sines, swelling in and out with its parts.
		m.drone_g += ((m.drone_on && !m.ending ? f32(1) : 0) - m.drone_g) * lp_k(0.6)
		if m.drone_g > 0.0005 {
			x: f32
			for d, i in ([3]f32{0.997, 1, 1.004}) {
				m.drone_ph[i] += m.drone_f * d * f32(i == 1 ? 2 : 1) * dt
				m.drone_ph[i] -= math.floor(m.drone_ph[i])
				x += math.sin(math.TAU * m.drone_ph[i]) * (i == 1 ? 0.35 : 1)
			}
			xbed += x * m.drone_g * 0.07
		}
	}
	if m.bell_env > 0.001 {
		// A bell: a sine struck, its overtones (an octave, a twelfth) fading first.
		m.bell_ph += m.bell_f * dt
		m.bell_ph -= math.floor(m.bell_ph)
		m.bell_g += (m.bell_env - m.bell_g) * lp_k(NOTE_EDGE)
		e := m.bell_env
		x := math.sin(math.TAU * m.bell_ph) + 0.35 * math.sin(math.TAU * m.bell_ph * 2) * e + 0.18 * math.sin(math.TAU * m.bell_ph * 3) * e * e
		xbed += x * m.bell_g * 0.08
		m.bell_env *= 1 - 1.6 * dt
	}
	if m.tick_env > 0.001 {
		// The clock: a quick wooden click.
		m.tick_ph += m.tick_f * dt
		m.tick_ph -= math.floor(m.tick_ph)
		xbed += (math.sin(math.TAU * m.tick_ph) * 0.8 + noise(sy) * 0.2 * m.tick_env) * m.tick_env * 0.07 * (tune.tick_lvl > 0 ? tune.tick_lvl : 1)
		m.tick_env *= 1 - 70 * dt
	}
	if m.boing_env > 0.001 {
		// A goo spring: a sine that scoops up from a fourth under and
		// wobbles fast, the wobble dying away (boing-g-g).
		m.boing_t += dt
		t := m.boing_t
		n := -5 * math.exp(-30 * t) + 2.2 * math.sin(math.TAU * 17 * t) * math.exp(-9 * t)
		m.boing_ph += m.boing_f * math.pow(2, n / 12) * dt
		m.boing_ph -= math.floor(m.boing_ph)
		x := math.sin(math.TAU * m.boing_ph) + 0.3 * math.sin(math.TAU * m.boing_ph * 2)
		xtop += x * m.boing_env * min(t / 0.004, 1) * 0.45
		m.boing_env *= 1 - 5 * dt
	}
	if m.sing2_env > 0.001 {
		// The second voice: the same singer's build, a little brighter, its
		// vibrato a touch faster (another person).
		m.sing2_age += dt
		d := clamp((m.sing2_age - tune.vib_delay) / max(tune.vib_ramp, 0.01), 0, 1)
		m.sing2_ph += m.sing2_f * math.pow(2, tune.sing_vib * d * math.sin(math.TAU * m.sing_vph * 1.13) / 12) * dt
		m.sing2_ph -= math.floor(m.sing2_ph)
		m.sing2_g += (m.sing2_env - m.sing2_g) * lp_k(NOTE_EDGE / 3)
		x := math.sin(math.TAU * m.sing2_ph) + 0.35 * math.sin(math.TAU * m.sing2_ph * 2) + 0.12 * math.sin(math.TAU * m.sing2_ph * 3)
		xtop += x * m.sing2_g * 0.13
		m.sing2_env *= 1 - dt / max(tune.sing_decay, 0.01) * 2.5
	}
	if m.stab_env > 0.001 {
		// A brass stab: per note a saw and a narrow pulse, detuned, lipped up
		// into pitch; a filter that blats open on the hit and darkens as it
		// fades; a fall-off slides down after its hold.
		m.stab_t += dt
		t := m.stab_t
		bend := -0.7 * max(0, 1 - t / 0.035)
		if m.stab_kind == 3 && t > 0.16 do bend -= 7 * min((t - 0.16) * (t - 0.16) / 0.12, 1)
		swell: f32 = 1
		if m.stab_kind == 4 {
			// The blast (Mark: less chip): a big section, not a chip stab. It
			// rips up into the chord from a fourth under, hits (forte), drops
			// back (piano) and swells again with a slow, wide vibrato, then
			// falls off a cliff.
			bend = -5 * max(0, 1 - t / 0.09) * max(0, 1 - t / 0.09)
			if t > 0.35 do bend += 0.3 * math.sin(math.TAU * 5.4 * t) * min((t - 0.35) / 0.3, 1)
			if t > 1.15 do bend -= 9 * min((t - 1.15) * (t - 1.15) / 0.15, 1)
			swell = t < 0.1 ? 1 : t < 0.25 ? 1 - 0.45 * (t - 0.1) / 0.15 : min(0.55 + 0.45 * (t - 0.25) / 0.7, 1)
		}
		if tune.section_voice == 1 || tune.section_voice >= 3 do bend = 0 // (keys don't bend)
		k := math.pow(2, bend / 12)
		x: f32
		if tune.section_voice != 0 {
			x = section_voice(sy, tune, k, t, dt)
		} else if m.stab_kind == 4 {
			lo: f32 = 1e9
			for f in m.stab_f do if f > 0 do lo = min(lo, f)
			DET := [3]f32{0.993, 1, 1.0068}
			for i in 0 ..< 5 {
				f := i < 4 ? m.stab_f[i] : lo / 2
				if f == 0 || f >= 1e9 do continue
				for d in 0 ..< 3 {
					m.blast_ph[i][d] += f * k * DET[d] * dt
					m.blast_ph[i][d] -= math.floor(m.blast_ph[i][d])
					x += (2 * m.blast_ph[i][d] - 1) * (i < 4 ? 0.62 : 0.8)
				}
			}
			x = math.tanh(0.5 * x) * 2.2 // (pushed a little: brass edge)
		} else do for f, i in m.stab_f {
			if f == 0 do continue
			for d in 0 ..< 2 {
				m.stab_ph[i][d] += f * k * (d == 0 ? 0.9965 : 1.0035) * dt
				m.stab_ph[i][d] -= math.floor(m.stab_ph[i][d])
				x += d == 0 ? 2 * m.stab_ph[i][d] - 1 : (m.stab_ph[i][d] < 0.3 ? 0.8 : -0.8)
			}
		}
		e := m.stab_env
		cut := 450 + 2600 * e * e + 3200 * math.exp(-28 * t)
		if m.stab_kind == 4 do cut = 500 + 3800 * swell * swell * e // (the tone opens and closes with the swell)
		if tune.section_voice != 0 do cut = 9000
		m.stab_y += lp_k(cut) * (x - m.stab_y)
		m.stab_z += lp_k(cut) * (m.stab_y - m.stab_z)
		m.stab_g += (e * swell * min(t / 0.008, 1) - m.stab_g) * lp_k(NOTE_EDGE)
		y := m.stab_z * m.stab_g * 0.05 * (tune.stab_lvl > 0 ? tune.stab_lvl : 1) * (m.stab_kind == 4 ? 1.35 : 1) * (tune.section_gain > 0 ? tune.section_gain : 1)
		xtop += y
		m.sec_send = y
		hold: f32 = m.stab_kind == 1 ? 0.05 : m.stab_kind == 2 ? 0.32 : m.stab_kind == 4 ? 1.15 : m.stab_kind == 5 ? 0 : 0.16
		rate: f32 = m.stab_kind == 1 ? 24 : m.stab_kind == 2 ? 5 : m.stab_kind == 4 ? 3 : m.stab_kind == 5 ? (m.stab_rel ? 30 : 1.3) : 4
		if t > hold do m.stab_env *= 1 - rate * dt
	}
	if m.glk_env > 0.001 {
		m.glk_age += dt
		xtop += mallet(sy, &m.glk_pp, 0, m.glk_f, m.glk_age, dt) * m.glk_env * 0.5
		m.glk_env *= 1 - 0.8 * dt
	}
	if m.mroll_on && !m.ending {
		// The roll: the marimba re-struck every 65 ms.
		m.mroll_wait -= dt
		if m.mroll_wait <= 0 do m.mar_f, m.mar_age, m.mar_env, m.mroll_wait = m.mroll_f, 0, m.mroll_lvl * 2.2, 0.065 // (Mark: a little more present)
	}
	if m.mar_env > 0.001 {
		m.mar_age += dt
		xbed += mallet(sy, &m.mar_pp, 2, m.mar_f, m.mar_age, dt) * m.mar_env * 0.22
		m.mar_env *= 1 - 2 * dt
	}
	if tune.section_fx != 0 {
		xtop += section_fx(m, tune, m.sec_send, step_len)
		m.sec_send = 0
	}
	if m.roll_wait > 0 {
		m.roll_wait -= dt
		if m.roll_wait <= 0 do m.snare_env, m.snare_lvl, m.roll_wait = 1, m.roll_lvl, 0
	}
	if m.snare_env > 0.001 {
		// A snare: a band of noise (the wires) over a quick low thump (the head).
		x := noise(sy)
		m.snare_y += lp_k(6000) * (x - m.snare_y)
		m.snare_z += lp_k(900) * (m.snare_y - m.snare_z)
		m.snare_ph += 185 * (0.8 + 0.2 * m.snare_env) * dt
		m.snare_ph -= math.floor(m.snare_ph)
		e := m.snare_env
		xtop += ((m.snare_y - m.snare_z) * 0.9 + math.sin(math.TAU * m.snare_ph) * 0.5 * e * e) * e * m.snare_lvl * 0.16
		m.snare_env *= 1 - 22 * dt
	}
	if m.crash_env > 0.001 {
		// A crash: a wash of high noise, a long tail.
		x := noise(sy)
		m.crash_y += lp_k(3000) * (x - m.crash_y)
		xtop += (x - m.crash_y) * m.crash_env * 0.08
		m.crash_env *= 1 - 2.2 * dt
	}
	if m.ride_env > 0.001 {
		// The ride: high noise and three inharmonic square partials (its
		// bell), highs only, a long shimmer.
		RATIOS :: [3]f32{1, 1.38, 1.83}
		x := noise(sy)
		for r, i in RATIOS {
			m.ride_ph[i] += 2900 * r * dt
			m.ride_ph[i] -= math.floor(m.ride_ph[i])
			x += (m.ride_ph[i] < 0.5 ? 0.3 : -0.3)
		}
		m.ride_y += lp_k(4500) * (x - m.ride_y)
		xbed += (x - m.ride_y) * m.ride_env * 0.045
		m.ride_env *= 1 - 9 * dt
	}
	if m.chick_env > 0.001 {
		// The hat's foot: a tight chick.
		x := noise(sy)
		m.chick_y += lp_k(6000) * (x - m.chick_y)
		xbed += (x - m.chick_y) * m.chick_env * 0.05
		m.chick_env *= 1 - 70 * dt
	}
	if m.bng_env > 0.001 {
		// A bongo: a sine that drops a little as it fades, a slap of noise on the hit.
		m.bng_ph += m.bng_f * (0.86 + 0.14 * m.bng_env) * dt
		m.bng_ph -= math.floor(m.bng_ph)
		m.bng_g += (m.bng_env - m.bng_g) * lp_k(NOTE_EDGE)
		xbed += (math.sin(math.TAU * m.bng_ph) + noise(sy) * (m.bng_slap ? 1.1 : 0.25) * m.bng_env * m.bng_env * m.bng_env) * m.bng_g * 0.17 * (tune.bongo_lvl > 0 ? tune.bongo_lvl : 1)
		m.bng_env *= 1 - 24 * dt
	}
	dry: f32
	switch tune.stem {
	case 1: dry = bed + xbed
	case 2: dry = out - bed + xtop
	case: dry = out + xbed + xtop
	}
	if tune.verb > 0 {
		// The room: four damped combs into two allpasses (a small Freeverb),
		// fed the song; the wet goes on top of the dry.
		x := dry * 0.25
		COMB := [4]int{1217, 1295, 1392, 1478}
		AP := [2]int{606, 481}
		wet: f32
		for k in 0 ..< 4 {
			i := m.comb_i[k]
			y := m.comb[k][i]
			m.comb_lp[k] = y * 0.65 + m.comb_lp[k] * 0.35
			m.comb[k][i] = x + m.comb_lp[k] * 0.8
			m.comb_i[k] = (i + 1) % COMB[k]
			wet += y
		}
		for k in 0 ..< 2 {
			i := m.ap_i[k]
			b := m.ap[k][i]
			m.ap[k][i] = wet + b * 0.5
			m.ap_i[k] = (i + 1) % AP[k]
			wet = b - wet
		}
		dry += wet * tune.verb
	}
	return dry
}

// The title to the run, smooth but tight (Mark, 2026-12-16: the old slow
// fade out and in took ~4 s; a plain quick fade was too abrupt). Tapped to
// play, the title theme ends: a chord on the next sixteenth that rings out
// over his way out (end_chord). As the run starts, what's left of it fades
// quickly, and the Meadow's tune starts on its downbeat and comes up over
// RUN_FADE (a straight line). Elsewhere: the usual slow ease (0).
RUN_FADE :: 0.6 // s for a full fade, at the run's start
TITLE_HUSH :: 0.5 // s of silence as the title opens, then its theme from the top at full level (Mark)...
LAUNCH_HUSH :: 1 // ...when the app has just launched (its first frames are slow: the theme waits them out)
HUSH_DT :: 1.0 / 30 // a frame longer than this counts only this much toward a hush (a hitch doesn't use it up)
music_fade :: proc(s: ^State) -> f32 {
	if s.run.mode == .Play && s.level.on && s.level.time < 1.2 do return RUN_FADE
	if s.run.mode == .Title && s.run.quit_tune != 0 && s.run.hush < QUIT_RING + QUIT_FADE + 0.5 do return QUIT_FADE
	return 0
}

// The run to the title (Mark, 2026-12-17: quitting still used the old slow
// fade, sluggish next to the title's quick handoff into a run): the run's
// tune ends on its chord (end_chord) on the next sixteenth and rings for
// QUIT_RING s, the rest of it fades out in a straight line over QUIT_FADE,
// and the title theme starts from the top at full.
QUIT_RING :: 0.7 // s
QUIT_FADE :: 0.3 // s
quitting :: proc(s: ^State) -> bool {
	return s.run.mode == .Title && s.run.quit_tune != 0 && s.run.hush < QUIT_RING
}

// What the music should play now (sound_tick): the zone's tune, faded out
// over a buffer between zones.
music_bed :: proc(s: ^State) -> (tune: int, level: f32) {
	switch {
	case s.run.mode == .Title:
		if quitting(s) do return s.run.quit_tune, 0.7 // (its chord: sound_tick)
		hush := s.run.launched ? f32(TITLE_HUSH) : f32(LAUNCH_HUSH)
		if s.run.quit_tune != 0 do hush = QUIT_RING + QUIT_FADE * 0.7 // (faded out by then)
		if s.run.hush < hush do return 0, 0
		return title_tune(s.run.title_song), 0.7 // (tapped: its ending rings, sound_tick)
	case !s.level.on:
		return 0, 0
	}
	if on, _, _, playing := boss_music(s); on {
		// The arena: silence at the door (the Storm song fades out over the
		// post, like a zone's buffer) till he drops into view; then Blue
		// Signal, all at once (music_cut), on through splats till he's beaten.
		if !playing do return 0, 0
		level = 1
		if s.run.mode == .Paused || s.run.mode == .End do level = 0.4
		return BOSS_TUNE, level
	}
	a, b, t := zone_blend(s, s.ball.pos.x)
	if a != b && t > 0 do return int(a), 0 // (the buffer: silence)
	if a == .Any do a = .Meadow
	level = 1
	if s.run.mode == .Paused || s.run.mode == .End do level = 0.4
	return int(a), level
}
