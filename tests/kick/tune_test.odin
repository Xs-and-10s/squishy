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
	case .Copy:  return {r.x + r.w / 6, r.y + r.h - R * 0.5}
	case .Reset: return {r.x + r.w / 2, r.y + r.h - R * 0.5}
	case .Close: return {r.x + r.w * 5 / 6, r.y + r.h - R * 0.5}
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
	testing.expectf(t, strings.contains(out, "kick.full_jump_speed: 20.5, // was 20") && strings.contains(out, "ball.roll_max:"), "copy text (%v)", out)
	// Predictions follow: a faster full jump goes higher.
	for _ in 0 ..< 20 do thumb_frame(s)
	testing.expectf(t, strings.contains(s.tune.predict[0], "full 5.3"), "predicted (%v)", s.tune.predict[0])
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
	testing.expectf(t, strings.contains(p, "flick 2.0") && strings.contains(p, "full 5.0"), "heights (%v)", p)
	tn := game.DEFAULT_TUNING
	k := tn.kick
	testing.expect(t, k.super_jump > k.full_jump_speed * tn.ball.critical_jump, "the super jump beats a critical jump")
	// Every panel value points at a real float in Tuning (the step and the
	// default are sane).
	for page in game.tune_pages() do for prm in page.params {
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
