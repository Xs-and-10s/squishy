// Sticky Business, draft 1. Preview with odin run tools/sticky -- build/sticky-business.wav
package sticky

import "core:fmt"
import "core:math"
import "core:os"
import game "../../src/game"

RATE :: game.SYNTH_RATE
STEP :: 15.0 / 104
Voice :: enum {Bass, Clav, Pipe, Kick, Snare, Hat, Pop, Stick, Shaker}
Note :: struct { at, pitch: int, length: f64 }
Bar :: []Note
mix: []f64
sy: game.Synth
// The four changes of 2026-12-23. See revised.odin.
revised: bool

// G2 is zero. Delay alternate sixteenths slightly.
hit :: proc(v: Voice, step, pitch: int, length, level: f64, delay: f64 = 0) {
	start := int((f64(step) + 0.09*f64(step%2))*STEP*RATE)+int(delay*RATE)
	hz := f64(game.semi(98, i8(pitch)))
	dur := length*STEP
	previous: f64
	for i in 0 ..< min(int(dur*RATE), len(mix)-start) {
		t := f64(i)/RATE
		p := math.TAU*hz*t
		s, exp := math.sin_f64, math.exp_f64
		x: f64
		switch v {
		case .Bass:
			// The string snaps sharp, then settles. The buzz dies before the fundamental.
			q := p + 0.95*(1-exp(-95*t))
			x = (s(q+0.74*exp(-17*t)*s(2*q)) + 0.32*s(2*q) + 0.22*exp(-9*t)*s(3*q))*exp(-3*t)
			// Upper harmonics, so the riff carries on a phone speaker.
			if revised do x += (.30*s(3*q)+.22*s(4*q)+.16*s(5*q)+.10*s(7*q))*exp(-7*t)
		case .Clav:
			x = (s(p + (0.3+1.6*exp(-19*t))*s(2*p)) + 0.26*s(2*p))*exp(-10*t)
		case .Pipe:
			q := p + 0.07*s(33*t) - 1.6*(1-exp(-44*t))
			x = (s(q)+0.18*s(3*q)+0.12*s(2*q))*exp(-3.5*t)
		case .Kick:
			x = s(327*t + 16*(1-exp(-51*t)))*exp(-13*t)
		case .Snare:
			x = (0.63*s(1130*t+2*(1-exp(-80*t)))*exp(-29*t) + f64(game.noise(&sy))*exp(-20*t))
		case .Hat:
			x = (s(40213*t+2*s(17322*t))+s(51823*t)+f64(game.noise(&sy)))*exp(-4*t/dur)
		case .Pop:
			x = s(1120*t + 25*exp(-38*t) + 0.5*s(100*t))*exp(-16*t)
		case .Stick:
			x = (.8*s(3250*t)+.55*s(5170*t)+.41*s(9110*t))*exp(-58*t)+.6*f64(game.noise(&sy))*exp(-175*t)
		case .Shaker:
			grain := f64(game.noise(&sy))
			x = (grain-previous)*min(1.0,t*100)*exp(-3*t/dur)
			previous = grain
		}
		mix[start+i] += level*x*min(1.0,t*650,(dur-t)*90)
	}
}

