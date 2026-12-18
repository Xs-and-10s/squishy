// The recognizer, driven by synthetic touch sequences. No SDL.
package gestures_test

import "core:math"
import "core:testing"

import g "../../src/gestures"

Rec :: g.Recognizer

new_rec :: proc() -> Rec {
	r: Rec
	g.init(&r, g.DEFAULT_CONFIG)
	return r
}

// The retired wiggle, turned back on (spin_on) to test how it works.
wiggle_rec :: proc() -> Rec {
	r := new_rec()
	r.cfg.spin_on = true
	return r
}

// A straight stroke from a to b over dur seconds, sampled at 120 Hz.
stroke :: proc(r: ^Rec, id: u64, a, b: g.Vec2, t0, dur: f64, lift := true) -> f64 {
	g.feed(r, {id = id, phase = .Down, pos = a, time = t0})
	steps := max(int(dur * 120), 1)
	for i in 1 ..= steps {
		k := f32(i) / f32(steps)
		g.feed(r, {id = id, phase = .Move, pos = a + (b - a) * k, time = t0 + dur * f64(k)})
	}
	if lift do g.feed(r, {id = id, phase = .Up, pos = b, time = t0 + dur})
	return t0 + dur
}

// The pizza-dough wiggle: back and forth along angle (deg, y down).
// band: it lands on Squishy's column (a charge finger), where the disc starts.
wiggle :: proc(r: ^Rec, id: u64, at: g.Vec2, angle: f32, amp: f32, legs: int, leg_time: f64, band := true) {
	a := angle * math.RAD_PER_DEG
	d := g.Vec2{math.cos(a), math.sin(a)}
	t := 0.0
	g.feed(r, {id = id, phase = .Down, pos = at, time = t})
	if band do g.set_charge(r, id)
	pos := at
	for leg in 0 ..< legs {
		target := at + d * amp * (leg % 2 == 0 ? 1 : -1)
		// Elliptical: a little sideways bulge, like a real hand.
		side := g.Vec2{-d.y, d.x} * amp * 0.15 * (leg % 2 == 0 ? 1 : -1)
		start := pos
		N :: 16
		for i in 1 ..= N {
			k := f32(i) / N
			p := start + (target - start) * k + side * math.sin(k * math.PI)
			g.feed(r, {id = id, phase = .Move, pos = p, time = t + leg_time * f64(k)})
		}
		pos = target
		t += leg_time
	}
	g.feed(r, {id = id, phase = .Up, pos = pos, time = t})
}

@(test)
tap :: proc(t: ^testing.T) {
	r := new_rec()
	g.feed(&r, {id = 1, phase = .Down, pos = {100, 100}, time = 0})
	g.feed(&r, {id = 1, phase = .Up, pos = {102, 101}, time = 0.1})
	out := g.take(&r)
	testing.expect_value(t, len(out), 1)
	testing.expect_value(t, out[0].kind, g.Kind.Tap)
}

@(test)
hold_is_move_not_tap :: proc(t: ^testing.T) {
	r := new_rec()
	g.feed(&r, {id = 1, phase = .Down, pos = {100, 100}, time = 0})
	testing.expect(t, g.is_move_finger(&r.fingers[0]), "moves the ball the moment it lands")
	g.feed(&r, {id = 1, phase = .Move, pos = {103, 100}, time = 0.3})
	testing.expect_value(t, r.fingers[0].role, g.Role.Move)
	g.feed(&r, {id = 1, phase = .Up, pos = {103, 100}, time = 1.0})
	testing.expect_value(t, len(g.take(&r)), 0)
}

@(test)
swipe_on_lift :: proc(t: ^testing.T) {
	r := new_rec()
	stroke(&r, 1, {100, 100}, {100, 150}, 0, 0.08) // 50 pt down, quick
	out := g.take(&r)
	testing.expect_value(t, len(out), 1)
	testing.expect_value(t, out[0].kind, g.Kind.Swipe)
	testing.expect(t, out[0].dir.y > 0.99, "points down")
}

