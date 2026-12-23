package sticky

import "core:math"
import game "../../src/game"

// odin run tools/sticky -- build/sticky-c2.wav float linger duet h4 p2 c2
// Soft struck glass. Keep the high partial short and let the pair of
// slightly detuned fundamentals ring through the piano's next attack.
glass :: proc(at, pitch: int, steps, amp: f64) {
	start := int((f64(at)+.09*f64(at%2))*STEP*RATE)
	hz := f64(game.semi(98,i8(pitch)))
	dur := steps*STEP
	for i in 0 ..< int(dur*RATE) {
		t := f64(i)/RATE
		p := math.TAU*hz*t
		s,exp := math.sin_f64,math.exp_f64
		x := .72*s(p)+.28*s(1.003*p)+.33*exp(-10*t)*s(2.71*p)
		mix[start+i] += amp*x*exp(-3.4*t)*min(1.0,t*450,(dur-t)*16)
	}
}

// C2. Replace the mallet rolls with an answer that inverts the lead's
// downward motion, then echoes the opening repeated D over D9.
reflections :: proc(a,i: int) {
	answers := [?]Bar{
		{{9,34,3.8},{12,36,5.5},{15,39,4.6}},
		{{1,38,3.8},{9,36,4.2},{12,33,5}},
		{{4,31,3.6},{7,34,3.6},{10,36,6}},
		{{2,33,4.5},{6,31,3.3},{10,31,3.2},{13,35,2.9}},
	}
	for n in answers[i] do glass(a+n.at,n.pitch,n.length,i==3 ? .081 : .092)
}

// C3. Ebmaj9 – Abmaj9 – Am7b5 – D7(b9). The bass slips up
// chromatically from Ab to A. G falls to F# inside the last chord.
reverie :: proc(a,i: int) {
	chords := [4][4]int{{12,15,19,22},{12,15,17,20},{12,17,20,26},{11,17,20,26}}
	roots := [?]Bar{
		{{0,-4,6.6},{9,-2,2.4},{12,0,3.8}},
		{{0,1,7.5},{9,5,2.6},{13,3,2.6}},
		{{0,2,6.5},{8,0,2.8},{12,-4,3.4}},
		{{0,-5,6.8},{9,2,2.4},{13,-1,2.9}},
	}
	lead := [?]Bar{
		{{0,31,3.6},{4,31,6.3},{11,36,6.8}},
		{{3,34,4.3},{8,32,6.8},{15,31,4.5}},
		{{4,29,5.3},{10,24,4.5}},
		{{0,27,3.8},{4,26,3.6},{8,23,7.8}},
	}
	for n,j in roots[i] do hit(.Bass,a+n.at,n.pitch,n.length,j==0 ? .282 : .218)
	for p,j in chords[i] {
		keys(a,p,13,.068)
		if j < 3 do keys(a+8+2*j,p+12,i == 3 ? 3.9 : 5,.06)
	}
	for n in lead[i] do keys(a+n.at,n.pitch,n.length,.188)
}
