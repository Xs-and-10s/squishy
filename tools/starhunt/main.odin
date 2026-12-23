// Star Hunt, draft 14. Galloping taiko and timpani against long strings, about eight bars a section.
//
//	odin run tools/starhunt -o:speed -- build/star-hunt.wav [first] [last]
//
// first, last  sections to play, counted from 1 (default all of ARC, below)
//
//	odin run tools/starhunt -o:speed -- build/phrases.wav phrases
//
// plays every string phrase by itself, in the order of PHRASES.
//
//	odin run tools/starhunt -o:speed -- build/catch.wav catch|time-up section bar
//
// plays the song up to that bar of the section, then breaks into one of the endings the game would
// trigger: the star is caught, or the clock runs out.
//
// The drums and strings start in separate rooms. The horns call across the gap, and each time they do,
// the two sides come further into each other. They fall apart again, then build to the horns and
// trumpet in unison with everyone playing. That is part one, sections 1 to PART_ONE.
//
// Part two goes where One Star has been pointing all along. Its bass falls D, Bb, F#, and those are
// the keys: F# minor at half speed, then with the drums in three; Bb with the strings galloping; a
// sunrise into D major; and home. Its chapters can be taken out whole to make the song shorter.
//
// A standalone stereo preview with its own voices. It isn't a game Song yet.
package starhunt

import "core:fmt"
import "core:math"
import "core:os"
import "core:strconv"
import "core:thread"

RATE :: 48000
BPM :: 146.0
BEAT :: 60.0 / BPM
BAR :: 4 * BEAT
TAIL :: 10.0 // seconds left to ring after the last pass

Frame :: [2]f64

// Each instrument plays into `dry`, and sends a share of itself to the hall.
// Sections render on their own threads, each with its own buffers and its own noise.
@(thread_local) dry, hall: []Frame
@(thread_local) rng: u64
NOISE_SEED :: 0x5741_5248_554E_5401

random :: proc() -> f64 { // -1 to 1
	rng ~= rng << 13
	rng ~= rng >> 7
	rng ~= rng << 17
	return f64(rng >> 11) / f64(1 << 52) - 1
}

midi_hz :: proc(note: f64) -> f64 {return 440 * math.pow(2, (note - 69) / 12)}

// Equal-power pan, -1 left to 1 right.
pan_gains :: proc(pan: f64) -> Frame {
	a := (pan + 1) * math.PI / 4
	return {math.cos(a), math.sin(a)}
}

put :: proc(i: int, x: f64, gains: Frame, send: f64) {
	if i < 0 || i >= len(dry) do return
	dry[i] += gains * x
	hall[i] += gains * x * send
}

// ---- Drums ----

Mode :: struct {ratio, level, decay: f64} // decay: seconds to fall by 1/e

Drum :: struct {
	hz, bend, bend_time: f64, // the skin starts `bend` sharper, then settles
	modes: []Mode,
	slap, slap_decay, slap_tone: f64, // stick noise; slap_tone is its lowpass in Hz
	attack: f64,
}

// Round membrane modes. The big drum booms, the small ones bark.
BIG := []Mode{{1, 1, .34}, {1.59, .55, .20}, {2.14, .38, .13}, {2.30, .25, .11}, {2.92, .22, .08}, {3.60, .15, .05}}
SMALL := []Mode{{1, 1, .15}, {1.59, .7, .10}, {2.14, .5, .07}, {2.65, .32, .05}, {3.16, .22, .04}, {4.06, .14, .03}}
// The kettle lines its modes up close to 2:3:4:5, which gives the timpani a pitch.
KETTLE := []Mode{{1, 1, 1.5}, {1.503, .75, 1.7}, {1.985, .5, 1.2}, {2.44, .32, .9}, {2.91, .2, .7}, {.85, .5, .12}, {3.9, .1, .3}}

// Deeper than the odaiko. Its fundamental needs headphones; the overtones carry on a phone.
GIANT := []Mode{{1, 1, .50}, {1.59, .7, .30}, {2.14, .55, .20}, {2.30, .4, .16}, {2.92, .35, .12}, {3.60, .25, .08}}

// A hollow wooden tock, tuned to the A that the strings keep coming back to.
WOOD := []Mode{{1, 1, .045}, {1.52, .6, .028}, {2.61, .3, .014}}

wood_block := Drum{hz = 880, bend = .02, bend_time = .006, modes = WOOD, slap = .8, slap_decay = .003, slap_tone = 6000, attack = .0004}
giant := Drum{hz = 49, bend = .45, bend_time = .040, modes = GIANT, slap = 1.2, slap_decay = .030, slap_tone = 1500, attack = .002}
// The tight, high drum that plays the rolls.
shime := Drum{hz = 392, bend = .12, bend_time = .010, modes = SMALL, slap = 2.6, slap_decay = .012, slap_tone = 6500, attack = .0005}
// Only for the hard strike: lower than the giant, and it rings for two bars.
BOOM := []Mode{{1, 1, 1.1}, {1.59, .8, .60}, {2.14, .6, .40}, {2.92, .4, .24}, {3.60, .3, .16}}
boom := Drum{hz = 44, bend = .55, bend_time = .050, modes = BOOM, slap = 2.2, slap_decay = .040, slap_tone = 1800, attack = .0015}
odaiko := Drum{hz = 73.4, bend = .35, bend_time = .030, modes = BIG, slap = 1.5, slap_decay = .022, slap_tone = 2600, attack = .0015}
nagado := Drum{hz = 220, bend = .28, bend_time = .018, modes = SMALL, slap = 1.9, slap_decay = .016, slap_tone = 4200, attack = .0008}
timpani := Drum{hz = 73.4, bend = .012, bend_time = .08, modes = KETTLE, slap = 3.2, slap_decay = .012, slap_tone = 3600, attack = .0012}

strike :: proc(d: Drum, at, level, pan, send: f64, tune: f64 = 1) {
	longest: f64
	for m in d.modes do longest = max(longest, m.decay)
	// Harder hits are brighter, as well as louder.
	bright := .45 + .55 * min(level, 1)
	gains := pan_gains(pan)
	start := int(at * RATE)
	phases: [8]f64
	for _, k in d.modes do phases[k] = random() * .25
	lp := 1 - math.exp(-math.TAU * d.slap_tone / RATE)
	low, low2: f64
	count := int(longest * 7 * RATE)
	for i in 0 ..< count {
		t := f64(i) / RATE
		hz := d.hz * tune * (1 + d.bend * level * math.exp(-t / d.bend_time))
		x: f64
		for m, k in d.modes {
			phases[k] += hz * m.ratio / RATE
			x += m.level * (k == 0 ? 1 : bright) * math.exp(-t / m.decay) * math.sin(math.TAU * phases[k])
		}
		low += lp * (random() - low)
		low2 += lp * (low - low2)
		x += 3 * d.slap * bright * low2 * math.exp(-t / d.slap_decay)
		put(start + i, level * x * min(1, t / d.attack) * min(1, f64(count - i) / 2400), gains, send)
	}
}

// Drum-line parts, four bars each, one character a sixteenth:
//	X accent   x o lighter strokes   f flam: a grace note into an accent
//	d two thirty-seconds on the shime, for rolls   1 2 3 4 one player alone, left to right
// The gallop 1 &uh 2 &uh is "X.xo".
Line :: [4]string

GALLOP_LINE :: "X.xoX.xoX.xoX.xo"
PLAIN := Line{GALLOP_LINE, GALLOP_LINE, GALLOP_LINE, GALLOP_LINE}
// The last bar tips from fours into 3+3+2.
TURN := Line{GALLOP_LINE, GALLOP_LINE, GALLOP_LINE, "X.xoX.xoXxxXxxXx"}
// A run crosses the stage, and the last bar is all 3+3+2.
RUNS := Line{GALLOP_LINE, "X.xoX.xo11223344", GALLOP_LINE, "XxxXxxXxXxxXxxXx"}
// Hardly any gaps left, with a roll into the next section.
ROLLS := Line{"X.xoX.xoXxxXxxXx", "X234123412341234", "XxxXxxXxXxxXxxXx", "f.ddf.ddfdfddddd"}
BLAZE := Line{"f.xoX.xoXxxXxxXx", "XddoXddoX.xo1234", "XxxXxxXxxXxxXoXo", "fdddfdddfdddffff"}
// The left pair and the right pair trade licks.
TRADE := Line{"X.xoX.xo1.1212.2", "X.xoX.xo3.3434.4", "X.xoX.xo1.1212.2", "XxxXxxXx33441122"}
// The gallop in glimpses, with long gaps: something moving out there.
STALK := Line{"X.......X.xo....", "X...X.xo........", "X.......X.xo....", "X...X.xoX.xoX.xo"}
// Half speed. A heartbeat, and the gallop at a walk.
HEART := Line{"X.o.............", "X.o.............", "X.o.............", "X.o.........x.x."}
WALK := Line{"X...x.o.X...x.o.", "X...x.o.X...x.o.", "X...x.o.X...x.o.", "X...x.o.X.x.XxXx"}
// Three to the bar. The same gallop, but the drums have gone over to the strings' other count.
THREE := Line{"X.xoX.xoX.xo", "X.xoX.xoX.xo", "X.xoX.xoX.xo", "X.xoX.xoX.xo"}
THREE_TURN := Line{"X.xoX.xoX.xo", "X.xoX.xo1234", "X.xoX.xoX.xo", "XxxoXxxoXxXx"}
THREE_ROLL := Line{"f.xoX.xoX.xo", "X.xof.xoXddo", "XxxoXxxoXxxo", "f.ddfdddfddd"}
// Just the ones and threes.
BONES := Line{"", "", "", ""}

