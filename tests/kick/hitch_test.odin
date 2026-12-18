package kick_test

import "core:strings"
import "core:testing"

import game "../../src/game"

// One 60 Hz frame through the game, with the probe the app would send.
hitch_step :: proc(s: ^game.State, dt: f64, p: game.Hitch_Probe = {}) {
	game.update(s, dt)
	q := p
	q.dt = dt
	q.ticks = s.frame_stats.last_ticks
	game.hitch_frame(s, q)
}

// The hitch recorder (Mark, 2026-12-17): steady play records nothing; a
// slow frame, a camera lurch and a jittered tick count are each recorded
// with where and what; LAG's report has them; overlay off records nothing.
@(test)
hitch_recorder :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.start_level(s, game.MAIN_RUN)
	s.display_hz = 60
	s.key_move = 1
	for _ in 0 ..< 240 do hitch_step(s, 1.0 / 60)
	testing.expectf(t, s.hitch.total == 0, "steady rolling records nothing (%v: %v)", s.hitch.total, s.hitch.counts)

	// A dropped frame, the update the slow part.
	hitch_step(s, 3.0 / 60, {update = 40})
	testing.expect_value(t, s.hitch.total, 1)
	r := &s.hitch.hitches[0]
	testing.expect(t, .Slow in r.kinds, "slow")
	testing.expect_value(t, game.hitch_cause(r, 60), "update")
	testing.expect(t, strings.contains(string(r.action[:r.action_n]), "ball"), "what he was doing")

	// The camera lurches (as PR 54's fall look-down did).
	for _ in 0 ..< 10 do hitch_step(s, 1.0 / 60)
	n := s.hitch.total
	s.camera.y += 0.6
	hitch_step(s, 1.0 / 60)
	testing.expectf(t, s.hitch.total == n + 1 && .Cam in s.hitch.hitches[n].kinds, "camera lurch (%v)", s.hitch.counts)

	// A teleport (respawn, warp) is not a hitch.
	for _ in 0 ..< 10 do hitch_step(s, 1.0 / 60)
	n = s.hitch.total
	s.ball.pos.x += 30
	for _ in 0 ..< 5 do hitch_step(s, 1.0 / 60)
	testing.expectf(t, s.hitch.counts[.Ball] == 0, "a warp isn't a ball jerk (%v)", s.hitch.counts)

	// Uneven: a frame that ran 3 ticks at 60 Hz.
	n = s.hitch.total
	game.hitch_frame(s, {dt = 1.0 / 60, ticks = 3})
	testing.expect(t, .Uneven in s.hitch.hitches[n].kinds, "uneven")

	// The audio thread's steady rhythm (iOS: 5.3 ms asks, ~22 ms apart,
	// Mark's phone) is not a hitch; a gap twice as long is.
	n = s.hitch.total
	game.hitch_frame(s, {dt = 1.0 / 60, ticks = 2, feed_gap = 0.2, feed_buf = 5.3}) // (an in-burst gap first: Mark's 2nd report learned 0.2 ms)
	for i in 0 ..< 300 do game.hitch_frame(s, {dt = 1.0 / 60, ticks = 2, feed_gap = i % 3 == 0 ? 0.2 : 22.4, feed_buf = 5.3})
	testing.expectf(t, s.hitch.total == n, "the device's own period isn't late (%v)", s.hitch.total - n)
	game.hitch_frame(s, {dt = 1.0 / 60, ticks = 2, feed_gap = 50, feed_buf = 5.3})
	testing.expect(t, .Audio in s.hitch.hitches[n].kinds, "audio gap")

	rep := game.hitch_report(s)
	defer delete(rep)
	testing.expect(t, strings.contains(rep, "SLOW(update)"), "report names the slow part")
	testing.expect(t, strings.contains(rep, "by zone:"), "report groups by zone")
	testing.expect(t, strings.contains(rep, "CAM"), "report has the lurch")

	// LAG puts it on the clipboard.
	game.debug_press(s, .Lag)
	c := game.take_clipboard(s)
	defer delete(c)
	testing.expect(t, strings.has_prefix(c, "SQUISHY HITCH REPORT"), "LAG copies the report")

	// Overlay off: nothing.
	s.tuning.debug_overlay = false
	n = s.hitch.total
	hitch_step(s, 5.0 / 60)
	testing.expect_value(t, s.hitch.total, n)
}

