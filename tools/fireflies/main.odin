// odin run tools/fireflies -o:speed -- build/fireflies-01.wav
package fireflies

import "core:fmt"
import "core:math"
import "core:os"
import game "../../src/game"

RATE :: game.SYNTH_RATE
STEP :: 60.0 / (66*6) // sixteenth, two dotted quarters per bar
PERIOD :: 36*12*RATE*60/(66*6)
Voice :: enum { Reed, Harp, Bell, Warm, Bass, Pulse }
mix: []f64
// With a remix each voice gets its own track. Otherwise they are all mix.
tracks: [Voice][]f64
Note :: struct { at, p: int, len: f64 }
Bar :: []Note
// Semitones above C3. Rising broken-chord notes follow the bass.
Chord :: [6]int
eb := Chord{-9,3,10,14,19,26}
ab := Chord{-4,3,8,15,19,22}
gm := Chord{-5,2,10,14,17,21}
cm := Chord{-12,3,10,14,19,22}
fm := Chord{-7,3,8,15,19,20}
bb := Chord{-2,5,10,14,20,24}
dm := Chord{-10,5,9,16,17,24}
ah := Chord{-3,3,7,12,15,19}
dom := Chord{-10,6,12,15,18,21}
score := [36]Chord{
	eb, ab, cm, bb,
	eb, {-5,3,10,14,19,22}, ab, bb, cm, gm, fm, bb,
	gm, {-7,2,10,14,17,22}, eb, {-10,5,10,14,17,22}, cm, ab, ah, dom,
	gm, {-7,2,10,14,17,21}, eb, {-5,3,10,14,19,22}, ab, ah, dom, dom,
	gm, cm, fm, bb,
	ab, {-5,3,10,14,19,22}, fm, {-2,5,8,12,15,17},
}

// Tails cross the loop boundary. Each note has its own phase and envelope.
sound :: proc(v: Voice, at: f64, pitch: int, len, amp: f64) {
	level := amp*build_gain(at)
	if v == .Bell do level *= bell_level(at)
	if transition != "" && at >= 204 && at < 240 {
		level *= approach(v,at)
		if level == 0 do return
	}
	start := int(at*STEP*RATE)
	hz := f64(game.semi(130.81278,i8(pitch)))
	dur := STEP*len
	s,ex := math.sin_f64,math.exp_f64
	track := tracks[v]
	for i in 0 ..< int(dur*RATE) {
		t := f64(i)/RATE
		p := math.TAU*t*hz
		x: f64
		switch v {
		case .Reed:
			q := p+.12*s(31*t)*min(t*2,1.0)+.8*ex(-51*t)
			x = (s(q)+.17*s(2*q)+.115*s(3*q)+.22*s(p*1.003))*(.68+.32*ex(-4*t))*min(1.0,t*33)
		case .Harp:
			x = (s(p+.72*ex(-9*t)*s(2*p))+.23*s(2.002*p))*ex(-4.1*t)
		case .Bell:
			x = (.72*s(p)+.28*s(p*1.002)+.31*s(2.71*p)*ex(-7*t)+.11*s(4.08*p)*ex(-12*t))*ex(-2.15*t)
			if sparkling do x += bell_strike(t,p)
		case .Warm:
			x = (s(p)+.55*s(.997*p)+.18*s(2*p))*min(1.0,t*3.3,(dur-t)*2.4)
		case .Bass:
			x = (s(p)+.32*s(2*p)+.09*s(3*p))*ex(-1.27*t)
			if phone_low do x += bass_overtones(t,p)
		case .Pulse:
			x = s(325*t+12*(1-ex(-42*t)))*ex(-16*t)
			if phone_low do x += pulse_knock(t)
		}
		track[(start+i)%PERIOD] += level*x*min(1.0,t*270,(dur-t)*14)
	}
}