@(test)
swipe_early :: proc(t: ^testing.T) {
	r := new_rec()
	stroke(&r, 1, {100, 100}, {200, 100}, 0, 0.1, lift = false)
	out := g.take(&r)
	testing.expect_value(t, len(out), 1)
	testing.expect_value(t, out[0].kind, g.Kind.Swipe)
	testing.expect(t, out[0].dir.x > 0.99, "points right")
	g.feed(&r, {id = 1, phase = .Up, pos = {200, 100}, time = 0.2})
	testing.expect_value(t, len(g.take(&r)), 0) // fires once
}

@(test)
slow_drag_is_not_a_swipe :: proc(t: ^testing.T) {
	r := new_rec()
	stroke(&r, 1, {100, 100}, {160, 100}, 0, 0.8)
	testing.expect_value(t, len(g.take(&r)), 0)
}

@(test)
flick_from_held_finger :: proc(t: ^testing.T) {
	r: Rec
	cfg := g.DEFAULT_CONFIG
	cfg.flick_min = 55 // off by default
	g.init(&r, cfg)
	g.feed(&r, {id = 1, phase = .Down, pos = {100, 300}, time = 0})
	g.feed(&r, {id = 1, phase = .Move, pos = {101, 300}, time = 0.5}) // held: a move finger
	testing.expect_value(t, r.fingers[0].role, g.Role.Move)
	stroke_from := 0.5
	for i in 1 ..= 10 {
		g.feed(&r, {id = 1, phase = .Move, pos = {101, 300 - f32(i) * 7}, time = stroke_from + f64(i) * 0.01})
	}
	out := only(g.take(&r), .Swipe) // (an up Drag fires on the way: stand up from a duck)
	testing.expect_value(t, len(out), 1)
	testing.expect_value(t, out[0].kind, g.Kind.Swipe)
	testing.expect(t, out[0].dir.y < -0.99, "points up")
	testing.expect(t, g.is_move_finger(&r.fingers[0]), "keeps rolling after the jump")
}

only :: proc(all: []g.Gesture, k: g.Kind) -> []g.Gesture {
	@(static) buf: [16]g.Gesture
	n := 0
	for x in all do if x.kind == k && n < len(buf) {
		buf[n] = x
		n += 1
	}
	return buf[:n]
}

// A held move finger, then moved by d over dur s (120 Hz).
held_then :: proc(r: ^Rec, d: g.Vec2, dur: f64) -> []g.Gesture {
	g.feed(r, {id = 1, phase = .Down, pos = {300, 500}, time = 0})
	g.feed(r, {id = 1, phase = .Move, pos = {301, 500}, time = 0.3})
	_ = g.take(r)
	steps := max(int(dur * 120), 1)
	for i in 1 ..= steps {
		k := f32(i) / f32(steps)
		g.feed(r, {id = 1, phase = .Move, pos = g.Vec2{301, 500} + d * k, time = 0.3 + dur * f64(k)})
	}
	return g.take(r)
}

@(test)
drag_down_from_held_thumb :: proc(t: ^testing.T) {
	r := new_rec()
	out := held_then(&r, {0, 36}, 0.15)
	testing.expect_value(t, len(out), 1)
	testing.expect_value(t, out[0].kind, g.Kind.Drag)
	testing.expect(t, out[0].dir.y > 0.99, "points down")
	testing.expect(t, g.is_move_finger(&r.fingers[0]), "still a move thumb")
	// 40° off vertical still counts; once per pull.
	r = new_rec()
	out = held_then(&r, {28, 34}, 0.2)
	testing.expect_value(t, len(out), 1)
	r = new_rec()
	out = held_then(&r, {0, 90}, 0.25)
	testing.expect_value(t, len(out), 1)
}