// The ring keeps the newest HITCH_N.
@(test)
hitch_ring :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.display_hz = 60
	for _ in 0 ..< game.HITCH_N + 20 do game.hitch_frame(s, {dt = 0.05, ticks = 6})
	testing.expect_value(t, s.hitch.total, game.HITCH_N + 20)
	rep := game.hitch_report(s)
	defer delete(rep)
	testing.expect(t, strings.count(rep, "SLOW") >= game.HITCH_SLOW_N, "the slow ones kept are listed")
}

// The debug buttons shown don't overlap, upright or sideways (LIT sat
// over LAG on Mark's iPhone 15, 2026-12-17).
@(test)
debug_buttons_apart :: proc(t: ^testing.T) {
	for land in ([]bool{false, true}) {
		s := land ? phone_land({20, 29.5}) : phone({20, 29.5})
		defer free(s)
		s.safe = land ? {59, 0, 59, 21} : {0, 59, 0, 34}
		shown := 0
		for a in game.Debug_Button {
			if !game.debug_button_shown(a) do continue
			shown += 1
			qa := game.debug_button_rect(s, a)
			for b in game.Debug_Button {
				if b <= a || !game.debug_button_shown(b) do continue
				qb := game.debug_button_rect(s, b)
				apart := qa.x + qa.w <= qb.x || qb.x + qb.w <= qa.x || qa.y + qa.h <= qb.y || qb.y + qb.h <= qa.y
				testing.expectf(t, apart, "%v %v overlaps %v %v (landscape %v)", a, qa, b, qb, land)
			}
		}
		testing.expect_value(t, shown, 6)
	}
}

// Slow frames survive a flood of other hitches (Mark's 2nd report: 9 slow
// frames pushed out by thousands of AUDIO flags).
@(test)
hitch_slow_kept :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.display_hz = 60
	game.hitch_frame(s, {dt = 0.137, ticks = 16, update = 120})
	for _ in 0 ..< 1000 do game.hitch_frame(s, {dt = 1.0 / 60, ticks = 3})
	rep := game.hitch_report(s)
	defer delete(rep)
	testing.expect(t, strings.contains(rep, "SLOW(update)"), "the old slow frame is still listed")
}

// The ghost's recording keeps to its budget per frame: no frame's update
// spirals (Mark's report, 2026-12-18: 110 ms frames at the dash pit and
// the hatch while the ghost recorded). Frames here run at 60 Hz through
// update, as the app does.
@(test)
ghost_recording_budget :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.start_level(s, game.MAIN_RUN)
	s.display_hz = 60
	hatch := -1
	for p, j in s.level.placed[:s.level.n] do if game.CHUNKS[p.chunk].name == "hatch" do hatch = j
	p := s.level.placed[hatch]
	s.ball.pos, s.ball.vel = {p.x + 2, p.y - 0.5}, {}
	worst := 0.0 // ms of recording in one frame
	for _ in 0 ..< 60 * 14 {
		game.update(s, 1.0 / 60)
		if s.level.teach.rec != nil do worst = max(worst, s.level.teach.rec_ms)
		if s.level.teach.ghost != 0 do break
	}
	testing.expect(t, s.level.teach.ghost != 0, "the ghost still comes")
	// (Its budget plus a step's overshoot. Generous: tests share the CPU and
	// aren't optimized; the old pace, 24 steps a tick, cost many times this.)
	testing.expectf(t, worst < 30, "a frame's recording keeps near its budget (worst %.1f ms)", worst)
}

