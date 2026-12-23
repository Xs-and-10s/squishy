package sticky

// odin run tools/sticky -- build/sticky-aab.wav aab
// Keep the two Ds. Turn the blues inflection upwards, sequence the
// repeated notes up to F, then descend to meet Cat Burglar's low F#.
second_take := [4]Bar{
	{{1,31,.65},{3,31,.65},{6,24,1.7},{9,27,.75},{10,28,1.3},{12,31,.8},{14,33,1.4}},
	{{1,34,2.6},{5,33,.7},{6,31,1.4},{9,29,2.4},{14,26,.8}},
	{{1,34,.65},{3,34,.65},{6,31,1.5},{8,33,.8},{9,34,.8},{10,36,2.6},{14,31,.8}},
	{{1,29,1.5},{4,26,.8},{5,24,1.8},{8,22,.8},{10,19,2.2}},
}

accents :: proc(bar: int, offset := 0, volume: f64 = 1) {
	a := bar*16 + offset
	// A few light hat pickups. Leave the next downbeat to the bass.
	if bar == 8 || bar == 10 || bar == 22 || bar == 24 {
		hit(.Hat,a+3,0,.48,.028)
		hit(.Hat,a+11,0,.52,.033)
	}
	if bar == 11 || bar == 19 {
		hit(.Snare,a+13,0,.6,.09)
		hit(.Snare,a+14,0,.7,.15)
		hit(.Hat,a+15,0,1.35,.054)
	}
	// A spare clav answer in the rests. Bring it back above the reprise.
	switch bar {
	case 16,18:
		hit(.Clav,a+5,31,.72,.112)
		hit(.Clav,a+6,34,.7,.094)
	case 17:
		hit(.Clav,a+11,34,.7,.10)
		hit(.Clav,a+12,31,.8,.09)
	case 23:
		hit(.Clav,a+9,31,.74,.12)
		hit(.Clav,a+10,34,.75,.10)
	case 25:
		hit(.Clav,a+8,33,.7,.11)
		hit(.Clav,a+9,30,.7,.10)
	}
}
