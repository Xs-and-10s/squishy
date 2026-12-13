/*
The disc's show (Mark's idea): taking the disc at the shrine takes the
controls away for a moment. Squishy stops, rolls a step east, jumps and
goes flat disc (the updraft lifts him), back to a ball, lands, and the
controls are yours again. The disc part plays in slow motion (Mark), and a
touch ripple shows the gesture each step is: a held touch to his east for
the roll, a swipe up for the jump, the wiggle for the disc, a tap back.

It plays through the same calls a player's gestures make (demo.odin's
steps). While it plays, touches and keys are ignored and the level's clock
stops.
*/
package game

import "core:math"

import sdl "vendor:sdl3"

import "../gestures"

SHOW_STEPS := [?]Demo_Step{
	{0.4, .Roll, 0.1, 0}, // a step east (deg 0.1: east)
	{0.58, .Roll, 0, 0},
	{0.9, .Swipe, 270, 200},  // a jump N
	{1.12, .Spin, 0, 0},      // disc- (and slow motion)
	{2.2, .Tap, 0, 0},        // back to a ball
}
SHOW_SLOW :: 0.33 // the world's speed during the disc part (Hang Tap's is 0.12)
SHOW_MAX :: 6.0   // s: it ends by then whatever happens

Show :: struct {
	on:   bool,
	t:    f32, // s (real time) into it
	step: int,
	move: f32, // -1, 0, +1: its roll (move_intent reads it instead of the fingers)
	fell: bool, // back to a ball and falling (then it's over once he settles)
	k:    f32, // the world's speed now (eases to SHOW_SLOW and back)
	ripple_at: f32, // t of the last step's touch...
	ripple:    Demo_Act, // ...and which
}

show_start :: proc(s: ^State) {
	sh := &s.level.show
	sh^ = {on = true, k = 1, ripple_at = -9}
	b := &s.ball
	b.vel.x = 0
	if b.form != .Ball do cancel_form(s)
	gestures.cancel_all(&s.recognizer)
	b.hang_wait_finger, b.shock_finger, b.charge_finger, b.charge_t = 0, 0, 0, 0
}

// How fast the world runs for the show (1 when it isn't on).
show_scale :: proc(s: ^State) -> f32 {
	sh := &s.level.show
	return sh.on ? sh.k : 1
}

// Each tick (real time), before the world moves.
show_tick :: proc(s: ^State, dt: f32) {
	sh := &s.level.show
	if !sh.on do return
	b := &s.ball
	sh.t += dt
	for sh.step < len(SHOW_STEPS) && SHOW_STEPS[sh.step].at <= sh.t {
		st := SHOW_STEPS[sh.step]
		if st.act == .Roll {
			sh.move = st.deg == 0 ? 0 : 1
		} else {
			demo_do(s, st)
		}
		sh.ripple, sh.ripple_at = st.act, sh.t
		sh.step += 1
	}
	slow := b.form == .Disc && sh.step >= 4 && sh.step < len(SHOW_STEPS)
	sh.k += ((slow ? SHOW_SLOW : 1) - sh.k) * min(dt * 10, 1)
	// Done once he's down: on the ground, or (the shrine's updraft holds a
	// ball up a little) settled over it after the fall.
	after := sh.t - SHOW_STEPS[len(SHOW_STEPS) - 1].at
	settled := b.grounded || (after > 0.4 && b.vel.y > -0.5 && b.vel.y < 1.5 && sh.fell)
	if sh.step >= len(SHOW_STEPS) && b.vel.y > 3 do sh.fell = true
	done := sh.step >= len(SHOW_STEPS) && b.form == .Ball && settled
	if done || sh.t > SHOW_MAX || s.life.dying {
		sh^ = {}
		note_input(s, "level: show over")
	}
}

// The touch ripple: where a finger would be for the step just played,
// a ring that grows and fades (a roll's stays while it's held).
draw_show :: proc(r: ^sdl.Renderer, s: ^State) {
	sh := &s.level.show
	if !sh.on do return
	k := px_per_u(s)
	age := sh.t - sh.ripple_at
	c := world_to_px(s, s.ball.pos)
	col := [4]f32{1, 1, 1, 0}
	switch sh.ripple {
	case .Roll:
		if sh.move != 0 {
			p := c + {2.2 * k, 0}
			ring(r, p, (0.35 + 0.08 * math.sin(sh.t * 9)) * k, col + {0, 0, 0, 0.7})
		}
	case .Swipe:
		if age < 0.45 {
			a := 1 - age / 0.45
			thick_line(r, c + {0, 0.2 * k}, c + {0, (0.2 - 2.0 * min(age / 0.2, 1)) * k}, max(0.12 * k, thin_line(s)), col + {0, 0, 0, 0.7 * a})
		}
	case .Spin:
		if age < 1.0 {
			a := 1 - age
			N :: 6
			prev: Vec2
			for i in 0 ..= N {
				x := (f32(i) / N - 0.5) * 1.6
				y: f32 = 0.9 + (i % 2 == 0 ? -0.12 : 0.12)
				p := c + Vec2{x, y} * k
				if i > 0 do thick_line(r, prev, p, max(0.08 * k, thin_line(s)), col + {0, 0, 0, 0.8 * a})
				prev = p
			}
		}
	case .Tap:
		if age < 0.4 do ring(r, c, (0.6 + age * 3) * k, col + {0, 0, 0, 0.8 * (1 - age / 0.4)})
	case .Hang, .Charge, .Lift, .Shock, .Hurt, .Heal, .Smoothie, .Kick:
	}
}