// `fade` is how loud the bar ends, as a share of how it started.
// A bar has 16 slots, or 12 when the gallop goes in three. `half` keeps the giant to the first beat.
drum_bar :: proc(bar_at: f64, part: string, loudness, send: f64, fade: f64 = 1, slots := 16, half := false) {
	slot := BAR / f64(slots)
	accents := [4]f64{1, .80, .90, .84}
	small :: proc(p: int, at, level, send: f64) {
		late := .004 + .006 * random()
		strike(nagado, at + late, .24 * level * (1 + .15 * random()), -.75 + .5 * f64(p), send, 1 + .035 * (f64(p) - 1.5))
	}
	// The giant only marks the halves of the bar, so it doesn't blur the gallop.
	strike(giant, bar_at, .52 * loudness, 0, send)
	if slots == 12 {
		strike(giant, bar_at + BAR / 3, .26 * loudness, 0, send)
		strike(giant, bar_at + 2 * BAR / 3, .33 * loudness * (1 + fade) / 2, 0, send)
	} else if !half {
		strike(giant, bar_at + 2 * BEAT, .31 * loudness * (1 + fade) / 2, 0, send)
	}
	for c, i in part {
		at := bar_at + f64(i) * slot
		level := loudness * math.lerp(f64(1), fade, f64(i) / f64(slots - 1))
		if i % 4 == 0 && c != '.' do strike(odaiko, at + .002 * random(), .40 * level * accents[i / 4], -.05, send)
		// Four small drums across the stage, never quite together.
		switch c {
		case 'X', 'x', 'o', 'f':
			force := c == 'x' ? .50 : c == 'o' ? .62 : i % 4 == 0 ? accents[i / 4] : .88
			for p in 0 ..< 4 do small(p, at, level * force, send)
			if c == 'f' do strike(shime, at - .028, .13 * level, .25, send)
			if c == 'f' do strike(shime, at, .26 * level, .15, send)
		case '1' ..= '4':
			small(int(c - '1'), at, level * 1.7, send)
		case 'd':
			// Each roll climbs towards the end of its bar.
			climb := .45 + .55 * f64(i) / f64(slots - 1)
			strike(shime, at + .002 * random(), .20 * level * climb, .15, send)
			strike(shime, at + slot / 2 + .002 * random(), .15 * level * climb, -.15, send)
			for p in 1 ..< 3 do small(p, at, level * .5 * climb, send)
		}
	}
}

// ---- Strings ----

Long :: struct {
	note:         int, // MIDI
	at, beats:    f64, // from the start of the strings
	level:        f64,
	players:      int,
	pan:          f64,
	release:      f64, // seconds to let the bow off
}

// Naive saw with its corner rounded off, so that high notes don't alias.
saw :: proc(phase, step: f64) -> f64 {
	x := 2 * phase - 1
	if phase < step {
		p := phase / step
		x -= p + p - p * p - 1
	} else if phase > 1 - step {
		p := (phase - 1) / step
		x -= p * p + p + p + 1
	}
	return x
}

Peak :: struct {b0, a1, a2, x1, x2, y1, y2: f64} // constant-peak bandpass

peak :: proc(hz, q: f64) -> (p: Peak) {
	w := math.TAU * hz / RATE
	alpha := math.sin(w) / (2 * q)
	p.b0 = alpha / (1 + alpha)
	p.a1 = -2 * math.cos(w) / (1 + alpha)
	p.a2 = (1 - alpha) / (1 + alpha)
	return
}

run_peak :: proc(p: ^Peak, x: f64) -> f64 {
	y := p.b0 * (x - p.x2) - p.a1 * p.y1 - p.a2 * p.y2
	p.x2, p.x1 = p.x1, x
	p.y2, p.y1 = p.y1, y
	return y
}

bow :: proc(n: Long, at: f64) {
	length := n.beats * BEAT
	attack, release := min(.55, length * .4), n.release
	hz := midi_hz(f64(n.note))
	for _ in 0 ..< n.players {
		cents := 7 * random()
		vib_hz, vib_depth := 5.3 + .5 * random(), 11 + 4 * random()
		vib_phase, phase := random(), .5 + .5 * random()
		// The section leans in together, but not exactly. Start early so it speaks on the beat.
		start := at + n.at * BEAT - (n.beats < 1 ? .015 : .14) + (n.beats < 1 ? .008 : .03) * random()
		gains := pan_gains(clamp(n.pan + .22 * random(), -1, 1))
		body := [3]Peak{peak(290, 1.6), peak(520, 2), peak(2400, 1.3)}
		body_levels := [3]f64{.8, .6, .35}
		drift, l1, l2, env, step, k: f64
		for i in 0 ..< int((length + release * 5) * RATE) {
			t := f64(i) / RATE
			if i % 16 == 0 {
				// Swell to the last quarter of the note, then lift the bow.
				env = t < attack ? math.smoothstep(0.0, 1.0, t / attack) : 1.0
				env *= .72 + .28 * min(1, t / (length * .75))
				if t > length do env *= math.exp(-(t - length) / (release * .45))
				vib := vib_depth * math.smoothstep(.35, 1.3, t) * math.sin(math.TAU * (vib_hz * t + vib_phase))
				step = hz * math.pow(2, (cents + vib + 250 * drift) / 1200) / RATE
				// More bow, more edge.
				cut := (700 + 2.2 * hz) * (.55 + .75 * env)
				k = 1 - math.exp(-math.TAU * min(cut, 7000) / RATE)
			}
			drift += .0004 * (random() - drift)
			phase += step
			if phase >= 1 do phase -= 1
			x := saw(phase, step) + .05 * random()
			l1 += k * (x - l1)
			l2 += k * (l1 - l2)
			y := .55 * l2
			for &b, j in body do y += body_levels[j] * run_peak(&b, l2)
			put(int(start * RATE) + i, y * env * n.level * .085, gains, .75)
		}
	}
}

// Glassy harmonics far above the section: the stars.
glint :: proc(note: int, at, beats, level, pan: f64) {
	hz := midi_hz(f64(note))
	gains := pan_gains(pan)
	length := beats * BEAT
	phase, breath: f64
	for i in 0 ..< int((length + 2) * RATE) {
		t := f64(i) / RATE
		env := math.smoothstep(0.0, 1.0, t / .9) * (t > length ? math.exp(-(t - length) / .4) : 1)
		breath += .2 * (random() - breath)
		phase += hz * (1 + .002 * math.sin(math.TAU * 4.6 * t)) / RATE
		x := math.sin(math.TAU * phase) + .15 * math.sin(math.TAU * 2 * phase) + .12 * breath
		put(int(at * RATE) + i, .03 * level * env * x * (.8 + .2 * math.sin(math.TAU * 3.1 * t)), gains, 1.4)
	}
}

// Two layers share each string phrase, and only agree on where it starts. One changes three times in
// the phrase and the other four times, equally loud, so neither count wins.
//
//	threes  |          |          |          |
//	fours   |       |       |       |        |
Desk :: struct {players: int, level, pan: f64}
Layer :: struct {desk: Desk, notes: []int} // the notes share the four bars equally

Phrase :: struct {
	name:   string,
	layers: []Layer,
	star:   bool, // hold a high A over all of it
	roots:  [4]f64, // timpani, as multiples of D
}

BASSES :: Desk{2, .9, .55}
CELLOS :: Desk{4, 1, .4}
CELLO_TUNE :: Desk{6, 1.35, .25}
TENORS :: Desk{3, .85, .3}
VIOLAS :: Desk{4, .85, .05}
SECONDS :: Desk{4, .75, -.25}
FIRSTS :: Desk{6, .95, -.5}

// The inner parts leave F4 alone where the horns hold E4.
//
// The motif is A, D, E: up a fourth, up a step. Every Open Sky phrase bends it a different way.

// The motif itself, in threes, over Dm F Bb A in fours. D and E each hang over a chord change.
HOME := Phrase{"home: A D E", {
	{FIRSTS, {69, 74, 76}}, {SECONDS, {64, 62, 69}},
	{BASSES, {26, 29, 34, 33}}, {CELLOS, {38, 41, 46, 45}}, {TENORS, {57, 57, 53, 52}}, {VIOLAS, {62, 60, 62, 61}},
}, false, {1, 1.189, 1.587, 1.498}}
// Backwards, coming down: E, D, A.
FALL := Phrase{"fall: E D A", {
	{FIRSTS, {76, 74, 69}}, {SECONDS, {69, 62, 57}},
	{BASSES, {26, 29, 34, 33}}, {CELLOS, {38, 41, 46, 45}}, {TENORS, {57, 57, 53, 52}}, {VIOLAS, {62, 60, 62, 61}},
}, false, {1, 1.189, 1.587, 1.498}}
// The same three notes, but the leap goes down: A, low E, D. Dark, over Dm C Bb Gm.
MIRROR := Phrase{"mirror: A, down to E, D", {
	{FIRSTS, {69, 64, 62}}, {SECONDS, {57, 64, 62}},
	{BASSES, {38, 36, 34, 31}}, {CELLOS, {50, 48, 46, 43}}, {TENORS, {57, 55, 53, 50}}, {VIOLAS, {65, 60, 62, 58}},
}, false, {1, .891, 1.587, 1.335}}
// The motif over new ground: Dm G C A. G's B natural is dorian, and hopeful.
GROUND := Phrase{"new ground: A D E over Dm G C A", {
	{FIRSTS, {69, 74, 76}}, {SECONDS, {65, 67, 69}},
	{BASSES, {38, 31, 36, 33}}, {CELLOS, {50, 43, 48, 45}}, {TENORS, {57, 59, 55, 52}}, {VIOLAS, {62, 62, 64, 61}},
}, false, {1, 1.335, 1.782, 1.498}}
// The horns' question, slowed down: A, D, F, sighing onto E. The tune takes the fours, the bass the threes.
SIGH := Phrase{"sigh: A D F E", {
	{FIRSTS, {69, 74, 77, 76}}, {VIOLAS, {65, 57, 62, 61}},
	{BASSES, {38, 34, 33}}, {CELLOS, {50, 46, 45}}, {TENORS, {57, 53, 57}}, {SECONDS, {62, 62, 57}},
}, false, {1, 1, 1.587, 1.498}}
// The motif keeps going, over the top and down the other side: A D E, A G E. Six against four.
WIDE := Phrase{"wide arc: A D E A G E", {
	{FIRSTS, {69, 74, 76, 81, 79, 76}}, {SECONDS, {64, 62, 69}},
	{BASSES, {26, 29, 34, 33}}, {CELLOS, {38, 41, 46, 45}}, {TENORS, {57, 57, 53, 52}}, {VIOLAS, {62, 60, 62, 61}},
}, false, {1, 1.189, 1.587, 1.498}}
// It starts where the motif was going: D, E, and at last the high A.
REACH := Phrase{"reach: D E A", {
	{FIRSTS, {74, 76, 81}}, {SECONDS, {69, 72, 76}},
	{BASSES, {26, 29, 34, 33}}, {CELLOS, {38, 41, 46, 45}}, {TENORS, {57, 57, 53, 52}}, {VIOLAS, {62, 60, 62, 61}},
}, false, {1, 1.189, 1.587, 1.498}}

