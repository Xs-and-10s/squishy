// Star Hunt, draft 1: four bars of galloping taiko and timpani, four bars of long strings, repeat.
//
//	odin run tools/starhunt -o:speed -- build/star-hunt.wav [open-sky|one-star|still-running] [passes]
//
// A standalone stereo preview with its own voices. It isn't a game Song yet.
package starhunt

import "core:fmt"
import "core:math"
import "core:os"
import "core:strconv"

RATE :: 48000
BPM :: 132.0
BEAT :: 60.0 / BPM
BAR :: 4 * BEAT
LOOP_BARS :: 8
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

odaiko := Drum{hz = 73.4, bend = .35, bend_time = .030, modes = BIG, slap = 1.5, slap_decay = .022, slap_tone = 2600, attack = .0015}
nagado := Drum{hz = 220, bend = .28, bend_time = .018, modes = SMALL, slap = 1.9, slap_decay = .016, slap_tone = 4200, attack = .0008}
timpani := Drum{hz = 73.4, bend = .012, bend_time = .08, modes = KETTLE, slap = .6, slap_decay = .014, slap_tone = 1200, attack = .004}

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
	attack, release := min(.55, length * .4), .55
	hz := midi_hz(f64(n.note))
	for _ in 0 ..< n.players {
		cents := 7 * random()
		vib_hz, vib_depth := 5.3 + .5 * random(), 11 + 4 * random()
		vib_phase, phase := random(), .5 + .5 * random()
		// The section leans in together, but not exactly. Start early so it speaks on the beat.
		start := at + n.at * BEAT - .09 + .03 * random()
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

// Beats count from the first string bar; four bars are 16 beats. Low strings right, violins left.
OPEN_SKY := []Long { // Dm9, then Bbmaj7#11, then Asus4 leaning on A
	{26, 0, 8, .9, 2, .55}, {38, 0, 8, 1, 4, .4}, {45, 0, 8, .8, 3, .3}, {53, 0, 8, .8, 4, .1}, {64, 0, 8, .65, 4, -.25}, {69, 0, 8, .95, 6, -.5},
	{22 + 12, 8, 4, 1, 4, .4}, {46, 8, 4, .8, 3, .3}, {53, 8, 4, .8, 4, .1}, {62, 8, 4, .7, 4, -.25}, {76, 8, 4, .95, 6, -.5},
	{33, 12, 4, 1, 4, .4}, {45, 12, 4, .8, 3, .3}, {52, 12, 4, .8, 4, .1}, {62, 12, 2, .7, 4, -.25}, {61, 14, 2, .7, 4, -.25}, {74, 12, 2, .95, 6, -.5}, {73, 14, 2, .95, 6, -.5},
}
ONE_STAR := []Long { // Dm, then F# minor, under one high A that never moves
	{26, 0, 8, .9, 2, .55}, {38, 0, 8, 1, 4, .4}, {45, 0, 8, .8, 3, .3}, {53, 0, 8, .85, 4, .1}, {62, 0, 8, .7, 4, -.25},
	{30, 8, 8, .9, 2, .55}, {42, 8, 8, 1, 4, .4}, {49, 8, 8, .8, 3, .3}, {54, 8, 8, .85, 4, .1}, {61, 8, 8, .7, 4, -.25},
	{81, 0, 16, .8, 6, -.5}, {69, 0, 16, .7, 4, -.3},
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
	version := len(os.args) > 2 ? os.args[2] : "open-sky"
	passes := 4
	if len(os.args) > 3 do passes = strconv.parse_int(os.args[3]) or_else 4

	strings_part: []Long
	switch version {
	case "open-sky", "still-running": strings_part = OPEN_SKY
	case "one-star": strings_part = ONE_STAR
	case:
		fmt.eprintln("unknown version", version)
		os.exit(1)
	}

	lead_in := .15 // room for the first hit's early players
	frames := int((lead_in + f64(passes) * LOOP_BARS * BAR + TAIL) * RATE)
	dry, hall = make([]Frame, frames), make([]Frame, frames)

	for pass in 0 ..< passes {
		top := lead_in + f64(pass) * LOOP_BARS * BAR
		for bar in 0 ..< 4 {
			at := top + f64(bar) * BAR
			gallop(at, .82 + .06 * f64(bar), .22)
			// D, D, D, then an A that wants to go home.
			strike(timpani, at, .50, .1, .5, bar == 3 ? 1.498 : 1)
		}
		sky := top + 4 * BAR
		for n in strings_part do bow(n, sky)
		glint(version == "one-star" ? 93 : 88, sky + 2 * BEAT, 5, .8, .6)
		glint(version == "one-star" ? 97 : 93, sky + 9 * BEAT, 5, .7, -.7)
		if version == "still-running" {
			// The hunt goes on far away, and closes in again before the loop.
			distance := [4]f64{.20, .16, .20, .32}
			roots := [4]f64{1, 1, 1.587, 1.498} // D, D, Bb, A
			for bar in 0 ..< 4 {
				at := sky + f64(bar) * BAR
				gallop(at, distance[bar], .6)
				strike(timpani, at, .22, .2, .8, roots[bar])
			}
		}
	}
	reverb(2.8)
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