@(test)
drag_down_needs_steep_quick_and_far :: proc(t: ^testing.T) {
	r := new_rec()
	testing.expect_value(t, len(held_then(&r, {60, 32}, 0.2)), 0) // sideways (the fence): no
	r = new_rec()
	testing.expect_value(t, len(held_then(&r, {0, 24}, 0.15)), 0) // too short
	r = new_rec()
	testing.expect_value(t, len(held_then(&r, {0, 36}, 0.8)), 0) // slow drift
	// Out along the fence and back, drifting down as it goes (zigzag): no.
	r = new_rec()
	_ = held_then(&r, {-90, 12}, 8.0 / 60)
	p := r.fingers[0].pos
	tm := 0.3 + 8.0 / 60
	n := 0
	for sg in ([][2]f32{{60, 10}, {40, 30}}) {
		for _ in 0 ..< 8 {
			p += sg / 8
			tm += 1.0 / 60
			g.feed(&r, {id = 1, phase = .Move, pos = p, time = tm})
			n += len(g.take(&r))
		}
	}
	testing.expect_value(t, n, 0)
	// On a wall a pull down is the wall-jump flick's.
	r = new_rec()
	r.down_flicks = true
	out := held_then(&r, {0, 60}, 0.1)
	testing.expect_value(t, len(out), 1)
	testing.expect_value(t, out[0].kind, g.Kind.Swipe)
}

@(test)
drag_back_up_slowly :: proc(t: ^testing.T) {
	r := new_rec()
	out := held_then(&r, {0, -34}, 0.7)
	testing.expect_value(t, len(out), 1)
	testing.expect_value(t, out[0].kind, g.Kind.Drag)
	testing.expect(t, out[0].dir.y < -0.99, "points up")
	// Down, then back up: one each; then down again re-arms.
	r = new_rec()
	out = held_then(&r, {0, 36}, 0.15)
	testing.expect_value(t, len(out), 1)
	for i in 1 ..= 60 do g.feed(&r, {id = 1, phase = .Move, pos = {301, 536 - f32(i) * 0.6}, time = 0.45 + f64(i) / 120})
	out = g.take(&r)
	testing.expect_value(t, len(out), 1)
	testing.expect(t, len(out) == 1 && out[0].dir.y < 0, "up")
}

@(test)
spin_angles :: proc(t: ^testing.T) {
	Case :: struct {
		angle, want: f32,
	}
	cases := []Case{{0, 0}, {14, 0}, {20, 0}, {30, 45}, {44, 45}, {60, 45}, {75, 90}, {88, 90}, {120, 135}, {136, 135}, {160, 0}, {-12, 0}, {192, 0}}
	for c in cases {
		r := wiggle_rec()
		wiggle(&r, 1, {200, 400}, c.angle, 30, 4, 0.07)
		out := g.take(&r)
		testing.expect_value(t, len(out), 1)
		if len(out) != 1 do continue
		testing.expect_value(t, out[0].kind, g.Kind.Spin)
		testing.expectf(t, g.snap_tilt(out[0].angle) == c.want, "wiggle at %v: axis %v snapped to %v, want %v", c.angle, out[0].angle, g.snap_tilt(out[0].angle), c.want)
	}
}

@(test)
slow_wiggle_is_not_a_spin :: proc(t: ^testing.T) {
	r := wiggle_rec()
	wiggle(&r, 1, {200, 400}, 0, 30, 3, 2.0) // legs far slower than spin_window: too slow
	for o in g.take(&r) do testing.expect(t, o.kind != .Spin, "no spin")
}

@(test)
snap :: proc(t: ^testing.T) {
	testing.expect_value(t, g.snap_tilt(0), 0)
	testing.expect_value(t, g.snap_tilt(22), 0) // flat gets 22.5° either side
	testing.expect_value(t, g.snap_tilt(158), 0)
	testing.expect_value(t, g.snap_tilt(178), 0)
	testing.expect_value(t, g.snap_tilt(23), 45)
	testing.expect_value(t, g.snap_tilt(67), 45)
	testing.expect_value(t, g.snap_tilt(68), 90)
	testing.expect_value(t, g.snap_tilt(112), 90)
	testing.expect_value(t, g.snap_tilt(113), 135)
	testing.expect_value(t, g.snap_tilt(157), 135)
}

