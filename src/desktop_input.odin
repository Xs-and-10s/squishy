/*
Desktop only: the mouse is one finger (drag to swipe, wiggle to spin, click
to tap, hold left/right of the ball to roll), and the keys roll the ball so
you can hold a direction and swipe with the mouse at the same time.

	Left / A, Right / D   roll
	R                     ball back to the start
	O                     swap the window between portrait and landscape
	F1                    debug overlay
	Esc                   quit

Real touchscreens still work: SDL's finger events go through as usual.
*/
package squishy

import "core:c"
import sdl "vendor:sdl3"

import "game"

MOUSE_FINGER :: 0xF1A6_E200

desktop_mouse :: proc(app: ^App, event: ^sdl.Event) {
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
