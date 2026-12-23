package sticky

import "core:os"

// odin run tools/sticky -- build/sticky-r2.wav float linger duet h4 p2 c3 r2
// I through the first three bars of B. T5 takes over at bar 14.
drummer :: proc(pattern: string, bar: int) {
	// Four digits select the takes for I, A, A' and B, respectively.
	kit := pattern
	if len(pattern) == 4 {
		section := bar < 2 ? 0 : bar < 6 ? 1 : bar < 10 ? 2 : 3
		switch pattern[section] {
		case '2': kit = "r2"
		case '3': kit = "r3"
		case '4': kit = "r4"
		case '5': kit = "r5"
		case: os.exit(2)
		}
	}
	seed := sy.rng
	defer sy.rng = seed
	a := bar*16
	odd := bar%2 == 1
	turn := bar == 5 || bar == 9 || bar == 21 || bar == 25
	for j in 0 ..< 16 {
		t := a+j
		back := j == 4 || j == 12
		if kit == "r2" || kit == "r3" {
			if j == 0 || j == 6 || j == 9 || (odd && j == 14) do hit(.Kick,t,0,2,.43)
		}
		switch kit {
		case "r2":
			// Pocket: 15 ms late on the backbeat, feather the pickups.
			if back do hit(.Snare,t,0,1.35,j == 4 ? .188 : .21,.015)
			if (odd && j == 7) || (!odd && j == 3) || (turn && j == 14) do hit(.Snare,t,0,.48,.076,.006)
			if j%2 == 0 do hit(.Hat,t,0,odd && j == 10 ? 1.4 : .55,j%4 == 0 ? .033 : .018,.004)
		case "r3":
			// Cross-stick: a soft wrist return between stronger shaker strokes.
			if back do hit(.Stick,t,0,.77,j == 4 ? .253 : .217,.007)
			if odd && j == 10 do hit(.Stick,t,0,.52,.087)
			if j%2 == 0 || j%4 == 3 do hit(.Shaker,t,0,.78,j%4 == 2 ? .107 : j%2 == 0 ? .069 : .038)
			if turn && j == 14 do hit(.Hat,t,0,1.42,.038)
		case "r4":
			// Offbeat: chase the octave slap and answer with a loose hat.
			if j == 0 || j == 9 || (odd && (j == 6 || j == 15)) || (!odd && (j == 3 || j == 7)) do hit(.Kick,t,0,j == 15 ? .84 : 1.65,j == 0 ? .45 : .335)
			if back do hit(.Snare,t,0,1.27,.232)
			if odd && j == 2 do hit(.Snare,t,0,.48,.084)
			if j%2 == 0 || j == 5 || j == 11 {
				open := j == (odd ? 6 : 10) || (turn && j == 14)
				hit(.Hat,t,0,open ? 1.66 : .39,open ? .053 : j%2 == 0 ? .03 : .019)
			}
		case "r5":
			// Featherweight: thin out the downbeats and let the bass supply the subdivisions.
			if j == 0 || (odd && j == 9) || (!odd && j == 6) do hit(.Kick,t,0,1.75,.34)
			if j == 12 || (odd && j == 4) do hit(.Stick,t,0,.7,.159)
			if j%4 == 2 do hit(.Hat,t,0,.72,.026)
			if turn && j == 13 do hit(.Shaker,t,0,1.3,.069)
		case: os.exit(2)
		}
	}
}
