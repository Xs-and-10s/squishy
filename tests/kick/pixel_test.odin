package kick_test

import "core:testing"
import game "../../src/game"

// [pixel look] On by default at 3-pt blocks (9 px on a 3x phone; Mark's pick); the PIX
// debug button cycles the block size, through 0 (smooth) and back; the
// camera snaps to the block grid only while pixelated.
@(test)
phone_pixel_button :: proc(t: ^testing.T) {
	s := phone({50, 29.5})
	defer free(s)
	testing.expect_value(t, s.tuning.look.pixel, 3)
	testing.expect_value(t, game.pixel_block(s), 9)
	q := game.debug_button_rect(s, .Pixel)
	x0 := s.ball.pos
	seen := [dynamic]f32{}
	defer delete(seen)
	for _ in 0 ..< 5 {
		tap_at(s, 9, {q.x + q.w / 2, q.y + q.h / 2})
		append(&seen, s.tuning.look.pixel)
	}
	testing.expectf(t, seen[0] == 4 && seen[1] == 6 && seen[2] == 0 && seen[3] == 2 && seen[4] == 3, "cycles 4, 6, 0 (smooth), 2, 3 (%v)", seen)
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

// [zone backdrop] Wind and fountain zones show only their particles by
// default; the BG debug button flips the tinted backdrop on and off.
@(test)
phone_tint_button :: proc(t: ^testing.T) {
	s := phone({50, 29.5})
	defer free(s)
	testing.expect_value(t, s.tuning.look.zone_tint, 0)
	testing.expect(t, !game.debug_button_shown(.Tint), "retired from the overlay (TUN still has it)")
	for want in ([]f32{1, 0}) {
		game.debug_press(s, .Tint)
		testing.expect_value(t, s.tuning.look.zone_tint, want)
	}
}

// [shock ring] The shock's release ring starts as a spreading shockwave;
// the RNG debug button cycles it to the edge ring, none, and back.
@(test)
phone_ring_button :: proc(t: ^testing.T) {
	s := phone({50, 29.5})
	defer free(s)
	testing.expect_value(t, s.tuning.water.shock_ring, 1)
	testing.expect(t, !game.debug_button_shown(.Ring), "retired from the overlay (TUN still has it)")
	for want in ([]f32{2, 0, 1}) {
		game.debug_press(s, .Ring)
		testing.expect_value(t, s.tuning.water.shock_ring, want)
	}
}

// [crusher] The bit-crusher is on at 0.5 (Mark's pick); the CRU debug
// button cycles it 0.75, 1, 0 (clean), 0.25, 0.5.
@(test)
phone_crush_button :: proc(t: ^testing.T) {
	s := phone({50, 29.5})
	defer free(s)
	testing.expect_value(t, s.tuning.sound.crush, 0.5)
	testing.expect(t, !game.debug_button_shown(.Crush), "retired from the overlay (TUN still has it)")
	seen := [dynamic]f32{}
	defer delete(seen)
	for _ in 0 ..< 5 {
		game.debug_press(s, .Crush)
		append(&seen, s.tuning.sound.crush)
	}
	testing.expectf(t, seen[0] == 0.75 && seen[1] == 1 && seen[2] == 0 && seen[3] == 0.25 && seen[4] == 0.5, "cycles (%v)", seen)
}