// One Star: the bass falls D, Bb, F# in threes, and the middle moves in fours.
STAR := Phrase{"one star", {
	{BASSES, {38, 34, 30}}, {CELLOS, {50, 46, 42}},
	{VIOLAS, {62, 64, 62, 61}}, {TENORS, {53, 50, 57, 54}},
}, true, {1, 1, 1.587, 1.26}}
// The motif under the star, low in the cellos, going one step further: A D E F#.
STAR_SONG := Phrase{"one star, cellos sing A D E F#", {
	{BASSES, {38, 34, 30}}, {TENORS, {53, 50, 49}}, {VIOLAS, {62, 62, 61}},
	{CELLO_TUNE, {57, 62, 64, 66}},
}, true, {1, 1, 1.587, 1.26}}

// And coming back down: E, D, A, F#.
STAR_FALL := Phrase{"one star, cellos fall E D A F#", {
	{BASSES, {38, 34, 30}}, {TENORS, {53, 50, 49}}, {VIOLAS, {62, 62, 61}},
	{CELLO_TUNE, {64, 62, 57, 54}},
}, true, {1, 1, 1.587, 1.26}}

// Fragments: one or two notes where the ear expects three.
ONE := Phrase{"one note: A, over an open D", {
	{FIRSTS, {69}}, {SECONDS, {64}}, {BASSES, {26}}, {CELLOS, {38}}, {TENORS, {45}}, {VIOLAS, {57}},
}, false, {1, 1, 1, 1}}
// Low Bb sinking to A. The ear expects D here, and D would sound like the end of the song.
TWO_LOW := Phrase{"two low notes: Bb A", {
	{CELLO_TUNE, {46, 45}}, {BASSES, {34, 33}}, {CELLOS, {46, 45}}, {TENORS, {53, 52}},
}, false, {1.587, 1.587, 1.498, 1.498}}
// F sinking to E, over Bb and A.
TWO_SIGH := Phrase{"two notes: F E", {
	{FIRSTS, {77, 76}}, {SECONDS, {69, 69}},
	{BASSES, {34, 33}}, {CELLOS, {46, 45}}, {TENORS, {53, 52}}, {VIOLAS, {62, 61}},
}, false, {1.587, 1.587, 1.498, 1.498}}
// A dropping to E, over Dm and C.
TWO_DROP := Phrase{"two notes: A, down to E", {
	{FIRSTS, {69, 64}}, {SECONDS, {65, 60}},
	{BASSES, {38, 36}}, {CELLOS, {50, 48}}, {TENORS, {57, 55}}, {VIOLAS, {62, 60}},
}, false, {1, 1, 1.782, 1.782}}
// A leaping to D, over Dm and a bright G.
TWO_LEAP := Phrase{"two notes: A, up to D", {
	{FIRSTS, {69, 74}}, {SECONDS, {65, 67}},
	{BASSES, {38, 31}}, {CELLOS, {50, 43}}, {TENORS, {57, 59}}, {VIOLAS, {62, 62}},
}, false, {1, 1, 1.335, 1.335}}
// Nothing but the star, and the ground far below it.
STAR_ONE := Phrase{"the star alone", {
	{BASSES, {38}}, {CELLOS, {45}},
}, true, {1, 1, 1, 1}}

// Part two. Something is following: D, Eb, D, C# over a D that won't move.
HUNTED := Phrase{"hunted: D Eb D C#", {
	{FIRSTS, {62, 63, 62, 61}}, {SECONDS, {57, 58, 57, 57}}, {VIOLAS, {53, 55, 53, 52}},
	{CELLOS, {38}}, {BASSES, {26}}, {TENORS, {45, 46, 45, 45}},
}, false, {1, 1, 1, 1}}
// And closer: D, F, Ab, A.
CLOSER := Phrase{"closer: D F Ab A", {
	{FIRSTS, {62, 65, 68, 69}}, {SECONDS, {57, 57, 59, 61}}, {VIOLAS, {53, 53, 53, 52}},
	{CELLOS, {38, 38, 38, 45}}, {BASSES, {26, 26, 26, 33}}, {TENORS, {50, 50, 50, 57}},
}, false, {1, 1, 1, 1.498}}
// Two high notes that can't settle: A, Bb.
EYES := Phrase{"eyes: A Bb", {
	{FIRSTS, {81, 82}}, {SECONDS, {69, 70}}, {VIOLAS, {57, 62}}, {TENORS, {53, 55}},
	{CELLOS, {38}}, {BASSES, {26}},
}, false, {1, 1, 1, 1}}
// Every part in threes at last. Dm, C, Bb, all sliding down together.
SLIDE := Phrase{"slide: A G F, in threes", {
	{FIRSTS, {81, 79, 77}}, {SECONDS, {77, 76, 74}}, {VIOLAS, {69, 67, 65}},
	{TENORS, {62, 60, 58}}, {CELLOS, {50, 48, 46}}, {BASSES, {38, 36, 34}},
}, false, {1, 1, .891, 1.587}}
// Dm, C over E, F, all climbing.
STAIRS := Phrase{"stairs: A C F, in threes", {
	{FIRSTS, {69, 72, 77}}, {SECONDS, {65, 67, 72}}, {VIOLAS, {62, 64, 69}},
	{TENORS, {57, 60, 60}}, {CELLOS, {50, 52, 53}}, {BASSES, {38, 40, 41}},
}, false, {1, 1, 1.122, 1.189}}
// Gm, Bb, A: the way back round.
ROUND := Phrase{"round: D F E, in threes", {
	{FIRSTS, {74, 77, 76}}, {SECONDS, {70, 74, 73}}, {VIOLAS, {67, 65, 64}},
	{TENORS, {58, 62, 57}}, {CELLOS, {43, 46, 45}}, {BASSES, {31, 34, 33}},
}, false, {1.335, 1.335, 1.587, 1.498}}
// The motif in the major: D, Bm, G, A.
DAWN := Phrase{"dawn: A D E in the major", {
	{FIRSTS, {69, 74, 76}}, {SECONDS, {66, 62, 64}}, {VIOLAS, {62, 62, 62, 61}},
	{TENORS, {57, 54, 59, 52}}, {CELLOS, {50, 47, 43, 45}}, {BASSES, {38, 35, 31, 33}},
}, false, {1, 1.682, 1.335, 1.498}}
// The sigh in the major: A, D, F#, E.
SMILE := Phrase{"smile: A D F# E", {
	{FIRSTS, {69, 74, 78, 76}}, {VIOLAS, {66, 62, 62, 61}}, {SECONDS, {62, 67, 64}},
	{TENORS, {57, 59, 57}}, {CELLOS, {50, 43, 45}}, {BASSES, {38, 31, 33}},
}, false, {1, 1, 1.335, 1.498}}
ONE_MAJOR := Phrase{"one note: F#", {
	{FIRSTS, {78}}, {SECONDS, {69}}, {VIOLAS, {62}}, {TENORS, {57}}, {CELLOS, {50}}, {BASSES, {38}},
}, false, {1, 1, 1, 1}}

PHRASES := []^Phrase{&HOME, &FALL, &MIRROR, &GROUND, &SIGH, &WIDE, &REACH, &STAR, &STAR_SONG, &STAR_FALL, &ONE, &TWO_LOW, &TWO_SIGH, &TWO_DROP, &TWO_LEAP, &STAR_ONE, &HUNTED, &CLOSER, &EYES, &SLIDE, &STAIRS, &ROUND, &DAWN, &SMILE, &ONE_MAJOR}

Ending :: enum {
	Clean,   // off a beat early, so the drums come in to an empty room
	Cut,     // swell all the way, and stop dead on the drums' downbeat
	Cross,   // B only: the star rings on over the drums' first two bars
	Through, // hand straight over to whatever plays next
}

BEATS :: 16.0 // in four bars

// The basses run out of string below E, so they go up an octave there.
in_key :: proc(note, key: int) -> int {
	moved := note + key
	return key != 0 && moved < 28 ? moved + 12 : moved
}

// Four bars of strings. The level slides from `from` to `to`, so they can creep in under the drums.
// `slow` doubles every note, and `key` moves it all, in semitones. `beats` stretches or cuts the
// last chord, and `early` slips the first one in before the downbeat.
phrase :: proc(p: ^Phrase, at: f64, ending: Ending, from, to: f64, beats: f64 = BEATS, early: f64 = 0, slow := false, key := 0) {
	span := slow ? 2 * BEATS : BEATS
	stop, release := beats, .55
	if ending == .Clean do stop, release = beats - 1, .28
	if ending == .Cut do release = .16
	push := ending == .Cut ? 1.4 : 1.0

	layer :: proc(desk: Desk, notes: []int, at, stop, release, push, from, to, early, span: f64, key: int) {
		width := span / f64(len(notes))
		for n, k in notes {
			start := f64(k) * width
			// In a phrase cut short, a note with no room to speak is left out, and the one before holds on.
			if start > stop - 2 do break
			last := k == len(notes) - 1 || start + width > stop - 2
			level := desk.level * math.lerp(from, to, start / span) * (last ? push : 1)
			end := last ? stop : start + width
			if k == 0 do start -= early
			bow({in_key(n, key), start, end - start, level, desk.players, desk.pan, last ? release : .55}, at)
		}
	}
	for v in p.layers do layer(v.desk, v.notes, at, stop, release, push, from, to, early, span, key)
	if p.star {
		length := ending == .Cross ? beats + 7 : stop
		held := ending == .Cross ? 1.1 : release
		level := (from + to) / 2
		bow({81 + key, -early, length + early, .8 * level, 6, -.5, held}, at)
		bow({69 + key, -early, length + early, .7 * level, 4, -.3, held}, at)
		glint(93 + key, at + 2 * BEAT, length - 3, .8 * level, .6)
	} else {
		glint(88 + key, at + 2 * BEAT, 5, .8 * from, .6)
		glint(93 + key, at + 9 * BEAT, 5, .7 * to, -.7)
	}
}

// The strings take the gallop off the drums: three short bows a beat, low, middle and high.
Run :: [4][3]int // a chord for each bar

RUN_STILL := Run{{50, 57, 62}, {50, 57, 62}, {50, 57, 62}, {45, 52, 61}}
RUN_CREEP := Run{{50, 57, 62}, {50, 58, 63}, {50, 57, 62}, {50, 57, 61}}
RUN_HOME := Run{{50, 57, 62}, {53, 57, 60}, {46, 50, 62}, {45, 52, 61}}
RUN_MIRROR := Run{{50, 57, 62}, {48, 55, 60}, {46, 50, 62}, {43, 50, 58}}
RUN_SMILE := Run{{50, 57, 62}, {50, 59, 62}, {43, 50, 59}, {45, 52, 61}}
RUN_DAWN := Run{{50, 57, 62}, {47, 54, 62}, {43, 50, 59}, {45, 52, 61}}