// Land in the neutral zone, then slide across: still a move finger
// (slow enough not to be a swipe), and quick early slides become one again.
@(test)
slide_keeps_moving :: proc(t: ^testing.T) {
	r := new_rec()
	g.feed(&r, {id = 1, phase = .Down, pos = {200, 400}, time = 0})
	// A fairly quick slide right, 35 pt in 0.1 s: a stroke at first...
	for i in 1 ..= 10 do g.feed(&r, {id = 1, phase = .Move, pos = {200 + f32(i) * 3.5, 400}, time = f64(i) * 0.01})
	testing.expect_value(t, r.fingers[0].role, g.Role.Stroke)
	// ...then held there: no swipe, and it's moving the ball again.
	g.feed(&r, {id = 1, phase = .Move, pos = {241, 400}, time = 0.4})
	testing.expect(t, g.is_move_finger(&r.fingers[0]), "a move finger again")
	// Slide all the way to the other side, slowly.
	for i in 1 ..= 40 do g.feed(&r, {id = 1, phase = .Move, pos = {241 - f32(i) * 3, 400}, time = 0.4 + f64(i) * 0.02})
	testing.expect(t, g.is_move_finger(&r.fingers[0]), "still moving")
	testing.expect_value(t, len(g.take(&r)), 0)
}

@(test)
swipe_reports_its_finger :: proc(t: ^testing.T) {
	r := new_rec()
	stroke(&r, 42, {100, 100}, {100, 200}, 0, 0.1, lift = false)
	out := g.take(&r)
	testing.expect_value(t, len(out), 1)
	testing.expect_value(t, out[0].finger, 42)
	testing.expect(t, g.finger_down(&r, 42), "still down: the jump is held")
	g.feed(&r, {id = 42, phase = .Up, pos = {100, 200}, time = 0.3})
	testing.expect(t, !g.finger_down(&r, 42), "lifted")
}

// With the default upward-only flick, a fast sideways slide of a held thumb
// is just movement.
@(test)
sideways_slide_of_held_finger_is_not_a_kick :: proc(t: ^testing.T) {
	r := new_rec()
	g.feed(&r, {id = 1, phase = .Down, pos = {100, 300}, time = 0})
	g.feed(&r, {id = 1, phase = .Move, pos = {101, 300}, time = 0.5})
	for i in 1 ..= 10 do g.feed(&r, {id = 1, phase = .Move, pos = {101 + f32(i) * 8, 300}, time = 0.5 + f64(i) * 0.01})
	testing.expect_value(t, len(g.take(&r)), 0)
	for i in 1 ..= 8 do g.feed(&r, {id = 1, phase = .Move, pos = {181, 300 - f32(i) * 7}, time = 0.7 + f64(i) * 0.01})
	out := g.take(&r)
	testing.expect_value(t, len(out), 1)
	if len(out) == 1 do testing.expect(t, out[0].dir.y < -0.5, "an upward flick jumps")
}

// A charge finger can be held as long as it likes, then swipe; the swipe
// says how long it was held.
@(test)
charge_finger_holds_then_swipes :: proc(t: ^testing.T) {
	r := new_rec()
	g.feed(&r, {id = 3, phase = .Down, pos = {200, 400}, time = 0})
	g.set_charge(&r, 3)
	testing.expect(t, !g.is_move_finger(&r.fingers[0]), "never moves the ball")
	g.feed(&r, {id = 3, phase = .Move, pos = {202, 400}, time = 0.6})
	stroke_t := 0.6
	for i in 1 ..= 10 do g.feed(&r, {id = 3, phase = .Move, pos = {202 + f32(i) * 8, 400}, time = stroke_t + f64(i) * 0.01})
	out := g.take(&r)
	testing.expect_value(t, len(out), 1)
	if len(out) == 1 {
		testing.expect_value(t, out[0].kind, g.Kind.Swipe)
		testing.expectf(t, out[0].hold > 0.55, "held %v", out[0].hold)
	}
}

