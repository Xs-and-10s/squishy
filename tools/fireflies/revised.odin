package fireflies

import "core:math"

// odin run tools/fireflies -- build/fireflies-v2-4.wav t4 r4 c5c m3 b1 build
// python3 tools/fireflies/six_loops.py renders the whole rotation.

// m1, m2 and m3 are L1, L2 and L3, except in the four bars among the trees.
// B1 to B3 change the chords there. L1 and L2 have a G and a D that rub
// against B2's Gb major and Eb minor, so L3 plays that part in all of them.
// Its F over B1's F# bass becomes a D.
WOODS_FROM :: 144
WOODS_TO :: 192

mixed_lights :: proc(pattern, trees: string) {
	switch pattern {
	case "m2","m3":
		id := pattern == "m2" ? "l2" : "l3"
		living_lights(id,0,WOODS_FROM)
		living_lights(id,WOODS_TO,432)
	}
	if trees == "b1" {
		living_lights("l3",WOODS_FROM,166)
		sound(.Bell,166,26,6,.094)
		living_lights("l3",167,WOODS_TO)
	} else {
		living_lights("l3",WOODS_FROM,WOODS_TO)
	}
}

// The peak used to arrive at full level. Start under it, grow through three
// bars into the high D (step 281), then ease back to the old level.
building: bool
PEAK_START_DB :: -3.2
PEAK_TOP_DB :: 1.2

build_gain :: proc(at: f64) -> f64 {
	if !building || at < 240 || at >= 300 do return 1
	db: f64
	switch {
	case at < 281: db = PEAK_START_DB+(PEAK_TOP_DB-PEAK_START_DB)*(at-240)/41
	case at < 288: db = PEAK_TOP_DB
	case:          db = PEAK_TOP_DB*(300-at)/12
	}
	return math.pow(10,db/20)
}
