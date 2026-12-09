/*
Hands platform-specific work to the platform.

iOS      ios/platform.m: Core Haptics for kicks, spins and impacts, and
         opting out of iOS's three-finger text-editing gestures.
Desktop  Nothing: haptics are dropped.
Android  Not yet.
*/
package squishy

import sdl "vendor:sdl3"

import "game"

when IS_IOS {
	// These live in ios/platform.m, linked into the same app. A static
	// library leaves the symbols for the app's link to resolve.
	foreign import platform_lib "system:System"

	@(default_calling_convention = "c")
	foreign platform_lib {
		sq_haptics_init             :: proc() ---
		sq_haptics_pause            :: proc(paused: b8) ---
		sq_haptic                   :: proc(intensity, sharpness: f32) ---
		sq_disable_editing_gestures :: proc(window: rawptr) ---
	}
}

platform_init :: proc(window: ^sdl.Window) {
	when IS_IOS {
		sq_haptics_init()
		props := sdl.GetWindowProperties(window)
		ui_window := sdl.GetPointerProperty(props, sdl.PROP_WINDOW_UIKIT_WINDOW_POINTER, nil)
		sq_disable_editing_gestures(ui_window)
	} else {
		_ = window
	}
}

platform_pause :: proc(paused: bool) {
	when IS_IOS do sq_haptics_pause(b8(paused))
	else do _ = paused
}

haptics_pump :: proc(g: ^game.State) {
	for h in game.take_haptics(g) {
		when IS_IOS {
			sq_haptic(h.intensity, h.sharpness)
		} else {
			_ = h
		}
	}
}
