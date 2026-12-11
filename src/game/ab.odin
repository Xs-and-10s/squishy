package game

import "core:fmt"

import sdl "vendor:sdl3"

/*
A/B tuning (movement constants pass): the game tunes the feels (feel.odin)
by asking you which of two feels better, never for a number.

A/B on the TUN panel starts it. Each round changes one feel (they take
turns): one of A and B is how it is now, the other has that feel nudged.
Which is which is hidden, so you judge by feel alone. The big button flips
between them (it shows which one is live), so play, flip, play again, then
KEEP A or KEEP B.

- Keep the nudged one: it becomes the new "now", and that feel's next nudge
  goes the same way, a little bigger.
- Keep the old one: the next nudge for that feel goes the other way, and
  smaller.

So each feel closes in on what you like, in steps that shrink as you get
close (a simple evolution strategy, steered by your picks). END keeps the
current best and stops. COPY lists everything that changed, as always.
*/

// The feels A/B takes turns on (the speeds themselves stay yours to set).
AB_FEELS :: [?]Feel {
	.Jump_Height, .Jump_Time, .Fall_Weight, .Hop_Height, .Run_Time, .Stop_Distance,
	.Turn_Time, .Roll_Time, .Double_Height, .Hang_Height, .Climb_Height, .Super_Height, .Critical_Height,
}

AB_Test :: struct {
	on:        bool,
	best:      Tuning, // what you've kept so far
	other:     Tuning, // this round's nudge
	b_is_new:  bool,   // (hidden) the nudge is B, else A
	showing_b: bool,
	feel:      Feel,   // what this round nudges
	turn:      int,
	delta:     [Feel]f32, // each feel's next nudge, signed
	picks:     int,
	rng:       u32,
}

ab_start :: proc(s: ^State) {
	ab := &s.tune.ab
	ab^ = {on = true, best = s.tuning, rng = u32(s.frame_time * 997) | 1}
	for f in Feel do ab.delta[f] = 3 * FEEL_STEPS[f]
	ab_round(s)
	note_input(s, "A/B: on")
}

ab_stop :: proc(s: ^State) {
	ab := &s.tune.ab
	if !ab.on do return
	s.tuning = ab.best
	ab.on = false
	s.tune.dirty_t = 0.01
	note_input(s, "A/B: ended after %d picks", ab.picks)
}

// The next round: the next feel, nudged.
ab_round :: proc(s: ^State) {
	ab := &s.tune.ab
	feels := AB_FEELS
	ab.feel = feels[ab.turn % len(feels)]
	ab.turn += 1
	ab.other = ab.best
	now := feel_measure(ab.best, ab.feel)
	target := max(now + ab.delta[ab.feel], FEEL_STEPS[ab.feel])
	feel_set(&ab.other, ab.feel, target)
	ab.rng = ab.rng * 1664525 + 1013904223
	ab.b_is_new = (ab.rng >> 16) & 1 == 1
	ab.showing_b = false
	ab_apply(s)
}

ab_apply :: proc(s: ^State) {
	ab := &s.tune.ab
	s.tuning = ab.showing_b == ab.b_is_new ? ab.other : ab.best
	s.tune.dirty_t = 0.01
}

ab_flip :: proc(s: ^State) {
	ab := &s.tune.ab
	if !ab.on do return
	ab.showing_b = !ab.showing_b
	ab_apply(s)
}

ab_keep :: proc(s: ^State, chose_b: bool) {
	ab := &s.tune.ab
	if !ab.on do return
	f := ab.feel
	if chose_b == ab.b_is_new {
		ab.best = ab.other
		ab.delta[f] *= 1.25 // the same way, a little further
		note_input(s, "A/B: %s -> %.2f kept", FEEL_NAMES[f], feel_measure(ab.best, f))
	} else {
		ab.delta[f] *= -0.6 // the other way, smaller
		note_input(s, "A/B: %s stays %.2f", FEEL_NAMES[f], feel_measure(ab.best, f))
	}
	// Never finer than half a step (it can't be felt), never wild.
	lim := FEEL_STEPS[f]
	if abs(ab.delta[f]) < lim * 0.5 do ab.delta[f] = ab.delta[f] < 0 ? -lim * 0.5 : lim * 0.5
	if abs(ab.delta[f]) > lim * 8 do ab.delta[f] = ab.delta[f] < 0 ? -lim * 8 : lim * 8
	ab.picks += 1
	ab_round(s)
}

draw_ab :: proc(r: ^sdl.Renderer, s: ^State, o: Vec2, w, row, cw: f32) {
	ab := &s.tune.ab
	pt := s.px_per_pt
	mid := (row - cw) * 0.5
	text(r, s, o.x + 8 * pt, o.y + 2 * row + mid, fmt.ctprintf("this round: %s", FEEL_NAMES[ab.feel]), {0.6, 0.85, 1, 1})
	text(r, s, o.x + 8 * pt, o.y + 3 * row + mid, "one of A/B is changed: play, flip", {1, 1, 1, 0.55})
	// The flip button: the live one, big.
	fy := o.y + 4 * row
	fill_rect(r, {o.x + 6 * pt, fy + 3 * pt}, {w - 12 * pt, 2 * row - 6 * pt}, ab.showing_b ? [4]f32{0.95, 0.6, 0.25, 0.35} : [4]f32{0.3, 0.6, 1, 0.35})
	big := text_scale(s) * 2.5
	letter: cstring = ab.showing_b ? "B" : "A"
	sdl.SetRenderScale(r, big, big)
	set_color(r, {1, 1, 1, 1})
	bw := f32(sdl.DEBUG_TEXT_FONT_CHARACTER_SIZE) * big
	sdl.RenderDebugText(r, (o.x + (w - bw) * 0.5) / big, (fy + (2 * row - bw) * 0.5) / big, letter)
	sdl.SetRenderScale(r, 1, 1)
	text(r, s, o.x + w - 15 * cw, fy + 2 * row - cw - 8 * pt, "tap to flip", {1, 1, 1, 0.6})
	// Keep A | keep B.
	ky := o.y + 7 * row
	half := w * 0.5
	labels := [2]cstring{"KEEP A", "KEEP B"}
	for l, i in labels {
		x := o.x + f32(i) * half
		fill_rect(r, {x + 4 * pt, ky + 4 * pt}, {half - 8 * pt, 2 * row - 8 * pt}, {1, 1, 1, 0.14})
		text(r, s, x + (half - 6 * cw) * 0.5, ky + row - cw * 0.5, l, {1, 1, 1, 0.95})
	}
}
