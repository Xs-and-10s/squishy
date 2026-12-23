package sticky

import "core:os"

// odin run tools/sticky -- build/sticky-new-2.wav float linger duet h4 p4 c2 3344 revised-hint
// Mark's four changes (2026-12-23): B's clavinet in its own bars, a brighter
// bass, the loop's drummer through C' and D, and a hint of the hook at the
// loop point (revised-hint: every loop but the first). Without the last
// argument, everything renders exactly as before.

// Match the loudness of the old mix, now that the bass has more harmonics.
REVISED_GAIN :: 0.963

// C' and D. B's drummer (the pattern's last digit) stays on. C' still builds
// from half time: the backbeat on 3, then ghosts on 2 and 4, then the full kit.
second_half :: proc(bar: int) {
	pattern := os.args[8]
	if bar >= 20 {
		drummer(pattern,bar)
		return
	}
	seed := sy.rng
	defer sy.rng = seed
	kit := pattern[len(pattern)-1]
	voice: Voice = kit == '3' || kit == '5' ? .Stick : .Snare
	a := bar*16
	hit(.Kick,a,0,2,.38)
	hit(.Kick,a+10,0,1.7,.31)
	hit(voice,a+8,0,voice == .Stick ? .77 : 1.6,voice == .Stick ? .235 : .18)
	if bar == 19 {
		hit(.Kick,a+6,0,1.6,.3)
		for j in ([2]int{4,12}) do hit(voice,a+j,0,.7,voice == .Stick ? .1 : .075)
	}
	for j in 0 ..< 8 {
		if bar == 18 && j%2 == 0 do continue
		switch kit {
		case '3': hit(.Shaker,a+j*2,0,.78,.085)
		case '4': hit(.Hat,a+j*2,0,j == 5 ? 1.66 : .5,j == 5 ? .045 : .03)
		case '5': if j%2 == 1 do hit(.Hat,a+j*2,0,.72,.024)
		case: hit(.Hat,a+j*2,0,.76,.027)
		}
	}
}

// The hook's two Ds, quiet and alone, two bars before Double Take plays them.
hook_hint :: proc() {
	for at in ([2]int{1,3}) do hit(.Pipe,at,31,.65,.085)
}
