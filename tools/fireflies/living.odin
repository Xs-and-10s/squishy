package fireflies

import "core:os"

// Two independent answers to the original G–Bb–D. Times are sixteenths.
// Keep the reed's entrances clear and let both patterns converge before T4.
living_lights :: proc(pattern: string, first := 0, stop := 432) {
	switch pattern {
	case "l4":
		// Let the last L2 reply ring over the pickup. L3 takes over at A.
		living_lights("l2",0,48)
		living_lights("l3",48,432)
	case "l2":
		// Pairs: a high flicker answered at a distance in the lower octave.
		near := [?]Note{
			{2,38,5},{5,34,4},{8,31,5}, {20,39,4},{22,36,5},
			{31,34,4},{34,38,5},{39,41,5},
			{57,34,4},{60,38,5},{71,31,5},
			{90,29,4},{92,34,5},{105,39,5},{109,38,5},
			{127,36,5},{130,31,5},{141,34,4},
			{155,38,6},{158,34,5},{173,31,4},{177,34,5},{194,39,5},
			{342,38,5},{345,34,4},{354,31,5},
			{369,36,4},{373,34,6},{389,39,5},{393,36,6},
			{405,38,5},{409,34,5},{416,31,5},
		}
		far := [?]Note{
			{10,26,5},{13,24,6},{26,27,5},{29,24,5},{42,22,5},
			{65,26,4},{68,22,5},{80,24,5},{84,20,4},
			{114,26,6},{118,22,4},{135,26,5},
			{147,22,6},{163,26,5},{182,29,5},{185,26,6},{196,27,4},
			{350,26,4},{358,24,5},{379,26,6},{383,22,4},{398,26,5},{420,24,5},
		}
		for n in near do if n.at >= first && n.at < stop do sound(.Bell,f64(n.at),n.p,n.len,.084)
		for n in far do if n.at >= first && n.at < stop do sound(.Bell,f64(n.at),n.p,n.len,.057)
	case "l3":
		// Long dark gaps, then a sudden cluster. Reverse the contour
		// of the opening at the end, like a distant answer across the loop.
		flights := [?]Note{
			{5,31,8},{15,36,7},{23,39,6},
			{37,29,4},{39,34,4},{41,38,4},{44,41,6},
			{72,31,6},{76,36,7},{82,39,5},
			{115,26,5},{117,29,4},{120,31,4},{124,36,7},
			{152,34,8},{166,29,6},
			{190,26,4},{193,31,4},{195,34,4},{197,39,3},
			{343,31,6},{355,39,8},{375,38,7},
			{394,39,5},{397,38,4},{399,34,4},{402,31,6},{413,24,7},
		}
		for n in flights do if n.at >= first && n.at < stop do sound(.Bell,f64(n.at),n.p,n.len,n.p>=38 ? .076 : .094)
	case: os.exit(2)
	}
}
