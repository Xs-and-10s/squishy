/*
Frame-time probe: plays the main run headless at 60 fps (a bot holds right
and jumps; ZON skips a zone every 40 s) and times each frame's update,
draw (software renderer, so only relative) and audio, and counts heap
allocations per frame. Prints the slowest frames and what was going on,
then the hitch recorder's report (game/hitch.odin) for the run.

	odin run tools/perf -o:speed -- [seconds]
*/
package perf

import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:time"
import sdl "vendor:sdl3"

import game "../../src/game"

Frame :: struct {
	i:                int,
	upd, drw, aud:    f64, // ms
	allocs:           int,
	x:                f32,
	mode:             game.Mode,
	ghost:            bool,
}

main :: proc() {
	secs := 160.0
	if len(os.args) > 1 do secs, _ = strconv.parse_f64(os.args[1])
	sdl.SetHint(sdl.HINT_VIDEO_DRIVER, "offscreen")
	if !sdl.Init({.VIDEO}) do os.exit(1)
	win := sdl.CreateWindow("perf", 2556 / 3, 1179 / 3, {})
	r := sdl.CreateRenderer(win, "software")

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)

	s := new(game.State)
	game.init(s, game.DEFAULT_TUNING)
	s.px_per_pt = 1
	s.screen = {2556 / 3, 1179 / 3}
	s.display_hz = 60
	s.tuning.debug_overlay = true // (the hitch recorder only watches with it on; its report is printed at the end)
	game.start_level(s, game.MAIN_RUN)
	synth: game.Synth
	game.synth_init(&synth, s.tuning.sound)
	buf: [2048]f32

	DT :: 1.0 / 60.0
	frames: [dynamic]Frame
	jump_t := 0.0
	zone_t := 0.0
	for t, i := 0.0, 0; t < secs; t, i = t + DT, i + 1 {
		s.key_move = 1
		jump_t += DT
		zone_t += DT
		if s.ball.grounded && jump_t > 0.7 {
			game.handle_gesture(s, {kind = .Swipe, dir = {0, -1}, len = 1000})
			jump_t = 0
		}
		if zone_t > 40 {
			game.skip_zone(s)
			zone_t = 0
		}
		f := Frame{i = i, x = s.ball.pos.x, mode = s.run.mode}
		n0 := track.total_allocation_count
		t0 := time.tick_now()
		game.update(s, DT)
		t1 := time.tick_now()
		game.draw(s, r)
		free_all(context.temp_allocator)
		t2 := time.tick_now()
		events := game.take_sfx(s)
		synth.bed = s.bed
		for e in events do game.synth_event(&synth, e.kind, e.scale)
		game.synth_render(&synth, buf[:800])
		t3 := time.tick_now()
		game.take_haptics(s)
		f.upd = time.duration_milliseconds(time.tick_diff(t0, t1))
		f.drw = time.duration_milliseconds(time.tick_diff(t1, t2))
		f.aud = time.duration_milliseconds(time.tick_diff(t2, t3))
		f.allocs = int(track.total_allocation_count - n0)
		f.ghost = s.level.teach.frame_n > 0
		append(&frames, f)
		game.hitch_frame(s, {dt = DT, update = f.upd, draw = f.drw, audio = f.aud, allocs = f.allocs, ticks = s.frame_stats.last_ticks})
	}
	report :: proc(frames: []Frame, name: string, key: proc(f: Frame) -> f64) {
		v := make([]f64, len(frames))
		for f, i in frames do v[i] = key(f)
		slice.sort(v)
		fmt.printfln("%s ms: p50 %.3f p99 %.3f max %.3f", name, v[len(v) / 2], v[len(v) * 99 / 100], v[len(v) - 1])
	}
	report(frames[:], "update", proc(f: Frame) -> f64 {return f.upd})
	report(frames[:], "draw  ", proc(f: Frame) -> f64 {return f.drw})
	report(frames[:], "audio ", proc(f: Frame) -> f64 {return f.aud})
	allocs := 0
	for f in frames do if f.allocs > 0 do allocs += 1
	fmt.printfln("frames with heap allocations: %d of %d", allocs, len(frames))
	slice.sort_by(frames[:], proc(a, b: Frame) -> bool {return a.upd + a.aud > b.upd + b.aud})
	fmt.println("slowest update+audio frames:")
	for f in frames[:12] do fmt.printfln("  #%d x %.1f upd %.2f aud %.2f drw %.2f allocs %d mode %v ghost %v", f.i, f.x, f.upd, f.aud, f.drw, f.allocs, f.mode, f.ghost)
	slice.sort_by(frames[:], proc(a, b: Frame) -> bool {return a.allocs > b.allocs})
	fmt.println("most allocating frames:")
	for f in frames[:6] do fmt.printfln("  #%d allocs %d upd %.2f x %.1f", f.i, f.allocs, f.upd, f.x)
	// The hitch recorder's view of the same run: camera and ball lurches
	// show up here even with no slow frames (the bot can't feel them).
	fmt.println(game.hitch_report(s))
}
