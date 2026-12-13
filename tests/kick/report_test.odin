package kick_test

import "core:testing"

import game "../../src/game"

// The run report (the end screen): time per zone and splats per spot,
// both starting over with the run.
@(test)
run_report :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.begin_run(s, game.MAIN_RUN)
	run(s, 1)
	testing.expectf(t, abs(s.run.zone_time[.Meadow] - s.level.time) < 0.02, "the start's time is Meadow's (%v vs %v)", s.run.zone_time[.Meadow], s.level.time)

	// Into the Lake: its clock runs, Meadow's stops.
	find :: proc(s: ^game.State, name: string) -> int {
		for p, i in s.level.placed[:s.level.n] do if game.CHUNKS[p.chunk].name == name do return i
		return -1
	}
	basin := find(s, "lake basin")
	testing.expect(t, basin >= 0, "the main run has the lake basin")
	meadow := s.run.zone_time[.Meadow]
	p := s.level.placed[basin]
	s.ball.pos, s.ball.vel = {p.x + 10, p.y + 8}, {}
	run(s, 0.5)
	testing.expectf(t, s.run.zone_time[.Lake] > 0.4, "the Lake counts (%v)", s.run.zone_time[.Lake])
	testing.expect(t, s.run.zone_time[.Meadow] == meadow, "Meadow's time stays")

	// A splat there counts for the basin; two at the dash pit top it.
	game.splat(s)
	testing.expect_value(t, s.run.spot_splats[basin], 1)
	run(s, 4) // (reformed at the checkpoint)
	dash := find(s, "dash pit")
	d := s.level.placed[dash]
	for _ in 0 ..< 2 {
		s.ball.pos = {d.x + 13, d.y - 1}
		game.splat(s)
		run(s, 4)
	}
	top := game.report_top_spots(s)
	testing.expect(t, top[0] == {dash, 2} && top[1] == {basin, 1} && top[2].n == 0, "most splats first")

	// A new run starts the report over.
	game.begin_run(s, game.MAIN_RUN)
	testing.expect(t, s.run.zone_time[.Lake] == 0 && s.run.spot_splats[dash] == 0, "a fresh report")
}
