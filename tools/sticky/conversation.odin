package sticky

// odin run tools/sticky -- build/sticky-conversation.wav float linger duet
// L3 + L1. The pipe leaves the back half of its phrases to the piano.
// The piano takes the foreground in bar 3 and outlasts the pipe in F.
conversation :: proc(riffs: []Bar) {
	pipe := [?]Bar{
		{{1,31,.65},{3,31,.65},{6,24,1.7},{9,27,.75},{10,28,2}},
		{{5,22,1.4},{7,19,2.4},{11,15,.8},{12,16,2.4}},
		{{9,26,.67},{11,26,.67},{14,22,1.2}},
		{{2,33,1.5},{5,29,.8},{7,26,1.6}},
	}
	// Slow Float's D D Bb G begins on the offbeat across a bar line.
	piano := [?]Bar{
		{{10,19,2.8},{14,19,2.6}},
		{{1,15,3.4},{5,12,4},{13,19,2.7}},
		{{0,31,2.8},{4,31,2.6},{7,27,4.6},{13,24,4.5}},
		{{3,21,2.7},{7,23,4.7},{13,26,3.6}},
		{{1,24,4.3},{7,19,3.2},{12,16,4.8}},
		{{2,12,5.6}},
	}
	chords := [5][3]int{{16,22,26},{16,21,26},{15,21,26},{17,23,26},{16,22,26}}
	for phrase,i in piano {
		a := (22+i)*16
		k := i < 4 ? i : i%2
		for n in riffs[k] {
			pickup := i == 5 && n.at >= 13
			hit(.Bass,a+n.at,n.pitch,pickup ? .96 : n.length,pickup ? .32 : .36)
		}
		if i == 3 {
			for j in 0 ..< 2 do hit(.Bass,a+12+j,j-4,.72,.245)
		}
		if revised do second_half(22+i)
		for j in 0 ..< 16 {
			if revised do break
			if j == 0 || j == 6 || j == 9 || (i%2 == 1 && j == 14) do hit(.Kick,a+j,0,2,.46)
			if j == 4 || j == 12 do hit(.Snare,a+j,0,1.5,.29)
			if j == 11 do hit(.Snare,a+j,0,.7,.13)
			if j%2 == 0 || j == 7 || (j == 15 && i != 5) do hit(.Hat,a+j,0,j == 14 ? 1.25 : .43,j%4 == 2 ? .044 : .024)
		}
		if i < 4 {
			for n in pipe[i] do hit(.Pipe,a+n.at,n.pitch,n.length,.187-.012*f64(i))
		}
		for n in phrase do keys(a+n.at,n.pitch,n.length,i < 2 ? .125 : .171-.031*f64(i-2))
		if i < 5 {
			for j in ([3]int{2,7,11}) {
				if (i >= 3 && j == 11) || (i == 4 && j == 7) do continue
				for p in chords[i] do hit(.Clav,a+j,p,.77,.057-.005*f64(i))
			}
		}
	}
}
