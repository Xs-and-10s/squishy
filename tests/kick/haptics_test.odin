// The haptic vocabulary (juice pass 1).
package kick_test

import "core:testing"

import game "../../src/game"

// The pattern a buzz makes, on its own.
pattern :: proc(kind: game.Buzz, scale: f32 = 1) -> [dynamic]game.Haptic {
	s := new(game.State)
	defer free(s)
	game.init(s, game.DEFAULT_TUNING)
	game.buzz(s, kind, scale)
	out: [dynamic]game.Haptic
	for h in game.take_haptics(s) do append(&out, h)
	return out
}

same :: proc(a, b: [dynamic]game.Haptic) -> bool {
	if len(a) != len(b) do return false
	for i in 0 ..< len(a) do if a[i] != b[i] do return false
	return true
}

// Every event has a pattern, and the everyday ones all feel different.
@(test)
every_buzz_has_its_own_feel :: proc(t: ^testing.T) {
	for k in game.Buzz {
		p := pattern(k)
		defer delete(p)
		testing.expectf(t, len(p) > 0, "%v: no pattern", k)
		for h in p do testing.expectf(t, h.intensity > 0 && h.intensity <= 1 && h.sharpness >= 0 && h.sharpness <= 1 && h.at >= 0 && h.dur >= 0, "%v: %v", k, h)
	}
	kinds := []game.Buzz{.Land, .Jump, .Double_Jump, .Wall_Jump, .Kick, .Enemy_Hit, .Enemy_Bounce, .Hang, .Hang_Move, .Dash, .Thump_Land, .Hurt, .Splat, .Spring, .Bumper, .Break, .Switch, .Plate, .Checkpoint}
	for a, i in kinds do for b in kinds[i + 1:] {
		pa, pb := pattern(a), pattern(b)
		defer delete(pa)
		defer delete(pb)
		testing.expectf(t, !same(pa, pb), "%v and %v feel the same", a, b)
	}
	// A hard landing is stronger than a soft one.
	soft, hard := pattern(.Land, 0.2), pattern(.Land, 1)
	defer delete(soft)
	defer delete(hard)
	testing.expect(t, hard[0].intensity > soft[0].intensity && len(hard) > len(soft), "hard landings hit harder")
}

// haptic.strength scales everything; haptics off sends nothing.
@(test)
haptic_strength_and_off :: proc(t: ^testing.T) {
	s := new(game.State)
	defer free(s)
	game.init(s, game.DEFAULT_TUNING)
	s.tuning.haptic.strength = 0.5
	game.buzz(s, .Bumper)
	h := game.take_haptics(s)
	testing.expect(t, len(h) == 1 && abs(h[0].intensity - 0.5) < 1e-4, "half strength")
	s.tuning.haptics = false
	game.buzz(s, .Bumper)
	testing.expect(t, len(game.take_haptics(s)) == 0, "off: nothing")
}

// Drains a frame's haptics into counts per (intensity, sharpness) feel.
count_like :: proc(s: ^game.State, like: game.Haptic) -> int {
	n := 0
	for h in game.take_haptics(s) do if abs(h.intensity - like.intensity) < 0.05 && abs(h.sharpness - like.sharpness) < 0.01 && h.dur == like.dur do n += 1
	return n
}

// With real thumbs: an up-flick on the ground is the jump's tap.
@(test)
phone_jump_feel :: proc(t: ^testing.T) {
	jump := pattern(.Jump)
	defer delete(jump)
	s := phone({20, 29.5})
	defer free(s)
	game.take_haptics(s)
	fl := thumb_down(s, 1, ball_pt(s) + {90, 200})
	thumb_stroke(&fl, {0, -90}, 0)
	thumb_up(&fl)
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Jump_Fallback)
	testing.expect(t, count_like(s, jump[0]) == 1, "the jump's tap")
}

// Rolling on stone at speed ticks; on ice it's smooth; standing still, nothing.
@(test)
rolling_texture :: proc(t: ^testing.T) {
	ticks :: proc(at: game.Vec2) -> int {
		s := setup(at)
		defer free(s)
		s.ball.vel.x = 8
		s.key_move = 1
		n := 0
		for _ in 0 ..< 60 {
			game.tick(s, DT)
			for h in game.take_haptics(s) do if h.sharpness == 0.55 do n += 1
		}
		return n
	}
	testing.expectf(t, ticks({36, 29.5}) >= 3, "stone: ticks (%v)", ticks({36, 29.5}))
	testing.expectf(t, ticks({65.6, 29.5}) == 0, "ice: smooth (%v)", ticks({65.6, 29.5}))
	s := setup({20, 29.5})
	defer free(s)
	run(s, 0.5)
	n := 0
	for h in game.take_haptics(s) do if h.sharpness == 0.55 do n += 1
	testing.expect(t, n == 0, "standing still: nothing")
}

// The Hang Tap's slow motion beats like a heart.
@(test)
hang_heartbeat :: proc(t: ^testing.T) {
	s := phone_air()
	defer free(s)
	game.take_haptics(s)
	game.start_hang(s)
	beats := 0
	for _ in 0 ..< 60 {
		thumb_frame(s)
		for h in game.take_haptics(s) do if h.sharpness == 0.15 && h.at == 0 && h.dur == 0 do beats += 1
	}
	testing.expectf(t, beats >= 1 && beats <= 3, "a beat or two in a second of slow motion (%v)", beats)
}

// A button's countdown ticks once a second, then 4 a second at the end.
@(test)
button_countdown_ticks :: proc(t: ^testing.T) {
	s := setup({212.7, 29.5})
	defer free(s)
	s.key_move = 1
	for i := 0; i < 240 && !s.room.channel[.Green]; i += 1 do game.tick(s, DT)
	s.key_move = 0
	game.take_haptics(s)
	ticks_in :: proc(s: ^game.State, secs: f32) -> int {
		n := 0
		for x := f32(0); x < secs; x += DT {
			game.tick(s, DT)
			for h in game.take_haptics(s) do if h.sharpness == 1 && abs(h.intensity - s.tuning.haptic.tick) < 1e-4 do n += 1
		}
		return n
	}
	early := ticks_in(s, 3)
	testing.expectf(t, early >= 2 && early <= 4, "once a second (%v in 3 s)", early)
	run(s, s.room.channel_t[.Green] - s.tuning.logic.button_warn + 0.05)
	game.take_haptics(s)
	late := ticks_in(s, 1)
	testing.expectf(t, late >= 3, "faster at the end (%v in 1 s)", late)
}

// [shock feel] Charging the shock underwater with a real thumb: a buzzing
// sound bed that grows with the charge and a steady haptic rumble; the
// release is a long buzzing discharge (more than a tap).
@(test)
phone_shock_buzzes :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.grounded = {-19, 26}, {}, false
	for _ in 0 ..< 3 do thumb_frame(s)
	_ = game.take_haptics(s)
	held := thumb_down(s, 1, ball_pt(s))
	rumbles := 0
	for _ in 0 ..< 20 {
		thumb_frame(s)
		for h in game.take_haptics(s) do if h.dur > 0 do rumbles += 1
	}
	testing.expectf(t, s.bed.shock > 0.99, "the buzz bed, full (%v)", s.bed.shock)
	testing.expectf(t, rumbles >= 3, "a steady rumble while charging (%v)", rumbles)
	thumb_up(&held)
	testing.expect_value(t, s.bed.shock, 0)
	testing.expectf(t, len(pattern(.Shock)) >= 6, "the discharge rumbles on (%v)", len(pattern(.Shock)))
}
