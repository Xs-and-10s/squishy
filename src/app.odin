/*
SDL3 "main callbacks" app. SDL owns the loop and calls these four procs:

	app_init     once, before anything else
	app_iterate  once per frame (vsync-paced)
	app_event    for every event, including iOS/Android lifecycle events
	app_quit     once, then SDL calls SDL_Quit itself

Callbacks are the model SDL recommends for iOS and Android, where the OS owns
the run loop, and the same code runs unchanged on desktop. Entry points live
in entry.odin. The infrastructure follows lostlink (and Tiny Monopole).
*/
package squishy

import "base:runtime"
import "core:c"
import "core:log"
import "core:strings"
import sdl "vendor:sdl3"

import "game"

IS_IOS     :: ODIN_PLATFORM_SUBTARGET_IOS
IS_ANDROID :: ODIN_PLATFORM_SUBTARGET == .Android
IS_MOBILE  :: IS_IOS || IS_ANDROID

// Desktop window, roughly an iPhone 15 held upright, in points. O swaps it
// to landscape.
PHONE_LONG  :: 852
PHONE_SHORT :: 393

App :: struct {
	// SDL calls us through "c" procs with no Odin context, so keep one here
	// and restore it at the top of every callback.
	ctx:        runtime.Context,
	window:     ^sdl.Window,
	renderer:   ^sdl.Renderer,
	last_ticks: u64,
	paused:     bool,
	game:       game.State,
	mouse_down: bool, // desktop: the mouse is one finger
	spread_from: [2]f32, // desktop: right-drag spreads two fingers out from here...
	spread_on:   int, // ...0 off, 1 pressed, 2 fingers down
	keys:       [4]bool, // desktop: left, right, a, d
	audio:      Audio,
	work_end:   u64, // GetTicksNS when the last frame's work ended (the hitch recorder's "between")
}

app_init :: proc "c" (appstate: ^rawptr, argc: c.int, argv: [^]cstring) -> sdl.AppResult {
	context = runtime.default_context()
	context.allocator = counting_allocator(context.allocator) // (counts heap allocations for the hitch recorder)
	context.logger = log.create_console_logger() // stderr: Xcode console on iOS

	app := new(App)
	app.ctx = context
	appstate^ = app

	if !sdl.SetAppMetadata("A Blob Called Squishy", "0.1.0", "com.xsand10s.squishy") {
		log.warnf("SDL_SetAppMetadata failed: %s", sdl.GetError()) // cosmetic; keep going
	}

	// Portrait first, landscape too: upright shows more height, sideways
	// more width (game.px_per_u).
	sdl.SetHint(sdl.HINT_ORIENTATIONS, "Portrait LandscapeLeft LandscapeRight")
	// "2": every screen edge defers its system gesture, so a swipe that
	// starts at an edge reaches the game first.
	sdl.SetHint(sdl.HINT_IOS_HIDE_HOME_INDICATOR, "2")
	when !IS_MOBILE {
		// The mouse fakes a finger itself (desktop_input.odin).
		sdl.SetHint(sdl.HINT_MOUSE_TOUCH_EVENTS, "0")
	}
	sdl.SetHint(sdl.HINT_TOUCH_MOUSE_EVENTS, "0")

	// Ambient: mixes with the player's music, and the mute switch silences it.
	sdl.SetHint(sdl.HINT_AUDIO_CATEGORY, "ambient")

	if !sdl.Init({.VIDEO, .AUDIO}) {
		log.errorf("SDL_Init failed: %s", sdl.GetError())
		return .FAILURE
	}

	flags: sdl.WindowFlags = {.HIGH_PIXEL_DENSITY}
	when IS_MOBILE {
		flags += {.FULLSCREEN, .BORDERLESS}
	} else {
		flags += {.RESIZABLE}
	}
	// On a phone the size is ignored and the window fills the screen.
	app.window = sdl.CreateWindow("A Blob Called Squishy", PHONE_SHORT, PHONE_LONG, flags)
	if app.window == nil {
		log.errorf("SDL_CreateWindow failed: %s", sdl.GetError())
		return .FAILURE
	}

	app.renderer = sdl.CreateRenderer(app.window, nil) // Metal on Apple
	if app.renderer == nil {
		log.errorf("SDL_CreateRenderer failed: %s", sdl.GetError())
		return .FAILURE
	}
	sdl.SetRenderVSync(app.renderer, 1)

	game.init(&app.game, game.load_tuning())
	update_scale(app)
	update_refresh(app)
	save_load(app)
	game.open_title(&app.game)
	platform_init(app.window, &app.game)
	audio_init(&app.audio, app.game.tuning.sound)

	app.last_ticks = sdl.GetTicksNS()
	log.info("Squishy started")
	return .CONTINUE
}

