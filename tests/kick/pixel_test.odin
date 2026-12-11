package kick_test

import "core:testing"
import game "../../src/game"

// [pixel look] On by default at 4-pt blocks (12 px on a 3x phone); the PIX
// debug button cycles the block size, through 0 (smooth) and back; the
// camera snaps to the block grid only while pixelated.
@(test)
phone_pixel_button :: proc(t: ^testing.T) {
	s := phone({50, 29.5})
	defer free(s)
	testing.expect_value(t, s.tuning.look.pixel, 4)
	testing.expect_value(t, game.pixel_block(s), 12)
	q := game.debug_button_rect(s, .Pixel)
	x0 := s.ball.pos
	seen := [dynamic]f32{}
	defer delete(seen)
	for _ in 0 ..< 5 {
		tap_at(s, 9, {q.x + q.w / 2, q.y + q.h / 2})
		append(&seen, s.tuning.look.pixel)
	}
	testing.expectf(t, seen[0] == 6 && seen[1] == 0 && seen[2] == 2 && seen[4] == 4, "cycles 6, 0 (smooth), 2, 3, 4 (%v)", seen)
	testing.expectf(t, s.ball.pos == x0, "the taps didn't move Squishy (%v)", s.ball.pos)
	// The camera snap, while pixelated (and only then).
	s.camera = {50.037, 20.051}
	s.pixel.block = game.pixel_block(s)
	cam := game.pixel_snap_camera(s)
	step := s.pixel.block / game.px_per_u(s)
	k := s.camera / step
	testing.expectf(t, abs(k.x - f32(int(k.x + 0.5))) < 1e-3 && cam == {50.037, 20.051}, "on the grid (%v), the real camera kept", s.camera)
	s.camera, s.pixel.block = cam, 0
	_ = game.pixel_snap_camera(s)
	testing.expect(t, s.camera == cam, "smooth: untouched")
}

// [crusher] The bit-crusher is on at 0.5 for the pixel look; the CRU
// debug button cycles it 0.75, 1, 0 (clean), 0.25, 0.5.
@(test)
phone_crush_button :: proc(t: ^testing.T) {
	s := phone({50, 29.5})
	defer free(s)
	testing.expect_value(t, s.tuning.sound.crush, 0.5)
	q := game.debug_button_rect(s, .Crush)
	seen := [dynamic]f32{}
	defer delete(seen)
	for _ in 0 ..< 5 {
		tap_at(s, 9, {q.x + q.w / 2, q.y + q.h / 2})
		append(&seen, s.tuning.sound.crush)
	}
	testing.expectf(t, seen[0] == 0.75 && seen[1] == 1 && seen[2] == 0 && seen[3] == 0.25 && seen[4] == 0.5, "cycles (%v)", seen)
}
