package sticky

import "core:math"
import game "../../src/game"

// odin run tools/sticky -o:speed -- build/sticky-colors-loop.wav suite
// The first 14 bars come from high-walk. No rests between sections.
// A soft electric piano and a more percussive struck bar share the same
// fundamental. Only the latter has an inharmonic partial and short decay.
keys :: proc(at, pitch: int, steps, amp: f64, mallet := false) {
	start := int((f64(at)+.09*f64(at%2))*STEP*RATE)
	hz := f64(game.semi(98,i8(pitch)))
	dur := steps*STEP
	for i in 0 ..< min(int(dur*RATE),len(mix)-start) {
		t := f64(i)/RATE
		p := math.TAU*hz*t
		s, exp := math.sin_f64, math.exp_f64
		x: f64
		if mallet {
			x = (s(p)+.54*s(3.97*p)*exp(-23*t)+.22*s(2*p))*exp(-8*t)
		} else {
			x = (s(p+.63*exp(-5*t)*s(2*p))+.32*s(1.004*p))*(.89+.11*s(29*t))*exp(-1.55*t)
		}
		mix[start+i] += amp*x*min(1.0,t*370,(dur-t)*25)
	}
}

play_suite :: proc(float_mix, duet: bool, riffs: []Bar, slow: string) {
	// C. A half-time backbeat on 3. Two Ds from Double Take stretched
	// over Ebmaj9, then a high answer hanging over the bar line.
	cloud := [?]Bar{
		{{0,31,2.8},{4,31,2.6},{7,27,4.6},{13,24,4.5}},
		{{3,26,2.7},{6,29,6},{14,28,2.6}},
		{{1,27,4.6},{6,22,2.5},{9,19,3},{12,26,4}},
		{{0,24,3.5},{4,21,2.5},{7,23,5}},
	}
	bed := [4][4]int{{12,15,19,22},{14,17,21,24},{8,12,15,19},{11,17,21,26}}
	cloud_roots := [4]int{-4,-2,-7,-5}
	for phrase,i in cloud {
		a := (14+i)*16
		root := cloud_roots[i]
		if slow == "c3" {
			reverie(a,i)
		} else {
			hit(.Bass,a,root,6,.29)
			hit(.Bass,a+10,root+7,2.6,.24)
		}
		hit(.Kick,a,0,2,.37)
		hit(.Kick,a+10,0,1.7,.24)
		hit(.Snare,a+8,0,1.6,.18)
		for j in 0 ..< 4 do hit(.Hat,a+j*4+2,0,1,.026)
		if slow == "c3" do continue
		if slow == "c2" do reflections(a,i)
		for p,j in bed[i] {
			keys(a,p,11,.076)
			if slow == "c1" && i != 3 do keys(a+10+j,p+12,5,.057,true)
		}
		for n in phrase do keys(a+n.at,n.pitch,n.length,.188)
	}
	// D. Two little mallet voices chase each other. Anticipate the first
	// Bb on the last sixteenth, then run through Bb–F/A–Gm–D7.
	run := [?]Bar{
		{{0,27,1.4},{2,31,1.3},{4,34,1.2},{6,33,1.3},{8,31,2.4}},
		{{1,29,1.2},{3,26,1.3},{5,22,2},{9,24,1.6},{11,26,2.5}},
		{{0,27,1.3},{2,31,1.2},{4,34,1.2},{6,36,1.3},{8,34,2},{11,31,1.4}},
		{{0,30,2},{3,26,1.5},{6,24,1.8},{9,21,1.3},{11,23,1.4}},
	}
	if float_mix do float_return()
	if !float_mix do keys(18*16-1,26,1,.14,true)
	run_roots := [4]int{3,2,0,-5}
	run_bass := [4]int{-2,-2,-5,2}
	for phrase,i in run {
		if float_mix do break
		a := (18+i)*16
		root := run_roots[i]
		fifth := run_bass[i]
		for j in 0 ..< 4 {
			hit(.Bass,a+4*j,j%2 == 0 ? root : fifth,2.5,.275)
			hit(.Kick,a+4*j,0,1.6,.29)
			hit(.Snare,a+4*j+2,0,.78,j%2 == 1 ? .148 : .095)
			hit(.Hat,a+4*j+1,0,.48,.035)
			hit(.Hat,a+4*j+3,0,.54,.03)
		}
		for n,j in phrase {
			keys(a+n.at,n.pitch,n.length,.22,true)
			if j < 4 do hit(.Pipe,a+6+n.at,n.pitch-12,n.length,.123)
		}
		if i == 3 do hit(.Pop,a+14,0,1.3,.17)
	}
	// Render the alternative on its own bus, retaining T5's exact drum
	// noise sequence for the open hat that wraps onto the first beat.
	duet_mix: []f64
	if duet {
		original, seed := mix, sy.rng
		duet_mix = make([]f64,len(mix))
		copy(duet_mix,mix)
		mix = duet_mix
		conversation(riffs)
		mix, sy.rng = original, seed
	}
	// E. Double Take comes home. The bass borrows the hook's repeated
	// notes in the gaps. Leave a beat of air before the drum conversation.
	home := [?]Bar{
		{{0,0,2.5},{3,12,.7},{5,10,1.6},{7,7,.75},{9,0,2},{12,3,.8},{13,4,1.5},{15,7,.8}},
		{{0,0,2},{3,12,.7},{6,10,1.4},{8,7,1},{10,7,1},{13,-3,.8},{14,-2,.8},{15,-1,.8}},
		{{0,0,2.5},{3,12,.7},{5,10,1.6},{7,7,.75},{9,0,2},{12,3,.8},{13,4,1.5},{15,7,.8}},
		{{0,-5,3},{4,2,1.5},{7,7,.8},{9,5,1},{11,2,1}},
	}
	for phrase,i in home {
		a := (22+i)*16
		for n in phrase do hit(.Bass,a+n.at,n.pitch,n.length,.35)
		for n in double_take[i] do hit(.Pipe,a+n.at,n.pitch,n.length,.196)
		for j in 0 ..< 16 {
			if i == 3 && j >= 12 do break
			if j == 0 || j == 6 || j == 9 do hit(.Kick,a+j,0,2,.43)
			if j == 4 || j == 12 do hit(.Snare,a+j,0,1.4,.27)
			if j%2 == 0 do hit(.Hat,a+j,0,j%4 == 2 ? 1.15 : .46,.039)
		}
		chord := i == 3 ? [4]int{17,23,26,33} : [4]int{16,22,26,31}
		for j in ([3]int{2,7,11}) do for p in chord do hit(.Clav,a+j,p,.88,.058)
		if i == 1 {
			keys(a+9,28,1.8,.132,true)
			keys(a+11,31,1.8,.141,true)
			keys(a+14,34,1.8,.146,true)
		}
	}
	// F. Stop time, then the bass pickup into the first bar.
	a := 26*16
	for j in ([3]int{0,6,11}) {
		hit(.Kick,a+j,0,1.8,.43)
		hit(.Bass,a+j,0,1.25,.36)
		for p in ([3]int{16,22,31}) do hit(.Clav,a+j,p,.76,.091)
	}
	hit(.Pop,a+3,0,1.6,.21)
	hit(.Pop,a+9,0,1.4,.14)
	for j in ([6]int{16,19,22,24,26,27}) do hit(.Snare,a+j,0,1,j%4 == 0 ? .24 : .112)
	for j in 0 ..< 3 do hit(.Bass,a+29+j,j-3,.96,.32)
	// A last open hat rings over the seam.
	if duet do mix = duet_mix
	hit(.Hat,a+31,0,2,.04)
}
