package fireflies

import "core:math"
import "core:os"
import "core:strings"

// odin run tools/fireflies -- build/fireflies-v2-4.wav t4 r4 c5c m3 b1 build
// python3 tools/fireflies/six_loops.py renders the whole rotation.

// m1, m2 and m3 are L1, L2 and L3, except in the four bars among the trees.
// B1 to B3 change the chords there. L1 and L2 have a G and a D that rub
// against B2's Gb major and Eb minor, so L3 plays that part in all of them.
// Its F over B1's F# bass becomes a D.
WOODS_FROM :: 144
WOODS_TO :: 192

mixed_lights :: proc(pattern, trees: string) {
	switch pattern {
	case "m2","m3":
		id := pattern == "m2" ? "l2" : "l3"
		living_lights(id,0,WOODS_FROM)
		living_lights(id,WOODS_TO,432)
	}
	if trees == "b1" {
		living_lights("l3",WOODS_FROM,166)
		sound(.Bell,166,26,6,.094)
		living_lights("l3",167,WOODS_TO)
	} else {
		living_lights("l3",WOODS_FROM,WOODS_TO)
	}
}

// The peak used to arrive at full level. Start under it, grow through three
// bars into the high D (step 281), then ease back to the old level.
building: bool
PEAK_START_DB :: -3.2
PEAK_TOP_DB :: 1.2

build_gain :: proc(at: f64) -> f64 {
	if !building || at < 240 || at >= 300 do return 1
	db: f64
	switch {
	case at < 281: db = PEAK_START_DB+(PEAK_TOP_DB-PEAK_START_DB)*(at-240)/41
	case at < 288: db = PEAK_TOP_DB
	case:          db = PEAK_TOP_DB*(300-at)/12
	}
	return math.pow(10,db/20)
}

// Options after "build", joined by commas: low, clear, spark, shallow,
// then a mix from remix.odin: full or phone, and verb.
phone_low, clear_rubs, sparkling: bool

take_options :: proc(list: string) {
	rest := list
	for option in strings.split_iterator(&rest,",") {
		switch option {
		case "low":   phone_low = true
		case "clear": clear_rubs = true
		case "spark": sparkling = true
		case "shallow": shallow = true
		case "full","phone": remix = option
		case "verb": bell_verb = true
		case: os.exit(2)
		}
	}
}

// Phone speakers play little below about 300 Hz, and the bass fundamentals
// are 65 to 117 Hz. The ear fills in the missing note from its overtones.
// The fifth one is left out: it is a major third, sour over the minor chords.
bass_overtones :: proc(t, p: f64) -> f64 {
	s := math.sin_f64
	if remix == "phone" do return phone_bass(t,p)
	return (.2*s(2*p)+.53*s(3*p)+.45*s(4*p)+.15*s(6*p))*math.exp_f64(-2.1*t)
}

// The pulse settles at 52 Hz. A short knock an octave or two up carries it.
pulse_knock :: proc(t: f64) -> f64 {
	return .7*math.sin_f64(math.TAU*311*t+3*(1-math.exp_f64(-60*t)))*math.exp_f64(-34*t)
}

// High partials that die within a tenth of a second, so only the strike shines.
bell_strike :: proc(t, p: f64) -> f64 {
	s,ex := math.sin_f64,math.exp_f64
	if remix != "" do return .25*s(5.4*p)*ex(-24*t)+.13*s(8.93*p)*ex(-38*t)
	return .5*s(5.4*p)*ex(-24*t)+.27*s(8.93*p)*ex(-38*t)
}

// Bar 24: the pad's A sat a minor ninth under the lead's high Bb. Use G.
// Bar 25: the pad's C sat a semitone under the low reed's Db. Use F.
revoice_peak :: proc(chords: []Chord) {
	chords[23] = {-10,5,10,17,19,24}
	chords[24] = {-11,5,8,15,17,20}
}
