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
	A          (after G0) at the foot of zone 1's hatch shaft
	C<name>    (after G0) at the entry of the chunk named <name>
	W<n>       the goal reached through n Lollipops (default 3; the end screen follows)
	B          the boss: the main run's storm arena, at its post
	Q<n>       Saggy posed (after B, once he's in): 0 sat, 1 the gulp, 2 mid-hop,
	           3 landing jiggle, 4 thumped, 5 one dent, 6 two dents, 7 the 2 Medium, 8 the 4 Small,
	           9 the landing's shockwaves, 10 the lunge, 11 swallowed, 12 the quake's tell,
	           21-24 the zone tints (Meadow, Cliffs, Lake, Storm)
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
	case 'Q':
		// Saggy posed, for a look sheet (Q<n>; see pose_saggy).
		n, _ := strconv.parse_int(arg)
		pose_saggy(s, n)
	case 'G':
		// The generated level (G<seed>).
		n, _ := strconv.parse_int(arg)
		game.start_level(s, u32(n))
	case 'A':
		// Zone 1's hatch: at the foot of its shaft, under it.
		for p in s.level.placed[:s.level.n] do if game.CHUNKS[p.chunk].name == "hatch" {
			s.ball.pos, s.ball.vel = {p.x + 6.5, p.y - game.ball_radius(s)}, {}
			s.camera = s.ball.pos
		}
	case 'C':
		// At a chunk's entry, by name (C<name>; after G0), x u into it.
		for p in s.level.placed[:s.level.n] do if game.CHUNKS[p.chunk].name == arg {
			s.ball.pos, s.ball.vel = {p.x + 3, p.y - game.ball_radius(s)}, {}
			s.camera = s.ball.pos
		}
	case 'P':
		xy := strings.split(arg, ";")
		x, _ := strconv.parse_f32(xy[0])
		y, _ := strconv.parse_f32(xy[1])
		s.ball.pos, s.ball.vel = {x, y}, {}
		s.camera = s.ball.pos
	}
}

// Saggy in one pose, beside the ball, with a mud trail behind him.
pose_saggy :: proc(s: ^game.State, n: int) {
	bs := &s.boss
	bt := &s.tuning.boss
	if !bs.on do return
	if !bs.started do game.boss_start(s)
	bs.pieces, bs.mud, bs.drips, bs.ripples = {}, {}, {}, {}
	x := bs.x0 + 8
	s.ball.pos, s.ball.vel = {bs.x0 + 2, bs.floor - game.ball_radius(s)}, {}
	s.camera = {x - 2, bs.floor - 4}
	s.life.mercy_t = 5
	place :: proc(s: ^game.State, i: int, size: game.Boss_Size, x: f32, air: f32) -> ^game.Boss_Piece {
		bt := &s.tuning.boss
		p := &s.boss.pieces[i]
		r := bt.radius[size]
		p^ = {alive = true, size = size, hp = bt.hp[size], phase = .Rest, t = 99, face = -1, eye = -0.6, ground = true, sag = 1}
		p.pos = {x, s.boss.floor - r - air}
		if air > 0 do p.phase, p.ground, p.sag = .Air, false, 0.05
		return p
	}
	// The trail: puddles where he sat, spots where drips fell.
	for i in 0 ..< 2 do game.mud_spot(s, x + 4.6 + f32(i) * 5, 1.6, 6)
	for &m in bs.mud do if m.alive do m.age = 2.5
	for i in 0 ..< 6 do game.mud_spot(s, x + 2.4 + f32(i) * 0.7, 0.22, 6)
	switch n {
	case 0:
		place(s, 0, .Big, x, 0)
	case 1:
		p := place(s, 0, .Big, x, 0)
		p.phase, p.t, p.squash = .Windup, bt.windup[.Big] * 0.3, 0.42
	case 2:
		p := place(s, 0, .Big, x, 1.6)
		p.vel = {-1, -0.5}
		p.drip_t = 0
		for i in 0 ..< 5 {
			for &d in bs.drips do if !d.alive {
				d = {alive = true, pos = p.pos + {f32(i) * 0.5 - 1, 2.2 + f32(i % 3) * 0.6}, vel = {0, 3}, size = 0.12}
				break
			}
		}
	case 3:
		p := place(s, 0, .Big, x, 0)
		p.jiggle, p.jig_t, p.squash = 1, 0.2, 0.2
		game.mud_spot(s, x, 1.8, 6)
	case 4:
		p := place(s, 0, .Big, x, 0)
		p.hurt, p.squash, p.hp, p.spin = 0.45, 0.55, 2, 0
		p.scars[0], p.nscar = {x = -0.3, dent = 1, seed = 0.3}, 1
	case 5:
		p := place(s, 0, .Big, x, 0)
		p.hp = 2
		p.scars[0], p.nscar = {x = -0.3, dent = 0.6, seed = 0.3}, 1
	case 6:
		p := place(s, 0, .Big, x, 0)
		p.hp = 1
		p.scars[0], p.scars[1], p.nscar = {x = -0.32, dent = 0.35, seed = 0.3}, {x = 0.3, dent = 0.7, seed = 0.7}, 2
	case 7:
		a := place(s, 0, .Medium, x - 1.5, 0)
		a.eye = -1
		b := place(s, 1, .Medium, x + 3, 1)
		b.eye = 1
	case 9:
		// Just landed: the shockwaves running out.
		p := place(s, 0, .Big, x, 0)
		p.jiggle, p.jig_t = 1, 0.25
		for dir, j in ([2]f32{-1, 1}) do bs.ripples[j] = {alive = true, x = x + dir * 3.4, y = bs.floor, dir = dir, gone = 1, reach = 6}
	case 10:
		// The lunge: mouth wide, along the floor at you.
		p := place(s, 0, .Big, x, 0)
		p.phase, p.lunge_left, p.face, p.eye = .Lunge, 99, -1, -1
		s.ball.pos.x = x - 5.5
	case 11:
		// Swallowed: Squishy inside him.
		p := place(s, 0, .Big, x, 0)
		p.full = true
		bs.swallowed, bs.swallow_t = 1, 5
	case 12:
		// The quake's tell: a deep squash before the belly flop.
		p := place(s, 0, .Big, x, 0)
		p.move, p.phase, p.t = .Quake, .Windup, bt.windup[.Big] * 0.4
	case 21, 22, 23, 24:
		// The zone tints (for mini-bosses in the real game).
		place(s, 0, .Big, x, 0)
		bs.look = game.Zone(n - 20)
	case 8:
		for i in 0 ..< 4 {
			p := place(s, i, .Small, x - 2.5 + f32(i) * 1.9, i == 2 ? 1 : 0)
			p.eye = i < 2 ? -1 : 1
		}
	}
}
