/*
Desktop only: the mouse is one finger (drag to swipe, wiggle to spin, click
to tap, hold left/right of the ball to roll), and the keys roll the ball so
you can hold a direction and swipe with the mouse at the same time.
A right-drag is the two-finger spread: two fingers spread out from where
it pressed, one under the mouse and its mirror opposite.

	Left / A, Right / D   roll
	R                     ball back to the start
	O                     swap the window between portrait and landscape
	F1                    debug overlay
	Esc                   quit

Real touchscreens still work: SDL's finger events go through as usual.
*/
package squishy

import "core:c"
import "core:math"
import sdl "vendor:sdl3"

import "game"

MOUSE_FINGER :: 0xF1A6_E200

desktop_mouse :: proc(app: ^App, event: ^sdl.Event) {
	if desktop_spread(app, event) do return
	#partial switch event.type {
	case .MOUSE_BUTTON_DOWN:
		if event.button.button != sdl.BUTTON_LEFT || app.mouse_down do return
		app.mouse_down = true
		send_mouse(app, .Down, {event.button.x, event.button.y}, event.button.timestamp)
	case .MOUSE_MOTION:
		if !app.mouse_down do return
		send_mouse(app, .Move, {event.motion.x, event.motion.y}, event.motion.timestamp)
	case .MOUSE_BUTTON_UP:
		if event.button.button != sdl.BUTTON_LEFT || !app.mouse_down do return
		app.mouse_down = false
		send_mouse(app, .Up, {event.button.x, event.button.y}, event.button.timestamp)
	}
}

MOUSE_FINGER_2 :: MOUSE_FINGER + 1

// Right-drag: two fingers, landing (once the mouse has moved a little, so
// their line has a direction) 4 px either side of the press, then one
// under the mouse and the other mirrored through the press.
desktop_spread :: proc(app: ^App, event: ^sdl.Event) -> bool {
	#partial switch event.type {
	case .MOUSE_BUTTON_DOWN:
		if event.button.button != sdl.BUTTON_RIGHT || app.mouse_down do return false
		app.spread_from, app.spread_on = {event.button.x, event.button.y}, 1
		return true
	case .MOUSE_MOTION:
		if app.spread_on == 0 do return false
		p := [2]f32{event.motion.x, event.motion.y}
		d := p - app.spread_from
		l := length2(d)
		if app.spread_on == 1 {
			if l < 6 * 6 do return true
			u := d / math.sqrt(l)
			app.spread_on = 2
			send_finger(app, MOUSE_FINGER, .Down, app.spread_from + u * 4, event.motion.timestamp)
			send_finger(app, MOUSE_FINGER_2, .Down, app.spread_from - u * 4, event.motion.timestamp)
		}
		send_finger(app, MOUSE_FINGER, .Move, p, event.motion.timestamp)
		send_finger(app, MOUSE_FINGER_2, .Move, app.spread_from - d, event.motion.timestamp)
		return true
	case .MOUSE_BUTTON_UP:
		if event.button.button != sdl.BUTTON_RIGHT || app.spread_on == 0 do return false
		if app.spread_on == 2 {
			p := [2]f32{event.button.x, event.button.y}
			send_finger(app, MOUSE_FINGER, .Up, p, event.button.timestamp)
			send_finger(app, MOUSE_FINGER_2, .Up, app.spread_from - (p - app.spread_from), event.button.timestamp)
		}
		app.spread_on = 0
		return true
	}
	return false
}

length2 :: proc(v: [2]f32) -> f32 {
	return v.x * v.x + v.y * v.y
}

send_finger :: proc(app: ^App, id: u64, phase: game.Touch_Phase, pos: [2]f32, ns: u64) {
	game.touch(&app.game, {id = id, phase = phase, pos = pos, time = f64(ns) / 1e9})
}

send_mouse :: proc(app: ^App, phase: game.Touch_Phase, pos: [2]f32, ns: u64) {
	game.touch(&app.game, {id = MOUSE_FINGER, phase = phase, pos = pos, time = f64(ns) / 1e9})
}

desktop_keys :: proc(app: ^App, event: ^sdl.Event) {
	down := event.type == .KEY_DOWN
	switch event.key.key {
	case sdl.K_LEFT:  app.keys[0] = down
	case sdl.K_RIGHT: app.keys[1] = down
	case sdl.K_A:     app.keys[2] = down
	case sdl.K_D:     app.keys[3] = down
	case:             return
	}
	m: f32
	if app.keys[0] || app.keys[2] do m -= 1
	if app.keys[1] || app.keys[3] do m += 1
	app.game.key_move = m
}

rotate_window :: proc(app: ^App) {
	w, h: c.int
	sdl.GetWindowSize(app.window, &w, &h)
	sdl.SetWindowSize(app.window, h, w)
}
