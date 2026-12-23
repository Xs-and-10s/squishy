package sticky

import "core:os"

// odin run tools/sticky -- build/sticky-h4-p1.wav float linger duet h4 p1
// Only the pipe in A' bars 2 and 3. Keep the register and gain of H4.
phrase_h4 :: proc(id: string, i,a: int) {
	notes: [2]Bar
	switch id {
	case "p1":
		// Double Take's short pair, first F F, then F# F#.
		// Match the falling answers until the second one springs up.
		notes = {
			{{1,34,.72},{3,34,.72},{6,31,1.6},{9,27,2.4},{14,26,1.1}},
			{{1,35,.72},{3,35,.72},{6,31,1.6},{9,28,1.3},{11,31,.84},{13,36,2.8}},
		}
	case "p2":
		// The Bb leans into B on the bar line. Leave space after
		// the change, then sing up to G by way of the raised fourth.
		notes = {
			{{0,34,3.8},{5,33,1.45},{7,31,2.8},{11,27,4.95}},
			{{0,28,4.6},{6,31,1.7},{8,33,1.45},{10,35,2.65},{13,36,2.88}},
		}
	case "p3":
		// Pickups in groups of three. The D anticipates the
		// second chord and carries across it. Leave beat four open.
		notes = {
			{{2,31,.76},{5,27,.78},{8,24,2.4},{12,27,.7},{15,31,2.1}},
			{{2,28,.75},{5,35,1.5},{8,36,.78},{9,35,.74},{10,33,.78},{11,31,1.55}},
		}
	case "p4":
		// P1's F pair opens the question. Stretch Bb into P2's B,
		// then answer the pair on F# near the crest of the ascent.
		notes = {
			{{1,34,.72},{3,34,.72},{6,31,1.85},{9,27,6.86}},
			{{0,28,4.6},{5,31,1.64},{7,33,1.54},{9,35,.72},{11,35,.72},{13,36,2.88}},
		}
	case: os.exit(2)
	}
	for n in notes[i] do hit(.Pipe,a+n.at,n.pitch,n.length,.19)
}