// A quick touch on the column (no stroke) is still a tap.
@(test)
charge_finger_tap :: proc(t: ^testing.T) {
	r := new_rec()
	g.feed(&r, {id = 3, phase = .Down, pos = {200, 400}, time = 0})
	g.set_charge(&r, 3)
	g.feed(&r, {id = 3, phase = .Up, pos = {200, 400}, time = 0.1})
	out := g.take(&r)
	testing.expect_value(t, len(out), 1)
	if len(out) == 1 do testing.expect_value(t, out[0].kind, g.Kind.Tap)
}

// [24] An early swipe's finger, still down, slid sideways: a move finger
// again (steer the jump).
@(test)
slide_after_swipe_steers :: proc(t: ^testing.T) {
	r := new_rec()
	g.feed(&r, {id = 1, phase = .Down, pos = {200, 500}, time = 0})
	for i in 1 ..= 8 do g.feed(&r, {id = 1, phase = .Move, pos = {200, 500 - f32(i) * 8}, time = f64(i) * 0.01})
	out := g.take(&r)
	testing.expect_value(t, len(out), 1)
	testing.expect_value(t, r.fingers[0].role, g.Role.Spent)
	g.feed(&r, {id = 1, phase = .Move, pos = {230, 436}, time = 0.15})
	testing.expect(t, g.is_move_finger(&r.fingers[0]), "steering now")
	testing.expect_value(t, len(g.take(&r)), 0)
}

// The disc only starts on Squishy's column: the same wiggle anywhere else
// is nothing (not a swipe, not a spin).
@(test)
wiggle_off_the_band_is_nothing :: proc(t: ^testing.T) {
	r := wiggle_rec()
	wiggle(&r, 1, {200, 400}, 0, 30, 3, 0.07, band = false)
	testing.expect_value(t, len(g.take(&r)), 0)
}

// Generous: a there-and-back of 20 pt legs, at a relaxed pace, after the
// finger rested on the column for half a second, is a disc.
@(test)
band_wiggle_after_a_rest :: proc(t: ^testing.T) {
	r := wiggle_rec()
	g.feed(&r, {id = 1, phase = .Down, pos = {200, 400}, time = 0})
	g.set_charge(&r, 1)
	tt := 0.5
	for i in 1 ..= 10 do g.feed(&r, {id = 1, phase = .Move, pos = {200 + f32(i) * 2, 400 + f32(i) * 0.5}, time = tt + f64(i) * 0.012})
	for i in 1 ..= 10 do g.feed(&r, {id = 1, phase = .Move, pos = {220 - f32(i) * 2, 405 - f32(i) * 0.5}, time = tt + 0.12 + f64(i) * 0.012})
	out := g.take(&r)
	testing.expect_value(t, len(out), 1)
	if len(out) == 1 {
		testing.expect_value(t, out[0].kind, g.Kind.Spin)
		testing.expect_value(t, g.snap_tilt(out[0].angle), 0) // a sloppy, slightly tilted wiggle: still flat
	}
}

// A single flick from the column (no wiggle back) stays a swipe: the hang
// moves and the ground dash.
@(test)
band_flick_is_a_swipe :: proc(t: ^testing.T) {
	r := new_rec()
	g.feed(&r, {id = 1, phase = .Down, pos = {200, 400}, time = 0})
	g.set_charge(&r, 1)
	for i in 1 ..= 6 do g.feed(&r, {id = 1, phase = .Move, pos = {200 + f32(i) * 9, 400}, time = 0.3 + f64(i) * 0.01})
	g.feed(&r, {id = 1, phase = .Up, pos = {254, 400}, time = 0.37})
	out := g.take(&r)
	testing.expect_value(t, len(out), 1)
	if len(out) == 1 do testing.expect_value(t, out[0].kind, g.Kind.Swipe)
}

