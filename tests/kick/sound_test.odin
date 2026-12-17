// The sound vocabulary and the synth (juice pass 3).
package kick_test

import "core:math"
import "core:testing"

import game "../../src/game"

// An event's sound on its own: n s of samples.
render_event :: proc(kind: game.Buzz, scale: f32 = 1, secs: f32 = 1.8, t := game.DEFAULT_TUNING.sound) -> []f32 {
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
		testing.expectf(t, peak(tail) < 1e-3, "%v: still sounding at 1.75 s", k)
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
	air.ball.vel = {14, 18}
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

// Slow motion and water muffle the mix; the crusher makes the sound
// effects coarse, but not the beds (quiet noise crushed crackled).
@(test)
synth_muffle_and_crush :: proc(t: ^testing.T) {
	mix :: proc(bed: game.Sound_Bed, crush: f32 = 0, event := false) -> []f32 {
		sy := new(game.Synth)
		defer free(sy)
		tn := game.DEFAULT_TUNING.sound
		tn.crush = crush
		game.synth_init(sy, tn)
		sy.bed = bed
		if event do game.synth_event(sy, .Thump_Land, 1)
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
	crushed := mix({}, 1, true)
	defer delete(crushed)
	levels := map[f32]bool{}
	defer delete(levels)
	for x in crushed do levels[x] = true
	testing.expectf(t, len(levels) < 40, "a sound effect crushed to few levels (%v)", len(levels))
	bed := mix({roll = 0.15}, 1)
	defer delete(bed)
	bed_levels := map[f32]bool{}
	defer delete(bed_levels)
	for x in bed do bed_levels[x] = true
	testing.expectf(t, len(bed_levels) > 1000, "a quiet bed isn't crushed (%v levels)", len(bed_levels))
	// Beds ease in: no click on the first sample.
	testing.expect(t, abs(open[0]) < 0.01, "eases in")
}

// Mark's round 1: ice shatters like crystal (high, ringing), not like stone;
// stone breaks heavier and deeper than before.
@(test)
ice_breaks_like_crystal :: proc(t: ^testing.T) {
	ice, stone := render_event(.Break_Ice), render_event(.Break)
	defer delete(ice)
	defer delete(stone)
	testing.expectf(t, roughness(ice) > roughness(stone) * 1.5, "ice is brighter (%v vs %v)", roughness(ice), roughness(stone))
	// It rings: still sounding at 0.3 s, where stone's crunch is mostly a rumble.
	ring := ice[int(0.3 * game.SYNTH_RATE):int(0.35 * game.SYNTH_RATE)]
	testing.expectf(t, peak(ring) > 0.01, "rings (%v)", peak(ring))
	// Breaking floating ice queues the crystal sound.
	s := setup({20, 29.5})
	defer free(s)
	i := block_near(s, .Ice, {70.5, 26})
	game.take_sfx(s)
	for _ in 0 ..< 3 do game.hit_block(s, i)
	testing.expect(t, has_sfx(s, .Break_Ice) && !has_sfx(s, .Break), "ice: crystal")
}

// Landing on a dark cloud starts the rain with far thunder; the rain is
// heard in it, fainter nearby, not at all far away.
@(test)
rain_has_its_own_sound :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.take_sfx(s)
	s.ball.pos, s.ball.vel = {93, 5.4}, {}
	found := false
	for _ in 0 ..< 120 {
		game.tick(s, DT)
		if has_sfx(s, .Rain_Start) {found = true; break}
	}
	testing.expect(t, found, "thunder as it starts")
	run(s, 0.5)
	on := s.bed.rain
	testing.expectf(t, on > 0.8, "on the cloud: right by the rain (%v)", on)
	s.ball.pos, s.ball.vel = {93, 14}, {}
	s.ball.grounded = false
	game.tick(s, DT)
	testing.expectf(t, s.bed.rain > 0.9, "in it (%v)", s.bed.rain)
	s.ball.pos = {101, 14} // 6 u beside it
	game.tick(s, DT)
	testing.expectf(t, s.bed.rain > 0.1 && s.bed.rain < 0.6, "fainter beside it (%v)", s.bed.rain)
	s.ball.pos = {130, 14}
	game.tick(s, DT)
	testing.expect_value(t, s.bed.rain, f32(0))
	// The synth makes it: a hiss with drops.
	sy := new(game.Synth)
	defer free(sy)
	game.synth_init(sy, game.DEFAULT_TUNING.sound)
	sy.bed = {rain = 1}
	out := make([]f32, game.SYNTH_RATE)
	defer delete(out)
	game.synth_render(sy, out)
	testing.expectf(t, peak(out[4800:]) > 0.05, "audible (%v)", peak(out[4800:]))
}

// The music skips the bit-crusher: crushed, Dew's soft sustained notes kept
// only ~30 levels and buzzed (Mark: "like the speakers are blown").
@(test)
music_is_not_crushed :: proc(t: ^testing.T) {
	tn := game.DEFAULT_TUNING.sound
	tn.crush = 0.75
	sy := new(game.Synth)
	defer free(sy)
	game.synth_init(sy, tn)
	sy.bed = {tune = f32(game.Zone.Meadow), music = 1}
	buf := make([]f32, game.SYNTH_RATE)
	defer delete(buf)
	for _ in 0 ..< 4 do game.synth_render(sy, buf)
	seen := make(map[f32]bool)
	defer delete(seen)
	for x in buf do seen[x] = true
	testing.expectf(t, len(seen) > 1000, "smooth, not stepped (%v levels)", len(seen))
}
