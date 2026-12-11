// The sound vocabulary and the synth (juice pass 3).
package kick_test

import "core:math"
import "core:testing"

import game "../../src/game"

// An event's sound on its own: n s of samples.
render_event :: proc(kind: game.Buzz, scale: f32 = 1, secs: f32 = 0.8, t := game.DEFAULT_TUNING.sound) -> []f32 {
	sy := new(game.Synth)
	defer free(sy)
	game.synth_init(sy, t)
	game.synth_event(sy, kind, scale)
	out := make([]f32, int(secs * game.SYNTH_RATE))
	game.synth_render(sy, out)
	return out
}

peak :: proc(xs: []f32) -> f32 {
	p: f32
	for x in xs do p = max(p, abs(x))
	return p
}

// How much high end: the mean step between samples.
roughness :: proc(xs: []f32) -> f32 {
	r: f32
	for i in 1 ..< len(xs) do r += abs(xs[i] - xs[i - 1])
	return r / f32(len(xs))
}

has_sfx :: proc(s: ^game.State, kind: game.Buzz) -> bool {
	for e in s.sfx[:s.sfx_n] do if e.kind == kind do return true
	return false
}

// Every event makes a sound: audible, never past full scale, and over soon.
@(test)
every_event_has_a_sound :: proc(t: ^testing.T) {
	for k in game.Buzz {
		out := render_event(k)
		defer delete(out)
		p := peak(out)
		testing.expectf(t, p > 0.02, "%v: silent (%v)", k, p)
		testing.expectf(t, p <= 1 && !math.is_nan(p), "%v: clips (%v)", k, p)
		tail := out[len(out) - 2400:]
		testing.expectf(t, peak(tail) < 1e-3, "%v: still sounding at 0.75 s", k)
	}
}

// The everyday ones all sound different (their voices differ).
@(test)
everyday_sounds_differ :: proc(t: ^testing.T) {
	voices :: proc(kind: game.Buzz) -> [game.MAX_VOICES]game.Voice {
		sy := new(game.Synth)
		defer free(sy)
		game.synth_init(sy, game.DEFAULT_TUNING.sound)
		game.synth_event(sy, kind)
		return sy.voices
	}
	kinds := []game.Buzz{.Land, .Jump, .Double_Jump, .Wall_Jump, .Kick, .Enemy_Hit, .Enemy_Bounce, .Hang, .Hang_Move, .Dash, .Thump_Land, .Hurt, .Splat, .Spring, .Bumper, .Break, .Switch, .Plate, .Checkpoint}
	for a, i in kinds do for b in kinds[i + 1:] {
		testing.expectf(t, voices(a) != voices(b), "%v and %v sound the same", a, b)
	}
	// A hard landing is louder than a soft one.
	soft, hard := render_event(.Land, 0.2), render_event(.Land, 1)
	defer delete(soft)
	defer delete(hard)
	testing.expect(t, peak(hard) > peak(soft) * 1.5, "hard landings land harder")
}

// buzz queues the sound; sounds off queues nothing.
@(test)
buzz_queues_sound :: proc(t: ^testing.T) {
	s := new(game.State)
	defer free(s)
	game.init(s, game.DEFAULT_TUNING)
	game.buzz(s, .Spring, 0.5)
	q := game.take_sfx(s)
	testing.expect(t, len(q) == 1 && q[0].kind == .Spring && q[0].scale == 0.5, "queued")
	testing.expect(t, len(game.take_sfx(s)) == 0, "taken")
	s.tuning.sounds = false
	game.buzz(s, .Spring)
	testing.expect(t, len(game.take_sfx(s)) == 0, "off: nothing")
	// Haptics off doesn't silence sounds.
	s.tuning.sounds, s.tuning.haptics = true, false
	game.buzz(s, .Jump)
	testing.expect(t, len(game.take_sfx(s)) == 1, "sound without haptics")
}

// A real thumb's jump queues the jump's bloop, and the landing its thud.
@(test)
phone_jump_sounds :: proc(t: ^testing.T) {
	s := phone({50, 29.5})
	defer free(s)
	game.take_sfx(s)
	th := thumb_down(s, 1, ball_pt(s) + {60, 200})
	thumb_stroke(&th, dir_deg(-90) * 120, 1)
	thumb_up(&th)
	testing.expect(t, has_sfx(s, .Jump), "jump")
	game.take_sfx(s)
	for _ in 0 ..< 240 {
		thumb_frame(s)
		if has_sfx(s, .Land) do break
	}
	testing.expect(t, has_sfx(s, .Land), "land")
}

// The beds follow the game: rolling (louder the faster), ice (a hiss
// instead), air rushing past a fast fall, the Hang Tap's drone, water.
@(test)
phone_beds_follow_the_game :: proc(t: ^testing.T) {
	s := phone({32, 29.5})
	defer free(s)
	testing.expect(t, s.bed == {}, "at rest: quiet")
	mv := thumb_down(s, 1, ball_pt(s) + {200, 150})
	for _ in 0 ..< 6 do thumb_frame(s)
	slow := s.bed.roll
	for _ in 0 ..< 30 do thumb_frame(s)
	testing.expectf(t, s.bed.roll > slow && s.bed.roll > 0.3, "rolling, louder at speed (%v, %v)", slow, s.bed.roll)
	thumb_up(&mv)

	ice := phone({67, 29.5})
	defer free(ice)
	ice.ball.vel.x = 8
	thumb_frame(ice)
	testing.expectf(t, ice.bed.roll_ice > 0.3 && ice.bed.roll == 0, "ice hisses (%v)", ice.bed)

	air := phone_air()
	defer free(air)
	air.ball.vel = {0, 18}
	thumb_frame(air)
	testing.expectf(t, air.bed.air > 0.3, "air rushing past (%v)", air.bed.air)
	band := thumb_down(air, 2, ball_pt(air))
	for _ in 0 ..< 10 do thumb_frame(air)
	testing.expect(t, air.ball.hang_t > 0 && air.bed.hang == 1, "hang drone")
	thumb_up(&band)

	wet := setup({-30, 20})
	defer free(wet)
	run(wet, 0.1)
	testing.expect(t, wet.ball.in_water && wet.bed.water == 1, "underwater")
}

// Slow motion and water muffle the mix; the crusher makes it coarse.
@(test)
synth_muffle_and_crush :: proc(t: ^testing.T) {
	mix :: proc(bed: game.Sound_Bed, crush: f32 = 0) -> []f32 {
		sy := new(game.Synth)
		defer free(sy)
		tn := game.DEFAULT_TUNING.sound
		tn.crush = crush
		game.synth_init(sy, tn)
		sy.bed = bed
		out := make([]f32, game.SYNTH_RATE / 2)
		game.synth_render(sy, out)
		return out
	}
	open := mix({air = 1})
	slow := mix({air = 1, hang = 1})
	wet := mix({air = 1, water = 1})
	defer delete(open)
	defer delete(slow)
	defer delete(wet)
	testing.expectf(t, roughness(slow) < roughness(open) * 0.8, "slow motion muffles (%v vs %v)", roughness(slow), roughness(open))
	testing.expectf(t, roughness(wet[4800:]) < roughness(open[4800:]), "water muffles")
	crushed := mix({air = 1}, 1)
	defer delete(crushed)
	levels := map[f32]bool{}
	defer delete(levels)
	for x in crushed do levels[x] = true
	testing.expectf(t, len(levels) < 40, "crushed to few levels (%v)", len(levels))
	// Beds ease in: no click on the first sample.
	testing.expect(t, abs(open[0]) < 0.01, "eases in")
}
