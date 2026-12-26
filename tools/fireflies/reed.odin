package fireflies

import "core:math"
import "core:os"
import game "../../src/game"

// odin run tools/fireflies -- build/fireflies-r1-clean.wav t4 r1
// Append "air" to reproduce the original noisy articulation studies.
// Keep the same fingering and T4 dynamics. Shape the space between notes.
performance: string
air_seed: u32 = 425
connected: bool
last_pitch: int

perform :: proc(b: int, n: Note, gap: int, level: f64) {
	at := b*12+n.at
	amp := level*build_gain(f64(at))
	if transition != "" && at >= 204 && at < 240 do amp *= approach(.Reed,f64(at))
	peak := b>=20 && b<27
	pickup := at==45 || at==93 || at==237 || at==345
	ending := f64(gap)-n.len>1.1 || at==138 || at==188 || at==282 || at==330
	short := n.len<2.1
	join := connected && !pickup
	slur := !ending && gap<=9
	attack, release, depth, air, edge, swell := .058,.115,8.0,.038,.14,.15
	offset := 0.0
	style := performance
	if performance == "r4" {
		style = b >= 12 && b < 30 ? "r3" : "r1"
		if at == 45 || at == 47 || at == 77 || at == 93 || at == 95 || at == 130 do style = "r2"
	}
	switch style {
	case "r1":
		// Long line, a light onset and a late, shallow vibrato.
		amp *= .98
	case "r2":
		// Tongue the offbeats. Lean into the dotted quarters.
		attack,release,depth,air,edge,swell = .019,.067,5,.065,.24,.035
		amp *= n.at%6==0 ? 1.1 : .92
		slur = slur && short && n.at%3!=0
		join = join && n.at%6!=0
	case "r3":
		// Quiet entrance, broad sustained notes and a brighter crest in C.
		attack,release,depth,air,edge,swell = .085,.16,16,.083,.115,.39
		amp *= peak ? 1.04 : .89
		if peak do edge = .2
		if !join && !pickup do offset = .012
		if performance == "r4" && b >= 28 {
			t := f64(at-336)/24
			swell -= .24*t
			depth -= 8*t
			amp *= 1+.1*t
			release -= .045*t
		}
	case: os.exit(2)
	}
	// The filtered noise was audible as a raspy layer on every attack.
	// Leave the pitched voice, dynamics and articulation alone.
	if len(os.args) <= 4 || os.args[4] != "air" do air = 0
	if pickup do amp *= .82
	if short {
		attack *= .47
		amp *= .94
	}
	if join do attack = .024
	dur := n.len*STEP
	if slur {
		dur = f64(gap)*STEP+.024
		release = .05
	} else if style == "r2" {
		dur *= short ? .79 : .9
	}
	if ending do release = min(dur*.48,release*1.6)
	release = min(release,dur*.44)
	hz := f64(game.semi(130.81278,i8(n.p)))
	start := int((f64(at)*STEP+offset)*RATE)
	bend := join && abs(last_pitch-n.p)<=3 ? f64(last_pitch-n.p)*.012 : -.008
	if style == "r2" do bend *= .35
	phase, fast, slow := 0.0,0.0,0.0
	s,ex := math.sin_f64,math.exp_f64
	for i in 0 ..< int(dur*RATE) {
		t := f64(i)/RATE
		u := t/dur
		air_seed = air_seed*1664525+1013904223
		noise := f64(air_seed)/2147483648.0-1
		fast += .47*(noise-fast)
		slow += .135*(noise-slow)
		vib := min(1.0,max(0.0,(t-.21)*3.2))*s(29.7*t+1.7*t*t+.38*f64(b))
		phase += math.TAU*hz/RATE*(1+bend*ex(-58*t)+depth*.0005776*vib)
		pressure := .79+.18*ex(-6*t)+swell*s(math.PI*u)-.12*u
		if ending do pressure *= 1-.28*u*u
		if style == "r2" do pressure += .27*ex(-20*t)
		envelope := min(1.0,t/attack,(dur-t)/release)
		envelope *= envelope*(3-2*envelope)
		tone := s(phase)+edge*pressure*s(2*phase)+.118*s(3*phase)+.105*s(phase*1.002)
		breath := (fast-slow)*air*(1+2.7*ex(-14*t))
		tracks[.Reed][start+i] += amp*pressure*envelope*(tone+breath)
	}
	last_pitch,connected = n.p,slur
}