// Only the beats between `from` and `to` are played.
play_run :: proc(run: ^Run, at, level: f64, key: int, from: f64 = 0, to: f64 = 16) {
	desks := [3]Desk{{3, 2.9, .4}, {3, 2.1, .2}, {3, 2.4, -.1}}
	for beat in 0 ..< 16 {
		if f64(beat) < from do continue
		chord := run[beat / 4]
		// The low string digs in on the beat, and the whole run leans into the last bar.
		lean := level * (1 + .02 * f64(beat)) * (beat % 4 == 0 ? 1.15 : 1)
		for offset, k in ([3]f64{0, .5, .75}) {
			if f64(beat) + offset >= to do break
			d := desks[k]
			bow({in_key(chord[k], key), f64(beat) + offset, .2, d.level * lean, d.players, d.pan, .07}, at)
		}
	}
}

// ---- Brass ----

Horn_Note :: struct {note: int, at, beats, level: f64} // beats from the start of the drums

Brass :: struct {
	players:       int,
	pan, send:     f64,
	body, edge:    f64, // Hz: the tone is strongest from body to edge
	rolloff:       f64, // how fast it dies above edge
	bloom:         f64, // Hz: partials above this only speak when blown hard
	attack:        f64,
	vibrato:       f64, // cents
	gain:          f64,
}

FRENCH_HORNS :: Brass{2, .35, .95, 330, 750, 2.0, 1000, .045, 3, .18}
TRUMPET :: Brass{1, -.35, .75, 1000, 1900, 2.0, 2100, .022, 9, .17}

blow :: proc(b: Brass, n: Horn_Note, top: f64) {
	PARTIALS :: 28
	BLOCK :: 48 // samples between tone updates
	hz := midi_hz(f64(n.note))
	length := n.beats * BEAT - .025 // tongue the next note
	release := .07
	shape: [PARTIALS + 1]f64
	count := 0
	for h in 1 ..= PARTIALS {
		f := hz * f64(h)
		if f > 12000 do break
		count = h
		shape[h] = f < b.body ? math.pow(f / b.body, .7) : f > b.edge ? math.pow(f / b.edge, -b.rolloff) : 1
	}
	for p in 0 ..< b.players {
		cents := b.players > 1 ? 5 * random() : 0
		late := b.players > 1 ? .006 + .006 * random() : .004
		gains := pan_gains(b.pan + (f64(p) - f64(b.players - 1) / 2) * .25)
		start := int((top + n.at * BEAT + late) * RATE)
		phase := random()
		wander, breath: f64
		now, slope: [PARTIALS + 1]f64
		for i in 0 ..< int((length + release * 6) * RATE) {
			t := f64(i) / RATE
			if i % BLOCK == 0 {
				// Where the breath will be at the end of this block: a firm start, a slight dip, a swell.
				u := t + f64(BLOCK) / RATE
				air := math.smoothstep(0.0, 1.0, u / b.attack) * (.80 + .20 * math.exp(-u / .09))
				if n.beats > 1.2 do air *= .86 + .20 * math.smoothstep(.15, length, u)
				if u > length do air *= math.exp(-(u - length) / release)
				air *= n.level
				for h in 1 ..= count {
					// Blow harder and the tone gets brighter, not just louder.
					want := shape[h] * math.pow(max(air, 1e-4), 1 + hz * f64(h) / b.bloom)
					slope[h] = (want - now[h]) / BLOCK
				}
			}
			wander += .0003 * (random() - wander)
			// The lips find the note from just under it.
			bend := cents - 45 * math.exp(-t / .018) + 160 * wander
			bend += b.vibrato * math.smoothstep(.3, .9, t) * math.sin(math.TAU * 5.1 * t)
			phase += hz * math.pow(2, bend / 1200) / RATE
			x: f64
			for h in 1 ..= count {
				now[h] += slope[h]
				x += now[h] * math.sin(math.TAU * f64(h) * phase)
			}
			breath += .25 * (random() - breath)
			x += .12 * breath * now[1]
			put(start + i, b.gain * x, gains, b.send)
		}
	}
}

// Every call is made of the strings' own tune in A: A, a leap to D, a step to E.

// Drums alone for a bar, then three galloping pickups, each to a higher held note.
CLIMB := []Horn_Note {
	{57, 3.5, .25, .75}, {57, 3.75, .25, .8}, {62, 4, 3, .9},
	{62, 7.5, .25, .75}, {62, 7.75, .25, .8}, {64, 8, 3, .95},
	{64, 11.5, .25, .8}, {64, 11.75, .25, .85}, {69, 12, 3.7, 1},
}
// Long, long, short: three uneven steps across the drums' even four. Then again, reaching for F.
QUESTION := []Horn_Note {
	{57, 0, 1.5, .85}, {62, 1.5, 1.5, .9}, {64, 3, 4.5, 1},
	{57, 8, 1.5, .85}, {62, 9.5, 1.5, .9}, {65, 11, 1, 1}, {64, 12, 3.7, .95},
}
// The other questions keep that rhythm and change the tune, so the horns aren't always climbing A, D, E.
// Falling: E, D, A, then F, E, D and down to C#.
QUESTION_FALL := []Horn_Note {
	{64, 0, 1.5, .9}, {62, 1.5, 1.5, .85}, {57, 3, 4.5, .95},
	{65, 8, 1.5, .95}, {64, 9.5, 1.5, .9}, {62, 11, 1, .9}, {61, 12, 3.7, .95},
}
// From D, up the chord to A, then circling it: Bb, A, G, A.
QUESTION_HIGH := []Horn_Note {
	{62, 0, 1.5, .85}, {65, 1.5, 1.5, .9}, {69, 3, 4.5, 1},
	{70, 8, 1.5, 1}, {69, 9.5, 1.5, .95}, {67, 11, 1, .9}, {69, 12, 3.7, .95},
}
// Deep, falling with Mirror: A, F, D, then Bb, A, G and a leap up to D.
QUESTION_LOW := []Horn_Note {
	{57, 0, 1.5, .9}, {53, 1.5, 1.5, .95}, {50, 3, 4.5, 1},
	{58, 8, 1.5, .9}, {57, 9.5, 1.5, .9}, {55, 11, 1, .9}, {62, 12, 3.7, .95},
}
// For One Star's chords: down A, F, D, then up to F# and away to C#.
QUESTION_STAR := []Horn_Note {
	{69, 0, 1.5, .95}, {65, 1.5, 1.5, .9}, {62, 3, 4.5, .95},
	{62, 8, 1.5, .85}, {64, 9.5, 1.5, .9}, {66, 11, 1, 1}, {61, 12, 3.7, .95},
}
// Its first half, called from the end of the drums and held into the strings.
SEAM := []Horn_Note{{57, 8, 1.5, .8}, {62, 9.5, 1.5, .85}, {64, 11, 6.7, .95}}
SEAM_FALL := []Horn_Note{{64, 8, 1.5, .85}, {62, 9.5, 1.5, .85}, {57, 11, 6.7, .95}}
SEAM_HIGH := []Horn_Note{{62, 8, 1.5, .8}, {65, 9.5, 1.5, .85}, {69, 11, 6.7, .95}}
// Calls with only one or two notes, on the last beats of the question's rhythm.
SEAM_ONE := []Horn_Note{{57, 11, 6.7, .95}}
SEAM_TWO := []Horn_Note{{62, 9.5, 1.5, .85}, {57, 11, 6.7, .95}}
CALL_ONE := []Horn_Note{{62, 3, 4.5, .95}}
CALL_TWO := []Horn_Note{{57, 1.5, 1.5, .9}, {62, 3, 4.5, .95}, {62, 11, 1, .9}, {64, 12, 3.7, .95}}
// In the major, the reach goes to F#.
QUESTION_MAJOR := []Horn_Note {
	{57, 0, 1.5, .85}, {62, 1.5, 1.5, .9}, {64, 3, 4.5, 1},
	{57, 8, 1.5, .85}, {62, 9.5, 1.5, .9}, {66, 11, 1, 1}, {64, 12, 3.7, .95},
}
// The question evened out, for drums in three.
QUESTION_THREE := []Horn_Note {
	{57, 0, 1.333, .85}, {62, 1.333, 1.333, .9}, {64, 2.667, 5, 1},
	{57, 8, 1.333, .85}, {62, 9.333, 1.333, .9}, {65, 10.667, 1.333, 1}, {64, 12, 3.7, .95},
}
THREE_FALL := []Horn_Note {
	{69, 0, 1.333, .95}, {67, 1.333, 1.333, .9}, {65, 2.667, 5, .95},
	{69, 8, 1.333, .95}, {67, 9.333, 1.333, .9}, {65, 10.667, 1.333, .9}, {62, 12, 3.7, .95},
}
// The trumpet a bar behind the horns, with an ending that fits where they've got to by then.
CHASE := []Horn_Note {
	{57, 0, 1.5, .85}, {62, 1.5, 1.5, .9}, {64, 3, 4, 1},
	{57, 8, 1.5, .85}, {61, 9.5, 1.5, .9}, {64, 11, 1, 1},
}
// The hunter's horns, turned on the hunter. Low, and with the strings' creeping line.
THREAT := []Horn_Note{{50, 0, 3.8, .9}, {51, 4, 3.8, .95}, {50, 8, 3.8, .9}, {49, 12, 3.7, 1}}
// Climb turned over: the pickups drop to F, D and C#.
DESCENT := []Horn_Note {
	{69, 3.5, .25, .8}, {69, 3.75, .25, .85}, {65, 4, 3, .95},
	{65, 7.5, .25, .8}, {65, 7.75, .25, .8}, {62, 8, 3, .9},
	{62, 11.5, .25, .8}, {62, 11.75, .25, .8}, {61, 12, 3.7, .95},
}
// The horns ride the taiko's own rhythm.
GALLOP := []Horn_Note {
	{57, 0, .5, .85}, {62, .5, .25, .75}, {62, .75, .25, .8}, {62, 1, .5, .9}, {64, 1.5, .25, .8}, {64, 1.75, .25, .85}, {69, 2, 4, 1},
	{69, 8, .5, .95}, {67, 8.5, .25, .8}, {67, 8.75, .25, .8}, {64, 9, .5, .9}, {62, 9.5, .25, .8}, {62, 9.75, .25, .85}, {64, 10, 5.5, 1},
}

