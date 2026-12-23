package sticky

import "core:os"

// odin run tools/sticky -- build/sticky-ripple.wav float ripple
// Only bar 14 changes. Bar 15 always opens on D over Ebmaj9.
float_transition :: proc(a: int, name: string) {
	switch name {
	case "undertone", "linger":
		// T4. Fm9, then D diminished over Bb (Bb7b9). The piano
		// touches Ab on its way up and falls to G with the inner voices.
		// Keep D in the bass under Gm7 until the Eb downbeat.
		for n in (Bar{{0,-2,3.6},{5,5,1.7},{8,3,3.8},{12,-5,3.96}}) do hit(.Bass,a+n.at,n.pitch,n.length,.31)
		for p in ([4]int{13,17,20,24}) do keys(a,p,7.7,.073)
		for n in (Bar{{0,24,2.8},{3,22,1.5},{5,20,2.7}}) do hit(.Pipe,a+n.at,n.pitch,n.length,.186)
		if name == "linger" {
			// T5: the bass leaves Bb for D while the upper chord stays put.
			// Arpeggiate up to Cb, resolving to Bb on the last eighth.
			for p in ([4]int{13,16,19,22}) do keys(a+8,p,6,.081)
			for p in ([4]int{12,15,19,22}) do keys(a+14,p,2.9,.074)
			for n in (Bar{{8,19,2.6},{10,22,1.8},{11,25,2.85},{12,28,1.97},{14,27,1.05},{15,29,1.7}}) do keys(a+n.at,n.pitch,n.length,.153)
		} else {
			for p in ([4]int{13,16,19,22}) do keys(a+8,p,4,.081)
			for p in ([4]int{12,15,19,22}) do keys(a+12,p,4.9,.074)
			for n in (Bar{{8,19,2.6},{10,22,1.8},{11,25,.94},{12,24,2.3},{13,26,2.4},{15,29,1.7}}) do keys(a+n.at,n.pitch,n.length,.153)
		}
		hit(.Kick,a,0,2,.41)
		hit(.Kick,a+6,0,1.65,.24)
		hit(.Snare,a+4,0,1,.14)
		hit(.Snare,a+8,0,1.45,.195)
		for j in ([4]int{2,6,10,14}) do hit(.Hat,a+j,0,.83,.031)
	case "ripple":
		// Fm9 – Bb13. The piano picks up the pipe's falling line,
		// turns it around and reaches C just before Slow Float's D.
		for n in (Bar{{0,-2,3.6},{5,5,1.7},{8,3,4},{14,-5,1.7}}) do hit(.Bass,a+n.at,n.pitch,n.length,.31)
		for p in ([4]int{13,17,20,24}) do keys(a,p,7.7,.073)
		for p in ([4]int{13,19,22,24}) do keys(a+8,p,7.8,.071)
		for n in (Bar{{0,24,2.8},{3,22,1.5},{5,20,2.7}}) do hit(.Pipe,a+n.at,n.pitch,n.length,.186)
		for n in (Bar{{8,19,2.8},{10,22,2.6},{12,24,2.3},{13,26,2.4},{15,29,1.7}}) do keys(a+n.at,n.pitch,n.length,.157)
		hit(.Kick,a,0,2,.41)
		hit(.Kick,a+6,0,1.65,.24)
		hit(.Snare,a+4,0,1,.14)
		hit(.Snare,a+8,0,1.45,.195)
		for j in ([4]int{2,6,10,14}) do hit(.Hat,a+j,0,.83,.031)
	case "suspense":
		// D diminished seventh: D F Ab Cb. Resolve Ab to G and Cb to Bb
		// over the held bass before D finally rises to Eb.
		hit(.Bass,a,-5,7,.326)
		hit(.Bass,a+8,-5,6.8,.28)
		for n in (Bar{{0,26,2.8},{3,25,.8},{4,24,1.8},{6,23,3.5}}) do hit(.Pipe,a+n.at,n.pitch,n.length,.18)
		for p in ([4]int{13,16,19,22}) do keys(a+6,p,6,.082)
		for p in ([4]int{12,15,19,22}) do keys(a+12,p,5,.083)
		keys(a+10,32,2,.168)
		keys(a+12,31,4,.174)
		hit(.Kick,a,0,2,.42)
		hit(.Snare,a+4,0,1.4,.24)
		hit(.Kick,a+8,0,2,.3)
		for j in ([4]int{0,2,4,6}) do hit(.Hat,a+j,0,.62,.038)
	case "skip":
		// Three clipped band hits. Leave beat 3 empty, then two Ds
		// an octave apart, with the second anticipating the downbeat.
		for j,i in ([3]int{0,3,6}) {
			hit(.Bass,a+j,i == 2 ? 3 : -5,1.26,.35)
			hit(.Kick,a+j,0,1.24,.39)
			hit(.Pipe,a+j,26-i,1.08,.19)
			for p in ([3]int{13,19,22}) do hit(.Clav,a+j,p,.78,.071)
		}
		hit(.Snare,a+6,0,1.3,.22)
		keys(a+12,19,3.8,.173)
		keys(a+14,31,1.87,.16)
	case: os.exit(2)
	}
}
