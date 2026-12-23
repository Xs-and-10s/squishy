package sticky

// odin run tools/sticky -- build/sticky-float.wav float
// A' leaves room for two quiet, clipped replies to the repeated notes.
second_reply :: proc(i,a: int) {
	for p in ([3]int{16,22,26}) {
		hit(.Clav,a+2,p,.64,.056)
		if i != 3 do hit(.Clav,a+7,p,1.06,.052)
	}
	if i == 0 || i == 2 {
		n := i == 0 ? 19 : 22
		hit(.Clav,a+4,n,.63,.136)
		hit(.Clav,a+5,n,.63,.101)
	} else if i == 1 {
		keys(a+11,24,1.45,.115,true)
		keys(a+13,22,1.3,.098,true)
	}
}

// B's last bar: Dm9 becomes Bb7/D. Keep the chromatic melody,
// letting its Ab and G point to the third of Ebmaj9. Anticipate C's
// backbeat and pass the final D to the piano while the bass rises D–Eb.
float_pickup :: proc(a: int) {
	for n in burglar[7] do hit(.Pipe,a+n.at,n.pitch,n.length,.19)
	for n in (Bar{{0,-5,3},{4,2,1.5},{7,7,.8},{10,1,1.4},{12,3,1.2},{14,-5,1.9}}) {
		hit(.Bass,a+n.at,n.pitch,n.length,.33)
	}
	for p in ([4]int{17,24,26,33}) do hit(.Clav,a+2,p,.75,.058)
	for p in ([4]int{13,15,19,22}) do keys(a+7,p,9.7,.073)
	keys(a+12,31,3.65,.134)
	hit(.Kick,a,0,2,.44)
	hit(.Kick,a+6,0,1.7,.33)
	hit(.Snare,a+4,0,1,.115)
	hit(.Snare,a+8,0,1.6,.222)
	for j in ([5]int{0,2,6,10,14}) do hit(.Hat,a+j,0,.85,.032)
}

// C' answers D9 with Gm9. The E natural over C13 brightens into Am7,
// then a D9 turnaround restores the original groove and pickup.
float_return :: proc() {
	reply := [?]Bar{
		{{0,24,3.4},{4,24,2.6},{7,31,4.6},{13,29,3.6}},
		{{1,28,1.6},{3,27,1.6},{5,26,3.6},{10,24,3},{14,21,2}},
		{{0,26,2.8},{4,29,2.5},{7,28,2.2},{10,24,3.3}},
		{{0,26,3.2},{4,24,1.5},{6,21,1.6},{9,23,3.7}},
	}
	bass := [?]Bar{
		{{0,0,6},{10,7,2.6},{14,10,1.5}},
		{{0,-7,4.5},{6,0,1.8},{10,5,2.4},{14,3,1.5}},
		{{0,2,3},{3,14,.8},{6,9,1.6},{9,2,2},{13,0,1.8}},
		{{0,-5,3},{4,2,1.5},{7,7,.8},{9,5,1},{11,2,1},{13,-3,.78},{14,-2,.78},{15,-1,.78}},
	}
	chords := [4][4]int{{15,19,22,26},{15,19,21,26},{12,17,21,24},{11,17,21,26}}
	for phrase,i in reply {
		a := (18+i)*16
		for n in phrase do keys(a+n.at,n.pitch,n.length,.183)
		for n in bass[i] do hit(.Bass,a+n.at,n.pitch,n.length,.29+.018*f64(i))
		for p in chords[i] {
			keys(a,p,11-2*f64(i),.072-.009*f64(i))
			if i >= 1 do hit(.Clav,a+11,p,.7,.037+.006*f64(i))
			if i >= 2 do hit(.Clav,a+7,p,1.12,.052)
		}
		if i == 0 {
			keys(a+10,19,2,.095,true)
			keys(a+12,22,2,.094,true)
		}
		if i == 2 || i == 3 {
			at := i == 2 ? 13 : 12
			hit(.Pipe,a+at,31,.72,.133)
			hit(.Pipe,a+at+2,31,.72,.16)
		}
		if revised {
			second_half(18+i)
			continue
		}
		hit(.Kick,a,0,2,.38)
		hit(.Kick,a+(i<2 ? 10 : 9),0,1.7,.31)
		if i > 0 do hit(.Kick,a+6,0,1.6,.3)
		if i < 2 do hit(.Snare,a+8,0,1.6,.18)
		if i > 0 {
			for j in ([2]int{4,12}) do hit(.Snare,a+j,0,1.4,i == 1 ? .075 : .235)
		}
		for j in 0 ..< 8 {
			if i > 0 || j%2 == 1 do hit(.Hat,a+j*2,0,.76,.026+.004*f64(i))
		}
	}
}