// The trumpet falls while the horns climb, then leans D onto C# to pull into the strings.
QUESTION_ABOVE := []Horn_Note {
	{74, 0, 1.5, .75}, {72, 1.5, 1.5, .75}, {69, 3, 1.5, .75}, {67, 4.5, .5, .7}, {69, 5, 2.5, .8},
	{74, 8, 1.5, .75}, {72, 9.5, 1.5, .75}, {69, 11, 1, .8}, {74, 12, 1.5, .85}, {73, 13.5, 2.2, .8},
}
// Against the falling question, the trumpet climbs.
FALL_ABOVE := []Horn_Note {
	{69, 0, 1.5, .75}, {72, 1.5, 1.5, .75}, {76, 3, 4.5, .8},
	{74, 8, 1.5, .75}, {76, 9.5, 1.5, .8}, {77, 11, 1, .85}, {76, 12, 3.7, .8},
}
HIGH_ABOVE := []Horn_Note {
	{77, 0, 1.5, .75}, {76, 1.5, 1.5, .75}, {74, 3, 1.5, .75}, {72, 4.5, 3, .8},
	{77, 8, 3, .75}, {74, 11, 1, .8}, {73, 12, 3.7, .8},
}
// The trumpet waits for the held notes and calls back at twice the speed, from further off.
QUESTION_ANSWER := []Horn_Note {
	{69, 5, .75, .75}, {74, 5.75, .75, .8}, {76, 6.5, 1.3, .85},
	{69, 13, .75, .75}, {74, 13.75, .75, .8}, {73, 14.5, 1.2, .8},
}

// The same answer, falling. It usually replies to a question that climbs.
ANSWER_FALL := []Horn_Note {
	{76, 5, .75, .8}, {74, 5.75, .75, .75}, {69, 6.5, 1.3, .8},
	{76, 13, .75, .8}, {74, 13.75, .75, .75}, {73, 14.5, 1.2, .8},
}
ANSWER_TWO := []Horn_Note{{74, 5.75, .75, .75}, {69, 6.5, 1.3, .8}, {74, 13.75, .75, .75}, {73, 14.5, 1.2, .8}}
SEAM_ANSWER_ONE := []Horn_Note{{76, 18.5, 3.2, .8}}
SEAM_ANSWER_FALL := []Horn_Note{{81, 17, .75, .7}, {76, 17.75, .75, .75}, {74, 18.5, 2.7, .8}}
SEAM_ANSWER := []Horn_Note{{69, 17, .75, .7}, {74, 17.75, .75, .75}, {76, 18.5, 2.7, .8}}

Call :: struct {
	horns, trumpet: []Horn_Note,
	at:             f64, // in beats; 16 is where the strings take over
	level, blend:   f64, // of the whole call, and of the trumpet within it
	far:            bool,
	players:        int, // horns, 2 if not set
	up:             int, // semitones added to the trumpet
	hold:           f64, // beats added to the last note
	slow:           bool, // every note twice as long
}

play_call :: proc(c: Call, top: f64, key: int) {
	pace: f64 = c.slow ? 2 : 1
	horn, trumpet := FRENCH_HORNS, TRUMPET
	if c.players > 0 do horn.players = c.players
	horn.gain *= math.sqrt(2 / f64(horn.players))
	if c.players > 0 do horn.gain *= 1.25
	trumpet.gain *= c.blend
	// An answer comes from further off than the horns do.
	for answer in ([6][]Horn_Note{QUESTION_ANSWER, ANSWER_FALL, ANSWER_TWO, SEAM_ANSWER, SEAM_ANSWER_ONE, SEAM_ANSWER_FALL}) {
		if raw_data(c.trumpet) == raw_data(answer) do trumpet.send = 1.5
	}
	if c.far do horn.send, trumpet.send = 2.6, 3
	// Half of the level is how hard they blow, so a quiet call is also a darker one.
	breath := math.sqrt(c.level)
	horn.gain *= breath
	trumpet.gain *= breath
	for n, k in c.horns {
		n := n
		if k == len(c.horns) - 1 do n.beats += c.hold
		n.level *= breath
		n.note += key
		n.at *= pace
		n.beats *= pace
		blow(horn, n, top + c.at * BEAT)
	}
	for n, k in c.trumpet {
		n := n
		if k == len(c.trumpet) - 1 do n.beats += c.hold
		n.level *= breath
		n.note += c.up + key
		n.at *= pace
		n.beats *= pace
		blow(trumpet, n, top + c.at * BEAT)
	}
}

// ---- The arc ----

Landing :: enum {
	Open,   // the drums stop, and nothing marks the strings' first beat
	Vanish, // the last bar of drums fades as it goes, so they slip out of sight
	Strike, // a half-beat gap, one hard hit from everyone, and the strings grow out of it
}

// How a section gets from drums to strings, and from strings to the next section. Zero means four
// bars of each, straight on the beat.
Handoff :: struct {
	landing:      Landing,
	drum_bars:    int, // any extra ones come first, before the calls and the strings over the drums
	string_beats: f64, // the last chord is held longer, or the phrase is cut short
	early:        f64, // beats the strings slip in before the drums are done
	late:         int, // bars the drums under the strings wait before they start
	rest:         f64, // beats of silence at the end
	key:          int, // semitones from D
	slow:         bool, // the strings take twice as long over their phrase
	half:         bool, // the drums only mark every other bar
	open:         bool, // a hard strike on the section's very first beat
	run:          [2]^Run, // galloping strings, over the drum bars and then the string bars
	run_level:    [2]f64,
	cross:        ^Line, // a second drum line against the first
}

drum_bars :: proc(h: Handoff) -> int {return h.drum_bars == 0 ? 4 : h.drum_bars}
string_beats :: proc(h: Handoff) -> f64 {return h.string_beats == 0 ? (h.slow ? 2 * BEATS : BEATS) : h.string_beats}
section_beats :: proc(s: Section) -> f64 {return f64(4 * drum_bars(s.hand)) + string_beats(s.hand) + s.hand.rest}

Section :: struct {
	name:       string,
	drums:      f64, // level of the four drum bars
	line:       ^Line, // nil for no drums at all
	over:       ^Phrase, // strings over those drums, if any
	creep:      [2]f64, // sliding from the first level to the second
	under:      f64, // drums under the four string bars
	under_line: ^Line,
	strings:    ^Phrase, // the four string bars
	swell:      [2]f64, // their level, sliding from the first to the second
	ending:     Ending,
	hand:       Handoff,
	calls:      []Call,
}

PART_ONE :: 29

