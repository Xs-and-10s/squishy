package sticky

// odin run tools/sticky -- build/sticky-walk.wav walk
// Move the second clav note on the existing offbeats. Keep the outer
// voices short, letting the moving note ring into the gaps.
walking_clav :: proc(bar, start, step: int, chord: [4]int, dorian: bool) -> bool {
	line: [3]int
	switch bar {
	case 8,12,22: line = {22,21,20} // F E Eb
	case 9,13,23: line = {19,18,19} // D C# D
	case 10,14,24: line = {19,20,21} // D Eb E
	case 11: line = {22,21,19}
	case 15,25: line = {24,23,22} // G F# F over D
	case 16: line = {24,23,22} // G Gb F over C
	case 17: line = {21,20,19} // E Eb D
	case 18: line = {19,20,21}
	case 19: line = {22,23,24}
	case: return false
	}
	// odin run tools/sticky -- build/sticky-high-walk.wav high-walk
	// Leave Bb in the lower voice over G and C. Lead into E natural
	// chromatically, avoiding a sustained Eb or F# against the minor chords.
	if dorian {
		switch bar {
		case 12,14: line = revised ? {22,19,21} : {22,21,19} // F D E (E under the pipe's held F rubs) : F E D
		case 13,18: line = {19,20,21} // D Eb E
		case 15: line = {24,22,21} // G F E
		case 16: line = {24,23,22} // G Gb F
		case 17: line = {21,19,17} // E D C
		case 19: line = {21,22,24} // E F G
		}
	}
	// start is the bar's place in the arrangement. The suite skips two bars,
	// so bar*16 is two bars late there.
	at := start+step
	for p,i in chord {
		if i == 1 {
			n := line[step == 2 ? 0 : step == 7 ? 1 : 2]
			hit(.Clav,at,n,2.6,.146)
		} else {
			hit(.Clav,at,p,step == 7 ? 1.4 : .58,.058)
		}
	}
	return true
}
