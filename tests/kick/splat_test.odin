// The splat (juice pass 2): goo sticks, runs, drips, flies back, reforms.
package kick_test

import "core:math/linalg"
import "core:testing"

import game "../../src/game"

// Splats Squishy where he is.
kill :: proc(s: ^game.State) {
	s.life.mercy_t = 0
	for !s.life.dying {
		s.life.mercy_t = 0
		game.hurt(s)
	}
}

// A live rect with open air on its left side (for wall runs) and under it
// (for drips), well inside the room.
open_rect :: proc(s: ^game.State) -> (game.Rect, bool) {
	for rect in s.room.live[:s.room.live_n] {
		if rect.w < 1 || rect.h < 2 || rect.y < 4 || rect.x < 2 do continue
		left := game.Vec2{rect.x - 0.3, rect.y + rect.h * 0.5}
		under := game.Vec2{rect.x + rect.w * 0.5, rect.y + rect.h + 0.3}
		if _, _, hit := game.drop_hits(s, left - {0.3, 0}, 0.2); hit do continue
		if _, _, hit := game.drop_hits(s, under + {0, 0.6}, 0.2); hit do continue
		return rect, true
	}
	return {}, false
}

// [1] The burst: drops fly out, and by the fly back most have landed and
// stuck to the floor and walls around him, flattened against them.
@(test)
phone_splat_drops_stick :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	kill(s)
	testing.expect(t, s.life.dying, "splat")
	flying := 0
	for d in s.life.drops do if d.state == .Flying do flying += 1
	testing.expect_value(t, flying, game.SPLAT_DROPS)
	// Slow motion first, then the world runs again.
	testing.expect(t, game.splat_scale(s) < 0.5, "slow motion")
	for s.life.dead_t < s.tuning.health.splat_time - 0.05 do thumb_frame(s)
	testing.expect(t, game.splat_scale(s) == 1, "full speed by the fly back")
	stuck := 0
	for d in s.life.drops {
		if d.state != .Stuck do continue
		stuck += 1
		_, _, hit := game.drop_hits(s, d.pos - d.normal * d.r * 0.5, d.r)
		testing.expectf(t, hit, "a stuck drop sits on a surface (%v)", d.pos)
	}
	testing.expectf(t, stuck > game.SPLAT_DROPS / 2, "most stuck (%v)", stuck)
	// Touches during the splat do nothing.
	testing.expect(t, s.ball.hang_t == 0 && s.life.dying, "still splatted")
}

// [1] A drop on a wall runs slowly down it, then falls off the bottom.
@(test)
splat_wall_drop_runs_down :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	rect, ok := open_rect(s)
	testing.expect(t, ok, "a wall to test on")
	if !ok do return
	d := game.Drop {
		pos    = {rect.x - 0.1, rect.y + rect.h - 0.6},
		r      = 0.12,
		state  = .Stuck,
		normal = {-1, 0},
	}
	y0 := d.pos.y
	game.drop_tick(s, &d, 0.25)
	testing.expect(t, d.state == .Stuck, "still on the wall")
	testing.expectf(t, d.pos.y > y0 + 0.1, "runs down (%v -> %v)", y0, d.pos.y)
	for _ in 0 ..< 600 {
		if d.state != .Stuck do break
		game.drop_tick(s, &d, DT)
	}
	testing.expectf(t, d.state == .Flying && d.pos.y > rect.y + rect.h - 0.2, "falls off the bottom (%v %v)", d.state, d.pos)
}

// [1] A drop on a ceiling hangs, then a drip lets go and lands again.
@(test)
splat_ceiling_drop_drips :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	rect, ok := open_rect(s)
	testing.expect(t, ok, "a ceiling to test on")
	if !ok do return
	d := game.Drop {
		pos    = {rect.x + rect.w * 0.5, rect.y + rect.h + 0.05},
		r      = 0.15,
		state  = .Stuck,
		normal = {0, 1},
		drip   = 0.4,
	}
	game.drop_tick(s, &d, 0.2)
	testing.expect(t, d.state == .Stuck, "hangs a moment")
	game.drop_tick(s, &d, 0.3)
	testing.expect(t, d.state == .Dripping, "then drips")
	testing.expect(t, d.r < 0.15, "a smaller drip")
	for _ in 0 ..< 1200 {
		if d.state == .Stuck do break
		game.drop_tick(s, &d, DT)
	}
	testing.expectf(t, d.state == .Stuck && d.normal.y < -0.6, "lands on a floor below (%v %v)", d.state, d.pos)
}

// [2, 3] The fly back: the swarm (and the camera) go to the checkpoint, and
// Squishy reforms there with a pop.
@(test)
phone_splat_flies_back_and_reforms :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	s.ball.pos, s.ball.vel = {32, 29.5}, {}
	thumb_frame(s)
	kill(s)
	target := game.respawn_point(s)
	for !s.life.flying do thumb_frame(s)
	testing.expect(t, !s.life.far, "near enough to fly")
	cam0 := s.camera
	spread: f32
	for d in s.life.drops do spread += linalg.length(d.pos - target)
	last_cam := linalg.length(cam0 - target)
	closer := true
	for s.life.dying {
		c := linalg.length(s.camera - target)
		if c > last_cam + 1e-3 do closer = false
		last_cam = c
		near: f32
		for d in s.life.drops do near += linalg.length(d.pos - target)
		if s.life.fly_t + 1.0 / 60 >= s.life.fly_len {
			testing.expectf(t, near / game.SPLAT_DROPS < 0.6, "all arrive together (%v)", near / game.SPLAT_DROPS)
		}
		thumb_frame(s)
	}
	testing.expect(t, closer, "the camera goes with the swarm")
	testing.expectf(t, linalg.length(s.ball.pos - target) < 0.3, "reformed at the checkpoint (%v)", s.ball.pos)
	testing.expectf(t, s.life.shrink > 0.3, "pops up from small (%v)", s.life.shrink)
	testing.expect(t, !s.ball.used_hang && s.life.wounds == 0, "healed, hang ready")
	for _ in 0 ..< 60 do thumb_frame(s)
	testing.expectf(t, abs(s.life.shrink) < 0.1, "grown back (%v)", s.life.shrink)
}

// [2] Too far to fly: the screen fades out, cuts, and the drops gather from
// round the checkpoint.
@(test)
splat_far_checkpoint_fades :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.ball.pos = s.room.lab2
	run(s, 0.05)
	s.life.checkpoint = 0 // back to the start, far away
	kill(s)
	for !s.life.flying do game.tick(s, DT)
	testing.expect(t, s.life.far, "far")
	target := game.respawn_point(s)
	for s.life.fly_t < s.tuning.health.fade_time * 0.5 do game.tick(s, DT)
	testing.expectf(t, linalg.length(s.camera - target) > 20, "no cut before the fade is out")
	for s.life.fly_t < s.tuning.health.fade_time + 0.02 do game.tick(s, DT)
	testing.expectf(t, linalg.length(s.camera - target) < 0.01, "cut behind the fade")
	for d in s.life.drops do testing.expectf(t, linalg.length(d.pos - target) < 6, "gathering round it (%v)", d.pos)
	run(s, 2)
	testing.expect(t, !s.life.dying, "reformed")
	testing.expectf(t, linalg.length(s.ball.pos - target) < 0.3, "at the start (%v)", s.ball.pos)
}