ARC := []Section {
	// Apart. Each phrase is heard cleanly, by itself, and the horns only speak across the seam.
	{"drums, then home", 0.72, &PLAIN, nil, {}, 0, nil, &HOME, {0.9, 1.05}, .Clean, {landing = .Vanish, string_beats = 20}, {}},
	{"one hit, and the star alone; a horn holds one note", 0.75, &PLAIN, nil, {}, 0, nil, &STAR_ONE, {1, 1}, .Cross, {landing = .Strike}, {{horns = SEAM_ONE, level = 0.8}}},
	{"two notes, and a trumpet far off", 0.77, &PLAIN, nil, {}, 0.22, &PLAIN, &TWO_DROP, {1.2, 1.3}, .Cut, {landing = .Strike, late = 1}, {{horns = SEAM_TWO, trumpet = SEAM_ANSWER_ONE, level = 0.7, blend = 0.8}}},
	{"the question, whole; two low notes", 0.8, &TURN, nil, {}, 0.26, &PLAIN, &TWO_LOW, {1.1, 1.35}, .Through, {landing = .Strike, late = 2}, {{horns = QUESTION, trumpet = ANSWER_TWO, level = 1, blend = 0.85}}},
	{"cellos under the star", 0.8, &TURN, nil, {}, 0.2, &PLAIN, &STAR_SONG, {1.25, 1.4}, .Cross, {landing = .Vanish}, {{horns = SEAM_ONE, level = 0.55}}},
	// Into the dark. Mirror and Sigh lead, and the two sides start to mix.
	{"the question, deep; strings sigh", 0.82, &TRADE, nil, {}, 0.28, &PLAIN, &SIGH, {1.15, 1.35}, .Cut, {landing = .Strike, late = 1, string_beats = 12}, {{horns = QUESTION_LOW, level = 1.05}}},
	{"mirror creeps in, then two notes", 0.82, &TURN, &MIRROR, {0.1, 0.95}, 0.24, &PLAIN, &TWO_SIGH, {1.3, 1.0}, .Through, {landing = .Strike, late = 1}, {}},
	{"sigh sings, horns behind; then horns over mirror", 0.84, &TRADE, &SIGH, {0.95, 1.25}, 0.32, &TURN, &MIRROR, {0.8, 0.65}, .Clean, {}, {{horns = CALL_ONE, level = 0.5}, {horns = CLIMB, at = 16, level = 0.95}}},
	{"horns fall; then cellos", 0.88, &RUNS, &FALL, {0.45, 0.6}, 0.34, &TURN, &STAR_FALL, {1.3, 1.45}, .Cross, {landing = .Strike, late = 1}, {{horns = QUESTION_FALL, trumpet = ANSWER_TWO, level = 1.1, blend = 0.85}}},
	// Open country. New ground and the wide arc lead, over a galloping harmony.
	{"new ground, then two notes up", 0.88, &TRADE, &GROUND, {1.05, 1.3}, 0.42, &TURN, &TWO_LEAP, {0.9, 1.2}, .Through, {landing = .Vanish, drum_bars = 5}, {{horns = GALLOP, level = 0.5}}},
	{"horns in harmony; then wide arc", 0.92, &RUNS, &SIGH, {0.45, 0.65}, 0.44, &TURN, &WIDE, {1.35, 1.5}, .Through, {landing = .Strike, late = 1}, {{horns = QUESTION_HIGH, trumpet = HIGH_ABOVE, level = 1.1, blend = 0.9}, {horns = GALLOP, at = 16, level = 0.65}}},
	{"one star, traded", 0.94, &RUNS, &STAR, {0.75, 0.75}, 0.5, &RUNS, &STAR_FALL, {1.35, 1.4}, .Through, {}, {{horns = QUESTION_STAR, trumpet = ANSWER_FALL, level = 1, blend = 0.8}, {horns = GALLOP, at = 16, level = 0.68}}},
	{"the first summit, side by side", 0.97, &ROLLS, &WIDE, {1.0, 1.2}, 0.56, &RUNS, &GROUND, {1.25, 1.5}, .Cut, {landing = .Strike, late = 1, string_beats = 24, rest = 4}, {{horns = QUESTION_FALL, trumpet = FALL_ABOVE, level = 1.15, blend = 0.9}, {horns = CLIMB, hold = 7.5, at = 16, level = 0.9}}},
	// Lost. Apart again, then the strings are left alone.
	{"two notes, small", 0.66, &PLAIN, nil, {}, 0, nil, &TWO_DROP, {0.95, 0.8}, .Clean, {landing = .Vanish, early = 4}, {}},
	{"the last hit; a horn far away", 0.56, &BONES, nil, {}, 0, nil, &STAR_ONE, {0.9, 0.9}, .Cross, {landing = .Strike}, {{horns = SEAM_TWO, level = 0.5, far = true}}},
	{"no drums: sigh, then mirror", 0, nil, &SIGH, {0.85, 0.95}, 0, nil, &MIRROR, {1, 1}, .Through, {}, {}},
	{"no drums: fall, then first light", 0, nil, &FALL, {0.8, 0.9}, 0, nil, &GROUND, {1, 1}, .Clean, {string_beats = 20}, {{horns = CLIMB, at = 16, level = 0.5, far = true}}},
	{"something moves; one note", 0.52, &STALK, nil, {}, 0, nil, &ONE, {1, 1.2}, .Clean, {landing = .Strike}, {{horns = SEAM_HIGH, trumpet = SEAM_ANSWER_ONE, level = 0.5, blend = 0.8, far = true}}},
	{"it moves closer", 0.62, &STALK, nil, {}, 0.16, &STALK, &STAR_SONG, {1.1, 1.3}, .Cross, {landing = .Vanish, early = 4}, {{horns = SEAM_ONE, level = 0.55}}},
	// The build. A new phrase every four bars now, and the lead changes hands almost as often.
	{"the question returns", 0.74, &TURN, &FALL, {0.05, 0.45}, 0.3, &PLAIN, &SIGH, {1.2, 1.4}, .Through, {landing = .Strike, late = 1}, {{horns = QUESTION, trumpet = ANSWER_FALL, level = 0.95, blend = 0.85}}},
	{"mirror sings; then horns gallop", 0.8, &TRADE, &MIRROR, {0.95, 1.15}, 0.38, &TURN, &WIDE, {0.75, 0.95}, .Through, {}, {{horns = CALL_TWO, level = 0.55}, {horns = GALLOP, at = 16, level = 1.05}}},
	{"horns under the star; then cellos", 0.86, &RUNS, &STAR, {0.5, 0.65}, 0.44, &RUNS, &STAR_FALL, {1.4, 1.5}, .Through, {}, {{horns = QUESTION_STAR, trumpet = ANSWER_TWO, level = 1.1, blend = 0.85}, {horns = DESCENT, at = 16, level = 0.7}}},
	{"new ground sings; then harmony", 0.9, &TRADE, &GROUND, {1.15, 1.35}, 0.54, &RUNS, &SIGH, {0.6, 0.85}, .Through, {landing = .Strike, late = 1}, {{horns = GALLOP, level = 0.5}, {horns = QUESTION_HIGH, trumpet = HIGH_ABOVE, at = 16, level = 1.15, blend = 0.9}}},
	{"wide arc over rolls; then horns climb", 0.93, &ROLLS, &WIDE, {1.3, 1.45}, 0.6, &TURN, &MIRROR, {0.75, 0.9}, .Cut, {string_beats = 12}, {{horns = CALL_ONE, level = 0.55}, {horns = CLIMB, at = 16, level = 1.15}}},
	{"harmony; then reach, together", 0.98, &ROLLS, &FALL, {0.65, 0.95}, 0.68, &ROLLS, &REACH, {1.35, 1.55}, .Cut, {landing = .Strike, late = 1, string_beats = 20, rest = 4}, {{horns = QUESTION_FALL, trumpet = FALL_ABOVE, level = 1.2, blend = 0.95}, {horns = CLIMB, hold = 3.8, at = 16, level = 0.95}}},
	// Unison. Everyone, everything.
	{"home, in unison; then two notes", 1.05, &BLAZE, &HOME, {1.0, 1.1}, 0.82, &ROLLS, &TWO_SIGH, {1.5, 1.55}, .Through, {landing = .Strike, late = 1}, {{horns = QUESTION, trumpet = QUESTION, level = 1.25, blend = 0.85, players = 4}, {horns = CALL_ONE, trumpet = CALL_ONE, at = 16, level = 0.9, blend = 0.8, players = 4}}},
	{"the star, in unison", 1.06, &ROLLS, &STAR, {0.9, 1.1}, 0.86, &RUNS, &STAR_SONG, {1.5, 1.6}, .Through, {landing = .Vanish, late = 1}, {{horns = QUESTION_STAR, trumpet = QUESTION_STAR, level = 1.2, blend = 0.85, players = 4}, {horns = CLIMB, trumpet = CLIMB, at = 16, level = 0.7, blend = 0.8, players = 4}}},
	{"new ground; then the gallop, in unison", 1.08, &BLAZE, &GROUND, {1.45, 1.55}, 0.94, &ROLLS, &WIDE, {1.15, 1.3}, .Cut, {rest = 2}, {{horns = CLIMB, trumpet = CLIMB, level = 0.65, blend = 0.8, players = 4}, {horns = GALLOP, trumpet = GALLOP, at = 16, level = 1.3, blend = 0.8, players = 4}}},
	{"reach, trumpet an octave up", 1.14, &BLAZE, &SIGH, {1.35, 1.45}, 1.1, &BLAZE, &REACH, {1.5, 1.65}, .Cut, {landing = .Strike, string_beats = 20}, {{horns = QUESTION, trumpet = QUESTION, level = 1.3, blend = 0.8, players = 4, up = 12}, {horns = CLIMB, hold = 4, trumpet = CLIMB, at = 16, level = 1.35, blend = 0.8, players = 4, up = 12}}},
	// Hunted. The big landing comes down in the wrong key, F# minor, at half speed.
	{"the ground shifts", 0.85, &HEART, &ONE, {0.95, 0.7}, 0.3, &HEART, &HUNTED, {0.8, 1.0}, .Through, {key = 4, open = true, slow = true, half = true}, {}},
	{"a call from behind", 0.66, &HEART, nil, {}, 0.3, &HEART, &HUNTED, {1.0, 1.15}, .Clean, {key = 4, landing = .Vanish, early = 4, slow = true, half = true}, {{horns = SEAM_TWO, level = 0.6, far = true}, {horns = THREAT, at = 16, level = 0.7, slow = true}}},
	{"the gallop at a walk; eyes", 0.84, &WALK, nil, {}, 0.34, &HEART, &EYES, {1.15, 1.3}, .Through, {key = 4, landing = .Strike, late = 2, slow = true, half = true}, {{horns = QUESTION_FALL, trumpet = ANSWER_TWO, level = 1.05, blend = 0.85}}},
	{"closer", 0.88, &WALK, &HUNTED, {0.45, 0.9}, 0.42, &WALK, &CLOSER, {1.0, 1.4}, .Cut, {key = 4, landing = .Strike, late = 2, rest = 2, slow = true, half = true}, {{horns = THREAT, level = 0.95}}},
	// Threes. The drums go over to the strings' other count.
	{"the drums turn to three", 0.86, &THREE, nil, {}, 0.3, &THREE, &SLIDE, {1.2, 1.3}, .Through, {key = 4, landing = .Strike, drum_bars = 5, late = 1}, {}},
	{"the question in three", 0.88, &THREE_TURN, nil, {}, 0.34, &THREE, &ROUND, {1.15, 1.25}, .Through, {key = 4, landing = .Vanish}, {{horns = QUESTION_THREE, level = 1.0}}},
	{"horns fall; stairs climb", 0.9, &THREE_TURN, &SLIDE, {0.55, 0.75}, 0.4, &THREE, &STAIRS, {1.3, 1.45}, .Through, {key = 4, landing = .Strike, late = 1}, {{horns = THREE_FALL, level = 1.0}}},
	{"strings climb alone; then horns", 0.93, &THREE_TURN, &ROUND, {1.0, 1.25}, 0.48, &THREE_TURN, &SLIDE, {0.7, 0.85}, .Through, {key = 4}, {{horns = CLIMB, trumpet = CLIMB, at = 16, level = 1.15, blend = 0.75}}},
	{"all in three, then two low notes", 0.97, &THREE_ROLL, &SLIDE, {0.85, 1.0}, 0, nil, &TWO_LOW, {1.25, 1.4}, .Cut, {key = 4, landing = .Strike, rest = 2}, {{horns = THREE_FALL, trumpet = THREE_FALL, level = 1.2, blend = 0.8, up = 12}}},
	// The run. Bb minor, and the strings steal the gallop.
	{"strings gallop, no drums", 0, nil, nil, {}, 0, nil, &HUNTED, {0.8, 1.0}, .Through, {key = -4, run = {&RUN_STILL, &RUN_CREEP}, run_level = {1.3, 1.1}}, {}},
	{"bones join; sigh", 0.74, &BONES, nil, {}, 0, nil, &SIGH, {1.15, 1.3}, .Clean, {key = -4, landing = .Strike, run = {&RUN_STILL, nil}, run_level = {0.8, 0}}, {{horns = SEAM_ONE, level = 0.7}}},
	{"the question at a gallop; fall", 0.86, &PLAIN, nil, {}, 0.28, &PLAIN, &FALL, {1.2, 1.35}, .Through, {key = -4, landing = .Strike, late = 1, run = {&RUN_STILL, &RUN_HOME}, run_level = {0.7, 0.6}}, {{horns = QUESTION, trumpet = ANSWER_FALL, level = 1.05, blend = 0.85}}},
	{"wide arc at a gallop; horns over mirror", 0.9, &TRADE, &WIDE, {1.0, 1.25}, 0.36, &TURN, &MIRROR, {0.7, 0.8}, .Through, {key = -4, run = {&RUN_HOME, &RUN_MIRROR}, run_level = {0.6, 0.75}}, {{horns = CLIMB, at = 16, level = 1.05}}},
	{"harmony; two notes", 0.94, &RUNS, &SIGH, {0.55, 0.75}, 0.45, &TURN, &TWO_SIGH, {1.35, 1.5}, .Clean, {key = -4, landing = .Strike, late = 1}, {{horns = QUESTION_HIGH, trumpet = HIGH_ABOVE, level = 1.1, blend = 0.9}}},
	{"the second summit", 0.98, &ROLLS, &FALL, {0.75, 0.95}, 0.62, &ROLLS, &REACH, {1.4, 1.55}, .Cut, {key = -4, landing = .Strike, late = 1, string_beats = 20, rest = 4, run = {&RUN_HOME, &RUN_HOME}, run_level = {0.6, 0.8}}, {{horns = QUESTION_FALL, trumpet = FALL_ABOVE, level = 1.2, blend = 0.95}, {horns = CLIMB, at = 16, level = 1.0, hold = 3.8}}},
	// First light. No drums. Bb turns major, and the sun comes up on D.
	{"one note, warm; smile", 0, nil, &ONE_MAJOR, {0.7, 0.7}, 0, nil, &SMILE, {0.9, 1.05}, .Through, {key = -4}, {{horns = QUESTION_MAJOR, at = 16, level = 0.5, players = 1}}},
	{"dawn; two notes up", 0, nil, &DAWN, {0.95, 1.05}, 0, nil, &TWO_LEAP, {1.0, 0.85}, .Clean, {key = -4, string_beats = 20}, {}},
	{"the sun on D", 0, nil, &DAWN, {0.9, 1.15}, 0, nil, &SMILE, {1.2, 1.35}, .Clean, {string_beats = 20}, {{horns = QUESTION_MAJOR, trumpet = ANSWER_FALL, level = 0.85, blend = 0.8}}},
	{"clouds: the star, and a far horn", 0.5, &BONES, nil, {}, 0, nil, &STAR, {0.95, 0.95}, .Cross, {landing = .Vanish, early = 4}, {{horns = SEAM_TWO, level = 0.5, far = true}}},
	// The last hunt. Home in D minor, with everything learned on the way.
	{"hunted again, at full speed", 0.76, &STALK, &HUNTED, {0.3, 0.7}, 0.28, &PLAIN, &CLOSER, {1.1, 1.3}, .Through, {landing = .Strike, late = 1}, {{horns = THREAT, level = 0.75}}},
	{"three", 0.84, &THREE_TURN, nil, {}, 0.38, &THREE, &ROUND, {1.2, 1.3}, .Cut, {landing = .Vanish, string_beats = 12}, {{horns = QUESTION_THREE, trumpet = ANSWER_TWO, level = 1.05, blend = 0.85}}},
	{"three against four, out loud", 0.88, &TURN, &SIGH, {0.5, 0.7}, 0.44, &TURN, &WIDE, {1.35, 1.5}, .Through, {landing = .Strike, late = 1, cross = &THREE}, {{horns = QUESTION_HIGH, trumpet = HIGH_ABOVE, level = 1.1, blend = 0.9}, {horns = GALLOP, at = 16, level = 0.65}}},
	{"new ground at a gallop; horns climb", 0.92, &RUNS, &GROUND, {1.2, 1.35}, 0.5, &TURN, &FALL, {0.75, 0.9}, .Through, {run = {nil, &RUN_HOME}, run_level = {0, .7}}, {{horns = GALLOP, level = 0.55}, {horns = CLIMB, at = 16, level = 1.15}}},
	{"mirror; two notes", 0.95, &TRADE, &MIRROR, {1.15, 1.3}, 0.56, &RUNS, &TWO_DROP, {1.4, 1.5}, .Through, {landing = .Strike, late = 1, run = {&RUN_MIRROR, nil}, run_level = {0.65, 0}}, {{horns = QUESTION_LOW, level = 0.7}}},
	{"the question chases itself; reach", 1.0, &ROLLS, &WIDE, {0.8, 0.95}, 0.7, &ROLLS, &REACH, {1.4, 1.6}, .Cut, {landing = .Strike, late = 1, string_beats = 20, rest = 4}, {{horns = QUESTION, level = 1.2}, {trumpet = CHASE, at = 4, level = 1.1, blend = 0.8, up = 12}, {horns = CLIMB, at = 16, level = 1.0, hold = 3.8}}},
	// Together. The unison goes round the star's three keys and comes home in the major.
	{"unison in D", 1.06, &BLAZE, &HOME, {1.0, 1.1}, 0.84, &ROLLS, &SLIDE, {1.4, 1.5}, .Through, {landing = .Strike, late = 1, cross = &THREE}, {{horns = QUESTION, trumpet = QUESTION, level = 1.25, blend = 0.85, players = 4}}},
	{"unison in Bb", 1.07, &BLAZE, &WIDE, {1.1, 1.2}, 0.88, &THREE_ROLL, &STAIRS, {1.45, 1.55}, .Through, {key = -4, landing = .Strike, late = 1, run = {&RUN_HOME, nil}, run_level = {0.8, 0}}, {{horns = GALLOP, trumpet = GALLOP, level = 1.25, blend = 0.8, players = 4}}},
	{"unison in F#, and a stop", 1.09, &ROLLS, &HOME, {1.1, 1.2}, 0.94, &BLAZE, &REACH, {1.5, 1.6}, .Cut, {key = 4, rest = 4}, {{horns = QUESTION, trumpet = QUESTION, level = 1.3, blend = 0.85, players = 4}, {horns = CLIMB, trumpet = CLIMB, at = 16, level = 1.1, blend = 0.8, players = 4}}},
	{"one last look", 0, nil, &STAR_ONE, {0.95, 0.95}, 0.55, &ROLLS, &SIGH, {1.0, 1.5}, .Through, {late = 1, string_beats = 20}, {{horns = CALL_TWO, level = 0.6, players = 1}, {horns = CALL_ONE, at = 16, level = 0.9}}},
	{"together, in the major", 1.15, &BLAZE, &SMILE, {1.35, 1.45}, 1.1, &BLAZE, &DAWN, {1.55, 1.7}, .Cut, {landing = .Strike, string_beats = 20, open = true, cross = &THREE, run = {&RUN_SMILE, &RUN_DAWN}, run_level = {0.9, 1.0}}, {{horns = QUESTION_MAJOR, trumpet = QUESTION_MAJOR, level = 1.35, blend = 0.8, players = 4, up = 12}, {horns = CLIMB, trumpet = CLIMB, at = 16, level = 1.35, blend = 0.8, players = 4, up = 12, hold = 4}}},
}

