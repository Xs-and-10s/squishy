/*
Renders a frame of the sandbox headless (SDL's offscreen video driver and
software renderer) and saves it as a BMP, after playing a little script of
inputs. For checking visuals and feel on a machine with no display, such as
CI or a cloud session.

	odin run tools/shot -- <out.bmp> [<W>x<H>] [seconds] [script]

script is a comma-separated list of time:action, actions applied at that
many seconds:

	R  L  S    hold right / hold left / let go
	K<deg>     swipe (kick) toward <deg>, y down: 0 right, 90 down, 270 up
	J<deg>     the same, full length (a full jump)
	H          hang tap (in the air)
	D<deg>     spin gesture along <deg> (snaps to flat, 45 down-right, vertical, 45 down-left)
	T          tap
	X          splat (the last hit)
	U<n>       open the tuning panel on view n
	V          the tuning panel in A/B mode
	P<x>;<y>   put the ball at x, y (u), at rest
	G<seed>    the generated level (G0: the main run)
	W<n>       the goal reached through n Lollipops (default 3; the end screen follows)
	B          the boss: the main run's storm arena, at its post
	M<n>       the run frame: 0 title, 1 pause, 2 a run

e.g. "0:R,0.6:K90,1.1:D15" rolls right, jumps, then goes disc at 15° down-right.
*/
package shot

import "core:c"
import "core:fmt"
import "core:math"
import "core:os"
import "core:strconv"
import "core:strings"
import sdl "vendor:sdl3"

import game "../../src/game"

Step :: struct {
	at:  f64,
	act: string,
}

main :: proc() {
	if len(os.args) < 2 {
		fmt.eprintln("usage: shot <out.bmp> [WxH] [seconds] [script]")
		os.exit(2)
	}
	out := os.args[1]
	w, h := 1179, 2556 // iPhone 15 Pro, portrait, in pixels
	if len(os.args) > 2 {
		dims := strings.split(os.args[2], "x")
		w, _ = strconv.parse_int(dims[0])
		h, _ = strconv.parse_int(dims[1])
	}
	secs := 1.0
	if len(os.args) > 3 do secs, _ = strconv.parse_f64(os.args[3])
	steps: [dynamic]Step
	if len(os.args) > 4 {
		for part in strings.split(os.args[4], ",") {
			colon := strings.index_byte(part, ':')
			if colon < 0 do continue
			t, _ := strconv.parse_f64(part[:colon])
			append(&steps, Step{t, part[colon + 1:]})
		}
	}

	sdl.SetHint(sdl.HINT_VIDEO_DRIVER, "offscreen")
	if !sdl.Init({.VIDEO}) {
		fmt.eprintln("SDL_Init:", sdl.GetError())
		os.exit(1)
	}
	win := sdl.CreateWindow("shot", c.int(w), c.int(h), {})
	r := sdl.CreateRenderer(win, "software")
	if win == nil || r == nil {
		fmt.eprintln("window/renderer:", sdl.GetError())
		os.exit(1)
	}

	s := new(game.State)
	tuning := game.DEFAULT_TUNING
	// VIEW=u: how many u across the short side (zoom in on the goo).
	if v, ok := strconv.parse_f32(os.get_env("VIEW", context.temp_allocator)); ok && v > 0 do tuning.view_short = v
	game.init(s, tuning)
	s.px_per_pt = 3 // a 3x phone
	// An iPhone 15's safe area, upright or sideways.
	s.safe = w > h ? [4]f32{59, 0, 59, 21} : [4]f32{0, 59, 0, 34}
	s.screen = {f32(w), f32(h)}

	DT :: 1.0 / 60.0
	next := 0
	for t := 0.0; t < secs; t += DT {
		for next < len(steps) && steps[next].at <= t {
			apply(s, steps[next].act)
			next += 1
		}
		game.update(s, DT)
	}
	fmt.printfln("ball %v vel %v form %v grounded %v", s.ball.pos, s.ball.vel, s.ball.form, s.ball.grounded)

	game.draw(s, r)
	surf := sdl.RenderReadPixels(r, nil)
	if surf == nil || !sdl.SaveBMP(surf, strings.clone_to_cstring(out)) {
		fmt.eprintln("save:", sdl.GetError())
		os.exit(1)
	}
	fmt.println("wrote", out)
}

