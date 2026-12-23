// Star Hunt, draft 3. Four bars of galloping taiko and timpani with a wood block on the ones, then four bars of long strings,
// three times over: A (Open Sky), B (One Star), A' (Still Running: A with the drums far away).
//
//	odin run tools/starhunt -o:speed -- build/star-hunt.wav [picks|flipped|quick] [laps]
//
// picks    A stops cleanly, B's star rings on over the drums, A' swells and is cut off by them
// flipped  the other way round: A and A' land inside the drums, B stops cleanly
// quick    picks, with the strings' three-against-four going round twice as fast
//
// A standalone stereo preview with its own voices. It isn't a game Song yet.
package starhunt

import "core:fmt"
import "core:math"
import "core:os"
import "core:strconv"

RATE :: 48000
BPM :: 146.0
BEAT :: 60.0 / BPM
BAR :: 4 * BEAT
SECTION_BARS :: 8 // four of drums, four of strings
LAP_BARS :: 3 * SECTION_BARS
TAIL :: 5.0 // seconds left to ring after the last pass

Frame :: [2]f64

// Each instrument plays into `dry`, and sends a share of itself to the hall.
dry, hall: []Frame

rng: u64 = 0x5741_5248_554E_5401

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
	for m, k in d.modes do phases[k] = random() * .25
	lp := 1 - math.exp(-math.TAU * d.slap_tone / RATE)
	low, low2: f64
	for i in 0 ..< int(longest * 7 * RATE) {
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
		put(start + i, level * x * min(1, t / d.attack), gains, send)
	}
}

