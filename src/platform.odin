/*
Hands platform-specific work to the platform.

iOS      ios/platform.m: Core Haptics (each frame's taps and buzzes as one pattern),
         opting out of iOS's three-finger text-editing gestures, and the
         device model and screen scale (real points per inch).
Desktop  Nothing: haptics are dropped.
Android  Not yet.
*/
package squishy

import "core:log"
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
		sq_haptic_events            :: proc(events: [^]game.Haptic, n: i32) ---
		sq_disable_editing_gestures :: proc(window: rawptr) ---
		sq_device_model             :: proc(buf: [^]u8, n: i32) ---
		sq_native_scale             :: proc() -> f32 ---
		sq_audio_latency            :: proc(bluetooth: ^b8) -> f32 ---
		sq_memory_mb                :: proc(avail_mb: ^f64) -> f64 ---
	}
}

platform_init :: proc(window: ^sdl.Window, g: ^game.State) {
	when IS_IOS {
		// Real points per inch, so swipe lengths are physical.
		buf: [64]u8
		sq_device_model(&buf[0], len(buf))
		model := string(cstring(&buf[0]))
		scale := sq_native_scale()
		ppi := game.device_pt_per_inch(model, scale)
		game.apply_device_pt_per_inch(g, ppi)
		log.infof("device %s, native scale %.2f: %.1f pt per inch -> kick.pt_per_inch %.1f", model, scale, ppi, g.tuning.kick.pt_per_inch)

		sq_haptics_init()
		props := sdl.GetWindowProperties(window)
		ui_window := sdl.GetPointerProperty(props, sdl.PROP_WINDOW_UIKIT_WINDOW_POINTER, nil)
		sq_disable_editing_gestures(ui_window)
	} else {
		_, _ = window, g
	}
}

platform_pause :: proc(paused: bool) {
	when IS_IOS do sq_haptics_pause(b8(paused))
	else do _ = paused
}

// This frame's haptics, played together as one pattern.
haptics_pump :: proc(g: ^game.State) {
	hs := game.take_haptics(g)
	if len(hs) == 0 do return
	when IS_IOS {
		sq_haptic_events(raw_data(hs), i32(len(hs)))
	}
}

// The app's memory footprint (MB, as iOS counts it toward the memory limit)
// and how much more it may use before iOS kills it (MB). Desktop: 0, 0
// (unknown).
memory_mb :: proc() -> (mb, avail_mb: f64) {
	when IS_IOS {
		mb = sq_memory_mb(&avail_mb)
		return
	}
	return 0, 0
}

// How late sound reaches the ears (s), and whether that's over Bluetooth
// (the debug overlay shows it). Desktop: unknown (0).
audio_latency :: proc() -> (secs: f32, bluetooth: bool) {
	when IS_IOS {
		bt: b8
		secs = sq_audio_latency(&bt)
		return secs, bool(bt)
	}
	return 0, false
}