// The timpani plays the strings' roots when they're there, otherwise D, D, D, A.
play_drums :: proc(line: ^Line, top, level, send: f64, roots: [4]f64, front: bool, first, count: int, landing: Landing, h: Handoff) {
	tune := math.pow(2, f64(h.key) / 12)
	for bar in first ..< count {
		at := top + f64(bar) * BAR
		// Extra bars go before the line at the front, and repeat its last bar under the strings.
		k := front && count > 4 ? max(0, bar - (count - 4)) : h.slow && !front ? bar % 4 : min(bar, 3)
		// A slow phrase stays on each root for twice as long.
		root := roots[h.slow && !front ? min(bar / 2, 3) : k]
		// Lean into the end of the phrase.
		lean := level * (1 + .07 * f64(k))
		final := bar == count - 1
		part := line[k]
		slots := len(part) == 12 ? 12 : 16
		if landing == .Strike && final && len(part) >= 12 do part = part[:slots - 2] // leave a hole for the hit
		drum_bar(at, part, lean, send, landing == .Vanish && final ? .22 : 1, slots, h.half)
		if h.half && bar % 2 == 1 do continue
		strike(timpani, at, .50 * lean * 1.1, .1, front ? .5 : .7, in_range(root * tune))
		// The wood block means the drums are at the front.
		if front || level > .8 do strike(wood_block, at, .45 * min(1, level * 1.15), -.15, .45, tune)
	}
}

// Keep the timpani within an octave of its low D.
in_range :: proc(root: f64) -> f64 {return root > 1.95 ? root / 2 : root}

// One hard hit on the strings' first beat, tuned to their root, with the hall wide open behind it.
hard_strike :: proc(at, level, root: f64, key := 0) {
	tune := math.pow(2, f64(key) / 12)
	strike(boom, at, 1.15 * level, 0, .45)
	strike(giant, at, 1.10 * level, 0, .5)
	strike(odaiko, at, 1.05 * level, -.05, .55)
	strike(timpani, at, .95 * level, .1, .9, in_range(root * tune))
	strike(shime, at, .50 * level, .15, .8)
	strike(wood_block, at, .65 * level, -.15, .8, tune)
	for p in 0 ..< 4 do strike(nagado, at + .002 * f64(p), .50 * level, -.75 + .5 * f64(p), .6, 1 + .035 * (f64(p) - 1.5))
}

HOME_ROOTS :: [4]f64{1, 1, 1, 1.498} // D, D, D, A

// ---- Hall ----

// Eight delay lines feeding each other through a Householder mix, with the highs dying first.
reverb :: proc(seconds: f64) {
	lengths := [8]int{1693, 1987, 2281, 2579, 2903, 3251, 3607, 3943}
	lines: [8][]f64
	gain: [8]f64
	for n, k in lengths {
		lines[k] = make([]f64, n)
		gain[k] = math.pow(10, -3 * f64(n) / RATE / seconds)
	}
	defer for l in lines do delete(l)
	low: [8]f64
	pre := int(.028 * RATE)
	hp: Frame
	for i in 0 ..< len(dry) {
		feed := i >= pre ? hall[i - pre] : Frame{}
		// Keep the drums' deepest rumble out of the hall.
		hp += .014 * (feed - hp)
		feed -= hp
		out: [8]f64
		sum: f64
		for l, k in lines {
			low[k] += .42 * (l[i % len(l)] - low[k])
			out[k] = low[k] * gain[k]
			sum += out[k]
		}
		for l, k in lines do l[i % len(l)] = out[k] - sum / 4 + feed[k % 2] * .35
		dry[i] += .5 * Frame{out[0] - out[2] + out[4] - out[6], out[1] - out[3] + out[5] - out[7]}
	}
}

LEAD_IN :: .15 // room for the first hit's early players

Job :: struct {
	number, start: int, // the section, counted from 1, and its first frame
	dry, hall:     []Frame,
}