// One bar of 1 &uh 2 &uh 3 &uh 4 &uh: sixteenths 0, 2 and 3 of every beat.
gallop :: proc(bar_at, level: f64, send: f64) {
	accents := [4]f64{1, .80, .90, .84}
	for beat in 0 ..< 4 {
		for s in ([3]int{0, 2, 3}) {
			at := bar_at + (f64(beat) + f64(s) / 4) * BEAT
			// The two pickups push into the next beat.
			force := s == 0 ? accents[beat] : s == 2 ? .50 : .62
			if s == 0 do strike(odaiko, at + .002 * random(), .40 * level * force, -.05, send)
			// The giant only marks the halves of the bar, so it doesn't blur the gallop.
			if s == 0 && beat % 2 == 0 do strike(giant, at, .52 * level * (beat == 0 ? 1 : .6), 0, send)
			// Four smaller drums across the stage, never quite together.
			for p in 0 ..< 4 {
				late := .004 + .006 * random()
				tune := 1 + .035 * (f64(p) - 1.5)
				strike(nagado, at + late, .24 * level * force * (1 + .15 * random()), -.75 + .5 * f64(p), send, tune)
			}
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
		start := at + n.at * BEAT - .14 + .03 * random()
		gains := pan_gains(clamp(n.pan + .22 * random(), -1, 1))
		body := [3]Peak{peak(290, 1.6), peak(520, 2), peak(2400, 1.3)}
		body_levels := [3]f64{.8, .6, .35}
		drift, l1, l2: f64
		for i in 0 ..< int((length + release * 5) * RATE) {
			t := f64(i) / RATE
			// Swell to the last quarter of the note, then lift the bow.
			env := t < attack ? math.smoothstep(0.0, 1.0, t / attack) : 1.0
			env *= .72 + .28 * min(1, t / (length * .75))
			if t > length do env *= math.exp(-(t - length) / (release * .45))
			drift += .0004 * (random() - drift)
			vib := vib_depth * math.smoothstep(.35, 1.3, t) * math.sin(math.TAU * (vib_hz * t + vib_phase))
			step := hz * math.pow(2, (cents + vib + 250 * drift) / 1200) / RATE
			phase += step
			if phase >= 1 do phase -= 1
			x := saw(phase, step) + .05 * random()
			// More bow, more edge.
			cut := (700 + 2.2 * hz) * (.55 + .75 * env)
			k := 1 - math.exp(-math.TAU * min(cut, 7000) / RATE)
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
Three :: struct {desk: Desk, notes: [3]int}
Four :: struct {desk: Desk, notes: [4]int}

BASSES :: Desk{2, .9, .55}
CELLOS :: Desk{4, 1, .4}
TENORS :: Desk{3, .85, .3}
VIOLAS :: Desk{4, .85, .05}
SECONDS :: Desk{4, .75, -.25}
FIRSTS :: Desk{6, .95, -.5}

// Dm, F, Bb, A in fours; the tune climbs A, D, E in threes, so D and E each hang over a chord change.
SKY_THREES := []Three{{FIRSTS, {69, 74, 76}}, {SECONDS, {64, 65, 69}}}
SKY_FOURS := []Four{{BASSES, {26, 29, 34, 33}}, {CELLOS, {38, 41, 46, 45}}, {TENORS, {57, 57, 53, 52}}, {VIOLAS, {62, 60, 62, 61}}}
// The roles swap: the bass falls D, Bb, F# in threes, and the middle moves in fours. One high A holds.
STAR_THREES := []Three{{BASSES, {38, 34, 30}}, {CELLOS, {50, 46, 42}}}
STAR_FOURS := []Four{{VIOLAS, {64, 65, 62, 61}}, {TENORS, {53, 50, 57, 54}}}

Ending :: enum {
	Clean, // off a beat early, so the drums come in to an empty room
	Cut,   // swell all the way, and stop dead on the drums' downbeat
	Cross, // land on the drums' downbeat and ring over their first two bars
}

BEATS :: 16.0 // in the four string bars

phrase :: proc(threes: []Three, fours: []Four, at: f64, turns: int, ending: Ending) {
	stop, release := BEATS, .55
	if ending == .Clean do stop, release = BEATS - 1, .28
	if ending == .Cut do release = .16
	push := ending == .Cut ? 1.4 : 1.0
	span := BEATS / f64(turns)
	for turn in 0 ..< turns {
		play :: proc(desk: Desk, note: int, at, from, to, stop, release, push: f64) {
			last := to > stop - .01
			bow({note, from, min(to, stop) - from, desk.level * (last ? push : 1), desk.players, desk.pan, last ? release : .55}, at)
		}
		base := f64(turn) * span
		for v in threes {
			notes := v.notes
			for n, k in notes do play(v.desk, n, at, base + f64(k) * span / 3, base + f64(k + 1) * span / 3, stop, release, push)
		}
		for v in fours {
			notes := v.notes
			for n, k in notes do play(v.desk, n, at, base + f64(k) * span / 4, base + f64(k + 1) * span / 4, stop, release, push)
		}
	}
}

open_sky :: proc(at: f64, turns: int, ending: Ending) {
	phrase(SKY_THREES, SKY_FOURS, at, turns, ending)
	glint(88, at + 2 * BEAT, 5, .8, .6)
	glint(93, at + 9 * BEAT, 5, .7, -.7)
	if ending == .Cross { // the A chord comes home to an open D
		bow({74, BEATS, 7, .75, 6, -.5, 1.1}, at)
		bow({69, BEATS, 7, .6, 4, -.25, 1.1}, at)
		bow({62, BEATS, 7, .55, 4, .05, 1.1}, at)
	}
}

one_star :: proc(at: f64, turns: int, ending: Ending) {
	phrase(STAR_THREES, STAR_FOURS, at, turns, ending)
	length := ending == .Cross ? BEATS + 7 : ending == .Clean ? BEATS - 1 : BEATS
	release := ending == .Clean ? .28 : 1.1
	bow({81, 0, length, .8, 6, -.5, release}, at)
	bow({69, 0, length, .7, 4, -.3, release}, at)
	glint(93, at + 2 * BEAT, length - 3, .8, .6)
}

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

main :: proc() {
	out := len(os.args) > 1 ? os.args[1] : "star-hunt.wav"
	version := len(os.args) > 2 ? os.args[2] : "picks"
	laps := 2
	if len(os.args) > 3 do laps = strconv.parse_int(os.args[3]) or_else 2

	endings := [3]Ending{.Clean, .Cross, .Cut}
	turns := 1
	switch version {
	case "picks":
	case "flipped": endings = {.Cross, .Clean, .Cross}
	case "quick": turns = 2
	case:
		fmt.eprintln("unknown version", version)
		os.exit(1)
	}

	lead_in := .15 // room for the first hit's early players
	frames := int((lead_in + f64(laps) * LAP_BARS * BAR + TAIL) * RATE)
	dry, hall = make([]Frame, frames), make([]Frame, frames)

	for lap in 0 ..< laps do for section in 0 ..< 3 {
		top := lead_in + f64(lap * LAP_BARS + section * SECTION_BARS) * BAR
		for bar in 0 ..< 4 {
			at := top + f64(bar) * BAR
			gallop(at, .82 + .06 * f64(bar), .18)
			// Only here, not under A' strings, so the tock means the drums are at the front.
			strike(wood_block, at, .45, -.15, .45)
			// D, D, D, then an A that wants to go home.
			strike(timpani, at, .50, .1, .5, bar == 3 ? 1.498 : 1)
		}
		sky := top + 4 * BAR
		switch section {
		case 0: open_sky(sky, turns, endings[0])
		case 1: one_star(sky, turns, endings[1])
		case 2:
			open_sky(sky, turns, endings[2])
			// The hunt goes on far away, and closes in again before the loop.
			distance := [4]f64{.20, .20, .28, .42}
			roots := [4]f64{1, 1.189, 1.587, 1.498} // D, F, Bb, A
			for bar in 0 ..< 4 {
				at := sky + f64(bar) * BAR
				gallop(at, distance[bar], .5)
				strike(timpani, at, .22, .1, .7, roots[bar])
			}
		}
	}
	reverb(2.3)
	write_wav(out)
}

write_wav :: proc(out: string) {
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
