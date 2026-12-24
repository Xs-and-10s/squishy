package fireflies

import "core:math"
import "core:os"

// odin run tools/fireflies -- build/fireflies-t1.wav t1
// Shape individual attacks in B's last three bars. Let all tails ring.
// The first downbeat of C is step 240 and is played at the original level.
transition: string

approach :: proc(v: Voice, at: f64) -> f64 {
	if !shallow do return take_gain(v,at)
	// T4 fell 6 dB and dropped the bass. Go about half as deep, and keep a
	// soft bass under it. The pulse still stops, so the breath stays.
	if v == .Bass && at >= 216 do return at >= 234 ? 1 : .55
	return math.sqrt(take_gain(v,at))
}

shallow: bool

take_gain :: proc(v: Voice, at: f64) -> f64 {
	switch transition {
	case "t1":
		// Peel back the accompaniment. The reed sings G–Bb alone.
		f := (at-204)/36
		if v == .Reed do return at >= 237 ? .64 : 1-.58*f
		if v == .Bell do return at >= 228 ? .23 : 1-.77*f
		if v == .Pulse && at >= 216 do return 0
		if at >= 228 do return 0
		return 1-.92*(at-204)/24
	case "t2":
		// Swell toward the dominant. Cut the arpeggios on beat two,
		// letting the high F# take the place of the two-note pickup.
		if at >= 233 do return v == .Bell ? .93 : 0
		return .76+.58*(at-204)/28
	case "t3":
		// The lead falls away after the Ab chord. The harp brings
		// the pulse back under the last bell and the returning pickup.
		if at < 216 do return 1-.41*(at-204)/12
		if at >= 237 && v == .Reed do return at == 237 ? .62 : .87
		if v == .Bell do return at == 233 ? .94 : .68
		if v == .Harp do return at < 228 ? .22 : .25+.86*(at-228)/10
		if v == .Warm do return .58
		return 0
	case "t4":
		// Keep the reed audible underneath the glass, especially the
		// low F# an octave below the last bell. Rise into G–Bb.
		if v == .Bell do return at == 233 ? 1.09 : .98
		if at < 216 do return 1-.35*(at-204)/12
		if v == .Reed {
			if at >= 237 do return at == 237 ? .68 : .88
			return at < 222 ? .56 : .43
		}
		if v == .Harp do return at < 228 ? .28 : .28+.72*(at-228)/10
		if v == .Warm do return .54
		return 0
	case: os.exit(2)
	}
	return 1
}