render_section :: proc(job: ^Job) {
	SPILL :: 12.0 // seconds for ringing notes and long drums to die away in
	s := ARC[job.number - 1]
	h := s.hand
	frames := int((LEAD_IN + section_beats(s) * BEAT + SPILL) * RATE)
	dry, hall = make([]Frame, frames), make([]Frame, frames)
	rng = NOISE_SEED * u64(2 * job.number + 1)

	top := LEAD_IN
	sky := top + f64(drum_bars(h)) * BAR
	four_before := sky - 4 * BAR
	home := s.over != nil ? s.over.roots : HOME_ROOTS
	if h.open do hard_strike(top, s.drums > 1 ? .85 : .9, 1, h.key) // with a full band behind it, less is enough
	if s.line != nil do play_drums(s.line, top, s.drums, .18, home, true, 0, drum_bars(h), h.landing, h)
	if h.cross != nil {
		for bar in 0 ..< 4 {
			part := h.cross[bar]
			slots := len(part)
			if h.landing == .Strike && bar == 3 do part = part[:slots - 2]
			drum_bar(four_before + f64(bar) * BAR, part, .5 * s.drums, .3, 1, slots, true)
		}
	}
	if s.over != nil do phrase(s.over, four_before, .Through, s.creep[0], s.creep[1], key = h.key)
	if h.landing == .Strike do hard_strike(sky, clamp(s.drums, .85, 1.1), s.strings.roots[0], h.key)
	if s.under > 0 do play_drums(s.under_line, sky, s.under, .5 - .3 * min(1, s.under), s.strings.roots, false, h.late, int(string_beats(h) / 4), .Open, h)
	// After a strike the strings wait half a beat, so the hit is heard alone.
	early := h.landing == .Strike ? -.5 : h.early
	phrase(s.strings, sky, s.ending, s.swell[0], s.swell[1], string_beats(h), early, h.slow, h.key)
	if h.run[0] != nil do play_run(h.run[0], four_before, h.run_level[0], h.key, 0, h.landing == .Strike ? 15.5 : 16)
	if h.run[1] != nil do play_run(h.run[1], sky, h.run_level[1], h.key, h.landing == .Strike ? 2 : 0)
	for c in s.calls do play_call(c, four_before, h.key)
	job.dry, job.hall = dry, hall
}

// The final landing: an open D, or everything on D major.
land :: proc(at: f64, major: bool) {
	for d in ([3]Drum{giant, odaiko, timpani}) do strike(d, at, .6, 0, .4)
	strike(wood_block, at, .45, -.15, .45)
	for n in ([5]int{38, 45, 62, 69, 74}) do bow({n, 0, 5, .9, 4, f64(56 - n) / 40, 1.2}, at)
	if major {
		hard_strike(at, 1.1, 1)
		for n in ([4]int{57, 66, 78, 81}) do bow({n, 0, 7, 1, 5, f64(66 - n) / 40, 1.4}, at)
		blow(FRENCH_HORNS, {66, 0, 6.5, 1}, at)
	}
	blow(FRENCH_HORNS, {62, 0, 5, 1}, at)
	blow(TRUMPET, {74, 0, 5, .8}, at)
}

star_bell := Drum{880, 0, 1, {{1, 1, .5}, {2.76, .35, .2}, {5.4, .12, .08}}, 0, .01, 5000, .001}

// Endings the game would trigger. They can break in on any bar line, in any key.
Trigger :: enum {Catch, Time_Up}
CATCH_BEATS :: 24.0
TIME_UP_BEATS :: 11.0

// Fades everything written so far from 1 to `low` between two times, and silences the rest. What is
// already in the hall still rings.
hush :: proc(from, to, low: f64) {
	a, b := int(from * RATE), int(to * RATE)
	click := int(.03 * RATE)
	for i in a ..< len(dry) {
		gain := i < b ? math.lerp(f64(1), low, f64(i - a) / f64(b - a)) * min(1, f64(b - i) / f64(click)) : 0
		dry[i] *= gain
		hall[i] *= gain
	}
}

// The star is caught. It rings at once; on the next bar line one hit stops the hunt, and the high A
// that belongs to all three of the song's keys turns into the way home: A major, then D major.
CATCH_RISE := []Horn_Note{{57, 2.5, .25, .8}, {57, 2.75, .25, .85}, {61, 3, 1.5, .9}, {64, 4.5, 1.5, .95}, {69, 6, 1.9, 1}}
catch_star :: proc(at: f64) {
	hush(at - .5 * BEAT - .03, at - .5 * BEAT, 1)
	for n, k in ([3]f64{1, 2, 4}) do strike(star_bell, at - 2.5 * BEAT + .09 * f64(k), .22, .5 - .4 * f64(k), 1.2, n)
	hard_strike(at, 1, 1.498)
	for half in 0 ..< 2 {
		level := .55 + .5 * f64(half)
		for n in ([7]int{33, 45, 52, 57, 61, 69, 81}) {
			start := half == 0 ? .5 : 4.0
			bow({n, start, f64(4 * half + 4) - start - (half == 1 ? .5 : 0), level * .85, 4, f64(60 - n) / 40, half == 0 ? .5 : .16}, at)
		}
	}
	glint(93, at + BEAT, 6, 1.4, .5)
	drum_bar(at + BAR, "dddddddddddddd", .9, .3)
	strike(timpani, at + BAR, .55, .1, .6, 1.498)
	play_call({horns = CATCH_RISE, trumpet = CATCH_RISE, level = 1.15, blend = .7, players = 4, up = 12}, at, 0)

	home := at + 2 * BAR
	hard_strike(home, 1.05, 1)
	play_drums(&BLAZE, home, 1.1, .2, DAWN.roots, true, 0, 4, .Strike, {})
	phrase(&DAWN, home, .Cut, 1.45, 1.7, 15.5)
	play_run(&RUN_DAWN, home, .95, 0, 0, 15.5)
	play_call({horns = QUESTION_MAJOR, trumpet = QUESTION_MAJOR, level = 1.35, blend = .8, players = 4, up = 12}, home, 0)
	land(at + CATCH_BEATS * BEAT, true)
}

// The clock runs out. The hunt fades over its last bar and the downbeat never comes. A far horn asks
// the question once more, over Bb sinking to an open A, and the place for the answer stays empty.
time_up :: proc(at: f64, key: int) {
	hush(at - BAR, at, .18)
	for n in ([3]int{34, 46, 53}) do bow({in_key(n, key), .5, 3.5, .8, 4, f64(56 - n) / 40, .5}, at)
	for n in ([3]int{33, 45, 52}) do bow({in_key(n, key), 4, 6, .75, 4, f64(56 - n) / 40, .9}, at)
	question := []Horn_Note{{57, 1, 1.5, .85}, {62, 2.5, 1.5, .9}, {64, 4, 5.5, .9}}
	play_call({horns = question, level = .7, far = true}, at, key)
	glint(93 + key, at + 7 * BEAT, 3, .9, .6)
}

main :: proc() {
	out := len(os.args) > 1 ? os.args[1] : "star-hunt.wav"
	if len(os.args) > 2 && os.args[2] == "phrases" {
		slot := 5 * BAR
		frames := int((f64(len(PHRASES)) * slot + TAIL) * RATE)
		dry, hall = make([]Frame, frames), make([]Frame, frames)
		rng = NOISE_SEED
		for p, n in PHRASES {
			at := LEAD_IN + f64(n) * slot
			fmt.printfln("%d:%02d  %s", int(at) / 60, int(at) % 60, p.name)
			phrase(p, at, .Through, 1, 1)
		}
		reverb(2.3)
		write_wav(out)
		return
	}
	first, last := 1, len(ARC)
	broken := len(os.args) > 4 && (os.args[2] == "catch" || os.args[2] == "time-up")
	ending: Trigger
	stop: f64 // the beat an ending breaks in on
	if broken {
		ending = os.args[2] == "catch" ? .Catch : .Time_Up
		last = clamp(strconv.parse_int(os.args[3]) or_else 1, 1, len(ARC))
		bar := max(1, strconv.parse_int(os.args[4]) or_else 1)
		// Hear at least four bars of the song first.
		first = bar > 4 ? last : max(1, last - 1)
		stop = f64(4 * (bar - 1))
		if first < last do stop += section_beats(ARC[first - 1])
	} else {
		if len(os.args) > 2 do first = clamp(strconv.parse_int(os.args[2]) or_else 1, 1, len(ARC))
		if len(os.args) > 3 do last = clamp(strconv.parse_int(os.args[3]) or_else len(ARC), first, len(ARC))
	}

	rng = NOISE_SEED
	length: f64 // in beats
	for s in ARC[first - 1:last] do length += section_beats(s)
	if broken do length = stop + (ending == .Catch ? CATCH_BEATS : TIME_UP_BEATS)
	frames := int((LEAD_IN + length * BEAT + TAIL) * RATE)
	dry, hall = make([]Frame, frames), make([]Frame, frames)

	jobs := make([]Job, last - first + 1)
	threads := make([]^thread.Thread, len(jobs))
	beat: f64
	for &job, n in jobs {
		job.number = first + n
		s := ARC[job.number - 1]
		job.start = int(beat * BEAT * RATE)
		at, sky := job.start / RATE, int((beat + f64(4 * drum_bars(s.hand))) * BEAT)
		beat += section_beats(s)
		fmt.printfln("%d:%02d  strings %d:%02d  %2d  %-7v %s", at / 60, at % 60, sky / 60, sky % 60, job.number, s.hand.landing, s.name)
		threads[n] = thread.create_and_start_with_poly_data(&job, proc(job: ^Job) {render_section(job)})
	}
	for t, n in threads {
		thread.join(t)
		job := jobs[n]
		for i in 0 ..< min(len(job.dry), frames - job.start) {
			dry[job.start + i] += job.dry[i]
			hall[job.start + i] += job.hall[i]
		}
		delete(job.dry)
		delete(job.hall)
	}
	if broken {
		at := LEAD_IN + stop * BEAT
		if ending == .Catch do catch_star(at)
		else do time_up(at, ARC[last - 1].hand.key)
	} else if last == PART_ONE || last == len(ARC) {
		// Part one lands on an open D, and the whole song on D major.
		land(LEAD_IN + length * BEAT, last == len(ARC))
	}
	reverb(2.3)
	write_wav(out)
}

write_wav :: proc(out: string) {
	// Leave headroom, so the loudest sections still punch.
	MASTER :: .75
	for &f in dry do f *= MASTER
	loudest: f64
	for f in dry do loudest = max(loudest, abs(math.tanh(f.x)), abs(math.tanh(f.y)))
	bytes := len(dry) * 4
	h: [dynamic]u8
	le :: proc(h: ^[dynamic]u8, v: u32, n: int) {for i in 0 ..< n do append(h, u8(v >> uint(8 * i)))}
	append(&h, "RIFF"); le(&h, u32(36 + bytes), 4)
	append(&h, "WAVEfmt "); le(&h, 16, 4)
	le(&h, 1, 2); le(&h, 2, 2); le(&h, RATE, 4); le(&h, RATE * 4, 4); le(&h, 4, 2); le(&h, 16, 2)
	append(&h, "data"); le(&h, u32(bytes), 4)
	for f in dry do for x in f do le(&h, u32(i32(.89 * 32767 * math.tanh(x) / loudest)), 2)
	if err := os.write_entire_file(out, h[:]); err != nil {
		fmt.eprintln("can't write", out, err)
		os.exit(1)
	}
	fmt.println("wrote", out)
}