apply :: proc(s: ^game.State, act: string) {
	if len(act) == 0 do return
	arg := act[1:]
	switch act[0] {
	case 'R': s.key_move = 1
	case 'L': s.key_move = -1
	case 'S': s.key_move = 0
	case 'K':
		deg, _ := strconv.parse_f32(arg)
		a := deg * math.RAD_PER_DEG
		game.handle_gesture(s, {kind = .Swipe, dir = {math.cos(a), math.sin(a)}})
	case 'J':
		// A full-length swipe: a full jump.
		deg, _ := strconv.parse_f32(arg)
		a := deg * math.RAD_PER_DEG
		game.handle_gesture(s, {kind = .Swipe, dir = {math.cos(a), math.sin(a)}, len = 1000})
	case 'Z':
		game.shock(s)
	case 'H':
		game.start_hang(s)
	case 'D':
		deg, _ := strconv.parse_f32(arg)
		game.handle_gesture(s, {kind = .Spin, angle = deg})
	case 'T':
		game.handle_gesture(s, {kind = .Tap})
	case 'U':
		// The tuning panel, open (U<n>: on view n).
		s.tune.open = true
		n, _ := strconv.parse_int(arg)
		s.tune.view = n
	case 'V':
		// The tuning panel in A/B mode.
		s.tune.open = true
		game.ab_start(s)
	case 'X':
		// The last hit: a splat.
		for !s.life.dying {
			s.life.mercy_t = 0
			game.hurt(s)
		}
	case 'W':
		// The goal reached (the banner).
		s.level.done, s.level.time, s.level.pass_speed, s.level.done_at = true, 39.6, 17, s.frame_time
		n, ok := strconv.parse_int(arg)
		if !ok do n = 3 // W<n>: through n of the three
		s.level.rings = n
		s.run.prev_best = 10 * 60
		for i in 0 ..< 3 do s.level.passed[i] = i < n
		s.run.splats, s.stats.defeated = 6, s.run.defeated0 + 5
		// A sample run report.
		s.level.time = 9 * 60 + 41.3
		s.run.zone_time = #partial {.Meadow = 2 * 60 + 12.4, .Cliffs = 2 * 60 + 3.9, .Lake = 2 * 60 + 31.6, .Storm = 2 * 60 + 53.4}
		for p, i in s.level.placed[:s.level.n] {
			switch game.CHUNKS[p.chunk].name {
			case "thump door": s.run.spot_splats[i] = 3
			case "low roof canyon": s.run.spot_splats[i] = 2
			case "dash pit": s.run.spot_splats[i] = 1
			}
		}
	case 'M':
		// The run frame: M0 the title, M1 paused, M2 a run (begin_run).
		n, _ := strconv.parse_int(arg)
		switch n {
		case 0: game.open_title(s)
		case 1: game.pause(s)
		case 2: game.begin_run(s, s.level.seed)
		}
	case 'Y':
		// The teach aids' ghost, at once (teach.odin).
		s.tuning.logic.ghost_idle = 0.01
	case 'B':
		// The main run's storm arena, at its post (BOS): Saggy past the gate.
		game.warp_boss(s)
	case 'G':
		// The generated level (G<seed>).
		n, _ := strconv.parse_int(arg)
		game.start_level(s, u32(n))
	case 'P':
		xy := strings.split(arg, ";")
		x, _ := strconv.parse_f32(xy[0])
		y, _ := strconv.parse_f32(xy[1])
		s.ball.pos, s.ball.vel = {x, y}, {}
		s.camera = s.ball.pos
	}
}