// The camera eases into up-and-down moves: a bot jumping through the
// Meadow (landings, ledges, drops) makes no camera lurch (Mark's report,
// 2026-12-18: 0.4..1.4 u a refresh at once; camera_accel_y).
@(test)
camera_no_lurches :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.screen, s.px_per_pt = {1179, 2556}, 3
	game.start_level(s, game.MAIN_RUN)
	s.display_hz = 60
	jt := 0.0
	for _ in 0 ..< 60 * 30 {
		s.key_move = 1
		jt += 1.0 / 60
		if s.ball.grounded && jt > 0.7 {
			game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
			jt = 0
		}
		hitch_step(s, 1.0 / 60)
	}
	testing.expectf(t, s.hitch.counts[.Cam] == 0, "no camera lurches (%v)", s.hitch.counts[.Cam])
	s.tuning.camera_accel_y = 0 // (the check: without the cap it lurches)
	game.start_level(s, game.MAIN_RUN)
	s.hitch = {}
	for _ in 0 ..< 60 * 30 {
		s.key_move = 1
		jt += 1.0 / 60
		if s.ball.grounded && jt > 0.7 {
			game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
			jt = 0
		}
		hitch_step(s, 1.0 / 60)
	}
	testing.expectf(t, s.hitch.counts[.Cam] > 0, "uncapped, the old lurches (%v)", s.hitch.counts[.Cam])
}

// A thump (32 u/s straight down) at the Meadow's thump pit: the view
// brakes into it before the bottom guard has to snap (Mark's 4th report,
// 2026-12-18: the one lurch left).
@(test)
camera_thump_no_lurch :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.screen, s.px_per_pt = {1179, 2556}, 3
	game.start_level(s, game.MAIN_RUN)
	s.display_hz = 60
	pit := -1
	for p, j in s.level.placed[:s.level.n] do if game.CHUNKS[p.chunk].name == "thump pit" do pit = j
	p := s.level.placed[pit]
	for x in 0 ..< int(game.CHUNKS[p.chunk].w) {
		s.hitch = {}
		game.start_level(s, game.MAIN_RUN)
		s.ball.pos, s.ball.vel = {p.x + f32(x) + 0.5, p.y - 8}, {}
		game.camera_reset(s, s.ball.pos)
		at := s.ball.pos
		for _ in 0 ..< 90 { // (held still in the air: a hang's slow-mo, the view settles)
			s.ball.pos, s.ball.vel = at, {}
			hitch_step(s, 1.0 / 60)
		}
		s.hitch = {}
		s.ball.vel, s.ball.thump = {0, 32}, true
		for _ in 0 ..< 60 do hitch_step(s, 1.0 / 60)
		testing.expectf(t, s.hitch.counts[.Cam] == 0, "thump at +%v: no camera lurch (%v)", x, s.hitch.counts[.Cam])
	}
}

// Memory (Mark, 2026-12-18): watched always, overlay off too; the report
// has the footprint now and at its peak, the closest to the limit, the
// biggest one-frame rise with where it happened, iOS's warnings and the
// trend. Unknown (desktop: 0) is said so.
@(test)
hitch_memory_line :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.start_level(s, game.MAIN_RUN)
	s.tuning.debug_overlay = false // (memory is watched anyway)
	rep := game.hitch_report(s)
	testing.expect(t, strings.contains(rep, "memory: unknown"), "no numbers: said so")
	delete(rep)
	s.key_move = 1
	for _ in 0 ..< 120 do hitch_step(s, 1.0 / 60, {mem = 68, mem_avail = 2900})
	hitch_step(s, 1.0 / 60, {mem = 410, mem_avail = 2550}) // a spike
	for _ in 0 ..< 60 do hitch_step(s, 1.0 / 60, {mem = 70, mem_avail = 2890})
	game.mem_warning(s)
	m := &s.hitch.mem
	testing.expect_value(t, m.first, 68)
	testing.expect_value(t, m.now, 70)
	testing.expect_value(t, m.peak.mb, 410)
	testing.expect_value(t, m.biggest.by, 342)
	testing.expect_value(t, m.jump_n, 1)
	testing.expect_value(t, m.least_avail, 2550)
	testing.expect_value(t, m.warnings, 1)
	testing.expect(t, m.peak.in_level && m.peak.chunk >= 0, "where it peaked")
	rep = game.hitch_report(s)
	defer delete(rep)
	for want in ([]string{"memory: now 70 MB (at launch 68), peak 410 MB", "MEADOW", "closest to the limit 2550 MB", "biggest one-frame rise +342.0 MB", "low-memory warnings 1", "memory every 30 s (MB): 68"}) {
		testing.expectf(t, strings.contains(rep, want), "report has %q", want)
	}
	testing.expect(t, s.hitch.total == 0, "(the overlay's off: no hitches recorded)")
}
