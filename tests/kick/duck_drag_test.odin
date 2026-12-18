// The down-drag duck (Mark, 2026-12-18): a held move thumb pulled down
// ducks on solid ground (drops through a semisolid), eased back up stands,
// and the thumb keeps Squishy going all the while.
package kick_test

import "core:testing"

import game "../../src/game"

// Rolling left with one held thumb, pull it down: a duck slide at full
// speed, no second finger, no stop. Easing it back up stands.
@(test)
phone_drag_down_ducks_while_running :: proc(t: ^testing.T) {
	s := phone({50, 29.5}) // open floor to the left, up to the dais (x 31)
	defer free(s)
	mv := thumb_down(s, 1, ball_pt(s) + {-120, 150})
	for _ in 0 ..< 30 do thumb_frame(s) // rolling left
	v0 := s.ball.vel.x
	testing.expectf(t, v0 < -5, "running (%v)", v0)
	thumb_move(&mv, {0, 40}, 6) // a pull down, 0.1 s
	testing.expect_value(t, s.ball.form, game.Form.Duck)
	for _ in 0 ..< 20 do thumb_frame(s)
	testing.expect_value(t, s.ball.form, game.Form.Duck)
	testing.expectf(t, s.ball.vel.x <= v0 + 0.5, "the held thumb keeps the slide going (%v, was %v)", s.ball.vel.x, v0)
	thumb_move(&mv, {0, -36}, 30) // eased back up, 0.5 s
	testing.expect_value(t, s.ball.form, game.Form.Ball)
	testing.expect(t, s.ball.grounded, "standing, not jumping")
	thumb_up(&mv)
}

// The thumb sliding sideways (the fence: faster, slower) never ducks, even
// drifting down a little as it goes.
@(test)
phone_fence_slides_dont_duck :: proc(t: ^testing.T) {
	s := phone({50, 29.5})
	defer free(s)
	mv := thumb_down(s, 1, ball_pt(s) + {-80, 150})
	for _ in 0 ..< 20 do thumb_frame(s)
	thumb_move(&mv, {-90, 12}, 8)
	thumb_move(&mv, {60, 10}, 8)
	thumb_move(&mv, {40, 30}, 10) // drifting down as it slides: too sideways
	thumb_move(&mv, {0, 20}, 30) // slow drift down
	testing.expect_value(t, s.ball.form, game.Form.Ball)
	thumb_up(&mv)
}

// On a semisolid the same pull drops through.
@(test)
phone_drag_down_drops_through_a_semi :: proc(t: ^testing.T) {
	s := phone({35, 26.5})
	defer free(s)
	for _ in 0 ..< 20 do thumb_frame(s)
	testing.expect(t, s.ball.grounded, "on the semisolid")
	mv := thumb_down(s, 1, ball_pt(s) + {90, 150})
	for _ in 0 ..< 10 do thumb_frame(s) // held (a move thumb)
	thumb_move(&mv, {0, 40}, 6)
	thumb_up(&mv)
	for _ in 0 ..< 60 do thumb_frame(s)
	testing.expect_value(t, s.stats.kicks[.Drop], 1)
	testing.expectf(t, s.ball.pos.y > 29, "dropped through (%v)", s.ball.pos)
	testing.expect_value(t, s.ball.form, game.Form.Ball)
}

// A swipe S (or SE/SW) on solid ground ducks too: down on the ground is a duck.
@(test)
swipe_down_on_solid_ground_ducks :: proc(t: ^testing.T) {
	s := setup({14, 29.5})
	defer free(s)
	game.swipe(s, dir_deg(90))
	testing.expect_value(t, s.ball.form, game.Form.Duck)
	u := setup({14, 29.5})
	defer free(u)
	game.swipe(u, dir_deg(135)) // SW
	testing.expect_value(t, u.ball.form, game.Form.Duck)
	testing.expect(t, u.ball.grounded, "no jump")
}

// A pull just before landing ducks on landing; long before, nothing.
@(test)
drag_down_just_before_landing :: proc(t: ^testing.T) {
	s := setup({14, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel, s.ball.grounded = {14, 28.9}, {0, 6}, false
	game.drag_gesture(s, {0, 1})
	testing.expect_value(t, s.ball.form, game.Form.Ball)
	run(s, 0.2)
	testing.expect(t, s.ball.grounded, "landed")
	testing.expect_value(t, s.ball.form, game.Form.Duck)

	u := setup({14, 29.5})
	defer free(u)
	u.ball.pos, u.ball.vel, u.ball.grounded = {14, 24}, {0, 0}, false
	game.drag_gesture(u, {0, 1})
	run(u, 1)
	testing.expect(t, u.ball.grounded, "landed")
	testing.expect_value(t, u.ball.form, game.Form.Ball)
}

// Off (kick.drag_duck false): a pull does nothing.
@(test)
drag_duck_toggle :: proc(t: ^testing.T) {
	s := setup({14, 29.5})
	defer free(s)
	s.tuning.kick.drag_duck = false
	game.drag_gesture(s, {0, 1})
	game.swipe(s, dir_deg(90))
	testing.expect_value(t, s.ball.form, game.Form.Ball)
}

// [16 duck] The crawl wall at a run, one thumb: hold right, pull down near
// the wall, slide through the crawlway without stopping.
@(test)
phone_crawl_wall_at_a_run :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	x0, y0 := teach_with(s, "crawl wall")
	for _ in 0 ..< 10 do thumb_frame(s)
	mv := thumb_down(s, 1, ball_pt(s) + {110, 150})
	pulled, ok := false, false
	slowest := f32(99)
	for _ in 0 ..< 6 * 60 {
		if ok do break
		if !pulled && s.ball.grounded && s.ball.pos.x > x0 + 7 {
			thumb_move(&mv, {0, 40}, 6)
			pulled = true
			testing.expect_value(t, s.ball.form, game.Form.Duck)
		}
		if pulled && s.ball.pos.x > x0 + 10 && s.ball.pos.x < x0 + 15 do slowest = min(slowest, s.ball.vel.x)
		thumb_frame(s)
		ok = past_chunk(s, x0, y0)
	}
	testing.expect(t, pulled, "pulled the thumb down")
	testing.expect(t, ok, "slid through the crawlway")
	testing.expectf(t, slowest > 5, "at a run all the way through (slowest %v u/s)", slowest)
	thumb_up(&mv)
}
