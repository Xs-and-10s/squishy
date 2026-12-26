package fireflies

import "core:math"

// Two mixes of the same performance. Add one of these after "shallow":
//   full   laptops, headphones, trailers: quieter bells, all else untouched
//   phone  the phone's own speaker: the bass moves up to where it can play
// and "verb" to put a little room around the bells.
remix: string
bell_verb: bool

db :: proc(x: f64) -> f64 {return math.pow(10,x/20)}

// Where the band is thin, each strike stood 3 to 5 dB over everything else
// together. Take those down further than the ones inside the full band.
bell_level :: proc(at: f64) -> f64 {
	if remix == "" do return 1
	b := int(at)/12
	thin := b < 4 || b == 18 || b == 19 || b >= 32
	return db(thin ? -6 : -4)
}

// A phone gives up below about 250 Hz. Lean on the octave, twelfth and double
// octave of each bass note, and let them ring nearly as long as the note, so
// they read as a bass line and not as a click at the start.
phone_bass :: proc(t, p: f64) -> f64 {
	s := math.sin_f64
	return (.55*s(2*p)+.85*s(3*p)+.72*s(4*p)+.2*s(6*p))*math.exp_f64(-1.5*t)
}

mix_tracks :: proc() {
	phone := remix == "phone"
	level := [Voice]f64{.Reed = 1, .Harp = 1, .Bell = 1, .Warm = 1, .Bass = 1, .Pulse = 1}
	if phone {
		level[.Warm] = db(1.5)
		level[.Harp] = db(1)
		level[.Pulse] = db(5)
	}
	for track,v in tracks do for x,i in track do mix[i] += level[v]*x
	if bell_verb do add_room(tracks[.Bell],phone ? .28 : .34)
	if phone {
		// The speaker can't play this, and it would only use up headroom.
		high_pass(mix,110)
		for &x in mix do x *= db(PHONE_MAKEUP_DB)
	}
}
// Same loudness as the full mix, so the two compare fairly.
PHONE_MAKEUP_DB :: -.6

// Four damped combs and two all-passes, about 1.7 seconds long. The first
// time round only fills the tails, so the room carries across the loop.
add_room :: proc(dry: []f64, wet: f64) {
	comb_len := [4]int{1687,1931,2203,2473}
	pass_len := [2]int{269,601}
	combs: [4][2473]f64
	passes: [2][601]f64
	damp: [4]f64
	PREDELAY :: 1200
	for n in 0 ..< 2*PERIOD {
		i := n%PERIOD
		x := dry[(i+PERIOD-PREDELAY)%PERIOD]
		y := 0.0
		for &line,k in combs {
			at := n%comb_len[k]
			back := line[at]
			damp[k] += .55*(back-damp[k])
			feed := math.pow(.001,f64(comb_len[k])/(1.7*RATE))
			line[at] = x+feed*damp[k]
			y += .25*back
		}
		for &line,k in passes {
			at := n%pass_len[k]
			back := line[at]
			line[at] = y+.5*back
			y = back-.5*line[at]
		}
		if n >= PERIOD do mix[i] += wet*y
	}
}

// Second order, 12 dB an octave.
high_pass :: proc(x: []f64, hz: f64) {
	w := math.TAU*hz/RATE
	c := math.cos(w)
	a := math.sin(w)/math.sqrt(f64(2))
	b0 := (1+c)/2/(1+a)
	a1,a2 := -2*c/(1+a),(1-a)/(1+a)
	x1,x2,y1,y2: f64
	first := make([]f64,len(x))
	copy(first,x)
	for n in 0 ..< 2*len(x) {
		i := n%len(x)
		y := b0*(first[i]-2*x1+x2)-a1*y1-a2*y2
		x2,x1,y2,y1 = x1,first[i],y1,y
		if n >= len(x) do x[i] = y
	}
}
