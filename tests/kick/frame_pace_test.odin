package kick_test

import "core:math/rand"
import "core:testing"

import game "../../src/game"

// Mark's stutter (2026-12-13): a 60 Hz screen's frame times jitter by a
// fraction of a ms, and unsnapped that tips the 120 Hz step's leftover over
// a tick's edge every so often (1 tick, then 3). Snapped, it's always 2.
@(test)
frame_pace_steady :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.start_level(s, game.MAIN_RUN)
	r := rand.create(7)
	context.random_generator = rand.default_random_generator(&r)
	odd := 0
	for hz in ([]f64{0, 60}) {
		s.display_hz = hz
		odd = 0
		for _ in 0 ..< 1200 {
			before := s.tick
			game.update(s, 1.0 / 60 + rand.float64_range(-0.0004, 0.0004))
			if s.tick - before != 2 do odd += 1
		}
		if hz == 0 do testing.expectf(t, odd > 0, "unsnapped, jitter makes uneven frames (%v)", odd)
		else do testing.expectf(t, odd == 0, "snapped to 60 Hz, every frame is 2 ticks (%v uneven)", odd)
	}
	// A slow frame (a dropped refresh) still counts in full.
	before := s.tick
	game.update(s, 2.0 / 60 + 0.0003)
	testing.expect_value(t, s.tick - before, 4)
	testing.expect_value(t, game.snap_frame(0.0255, 60), 0.0255) // far from a refresh: as measured
}