// Two fingers land together around center along angle (deg, y down), gap0
// apart, and spread to gap1 over dur, sampled at 120 Hz, interleaved like
// real touch events. lift: which finger lifts first (1 or 2; 0 = neither).
spread :: proc(r: ^Rec, center: g.Vec2, angle, gap0, gap1: f32, dur: f64, lift := 1, end_angle: f32 = -1) {
	a0 := angle * math.RAD_PER_DEG
	a1 := (end_angle < 0 ? angle : end_angle) * math.RAD_PER_DEG
	at :: proc(c: g.Vec2, a, gap: f32, side: f32) -> g.Vec2 {
		return c + g.Vec2{math.cos(a), math.sin(a)} * gap * 0.5 * side
	}
	g.feed(r, {id = 1, phase = .Down, pos = at(center, a0, gap0, -1), time = 0})
	g.feed(r, {id = 2, phase = .Down, pos = at(center, a0, gap0, 1), time = 0.02})
	steps := max(int(dur * 120), 1)
	p1, p2: g.Vec2
	for i in 1 ..= steps {
		k := f32(i) / f32(steps)
		gap := gap0 + (gap1 - gap0) * k
		a := a0 + (a1 - a0) * k
		t := 0.02 + dur * f64(k)
		p1, p2 = at(center, a, gap, -1), at(center, a, gap, 1)
		g.feed(r, {id = 1, phase = .Move, pos = p1, time = t})
		g.feed(r, {id = 2, phase = .Move, pos = p2, time = t + 0.001})
	}
	t := 0.03 + dur
	if lift == 1 {
		g.feed(r, {id = 1, phase = .Up, pos = p1, time = t})
		g.feed(r, {id = 2, phase = .Up, pos = p2, time = t + 0.05})
	} else if lift == 2 {
		g.feed(r, {id = 2, phase = .Up, pos = p2, time = t})
		g.feed(r, {id = 1, phase = .Up, pos = p1, time = t + 0.05})
	}
}

only_kind :: proc(t: ^testing.T, out: []g.Gesture, kind: g.Kind, loc := #caller_location) -> (g.Gesture, bool) {
	testing.expect_value(t, len(out), 1, loc)
	if len(out) != 1 do return {}, false
	testing.expect_value(t, out[0].kind, kind, loc)
	return out[0], out[0].kind == kind
}

@(test)
spread_each_tilt :: proc(t: ^testing.T) {
	// The four tilts, from each finger lifting first, and near the sector edges.
	cases := [][2]f32{{0, 0}, {45, 45}, {90, 90}, {135, 135}, {180, 0}, {225, 45}, {20, 0}, {33, 0}, {148, 0}, {212, 0}, {40, 45}, {115, 135}, {170, 0}, {300, 135}}
	for c in cases {
		for lift in 1 ..= 2 {
			r := new_rec()
			spread(&r, {200, 300}, c[0], 30, 110, 0.18, lift)
			gs, ok := only_kind(t, g.take(&r), .Spread)
			if !ok do continue
			got := g.snap_spread(gs.angle, g.DEFAULT_CONFIG.spread_flat_deg)
			testing.expectf(t, got == c[1], "spread at %v -> %v (angle %v), want %v", c[0], got, gs.angle, c[1])
			testing.expect(t, gs.finger == u64(lift) && gs.finger2 == u64(3 - lift))
		}
	}
}

@(test)
spread_angle_is_the_end_line :: proc(t: ^testing.T) {
	// Start flat, rotate to 45 while spreading: the angle at the lift counts.
	r := new_rec()
	spread(&r, {200, 300}, 0, 30, 110, 0.25, 1, 45)
	gs, ok := only_kind(t, g.take(&r), .Spread)
	if ok do testing.expect_value(t, g.snap_spread(gs.angle, 35), f32(45))
}

@(test)
spread_fingers_dont_move_or_kick :: proc(t: ^testing.T) {
	r := new_rec()
	spread(&r, {200, 300}, 90, 30, 140, 0.2, 0) // a long vertical spread, still held
	testing.expect_value(t, len(g.take(&r)), 0) // no early swipes, up or down
	for &f in r.fingers do if f.active {
		testing.expect_value(t, f.role, g.Role.Pair)
		testing.expect(t, !g.is_move_finger(&f))
	}
	testing.expect(t, g.paired(&r, 1) && g.paired(&r, 2))
}

