// The two-finger spread (Mark, 2026-12-18): two fingers spread apart (zoom
// in) make the disc, tilted along the line between them as the first lifts.
package kick_test

import "core:math"
import "core:testing"

import game "../../src/game"

// Two fingers land around c (pt) along deg, 30 pt apart, and spread to
// 120 pt over 0.2 s (a touch event each per frame), then lift.
two_finger_spread :: proc(s: ^game.State, c: game.Vec2, deg: f32) {
	a := deg * math.RAD_PER_DEG
	u := game.Vec2{math.cos(a), math.sin(a)}
	a1 := thumb_down(s, 11, c - u * 15)
	a2 := thumb_down(s, 12, c + u * 15)
	for _ in 0 ..< 12 {
		a1.p -= u * 3.75
		a2.p += u * 3.75
		game.touch(s, {a1.id, .Move, a1.p, s.frame_time})
		game.touch(s, {a2.id, .Move, a2.p, s.frame_time})
		thumb_frame(s)
	}
	thumb_up(&a1)
	thumb_up(&a2)
}

in_the_air :: proc() -> ^game.State {
	s := phone({20, 29.5})
	s.ball.pos, s.ball.vel, s.ball.coyote_t = {34, 18}, {3, 0}, 0
	thumb_frame(s)
	return s
}

@(test)
spread_makes_each_disc_tilt :: proc(t: ^testing.T) {
	for c in ([4][2]f32{{0, 0}, {45, 45}, {90, 90}, {135, 135}}) {
		s := in_the_air()
		defer free(s)
		// Centered over Squishy, so one finger lands on his column: no hang
		// tap from it, and the hang stays ready.
		two_finger_spread(s, ball_pt(s) + {0, 160}, c[0])
		testing.expectf(t, s.ball.form == .Disc && s.ball.tilt == c[1], "spread %v: %v tilt %v", c[0], s.ball.form, s.ball.tilt)
		testing.expectf(t, s.ball.hang_t == 0 && !s.ball.used_hang, "no hang from the spread (%v)", c[0])
		testing.expectf(t, s.stats.kicks == {}, "no kicks or jumps from the spread (%v): %v", c[0], s.stats.kicks)
	}
}

@(test)
spread_off_to_one_side_and_on_the_ground :: proc(t: ^testing.T) {
	s := in_the_air()
	defer free(s)
	two_finger_spread(s, ball_pt(s) + {110, 200}, 45)
	testing.expectf(t, s.ball.form == .Disc && s.ball.tilt == 45, "%v %v", s.ball.form, s.ball.tilt)

	g := phone({20, 29.5})
	defer free(g)
	two_finger_spread(g, ball_pt(g) + {0, 160}, 0)
	testing.expect_value(t, g.ball.form, game.Form.Duck) // like the wiggle: a duck on the ground
	testing.expect(t, g.ball.charge_finger == 0, "no dash charge left from the column finger")
}

// The wiggle is retired (gestures.spin_on false); tests of how it worked
// turn it back on.
wiggle_on :: proc(s: ^game.State) {
	s.tuning.gestures.spin_on = true
	s.recognizer.cfg.spin_on = true
}
