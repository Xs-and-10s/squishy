// The live tuning panel (movement constants pass).
package kick_test

import "core:strings"
import "core:testing"

import game "../../src/game"

// The center of a panel button (pt).
tune_at :: proc(s: ^game.State, btn: game.Tune_Button, row := -1) -> game.Vec2 {
	r := game.tune_rect(s)
	R := game.tune_row(s)
	Bw := f32(game.TUNE_BTN_PT)
	switch btn {
	case .Prev:  return {r.x + Bw * 0.5, r.y + R * 0.5}
	case .Next:  return {r.x + r.w - Bw * 0.5, r.y + R * 0.5}
	case .Minus, .Plus:
		first := game.tune_views()[s.tune.view].first
		y := r.y + (f32(row - first) + 2.5) * R
		return {btn == .Plus ? r.x + r.w - Bw * 0.5 : r.x + r.w - Bw * 1.5, y}
	case .Copy:  return {r.x + r.w / 8, r.y + r.h - R * 0.5}
	case .Reset: return {r.x + r.w * 3 / 8, r.y + r.h - R * 0.5}
	case .AB:    return {r.x + r.w * 5 / 8, r.y + r.h - R * 0.5}
	case .Close: return {r.x + r.w * 7 / 8, r.y + r.h - R * 0.5}
	case .Flip:  return {r.x + r.w / 2, r.y + R * 5}
	case .Keep_A: return {r.x + r.w / 4, r.y + R * 8}
	case .Keep_B: return {r.x + r.w * 3 / 4, r.y + R * 8}
	case .None:
	}
	return {}
}

tap_at :: proc(s: ^game.State, id: u64, p: game.Vec2, hold := 0) {
	th := thumb_down(s, id, p)
	for _ in 0 ..< hold do thumb_frame(s)
	thumb_up(&th)
}

// TUN opens the panel; + and − nudge a value at once (held, they repeat);
// the panel's touches never reach the game; RESET puts the page back.
@(test)
phone_tune_panel :: proc(t: ^testing.T) {
	s := phone({50, 29.5})
	defer free(s)
	defer tune_cleanup(s)
	b := game.debug_button_rect(s, .Tune)
	tap_at(s, 9, {b.x + b.w / 2, b.y + b.h / 2})
	testing.expect(t, s.tune.open, "open")
	testing.expect_value(t, game.tune_pages()[game.tune_views()[s.tune.view].page].name, "FEEL")
	s.tune.view = view_of("RUN")
	// RUN page, row 1: roll_max.
	before := s.tuning.ball.roll_max
	x0 := s.ball.pos.x
	tap_at(s, 1, tune_at(s, .Plus, 1))
	testing.expectf(t, s.tuning.ball.roll_max == before + 0.5, "one step (%v)", s.tuning.ball.roll_max)
	testing.expectf(t, abs(s.ball.pos.x - x0) < 0.01, "the ball didn't move (%v)", s.ball.pos.x - x0)
	tap_at(s, 2, tune_at(s, .Minus, 1), 60) // held a second: repeats
	testing.expectf(t, s.tuning.ball.roll_max < before - 3, "held: repeats (%v)", s.tuning.ball.roll_max)
	testing.expect(t, s.ball.vel == {} && s.ball.grounded, "still at rest")
	// On to JUMP; COPY lists what changed.
	tap_at(s, 3, tune_at(s, .Next))
	tap_at(s, 3, tune_at(s, .Next)) // (past RUN 2/2)
	testing.expect_value(t, game.tune_pages()[game.tune_views()[s.tune.view].page].name, "JUMP")
	tap_at(s, 4, tune_at(s, .Plus, 1)) // full_jump_speed
	out := game.tune_changes(s)
	testing.expectf(t, strings.contains(out, "kick.full_jump_speed: 22.5, // was 22.1") && strings.contains(out, "ball.roll_max:"), "copy text (%v)", out)
	// Predictions follow: a faster full jump goes higher.
	for _ in 0 ..< 20 do thumb_frame(s)
	testing.expectf(t, strings.contains(s.tune.predict[0], "full 6.3"), "predicted (%v)", s.tune.predict[0])
	tap_at(s, 5, tune_at(s, .Reset))
	testing.expect_value(t, s.tuning.kick.full_jump_speed, game.DEFAULT_TUNING.kick.full_jump_speed)
	testing.expect(t, s.tuning.ball.roll_max != before, "other pages keep their changes")
	tap_at(s, 6, tune_at(s, .Close))
	testing.expect(t, !s.tune.open, "closed")
	// Closed: play goes on (a held thumb rolls).
	mv := thumb_down(s, 7, ball_pt(s) + {150, 60})
	for _ in 0 ..< 20 do thumb_frame(s)
	thumb_up(&mv)
	testing.expect(t, abs(s.ball.pos.x - x0) > 0.5, "plays again")
}