@(test)
pinch_and_small_spread_are_nothing :: proc(t: ^testing.T) {
	r := new_rec()
	spread(&r, {200, 300}, 0, 120, 40, 0.2) // pinch (zoom out): two inward swipes, not a disc
	for gs in g.take(&r) do testing.expect(t, gs.kind != .Spread)
	r = new_rec()
	spread(&r, {200, 300}, 0, 40, 70, 0.2) // grew 30 < spread_pt
	testing.expect_value(t, len(g.take(&r)), 0)
}

@(test)
spread_off :: proc(t: ^testing.T) {
	r: Rec
	cfg := g.DEFAULT_CONFIG
	cfg.spread_pt = 0
	g.init(&r, cfg)
	spread(&r, {200, 300}, 0, 30, 110, 0.18)
	for gs in g.take(&r) do testing.expect(t, gs.kind != .Spread)
}

@(test)
held_thumb_and_swipe_is_not_a_spread :: proc(t: ^testing.T) {
	// A move thumb held for a while, then the other thumb swipes away from it.
	r := new_rec()
	g.feed(&r, {id = 1, phase = .Down, pos = {60, 600}, time = 0})
	g.feed(&r, {id = 1, phase = .Move, pos = {61, 600}, time = 0.3})
	stroke(&r, 2, {300, 600}, {360, 560}, 0.5, 0.08)
	gs, ok := only_kind(t, g.take(&r), .Swipe)
	_ = gs
	testing.expect(t, ok && g.is_move_finger(&r.fingers[0]))
}

@(test)
both_thumbs_land_one_swipes :: proc(t: ^testing.T) {
	// Both land together; the left one holds still, the right one swipes
	// away from it: a swipe (only one finger moved apart).
	r := new_rec()
	g.feed(&r, {id = 1, phase = .Down, pos = {60, 600}, time = 0})
	g.feed(&r, {id = 2, phase = .Down, pos = {300, 600}, time = 0.03})
	for i in 1 ..= 12 {
		k := f32(i) / 12
		g.feed(&r, {id = 1, phase = .Move, pos = {60 - k, 600 + k}, time = 0.03 + 0.08 * f64(k)})
		g.feed(&r, {id = 2, phase = .Move, pos = {300 + 50 * k, 600 - 30 * k}, time = 0.03 + 0.08 * f64(k)})
	}
	g.feed(&r, {id = 2, phase = .Up, pos = {350, 570}, time = 0.12})
	_, ok := only_kind(t, g.take(&r), .Swipe)
	testing.expect(t, ok)
}

@(test)
two_finger_pan_is_not_a_spread :: proc(t: ^testing.T) {
	// Both fingers move the same way together: no Pair.
	r := new_rec()
	g.feed(&r, {id = 1, phase = .Down, pos = {100, 300}, time = 0})
	g.feed(&r, {id = 2, phase = .Down, pos = {160, 300}, time = 0.01})
	for i in 1 ..= 20 {
		k := f32(i) / 20
		g.feed(&r, {id = 1, phase = .Move, pos = {100 + 60 * k, 300}, time = 0.01 + 0.15 * f64(k)})
		g.feed(&r, {id = 2, phase = .Move, pos = {160 + 80 * k, 300}, time = 0.01 + 0.15 * f64(k)})
	}
	for &f in r.fingers do if f.active do testing.expect(t, f.role != .Pair)
}

@(test)
spread_flat_is_widest :: proc(t: ^testing.T) {
	F :: 35
	for c in ([][2]f32{{0, 0}, {34, 0}, {146, 0}, {-30, 0}, {36, 45}, {67, 45}, {68, 90}, {112, 90}, {113, 135}, {144, 135}}) {
		testing.expectf(t, g.snap_spread(c[0], F) == c[1], "%v -> %v, want %v", c[0], g.snap_spread(c[0], F), c[1])
	}
	// flat_deg 22.5 is the wiggle's even split.
	for a in 0 ..< 180 do testing.expect_value(t, g.snap_spread(f32(a) + 0.3, 22.5), g.snap_tilt(f32(a) + 0.3))
}