main :: proc() {
	if len(os.args)>2 do transition = os.args[2]
	if len(os.args)>3 do performance = os.args[3]
	building = len(os.args)>7 && os.args[7]=="build"
	if len(os.args)>8 do take_options(os.args[8])
	mix = make([]f64,PERIOD)
	for &track in tracks do track = remix == "" ? mix : make([]f64,PERIOD)
	// I. G–Bb–D sparks. A. The reed stretches them into a question.
	// B. Follow the bass down. C. Climb a sixth, then wait on the dominant.
	tune := [36]Bar{
		{}, {}, {}, {{9,19,1.9},{11,22,.96}},
		{{0,26,5.5},{6,29,2.75},{9,27,2.8}},
		{{0,26,3.7},{4,22,1.8},{6,19,5}},
		{{0,24,4.5},{5,22,.95},{6,19,2.7},{9,15,2}},
		{{0,17,6.6},{9,19,1.8},{11,22,.95}},
		{{0,26,5.5},{6,31,3.8},{10,29,1.8}},
		{{0,26,5},{6,22,4.7}},
		{{0,24,3.8},{4,20,1.8},{6,19,3.8},{10,17,1.8}},
		{{0,15,5.7},{6,14,4.8}},
		{{0,19,8},{9,17,1.8},{11,14,.95}},
		{{0,10,5.6},{6,14,4.6}},
		{{0,15,3.8},{4,17,1.8},{6,19,5.7}},
		{{0,22,7.8},{9,19,2.8}},
		{{0,24,5.8},{7,26,1.95},{9,27,3.65}},
		{{1,26,2.8},{4,24,1.8},{6,19,5.7}},
		{{0,15,4.8},{6,19,3.7},{10,17,1.8}},
		{{0,18,7.8},{9,19,1.9},{11,22,.95}},
		{{0,26,4.8},{5,29,.95},{6,31,6.7}},
		{{1,29,2.85},{4,26,1.85},{6,24,3.7},{10,22,1.85}},
		{{0,26,5.5},{6,29,2.75},{9,31,2.8}},
		{{0,34,6.8},{7,31,2.6},{10,29,1.8}},
		{{0,27,3.85},{4,26,1.85},{6,24,4.8}},
		{{0,24,2.8},{3,26,2.8},{6,27,5.8}},
		{{0,27,4.8},{5,26,5.7}},
		{{0,24,3.6},{4,21,1.8},{6,18,3.7}},
		{{0,19,8.8},{9,19,1.8},{11,22,.95}},
		{{0,26,5.6},{6,27,2.8},{9,24,2.8}},
		{{0,19,4.6},{5,17,.95},{6,15,4.6}},
		{{0,14,5.7},{6,17,3.8}},
		{{0,19,8.8}}, {}, {}, {},
	}
	lights := len(os.args)>4 && os.args[4]!="air" ? os.args[4] : ""
	if lights != "" do arrange_lights(lights,tune[:],score[:])
	woods := len(os.args)>6 ? os.args[6] : "b0"
	if woods != "b0" do among_trees(woods,tune[:],score[:])
	if clear_rubs do revoice_peak(score[:])
	for c,b in score {
		a := f64(12*b)
		peak := b >= 20 && b < 27
		thin := b < 4 || b >= 32 || b == 27
		sound(.Bass,a,c[0],10.8,thin ? .149 : .209)
		if peak || (b>=12 && b<19) do sound(.Bass,a+6,c[0]+12,4.3,.098)
		// Carry the last half bar into the peak, so the level doesn't sag there.
		if shallow && b == 19 do sound(.Bass,a+6,c[0]+12,5.5,.15)
		for j in 2 ..= 4 do sound(.Warm,a,c[j],13.5,peak ? .042 : .029)
		order := [6]int{1,2,3,4,3,2}
		if b%2==1 do order = {1,3,4,5,4,3}
		if woods=="b3" && b>=12 && b<16 {
			// Two dotted quarters give way to three quarter notes.
			for k,j in ([3]int{1,3,2}) do sound(.Harp,a+4*f64(j),c[k],6,.119)
		} else {
			for k,j in order {
				if (thin && k>=4) || (b==35 && k>=3) do continue
				sound(.Harp,a+2*f64(j),c[k],5.6,j%3==0 ? .118 : .084)
			}
		}
		if !thin {
			sound(.Pulse,a,0,1.7,.173)
			if peak do sound(.Pulse,a+6,0,1.6,.119)
		}
		for n,j in tune[b] {
			level: f64 = peak ? .17 : .151
			if performance == "" {
				sound(.Reed,a+f64(n.at),n.p,n.len,level)
			} else {
				next := 24
				if j+1 < len(tune[b]) {
					next = tune[b][j+1].at
				} else if b+1 < len(tune) && len(tune[b+1]) > 0 {
					next = 12+tune[b+1][0].at
				}
				perform(b,n,next-n.at,level)
			}
		}
	}
	// Flecks of light alternate between registers. In the swell the bells
	// pick out a two-against-three rhythm across the harp's six eighths.
	flashes := [?]Note{
		{1,31,5},{4,34,5},{6,38,8},{15,36,5},{20,31,6},
		{25,31,4},{28,34,5},{30,39,7},{38,38,5},{42,29,5},
		{68,31,6},{71,26,5},{81,36,5},{89,34,5},{92,29,4},
		{116,38,6},{119,34,6},{139,26,6},{142,29,5},
		{150,26,4},{153,29,4},{156,34,6},{164,29,5},
		{175,31,4},{179,34,6},{188,29,6},{190,26,5},
		{205,31,4},{210,36,6},{223,31,5},{226,27,5},{233,30,7},
		{332,33,5},{335,30,4},{340,31,6},{344,34,6},
		{368,36,5},{372,34,6},{379,29,6},{391,31,6},{396,34,5},
		{400,38,7},{414,36,5},{418,31,5},{425,29,6},
	}
	pattern := len(os.args)>5 ? os.args[5] : "l1"
	for n in flashes {
		// Keep T4, both summits and the last bell before the seam intact.
		if pattern=="l1" || (pattern=="m1" && (n.at<WOODS_FROM || n.at>=WOODS_TO)) || (n.at>=204 && n.at<336) || n.at==425 {
			sound(.Bell,f64(n.at),n.p,n.len,.097)
		}
	}
	switch pattern {
	case "l1":
	case "m1","m2","m3": mixed_lights(pattern,woods)
	case: living_lights(pattern)
	}
	for b in 20 ..< 27 {
		c := score[b]
		if (lights == "c3" || lights == "c4" || lights == "c5a" || lights == "c5b" || lights == "c5c") && b >= 22 do continue
		for k,j in ([4]int{3,4,5,4}) do sound(.Bell,f64(b*12+j*3),c[k]+12,5,.069)
	}
	if remix != "" do mix_tracks()
	// Two quiet taps in a circular delay, so echoes also survive the seam.
	out := make([]i16,PERIOD)
	for x,i in mix {
		wet := x+.16*mix[(i+PERIOD-16311)%PERIOD]+.079*mix[(i+PERIOD-25579)%PERIOD]
		out[i] = i16(31000*math.tanh(wet*1.65))
	}
	write_wav(len(os.args)>1 ? os.args[1] : "fireflies.wav",out)
}

write_wav :: proc(out: string, samples: []i16) {
	data := len(samples) * 2
	h: [dynamic]u8
	put :: proc(h: ^[dynamic]u8, v: u32, n: int) {for i in 0 ..< n do append(h, u8(v >> uint(8 * i)))}
	append(&h, "RIFF")
	put(&h, u32(36 + data), 4)
	append(&h, "WAVEfmt ")
	put(&h, 16, 4); put(&h, 1, 2); put(&h, 1, 2)
	put(&h, game.SYNTH_RATE, 4); put(&h, game.SYNTH_RATE * 2, 4)
	put(&h, 2, 2); put(&h, 16, 2)
	append(&h, "data")
	put(&h, u32(data), 4)
	append(&h, ..([^]u8)(raw_data(samples))[:data])
	if err := os.write_entire_file(out, h[:]); err != nil {
		fmt.eprintln("can't write", out, err)
		os.exit(1)
	}
	fmt.println("wrote", out)
}