main :: proc() {
	game.synth_init(&sy, game.DEFAULT_TUNING.sound)
	float_mix := len(os.args) > 2 && os.args[2] == "float"
	study := len(os.args) > 5 ? os.args[5] : ""
	kit := len(os.args) > 8 ? os.args[8] : "r1"
	revised = len(os.args) > 9 && (os.args[9] == "revised" || os.args[9] == "revised-hint")
	suite := float_mix || (len(os.args) > 2 && os.args[2] == "suite")
	combined := suite || (len(os.args) > 2 && os.args[2] == "high-walk")
	walk := combined || (len(os.args) > 2 && os.args[2] == "walk")
	high := combined || (len(os.args) > 2 && os.args[2] == "high")
	pivot := high || (len(os.args) > 2 && os.args[2] == "pivot")
	register := high ? 12 : 0
	dorian := pivot || (len(os.args) > 2 && os.args[2] == "dorian")
	extended := walk || dorian || (len(os.args) > 2 && os.args[2] == "aab")
	bars := extended ? 28 : 24
	mix = make([]f64, bars*16*15*RATE/104+RATE)
	// Two-bar question, an octave slap and a chromatic walk back to G.
	riffs := [?]Bar{
		{{0,0,2.5},{3,12,0.7},{5,10,1.6},{7,7,0.75},{9,0,2},{12,3,0.8},{13,4,1.5},{15,7,0.8}},
		{{0,0,2},{3,12,0.7},{6,10,1.4},{8,7,2.4},{11,5,0.8},{13,-3,0.8},{14,-2,0.8},{15,-1,0.8}},
		{{0,-7,2.6},{3,5,0.8},{6,3,1.7},{9,0,2},{12,2,0.8},{14,3,1.5}},
		{{0,-5,3},{4,2,1.5},{7,7,0.8},{9,5,1},{11,2,1},{14,-2,0.7},{15,-1,0.7}},
	}
	hook := [?]Bar{
		{{6,19,1.4},{8,22,0.8},{9,24,2.4},{13,27,0.7},{14,26,1.6}},
		{{2,24,1.6},{5,22,1.4},{7,19,2.4},{11,15,0.8},{12,16,2.5}},
		{{2,17,1.4},{5,19,1.7},{8,22,3.4},{12,24,1.5},{14,22,1.6}},
		{{0,21,3.5},{5,19,1.5},{7,18,1.6},{10,14,1.6},{13,17,1.4}},
	}
	chords := [4][4]int{{16,22,26,31},{16,22,24,29},{15,19,26,29},{18,24,27,33}}
	// odin run tools/sticky -- build/sticky-dorian.wav dorian
	// Gm9, Gm6/9, C13, Dm9. Keep E natural against Bb.
	modal_chords := [4][4]int{{15,22,26,31},{15,21,26,31},{15,21,26,29},{17,24,26,33}}
	for section_bar in 0 ..< bars {
		if suite && section_bar == 14 do break
		bar := suite && section_bar >= 2 ? section_bar+2 : section_bar
		turned := dorian && bar >= 12 && bar < 20
		// Repeat the backing of bars 5–8 for the new phrase.
		b := extended && bar >= 8 ? bar-4 : bar
		a := 16*section_bar
		if float_mix && section_bar == 13 {
			if len(os.args) > 3 {
				float_transition(a,os.args[3])
			} else {
				float_pickup(a)
			}
			continue
		}
		bridge := b >= 12 && b < 16
		brk := b == 16 || b == 17
		k := b%2
		if bridge do k = b == 15 ? 3 : 2
		if b == 11 || b == 21 do k = 3
		reharmonize := study != "" && section_bar >= 7 && section_bar <= 8
		if reharmonize {
			harmony_study(study,section_bar-7,a)
		}
		for n in riffs[k] {
			if reharmonize do break
			if n.length == 0 || b == 17 || (b == 23 && n.at >= 9) do continue
			// Approach the minor third from A in place of Bb to B.
			lower := turned && k == 0 && (n.at == 12 || n.at == 13)
			hit(.Bass,a+n.at,n.pitch-(lower ? 1 : 0),n.length,0.36)
		}
		// Advance the original noise sequence even on alternate takes.
		// This keeps the exact same samples from T5 onward.
		alternate := float_mix && kit != "r1"
		volume: f64 = alternate ? 0 : 1
		for j in 0 ..< 16 {
			if b == 23 && j >= 9 do break
			if j == 0 || j == 6 || j == 9 || (b%2 == 1 && j == 14) do hit(.Kick,a+j,0,2,0.46*volume)
			if j == 4 || j == 12 do hit(.Snare,a+j,0,1.5,0.29*volume)
			if j == 11 || (b == 17 && j >= 13) do hit(.Snare,a+j,0,0.7,0.13*volume)
			if j%2 == 0 || j == 7 || j == 15 do hit(.Hat,a+j,0,j == 14 ? 1.25 : 0.43,(j%4 == 2 ? 0.044 : 0.024)*volume)
		}
		if alternate do drummer(kit, section_bar)
		if b >= 2 && !brk {
			for j in ([3]int{2,7,11}) {
				if float_mix && bar >= 8 && bar < 12 {
					if j == 2 && !reharmonize do second_reply(bar-8,a)
					continue
				}
				if b == 23 && j > 7 do continue
				voicing := turned ? modal_chords[k] : chords[k]
				if walk && walking_clav(bar,revised ? a : bar*16,j,voicing,turned) do continue
				for p in voicing do hit(.Clav,a+j,p, j == 7 ? 1.4 : 0.58,0.058)
			}
		}
		if b >= 4 && !brk && b < 22 {
			// odin run tools/sticky -- build/sticky-pivot.wav pivot
			// Continue Double Take's D with C–B, then land on Bb before
			// Cat Burglar's C#–D–E–F. The rising bass moves against the lead.
			if pivot && bar == 11 {
				hit(.Pipe,a+12,17+register,.86,.19)
				hit(.Pipe,a+13,16+register,2.9,.19)
			}
			if pivot && bar == 12 do hit(.Pipe,a,15+register,2.9,.19)
			if extended && bar >= 8 && bar < 12 {
				for n in second_take[bar-8] {
					if reharmonize do break
					p := high && bar == 11 && n.at >= 8 ? (n.at == 8 ? 26 : 31) : n.pitch
					hit(.Pipe,a+n.at,p,n.length,0.19)
				}
			} else if len(os.args) > 2 {
				for n in variation((walk || dorian) ? "aab" : os.args[2], b) {
					// Lower the exposed B. Retain the passing B in C–B–Bb–A.
					pitch := turned && bar == 13 && n.pitch == 28 ? 27 : n.pitch
					hit(.Pipe,a+n.at,pitch,n.length,0.19)
					if b >= 18 || bridge do hit(.Pipe,a+n.at,pitch-12,n.length,0.087)
				}
			} else {
			h := bridge ? (b == 15 ? 3 : 2) : (b%2)
			if k == 3 do h = 3
			for n in hook[h] {
				if n.length == 0 do continue
				lift := (b == 9 || b == 19) && n.at >= 11 ? 7 : 0
				hit(.Pipe,a+n.at,n.pitch+lift,n.length,0.19)
				if b >= 18 || bridge do hit(.Pipe,a+n.at,n.pitch+lift-12,n.length,0.087)
			}
			}
		}
		if b%4 == 3 || brk do hit(.Pop,a+10,0,1.3,0.18)
		if extended do accents(bar,a-bar*16,volume)
	}
	if suite {
		duet := float_mix && len(os.args) > 4 && os.args[3] == "linger" && os.args[4] == "duet"
		slow := len(os.args) > 7 ? os.args[7] : "c1"
		play_suite(float_mix, duet, riffs[:], slow)
		if revised && os.args[9] == "revised-hint" do hook_hint()
		// Fold note tails over the seam, with no ending chord or padding.
		period := bars*16*15*RATE/104
		for x,i in mix[period:] do mix[i] += x
		mix = mix[:period]
	} else {
		hit(.Bass,bars*16,0,5,0.4)
		hit(.Kick,bars*16,0,2,0.44)
		for p in chords[0] do hit(.Clav,bars*16,p,4,0.08)
	}
	gain: f64 = revised ? REVISED_GAIN*31500 : 31500
	samples := make([]i16,len(mix))
	for x,i in mix do samples[i] = i16(gain*math.tanh(1.45*x))
	write_wav(len(os.args)>1 ? os.args[1] : "sticky-business.wav",samples)
}

write_wav :: proc(out: string, samples: []i16) {
	data := len(samples) * 2
	h: [dynamic]u8
	put :: proc(h: ^[dynamic]u8, v: u32, n: int) {for i in 0 ..< n do append(h, u8(v >> uint(8 * i)))}
	append(&h, "RIFF")
	put(&h, u32(36 + data), 4)
	append(&h, "WAVEfmt ")
	put(&h, 16, 4); put(&h, 1, 2); put(&h, 1, 2)
	put(&h, game.SYNTH_RATE, 4); put(&h, game.SYNTH_RATE * 2, 4)
	put(&h, 2, 2); put(&h, 16, 2)
	append(&h, "data")
	put(&h, u32(data), 4)
	append(&h, ..([^]u8)(raw_data(samples))[:data])
	if err := os.write_entire_file(out, h[:]); err != nil {
		fmt.eprintln("can't write", out, err)
		os.exit(1)
	}
	fmt.println("wrote", out)
}
