package fireflies

import "core:os"

// odin run tools/fireflies -- build/fireflies-c1.wav t4 r4 c1
// The outer bars of the section still lead from T4 into Afterglow.
arrange_lights :: proc(id:string, tune:[]Bar, chords:[]Chord) {
	switch id {
	case "c5a","c5b","c5c":
		original := [3]Bar{tune[22],tune[23],tune[24]}
		arrange_lights(id == "c5a" ? "c4-ab" : "c4", tune, chords)
		tune[22] = original[0]
		if id == "c5a" {
			// Keep every C0 lead note. Abmaj9 lets its passing D
			// ring as a #11. Move to C4's Cm9 on the next downbeat.
			tune[23],tune[24] = original[1],original[2]
			chords[24] = ab
		} else if id == "c5b" {
			// Give Bb its downbeat alone. The upper line enters
			// one eighth later, sustaining D as the main voice falls to G.
			tune[23] = original[1]
			for n in (Bar{{2,36,2.7},{5,38,5.1},{10,34,1.95}}) {
				at := f64(276+n.at)
				sound(.Warm,at,n.p,n.len,.048)
				sound(.Reed,at,n.p,n.len,.058)
			}
		} else {
			// C0's D–F–G–Bb grows into C4's C–D. On the way
			// down, return the original G–F–Eb to the lower reed.
			tune[23] = double_crest
			for n in (Bar{{7,19,2.8},{10,17,1.9},{12,15,4.2}}) {
				sound(.Reed,f64(276+n.at),n.p,n.len,.076)
			}
		}
	case "c4","c4-ab":
		// C2's rising bass and chromatic descent, C3's crest and bells.
		arrange_lights("c2",tune,chords)
		arrange_lights("c3",tune,chords)
		// Keep G as a floating #11 over Db, then settle through F and Eb.
		tune[24] = lights_line_4
		// C1's answer turns down as the lead rises. Give the bells the
		// second half of bar four, then follow Db–C in the lower octave.
		answer := [?]Bar{
			{{6,14,3.7},{10,17,2}},
			{{0,19,5.7},{6,21,2.8},{9,22,3}},
			{{0,19,5.7},{6,15,2.8},{9,14,3}},
			{{0,17,5.8}},
			{{3,id == "c4-ab" ? 15 : 13,7.5}},
			{{0,12,5.6},{6,19,5.8}},
			{{0,21,4.8},{5,18,5.9}},
		}
		for line,i in answer {
			for n in line {
				at := f64(240+12*i+n.at)
				sound(.Reed,at,n.p,n.len,i<3 ? .08 : .061)
				sound(.Warm,at,n.p,n.len,.029)
			}
		}
	case "c1":
		// A lower voice enters a dotted beat behind the high reed.
		// Rise against the falling theme, then sing in harmony at the crest.
		answer := [?]Bar{
			{{6,14,3.7},{10,17,2}},
			{{0,19,5.7},{6,21,2.8},{9,22,3}},
			{{0,19,5.7},{6,22,2.8},{9,26,3}},
			{{0,27,6.8},{7,26,2.7},{10,22,2}},
			{{0,20,5.7},{6,19,3.7},{10,15,1.9}},
			{{0,15,3},{3,17,3},{6,19,5.8}},
			{{0,21,4.8},{5,18,5.9}},
		}
		for line,i in answer {
			for n in line {
				at := f64(240+12*i+n.at)
				sound(.Reed,at,n.p,n.len,.081)
				sound(.Warm,at,n.p,n.len,.036)
			}
		}
	case "c2":
		// The bass climbs G–A–Bb. Ebmaj9/Bb gives way to Bbmaj9/D,
		// then a borrowed Dbmaj9 slides to Cm9 before the dominant.
		chords[21] = { -3,5,9,12,16,19 }
		chords[22] = { -2,3,7,14,19,21 }
		chords[23] = { -10,5,10,17,21,24 }
		chords[24] = { -11,5,8,12,15,20 }
		chords[25] = cm
		tune[24] = lights_line_0
	case "c3":
		// Let the bells wait. The reed climbs past Bb to D, then
		// the opening G–Bb–D motif spills down from the top octave.
		tune[22] = lights_line_1
		tune[23] = lights_line_2
		tune[24] = lights_line_3
		sparks := [?]Note{
			{265,31,5},{271,34,5},{274,38,6},
			{282,43,5},{285,38,4},{287,34,4},{289,31,5},
			{292,36,5},{295,39,6},{299,34,4},
			{302,31,5},{305,27,6},{310,36,5},
			{313,33,5},{317,30,7},{322,26,5},
		}
		for n in sparks do sound(.Bell,f64(n.at),n.p,n.len,.094)
	case: os.exit(2)
	}
}

lights_line_0 := Bar{{0,27,3.85},{4,25,1.85},{6,24,4.8}}

lights_line_1 := Bar{{0,26,4.7},{5,29,.96},{6,31,2.85},{9,34,2.85}}

lights_line_2 := Bar{{0,36,3.8},{4,38,5.55},{10,34,1.85}}

lights_line_3 := Bar{{0,31,5.8},{6,27,3.8},{10,24,1.85}}

lights_line_4 := Bar{{0,31,3.8},{4,29,1.85},{6,27,3.8},{10,24,1.85}}

double_crest := Bar{{0,34,2.85},{3,36,1.85},{5,38,4.8},{10,34,1.85}}