// The numbers under the title come from the real physics: the defaults
// give the heights measured on a flat floor, and the super jump is the
// highest ground jump (charged; Mark's design).
@(test)
tune_predictions_and_super_jump :: proc(t: ^testing.T) {
	s := setup({50, 29.5})
	defer free(s)
	defer tune_cleanup(s)
	game.tune_predict(s)
	p := s.tune.predict[0]
	testing.expectf(t, strings.contains(p, "flick 1.0") && strings.contains(p, "full 6.1"), "heights (%v)", p)
	tn := game.DEFAULT_TUNING
	k := tn.kick
	testing.expect(t, k.super_jump > k.full_jump_speed * tn.ball.critical_jump, "the super jump beats a critical jump")
	// Every panel value points at a real float in Tuning (the step and the
	// default are sane).
	for page in game.tune_pages() do for prm in page.params {
		if prm.is_feel do continue
		v := game.tune_value(&tn, prm)^
		testing.expectf(t, v >= prm.min && prm.step > 0 && v < 1000, "%v = %v", prm.name, v)
	}
	views := game.tune_views()
	for v in views do testing.expect(t, v.first < len(game.tune_pages()[v.page].params), "views in range")
}

tune_cleanup :: proc(s: ^game.State) {
	delete(s.tune.predict[0])
	delete(s.tune.predict[1])
	delete(s.tune.clipboard)
}

view_of :: proc(name: string) -> int {
	for v, i in game.tune_views() do if game.tune_pages()[v.page].name == name do return i
	return -1
}

// Feel targets: setting one solves its constants so the game measures the
// new value, and every other feel stays where it was.
@(test)
feel_targets_solve :: proc(t: ^testing.T) {
	tn := game.DEFAULT_TUNING
	before: [game.Feel]f32
	for f in game.Feel do before[f] = game.feel_measure(tn, f)
	testing.expectf(t, abs(before[.Jump_Height] - 6.09) < 0.05 && abs(before[.Jump_Time] - 0.625) < 0.02, "measured (%v)", before)
	// A floatier jump: same height, later peak; every height kept.
	game.feel_set(&tn, .Jump_Time, 0.7)
	after: [game.Feel]f32
	for f in game.Feel do after[f] = game.feel_measure(tn, f)
	testing.expectf(t, abs(after[.Jump_Time] - 0.7) < 0.015, "jump time (%v)", after[.Jump_Time])
	testing.expectf(t, tn.ball.gravity < game.DEFAULT_TUNING.ball.gravity, "by lighter gravity (%v)", tn.ball.gravity)
	for f in ([]game.Feel{.Jump_Height, .Hop_Height, .Double_Height, .Super_Height, .Critical_Height, .Hang_Height, .Climb_Height}) {
		testing.expectf(t, abs(after[f] - before[f]) < 0.06, "%v kept (%v -> %v)", f, before[f], after[f])
	}
	// A higher jump; the critical one keeps its height (its ratio re-solved).
	tn = game.DEFAULT_TUNING
	game.feel_set(&tn, .Jump_Height, 7)
	testing.expectf(t, abs(game.feel_measure(tn, .Jump_Height) - 7) < 0.05, "jump height")
	testing.expectf(t, abs(game.feel_measure(tn, .Critical_Height) - before[.Critical_Height]) < 0.06, "critical kept")
	// Quicker to speed, shorter slide.
	tn = game.DEFAULT_TUNING
	game.feel_set(&tn, .Run_Time, 1.4)
	game.feel_set(&tn, .Stop_Distance, 5)
	testing.expectf(t, abs(game.feel_measure(tn, .Run_Time) - 1.4) < 0.03, "run time (%v)", game.feel_measure(tn, .Run_Time))
	testing.expectf(t, abs(game.feel_measure(tn, .Stop_Distance) - 5) < 0.05, "stop (%v)", game.feel_measure(tn, .Stop_Distance))
	testing.expectf(t, abs(game.feel_measure(tn, .Roll_Time) - before[.Roll_Time]) < 0.02, "roll time kept")
}

