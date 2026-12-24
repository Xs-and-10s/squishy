package fireflies

import "core:os"

// The first four bars of B vary. Return to the familiar Cm9 in bar 17
// so even the delay tails settle before T4. Keep L4's bell pitches.
shadow := [4]Bar{
	{{0,19,8},{9,17,1.8},{11,14,.95}},
	{{0,18,5.8},{6,19,3.7},{10,22,1.85}},
	{{0,26,5.7},{6,24,2.7},{9,22,2.8}},
	{{0,19,4.8},{5,16,2.8},{8,14,3.7}},
}
mirror := [4]Bar{
	{{0,19,5.8},{6,22,2.8},{9,26,2.85}},
	{{0,25,5.4},{6,22,3.8},{10,18,1.85}},
	{{0,15,6.5},{7,18,1.8},{9,22,2.8}},
	{{0,20,3.8},{4,17,1.85},{6,14,5.65}},
}
lantern := [4]Bar{
	{{0,14,2.8},{3,19,5.6}},
	{{0,17,2.8},{3,22,5.6}},
	{{0,19,2.8},{3,24,5.6}},
	{{0,22,5.65},{6,26,2.7},{9,22,2.8}},
}
among_trees :: proc(path: string, tune:[]Bar, chords:[]Chord) {
	switch path {
	case "b1":
		// Minor line cliché, G–F#–F–E, landing on Cm9.
		copy(tune[12:16],shadow[:])
		chords[13] = {-6,2,10,14,19,22}
		chords[14] = {-7,2,10,14,19,22}
		chords[15] = {-8,2,10,14,19,22}
		// The E natural falls to Eb in the lead.
	case "b2":
		// The motif tips into Gb major over Bb, then Eb minor.
		copy(tune[12:16],mirror[:])
		chords[13] = {-2,1,6,13,17,22}
		chords[14] = {-9,1,6,10,15,18}
		chords[15] = {-2,5,8,14,17,24}
	case "b3":
		// Hemiola against the 6/8 pulse. A distant reed returns
		// the last note of each call down an octave.
		copy(tune[12:16],lantern[:])
		chords[13] = {-2,5,10,14,17,24}
		chords[14] = ab
		chords[15] = {-5,2,10,14,17,22}
		for p,i in ([3]int{7,10,12}) {
			at := f64(153+i*12)
			sound(.Reed,at,p,3.7,.085)
			sound(.Warm,at,p+12,4.5,.04)
		}
	case: os.exit(2)
	}
}