app_iterate :: proc "c" (appstate: rawptr) -> sdl.AppResult {
	app := (^App)(appstate)
	context = app.ctx

	now := sdl.GetTicksNS()
	raw := f64(now - app.last_ticks) / 1e9
	dt := min(raw, 0.1) // clamp big gaps (debugger, background)
	app.last_ticks = now

	// iOS kills apps that render with Metal in the background.
	if app.paused do return .CONTINUE

	// The hitch recorder's timings (game/hitch.odin; it only keeps them with
	// the debug overlay on).
	ms :: proc(a, b: u64) -> f64 {return f64(b - a) / 1e6}
	a0, b0 := alloc_counts()
	game.update(&app.game, dt)
	t1 := sdl.GetTicksNS()
	haptics_pump(&app.game)
	if c := game.take_clipboard(&app.game); c != "" {
		sdl.SetClipboardText(strings.clone_to_cstring(c, context.temp_allocator))
		delete(c)
	}
	t2 := sdl.GetTicksNS()
	audio_pump(&app.audio, &app.game, f32(dt))
	t3 := sdl.GetTicksNS()
	save_write(app)
	t4 := sdl.GetTicksNS()
	game.draw(&app.game, app.renderer)
	t5 := sdl.GetTicksNS()
	free_all(context.temp_allocator)
	a1, b1 := alloc_counts()
	present := f64(app.game.hitch.present_ns) / 1e6
	mem, mem_avail := memory_mb()
	probe := game.Hitch_Probe{
		dt      = raw,
		between = app.work_end > 0 ? ms(app.work_end, now) : 0,
		update  = ms(now, t1),
		draw    = ms(t4, t5) - present,
		present = present,
		audio   = ms(t2, t3),
		save    = ms(t3, t4),
		allocs  = a1 - a0,
		mem     = mem,
		mem_avail = mem_avail,
		bytes   = b1 - b0,
		ticks   = app.game.frame_stats.last_ticks,
	}
	audio_probe(&app.audio, &probe)
	game.hitch_frame(&app.game, probe)
	app.work_end = sdl.GetTicksNS()
	return .CONTINUE
}

app_event :: proc "c" (appstate: rawptr, event: ^sdl.Event) -> sdl.AppResult {
	app := (^App)(appstate)
	context = app.ctx

	#partial switch event.type {
	case .QUIT:
		return .SUCCESS

	case .KEY_DOWN, .KEY_UP:
		if event.type == .KEY_DOWN && !event.key.repeat {
			switch event.key.key {
			case sdl.K_ESCAPE, sdl.K_AC_BACK: // Escape on desktop, Back on Android: pause, resume, back; quit from the title
				if !game.back(&app.game) do return .SUCCESS
			case sdl.K_F1: // touch / gesture overlay
				app.game.tuning.debug_overlay = !app.game.tuning.debug_overlay
			case sdl.K_R:
				game.reset_ball(&app.game)
			case sdl.K_O:
				when !IS_MOBILE do rotate_window(app)
			}
		}
		when !IS_MOBILE do desktop_keys(app, event)

	case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP, .MOUSE_MOTION:
		when !IS_MOBILE do desktop_mouse(app, event)

	case .WINDOW_RESIZED, .WINDOW_PIXEL_SIZE_CHANGED, .WINDOW_DISPLAY_SCALE_CHANGED, .WINDOW_SAFE_AREA_CHANGED:
		update_scale(app)
	case .WINDOW_DISPLAY_CHANGED, .DISPLAY_CURRENT_MODE_CHANGED:
		update_refresh(app)

	// Touches go to the game in points, with SDL's event time.
	case .FINGER_DOWN, .FINGER_MOTION, .FINGER_UP, .FINGER_CANCELED:
		f := event.tfinger
		// A trackpad's touches are in trackpad coordinates, not the screen's.
		if sdl.GetTouchDeviceType(f.touchID) != .DIRECT do break
		phase: game.Touch_Phase
		#partial switch event.type {
		case .FINGER_DOWN:     phase = .Down
		case .FINGER_MOTION:   phase = .Move
		case .FINGER_UP:       phase = .Up
		case .FINGER_CANCELED: phase = .Cancel
		}
		w, h: c.int
		sdl.GetWindowSize(app.window, &w, &h)
		game.touch(&app.game, game.Touch_Event{
			id    = u64(f.fingerID),
			phase = phase,
			pos   = {f.x * f32(w), f.y * f32(h)},
			time  = f64(f.timestamp) / 1e9,
		})

	// Lifecycle. With main callbacks SDL delivers these here right away.
	case .WILL_ENTER_BACKGROUND:
		save_write(app)
		app.paused = true
		platform_pause(true)
		audio_pause(&app.audio, true)
		game.cancel_touches(&app.game) // fingers lifted while we were away never arrive
		log.info("background")
	case .DID_ENTER_FOREGROUND:
		app.paused = false
		platform_pause(false)
		audio_pause(&app.audio, false)
		app.last_ticks = sdl.GetTicksNS()
		app.work_end = 0
		log.info("foreground")
	case .LOW_MEMORY:
		log.warn("low memory")
		game.mem_warning(&app.game)
	}
	return .CONTINUE
}