// The FEEL page on the phone: + on jump height raises it a step, and the
// constant behind it shows as changed for COPY.
@(test)
phone_feel_page :: proc(t: ^testing.T) {
	s := phone({50, 29.5})
	defer free(s)
	defer tune_cleanup(s)
	s.tune.open = true
	for _ in 0 ..< 2 do thumb_frame(s) // (measured)
	h := s.tune.feel_now[.Jump_Height]
	tap_at(s, 1, tune_at(s, .Plus, 0))
	testing.expectf(t, s.tune.feel_now[.Jump_Height] > h + 0.1 && s.tune.feel_now[.Jump_Height] < h + 0.35, "a step higher (%v -> %v)", h, s.tune.feel_now[.Jump_Height])
	out := game.tune_changes(s)
	testing.expectf(t, strings.contains(out, "kick.full_jump_speed"), "COPY has the constant (%v)", out)
}

// A/B on the phone: the flip button swaps the live tuning between the two
// (one is the nudge, hidden); keeping the nudge makes it the new best and
// pushes further that way; keeping the old one turns the next nudge round,
// smaller. END keeps the best.
@(test)
phone_ab_tuning :: proc(t: ^testing.T) {
	s := phone({50, 29.5})
	defer free(s)
	defer tune_cleanup(s)
	s.tune.open = true
	tap_at(s, 1, tune_at(s, .AB))
	ab := &s.tune.ab
	testing.expect(t, ab.on && ab.feel == .Jump_Height, "on, jump height first")
	h0 := game.feel_measure(game.DEFAULT_TUNING, .Jump_Height)
	a := game.feel_measure(s.tuning, .Jump_Height)
	tap_at(s, 2, tune_at(s, .Flip))
	testing.expect(t, ab.showing_b, "B live")
	b := game.feel_measure(s.tuning, .Jump_Height)
	testing.expectf(t, abs(a - b) > 0.5 && (abs(a - h0) < 0.02 || abs(b - h0) < 0.02), "one is now, one nudged (%v %v)", a, b)
	// Keep the nudged one.
	new_is_b := ab.b_is_new
	tap_at(s, 3, tune_at(s, new_is_b ? .Keep_B : .Keep_A))
	kept := game.feel_measure(ab.best, .Jump_Height)
	testing.expectf(t, kept > h0 + 0.5, "the higher jump kept (%v)", kept)
	testing.expect(t, ab.feel == .Jump_Time && ab.picks == 1, "next round, next feel")
	// Keep the old one this round: jump time's next nudge turns round, smaller.
	d := ab.delta[.Jump_Time]
	tap_at(s, 4, tune_at(s, ab.b_is_new ? .Keep_A : .Keep_B))
	testing.expectf(t, ab.delta[.Jump_Time] * d < 0 && abs(ab.delta[.Jump_Time]) < abs(d), "turned round, smaller (%v -> %v)", d, ab.delta[.Jump_Time])
	// Blind: across rounds the nudge is sometimes A, sometimes B.
	seen: [2]bool
	for _ in 0 ..< 12 {
		seen[ab.b_is_new ? 1 : 0] = true
		game.ab_keep(s, !ab.b_is_new)
	}
	testing.expect(t, seen[0] && seen[1], "the nudge is hidden")
	// END: the best stays live, and COPY lists it.
	best := ab.best
	tap_at(s, 5, tune_at(s, .AB))
	testing.expect(t, !ab.on && s.tuning == best, "the best stays")
	testing.expectf(t, strings.contains(game.tune_changes(s), "kick.full_jump_speed"), "COPY has it")
}
