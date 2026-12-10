/*
Per-platform entry points. Each one ends up in sdl.EnterAppMainCallbacks.
(Same as lostlink.)

Desktop  Odin's runtime provides C `main`, sets up the runtime, then calls
         `main` below.

iOS      Built with -build-mode:static -no-entry-point. A three-line
         ios/main.c calls `squishy_main`, which starts the Odin runtime by
         hand and hands control to SDL_RunApp. SDL_RunApp calls
         UIApplicationMain, and once UIKit has launched, SDL calls
         `ios_sdl_main`, which enters the callbacks.

Android  Not wired up yet. See README, "Android".
*/
package squishy

import "base:runtime"
import "core:c"
import "core:os"
import sdl "vendor:sdl3"

_ :: runtime // used only on iOS; keeps -vet happy on desktop
_ :: c
_ :: os // used only on desktop

main :: proc() {
	when !IS_MOBILE {
		os.exit(int(sdl.EnterAppMainCallbacks(0, nil, app_init, app_iterate, app_event, app_quit)))
	}
}

when IS_IOS {
	@(export, link_name="squishy_main")
	squishy_main :: proc "c" (argc: c.int, argv: [^]cstring) -> c.int {
		context = runtime.default_context()
		// With -no-entry-point nothing else runs Odin's startup (global
		// initializers, @(init) procs), so run it by hand.
		runtime._startup_runtime()
		// Some Odin releases' vendor:sdl3 declare sdl.main_func with no
		// return; it's the same pointer at the C level either way.
		return sdl.RunApp(argc, argv, cast(sdl.main_func)rawptr(ios_sdl_main), nil)
	}

	ios_sdl_main :: proc "c" (argc: c.int, argv: [^]cstring) -> c.int {
		return sdl.EnterAppMainCallbacks(argc, argv, app_init, app_iterate, app_event, app_quit)
	}
}