// Saved progress (game/save.odin): save.bin in the app's own folder
// (Application Support on iOS), read at launch.
save_path :: proc(name: string) -> cstring {
	pref := sdl.GetPrefPath("xsand10s", "squishy")
	if pref == nil do return nil
	defer sdl.free(pref)
	return strings.clone_to_cstring(strings.concatenate({string(cstring(pref)), name}, context.temp_allocator), context.temp_allocator)
}

save_load :: proc(app: ^App) {
	path := save_path("save.bin")
	if path == nil do return
	n: uint
	data := sdl.LoadFile(path, &n)
	if data == nil do return // (no save yet)
	defer sdl.free(data)
	ok := game.load_save(&app.game, ([^]u8)(data)[:n])
	log.infof("save: %s", ok ? "loaded" : "not ours (a fresh start)")
}

// Writes progress when there's something new: to a temp file, then renamed
// over the old one (a crash mid-write never leaves half a file).
save_write :: proc(app: ^App) {
	f, ok := game.take_save(&app.game)
	if !ok do return
	tmp, path := save_path("save.tmp"), save_path("save.bin")
	if tmp == nil || path == nil do return
	if !sdl.SaveFile(tmp, &f, size_of(f)) || !sdl.RenamePath(tmp, path) {
		log.warnf("save: can't write: %s", sdl.GetError())
	}
}

// The screen's refresh rate, for snapping frame times (game.snap_frame).
update_refresh :: proc(app: ^App) {
	mode := sdl.GetCurrentDisplayMode(sdl.GetDisplayForWindow(app.window))
	app.game.display_hz = mode != nil ? f64(mode.refresh_rate) : 0
	log.infof("display %.2f Hz", app.game.display_hz)
}

// Render pixels per point (2 or 3 on a phone), for touches.
update_scale :: proc(app: ^App) {
	w, pw: c.int
	sdl.GetWindowSize(app.window, &w, nil)
	sdl.GetWindowSizeInPixels(app.window, &pw, nil)
	app.game.px_per_pt = w > 0 ? f32(pw) / f32(w) : 1
	// The safe area (notch / island, rounded corners, home bar), as insets.
	h: c.int
	sdl.GetWindowSize(app.window, &w, &h)
	r: sdl.Rect
	if sdl.GetWindowSafeArea(app.window, &r) && w > 0 {
		app.game.safe = {f32(r.x), f32(r.y), f32(w - r.x - r.w), f32(h - r.y - r.h)}
	}
}

app_quit :: proc "c" (appstate: rawptr, result: sdl.AppResult) {
	app := (^App)(appstate)
	if app == nil do return
	context = app.ctx

	if app.renderer != nil do sdl.DestroyRenderer(app.renderer)
	if app.window != nil do sdl.DestroyWindow(app.window)
	log.infof("Squishy quit: %v", result)
	free(app)
	// SDL calls SDL_Quit after this returns.
}
