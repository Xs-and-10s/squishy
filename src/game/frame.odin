/*
The run frame around the vertical slice's level: the title screen, the HUD
(run timer and zone), pause, and the end screen.

	Title   the name, Squishy bobbing, what the run will be: the main
	        run (seed 0, the hand-built level) or a remix seed. Tap
	        anywhere to play it; REMIX rolls a remix seed; MAIN RUN (shown
	        on a remix) goes back; SANDBOX goes to the test rooms (with
	        the debug overlay on).
	Play    the game. The pause button sits in the top-right corner. A
	        triple tap on the timer flips the debug overlay (hidden on
	        purpose: it's for us, not players).
	Paused  the world stops. RESUME, RESTART (the same seed from the start),
	        QUIT (to the title).
	End     end_delay s after the goal: the time, the speed through the
	        ring, splats, enemies defeated, the seed. PLAY AGAIN (the same
	        seed), REMIX (a new remix seed), TITLE.

Menus act on a lift over the button the touch went down on, and only for
touches that began after the menu opened (a thumb still down from play
can't press anything).
*/
package game

import "core:fmt"
import "core:math"
import "core:strings"
import sdl "vendor:sdl3"

import "../gestures"

Mode :: enum {
	Play,   // (the zero value: tests and the sandbox start playing)
	Title,
	Paused,
	End,
}

Menu_Item :: enum {
	None,
	New_Seed, // REMIX
	Main_Run,
	Sandbox,
	Resume,
	Restart,
	Quit,
	Again,
	New_Level,
	Title,
	Theme, // (title) the next title theme (music.odin)
}

MENU_BEST_N :: 16

Best :: struct {
	seed:  u32,
	time:  f32, // s (0: never finished)
	rings: int, // the most Lollipops gone through in one run
}

Run :: struct {
	mode:      Mode,
	opened_at: f64,       // frame_time the menu opened
	pressed:   Menu_Item, // the button a menu touch went down on
	press_id:  u64,
	press_bg:  bool,      // (title) a touch down off the buttons: a tap there plays...
	press_name: bool,     // ...unless it's on the name: that changes the theme
	title_song: int,      // the title's theme (title_tune; Mark tries them, 2026-12-16)
	hush:      f32,       // s of steady frames since the title opened (its theme waits out a hush: music.odin)
	launched:  bool,      // the title's been left once (its first hush, at launch, is longer)
	quit_tune: int,       // quit to the title: the run's tune, which ends on a chord (0: none)
	song_at:   f64,       // frame_time the theme last changed (its name shows)
	splats:    int,       // this run's
	// The run report (the end screen): where the time went and where the
	// splats were, for tuning the clock and spotting a lesson that's too hard.
	zone_time: [Zone]f32,                // s in each zone (a buffer counts for the zone before it)
	spot_splats: [MAX_LEVEL_CHUNKS]u8,   // splats per placed chunk
	boss_tries: int, // Saggy drop-ins this run (boss.odin)...
	boss_time:  f32, // ...and s the winning one took (0: not beaten)
	defeated0: int,       // stats.defeated when the run began
	best:      [MENU_BEST_N]Best, // the best per seed (saved: save.odin)
	best_next: int,
	save_dirty: bool,     // there's progress the app hasn't written yet
	prev_best: f32,       // the best before this run (0: first time on this seed)
	taps:      [3]f64,    // the timer's last taps (the hidden overlay toggle)
	stage:     bool,      // the room is the title's stage (demo.odin)
	demo:      Demo,
	seed_at:   f64,       // frame_time NEW SEED was pressed
	time_up_at: f64,      // frame_time the clock last ran out (the TIME UP banner)
}

END_DELAY :: 1.2 // s from the goal to the end screen (the burst plays)
TOGGLE_TAPS :: 0.9 // s: three taps on the timer within this flip the overlay
PAUSE_PT :: Vec2{44, 32}
MENU_BUTTON :: Vec2{200, 50} // pt
MENU_GAP :: 14 // pt

// The title: Squishy on his stage, showing his moves (demo.odin), and
// the run it will play: the main run, or the remix seed played last (or
// the seed given).
open_title :: proc(s: ^State, seed: Maybe(u32) = nil) {
	if v, ok := seed.?; ok do s.level.seed = v
	// Quit from a run: its tune ends on a chord as the title comes up
	// (music.odin), like the title's own ending into a run.
	s.run.quit_tune = 0
	if s.level.on {
		if tune, level := music_bed(s); level > 0 do s.run.quit_tune = tune
	}
	s.level.on = false
	s.run.stage = true
	s.enemies = {}
	build_room(s)
	s.life = {}
	reset_ball(s)
	open_menu(s, .Title)
	demo_reset(s)
	s.camera = stage_camera(s)
}

// A run of the level from this seed, from the start: the clock, splats
// and defeats start over.
begin_run :: proc(s: ^State, seed: u32) {
	s.run.stage = false
	s.run.demo = {} // (the title's way out is over: menus take touches again)
	s.run.quit_tune = 0
	s.key_move = 0
	start_level(s, seed)
	s.run.splats = 0
	s.run.zone_time = {}
	s.run.spot_splats = {}
	s.run.boss_tries, s.run.boss_time = 0, 0
	s.run.defeated0 = s.stats.defeated
	s.run.prev_best = best_time(s, seed)
	s.run.mode = .Play
	gestures.init(&s.recognizer, s.tuning.gestures)
}

open_menu :: proc(s: ^State, m: Mode) {
	if s.run.mode == .Title && m != .Title do s.run.launched = true
	s.run.mode = m
	s.run.opened_at = s.frame_time
	if m == .Title do s.run.hush = 0
	s.run.pressed, s.run.press_id, s.run.press_bg = .None, 0, false
	gestures.cancel_all(&s.recognizer) // held thumbs let go
	s.key_move = 0
	s.bed = {}
}

pause :: proc(s: ^State) {
	if s.run.mode != .Play do return
	open_menu(s, .Paused)
	note_input(s, "paused")
}

resume :: proc(s: ^State) {
	s.run.mode = .Play
	gestures.init(&s.recognizer, s.tuning.gestures)
}

// Escape on desktop, Back on Android: pause, resume, back to the title.
// false at the title (the app may quit).
back :: proc(s: ^State) -> bool {
	switch s.run.mode {
	case .Play:   pause(s)
	case .Paused: resume(s)
	case .End:    open_title(s)
	case .Title:  return false
	}
	return true
}

// Each frame: the end screen once the goal's burst has played.
frame_tick :: proc(s: ^State) {
	lv := &s.level
	if s.run.mode == .Play && lv.on && lv.done && s.frame_time - lv.done_at >= END_DELAY {
		note_best(s, lv.seed, lv.time, lv.rings)
		open_menu(s, .End)
	}
	if s.run.mode == .Play && lv.on && lv.time_up {
		// Time up (Mark): back to the start of the level, a fresh run.
		begin_run(s, lv.seed)
		s.run.time_up_at = s.frame_time
		buzz(s, .Hurt)
	}
}

// The level clock as shown: the time left (logic.time_limit), or the time
// so far with no limit.
shown_clock :: proc(s: ^State) -> f32 {
	lim := s.tuning.logic.time_limit
	return lim > 0 ? max(lim - s.level.time, 0) : s.level.time
}

// The last logic.hurry_at s of the limit: the clock is red, the music faster.
hurrying :: proc(s: ^State) -> bool {
	lg := &s.tuning.logic
	return s.level.on && !s.level.done && s.run.mode == .Play && lg.time_limit > 0 && lg.time_limit - s.level.time <= lg.hurry_at
}

best_time :: proc(s: ^State, seed: u32) -> f32 {
	for b in s.run.best do if b.seed == seed && b.time > 0 do return b.time
	return 0
}

// The most Lollipops ever on this seed (0: none yet).
best_rings :: proc(s: ^State, seed: u32) -> int {
	for b in s.run.best do if b.seed == seed && b.time > 0 do return b.rings
	return 0
}

note_best :: proc(s: ^State, seed: u32, t: f32, rings: int) {
	s.run.save_dirty = true
	for &b in s.run.best do if b.seed == seed && b.time > 0 {
		if t < b.time do b.time = t
		b.rings = max(b.rings, rings)
		return
	}
	s.run.best[s.run.best_next] = {seed, t, rings}
	s.run.best_next = (s.run.best_next + 1) % MENU_BEST_N
}

// Saved progress the app should write now (and it's then clean).
take_save :: proc(s: ^State) -> (f: Save_File, ok: bool) {
	if !s.run.save_dirty do return
	s.run.save_dirty = false
	return save_bytes(s), true
}

// The run's numbers, for the end screen.
run_defeated :: proc(s: ^State) -> int {
	return max(s.stats.defeated - s.run.defeated0, 0)
}

pause_rect :: proc(s: ^State) -> Rect {
	w := s.screen.x / s.px_per_pt
	y: f32 = s.tuning.debug_overlay ? 76 : 4 // (under the debug buttons when they're up)
	return {w - s.safe[2] - PAUSE_PT.x - 8, y, PAUSE_PT.x, PAUSE_PT.y}
}

// The timer's box (pt), which is also the overlay's hidden toggle.
timer_rect :: proc(s: ^State) -> Rect {
	w := s.screen.x / s.px_per_pt
	y := safe_top(s) / s.px_per_pt
	if s.tuning.debug_overlay do y = max(y, 76) // under the debug buttons' second row
	return {w * 0.5 - 70, y, 140, 48}
}

// A build for playtesters (iOS Release passes -define:TESTER_BUILD=true):
// the main run only. No REMIX or SANDBOX buttons, and no hidden overlay
// toggle on the timer, so testers all play the same level with no debug
// tools. Debug builds from Xcode and desktop builds keep everything.
TESTER_BUILD :: #config(TESTER_BUILD, false)

menu_items :: proc(s: ^State) -> []Menu_Item {
	m := s.run.mode
	when TESTER_BUILD {
		@(static) t_end := [?]Menu_Item{.Again, .Title}
		#partial switch m {
		case .Title:  return nil
		case .End:    return t_end[:]
		}
	}
	@(static) title := [?]Menu_Item{.New_Seed, .Sandbox, .Theme}
	@(static) title_remix := [?]Menu_Item{.Main_Run, .New_Seed, .Sandbox, .Theme}
	@(static) paused := [?]Menu_Item{.Resume, .Restart, .Quit}
	@(static) end := [?]Menu_Item{.Again, .New_Level, .Title}
	switch m {
	case .Title:  return s.level.seed == MAIN_RUN ? title[:] : title_remix[:]
	case .Paused: return paused[:]
	case .End:    return end[:]
	case .Play:
	}
	return nil
}

menu_label :: proc(s: ^State, i: Menu_Item) -> cstring {
	switch i {
	case .Theme:     return fmt.ctprintf("THEME %d/%d", s.run.title_song + 1, TITLE_PICKS)
	case .New_Seed:  return "REMIX"
	case .Main_Run:  return "MAIN RUN"
	case .Sandbox:   return "SANDBOX"
	case .Resume:    return "RESUME"
	case .Restart:   return "RESTART"
	case .Quit:      return "QUIT"
	case .Again:     return "PLAY AGAIN"
	case .New_Level: return "REMIX"
	case .Title:     return "TITLE"
	case .None:
	}
	return ""
}

// A menu button's rect (pt): a column upright, a row sideways.
menu_rect :: proc(s: ^State, k: int) -> Rect {
	items := menu_items(s)
	n := f32(len(items))
	w := s.screen.x / s.px_per_pt
	h := s.screen.y / s.px_per_pt
	if landscape(s) && s.run.mode == .Title {
		// Beside the stage: a column on the right.
		return {w * 0.72 - MENU_BUTTON.x * 0.5, h * 0.56 + f32(k) * (MENU_BUTTON.y + MENU_GAP * 0.6), MENU_BUTTON.x, MENU_BUTTON.y}
	}
	if landscape(s) {
		row := n * MENU_BUTTON.x + (n - 1) * MENU_GAP
		top: f32 = s.run.mode == .End ? 0.78 : 0.74 // (the end: below the run report)
		return {w * 0.5 - row * 0.5 + f32(k) * (MENU_BUTTON.x + MENU_GAP), h * top, MENU_BUTTON.x, MENU_BUTTON.y}
	}
	top: f32
	switch s.run.mode {
	case .Title:  top = min(0.71, 1 - (n * (MENU_BUTTON.y + MENU_GAP) + 20) / h) // (with THEME, four fit above the bottom)
	case .Paused: top = 0.40
	case .End:    top = 0.67 // (below the run report)
	case .Play:
	}
	return {w * 0.5 - MENU_BUTTON.x * 0.5, h * top + f32(k) * (MENU_BUTTON.y + MENU_GAP), MENU_BUTTON.x, MENU_BUTTON.y}
}

menu_hit :: proc(s: ^State, p: Vec2) -> Menu_Item {
	for it, k in menu_items(s) do if in_rect(menu_rect(s, k), p) do return it
	return .None
}

// A touch while a menu is up (every touch then is the menu's).
menu_touch :: proc(s: ^State, e: Touch_Event) {
	r := &s.run
	switch e.phase {
	case .Down:
		if r.press_id != 0 || r.demo.exiting do return // one finger at a time; none once he's off
		r.press_id = e.id
		r.pressed = menu_hit(s, e.pos)
		r.press_bg = r.pressed == .None && r.mode == .Title
		r.press_name = r.press_bg && in_rect(title_name_rect(s), e.pos)
	case .Move:
	case .Up:
		if e.id != r.press_id do return
		it := menu_hit(s, e.pos)
		bg := r.press_bg && it == .None
		name := r.press_name && in_rect(title_name_rect(s), e.pos)
		pressed := r.pressed
		r.press_id, r.pressed, r.press_bg, r.press_name = 0, .None, false, false
		if name {
			next_title_song(s) // (not in tester builds: title_name_rect)
		} else if bg {
			demo_exit(s) // off he goes; then the run
			note_input(s, "title: play seed %v", s.level.seed)
		} else if it != .None && it == pressed {
			buzz(s, .Back_To_Ball)
			menu_press(s, it)
		}
	case .Cancel:
		if e.id == r.press_id do r.press_id, r.pressed, r.press_bg = 0, .None, false
	}
}

menu_press :: proc(s: ^State, it: Menu_Item) {
	switch it {
	case .New_Seed:
		s.level.seed = level_new_seed(s)
		s.run.seed_at = s.frame_time // (the number flashes)
	case .Main_Run:
		s.level.seed = MAIN_RUN
		s.run.seed_at = s.frame_time
	case .Sandbox:
		s.run.stage, s.level.on = false, false
		s.enemies = {}
		build_room(s)
		s.life = {}
		reset_ball(s)
		s.tuning.debug_overlay = true // the sandbox is for testing: its buttons are in the overlay
		resume(s)
	case .Resume:
		resume(s)
	case .Restart:
		if s.level.on do begin_run(s, s.level.seed)
		else {
			resume(s)
			debug_press(s, .Restart)
		}
	case .Quit, .Title:
		open_title(s)
	case .Again:
		begin_run(s, s.level.seed)
	case .New_Level:
		begin_run(s, level_new_seed(s))
	case .Theme:
		next_title_song(s)
	case .None:
	}
}

// The next title theme: the old one fades out, then the new one starts.
next_title_song :: proc(s: ^State) {
	s.run.title_song = (s.run.title_song + 1) % TITLE_PICKS
	s.run.song_at = s.frame_time
	note_input(s, "title: theme %v", title_tune_name(s.run.title_song))
}

// The title's name (pt), where a tap changes the theme (none in a tester
// build: playtesters all hear the title theme).
title_name_rect :: proc(s: ^State) -> Rect {
	when TESTER_BUILD do return {}
	pt := s.px_per_pt
	ts := text_scale(s) * 8
	h := s.screen.y
	top := landscape(s) ? h * 0.06 : h * 0.11
	w := s.screen.x / pt
	if landscape(s) do return {w * 0.44, 0, w * 0.56, (top + ts * 7) / pt}
	return {0, 0, w, (top + ts * 7) / pt}
}

// In play: the pause button and the timer's hidden toggle. true when the
// touch was theirs.
frame_touch :: proc(s: ^State, e: Touch_Event) -> bool {
	if e.phase != .Down do return false
	if in_rect(pause_rect(s), e.pos) {
		pause(s)
		return true
	}
	if !TESTER_BUILD && s.level.on && in_rect(timer_rect(s), e.pos) {
		r := &s.run
		r.taps[0], r.taps[1], r.taps[2] = r.taps[1], r.taps[2], s.frame_time
		if r.taps[0] > 0 && s.frame_time - r.taps[0] <= TOGGLE_TAPS {
			s.tuning.debug_overlay = !s.tuning.debug_overlay
			r.taps = {}
			note_input(s, "debug overlay %v", s.tuning.debug_overlay)
		}
		return true
	}
	return false
}

// The zone Squishy is in: the last zoned chunk he's reached.
current_zone :: proc(s: ^State) -> Zone {
	z := Zone.Meadow
	lv := &s.level
	for p in lv.placed[:lv.n] {
		if p.x > s.ball.pos.x do break
		if c := CHUNKS[p.chunk]; c.zone != .Any do z = c.zone
	}
	return z
}

zone_name :: proc(z: Zone) -> cstring {
	switch z {
	case .Any, .Meadow: return "1 MEADOW"
	case .Cliffs:       return "2 CLIFFS"
	case .Lake:         return "3 LAKE"
	case .Storm:        return "4 STORM WORKS"
	}
	return ""
}

// The run report's lines: the zones' times (two zones a line in
// portrait, all on one in landscape), and the top splat spots (none: no
// splats; one line in landscape, a spot a line in portrait).
report_lines :: proc(s: ^State) -> (zones, spots: [dynamic]cstring) {
	zones = make([dynamic]cstring, context.temp_allocator)
	per := landscape(s) ? 4 : 2
	b := strings.builder_make(context.temp_allocator)
	k := 0
	for z in Zone.Meadow ..= Zone.Storm {
		t := s.run.zone_time[z]
		if t <= 0 do continue
		if k > 0 do strings.write_string(&b, "   ")
		fmt.sbprintf(&b, "%s %s", zone_short(z), run_clock(t))
		k += 1
		if k == per {
			append(&zones, strings.clone_to_cstring(strings.to_string(b), context.temp_allocator))
			strings.builder_reset(&b)
			k = 0
		}
	}
	if k > 0 do append(&zones, strings.clone_to_cstring(strings.to_string(b), context.temp_allocator))
	// Saggy: how long the winning fight took, and in how many tries.
	if s.run.boss_tries > 0 {
		tries := s.run.boss_tries == 1 ? "1ST TRY" : fmt.tprintf("%d TRIES", s.run.boss_tries)
		if s.run.boss_time > 0 do append(&zones, fmt.ctprintf("SAGGY %s  %s", run_clock(s.run.boss_time), tries))
		else do append(&zones, fmt.ctprintf("SAGGY UNBEATEN  %s", tries))
	}
	top := report_top_spots(s)
	if top[0].n == 0 do return
	spots = make([dynamic]cstring, context.temp_allocator)
	strings.builder_reset(&b)
	strings.write_string(&b, "MOST SPLATS")
	for t, i in top {
		if t.n == 0 do break
		name := strings.to_upper(CHUNKS[s.level.placed[t.i].chunk].name, context.temp_allocator)
		if per == 2 {
			// Portrait: the header, then a spot a line.
			if i == 0 do append(&spots, strings.clone_to_cstring(strings.to_string(b), context.temp_allocator))
			append(&spots, fmt.ctprintf("%s x%d", name, t.n))
			continue
		}
		strings.write_string(&b, i > 0 ? ", " : "  ")
		fmt.sbprintf(&b, "%s x%d", name, t.n)
	}
	if per != 2 do append(&spots, strings.clone_to_cstring(strings.to_string(b), context.temp_allocator))
	return
}

Spot_Count :: struct {i, n: int}

// The (up to) three placed chunks with the most splats, most first.
report_top_spots :: proc(s: ^State) -> (top: [3]Spot_Count) {
	for c, i in s.run.spot_splats[:s.level.n] {
		n := int(c)
		if n == 0 do continue
		for k in 0 ..< len(top) do if n > top[k].n {
			for j := len(top) - 1; j > k; j -= 1 do top[j] = top[j - 1]
			top[k] = {i, n}
			break
		}
	}
	return
}

zone_short :: proc(z: Zone) -> string {
	#partial switch z {
	case .Cliffs: return "CLIFFS"
	case .Lake:   return "LAKE"
	case .Storm:  return "STORM"
	}
	return "MEADOW"
}

// The placed chunk at x (-1: none).
chunk_at :: proc(s: ^State, x: f32) -> int {
	lv := &s.level
	for p, i in lv.placed[:lv.n] do if x >= p.x && x < p.x + CHUNKS[p.chunk].w do return i
	return -1
}

// m:ss.s
run_clock :: proc(t: f32) -> cstring {
	m := int(t) / 60
	return fmt.ctprintf("%d:%04.1f", m, t - f32(m * 60))
}

// --- Drawing (crisp, over the pixelated scene) ---

// Text centered on cx (px), big times the overlay's size.
text_mid :: proc(r: ^sdl.Renderer, s: ^State, cx, y: f32, str: cstring, big: f32, col: [4]f32) {
	scale := text_scale(s) * big
	base := s.pixel.scale > 0 ? s.pixel.scale : 1
	w := f32(len(string(str))) * f32(sdl.DEBUG_TEXT_FONT_CHARACTER_SIZE) * scale
	sdl.SetRenderScale(r, scale * base, scale * base)
	set_color(r, col)
	sdl.RenderDebugText(r, (cx - w * 0.5) / scale, y / scale, str)
	sdl.SetRenderScale(r, base, base)
}

draw_frame :: proc(r: ^sdl.Renderer, s: ^State) {
	switch s.run.mode {
	case .Play:   draw_hud(r, s)
	case .Title:  draw_title(r, s)
	case .Paused: draw_paused(r, s)
	case .End:    draw_end(r, s)
	}
}

draw_hud :: proc(r: ^sdl.Renderer, s: ^State) {
	pt := s.px_per_pt
	// Pause: two bars.
	q := pause_rect(s)
	c := Vec2{q.x + q.w * 0.5, q.y + q.h * 0.5} * pt
	fill_rect(r, {q.x, q.y} * pt, {q.w, q.h} * pt, {0, 0, 0, 0.25})
	for dx in ([2]f32{-5, 3}) do fill_rect(r, c + {dx * pt, -8 * pt}, {4 * pt, 16 * pt}, {1, 1, 1, 0.8})
	if !s.level.on do return
	t := timer_rect(s)
	cx := (t.x + t.w * 0.5) * pt
	ts := text_scale(s) * 8
	col := [4]f32{1, 1, 1, 0.9}
	if hurrying(s) {
		// Red, with a beat on each second.
		f := shown_clock(s)
		col = {1, 0.25, 0.2, 0.75 + 0.25 * (f - math.floor(f))}
	}
	text_mid(r, s, cx, t.y * pt + 6 * pt, run_clock(shown_clock(s)), 1.5, col)
	text_mid(r, s, cx, t.y * pt + 6 * pt + ts * 1.9, zone_name(current_zone(s)), 0.8, {1, 1, 1, 0.55})
	if s.frame_time - s.run.time_up_at < 2.5 && s.run.time_up_at > 0 {
		text_mid(r, s, s.screen.x * 0.5, s.screen.y * 0.35, "TIME UP", 2.5, {1, 0.3, 0.25, 1})
	}
}

dim :: proc(r: ^sdl.Renderer, s: ^State, a: f32) {
	fill_rect(r, {0, 0}, s.screen, {0.02, 0.03, 0.08, a})
}

draw_menu_buttons :: proc(r: ^sdl.Renderer, s: ^State) {
	pt := s.px_per_pt
	ts := text_scale(s) * 8
	for it, k in menu_items(s) {
		q := menu_rect(s, k)
		p, size := Vec2{q.x, q.y} * pt, Vec2{q.w, q.h} * pt
		down := s.run.pressed == it && s.run.press_id != 0
		fill_rect(r, p, size, down ? [4]f32{1, 1, 1, 0.3} : [4]f32{1, 1, 1, 0.12})
		b := max(math.round(pt), 1) * 2
		col := [4]f32{0.55, 0.8, 1, 0.8}
		fill_rect(r, p, {size.x, b}, col)
		fill_rect(r, p + {0, size.y - b}, {size.x, b}, col)
		fill_rect(r, p, {b, size.y}, col)
		fill_rect(r, p + {size.x - b, 0}, {b, size.y}, col)
		text_mid(r, s, p.x + size.x * 0.5, p.y + size.y * 0.5 - ts * 0.5, menu_label(s, it), 1, {1, 1, 1, 0.95})
	}
}

// What a seed plays: the main run, or a remix.
run_name :: proc(seed: u32) -> cstring {
	return seed == MAIN_RUN ? "MAIN RUN" : fmt.ctprintf("REMIX %v", seed)
}

draw_title :: proc(r: ^sdl.Renderer, s: ^State) {
	land := landscape(s)
	cx := s.screen.x * (land ? 0.72 : 0.5) // sideways: right of the stage
	h := s.screen.y
	ts := text_scale(s) * 8
	t := f32(s.frame_time)
	// The name (Mark, 2026-12-13): A BLOB CALLED, small, over a big
	// SQUISHY (the word people will call it by).
	top := land ? h * 0.06 : h * 0.11
	text_mid(r, s, cx, top, "A BLOB CALLED", 1.4, {0.75, 0.9, 1, 0.85})
	name_y := top + ts * 1.9
	text_mid(r, s, cx, name_y, "SQUISHY", 4, {0.75, 0.9, 1, 1})
	if s.run.song_at > 0 {
		// A new theme: its name, under the title, for a moment.
		if a := clamp(2.5 - f32(s.frame_time - s.run.song_at), 0, 1); a > 0 {
			text_mid(r, s, cx, name_y + ts * 4.6, fmt.ctprintf("%d %s", s.run.title_song + 1, title_tune_name(s.run.title_song)), 1, {1, 0.95, 0.6, a})
		}
	}
	if s.run.demo.exiting do return
	// Upright, under the stage's floor (and its pool): the seed, and how
	// to start. Sideways, under the name.
	y := land ? name_y + ts * 5.5 : h * 0.6
	// A new seed flashes white and pops, then settles.
	k := clamp(1 - f32(s.frame_time - s.run.seed_at) / 0.4, 0, 1)
	if s.run.seed_at == 0 do k = 0
	text_mid(r, s, cx, y - ts * 0.3 * k, run_name(s.level.seed), 1.2 + 0.5 * k, {1, 0.95 + 0.05 * k, 0.6 + 0.4 * k, 0.95})
	if bt := best_time(s, s.level.seed); bt > 0 {
		br := best_rings(s, s.level.seed)
		line := br > 0 ? fmt.ctprintf("BEST %s  LOLLIPOPS %d/%d", run_clock(bt), br, GOAL_RINGS) : fmt.ctprintf("BEST %s", run_clock(bt))
		text_mid(r, s, cx, y + ts * 1.7, line, 0.9, {1, 1, 1, 0.6})
	}
	a := 0.45 + 0.45 * (0.5 + 0.5 * math.sin(t * 4))
	text_mid(r, s, cx, y + ts * 3.6, "TAP TO PLAY", 1.3, {1, 1, 1, a})
	draw_menu_buttons(r, s)
}

draw_paused :: proc(r: ^sdl.Renderer, s: ^State) {
	dim(r, s, 0.55)
	ts := text_scale(s) * 8
	h := s.screen.y
	y := landscape(s) ? h * 0.2 : h * 0.26
	text_mid(r, s, s.screen.x * 0.5, y, "PAUSED", 3, {1, 1, 1, 0.95})
	if s.level.on {
		text_mid(r, s, s.screen.x * 0.5, y + ts * 4, fmt.ctprintf("%s  %s", run_clock(shown_clock(s)), run_name(s.level.seed)), 1, {1, 1, 1, 0.6})
	}
	draw_menu_buttons(r, s)
}

draw_end :: proc(r: ^sdl.Renderer, s: ^State) {
	dim(r, s, 0.6)
	lv := &s.level
	ts := text_scale(s) * 8
	cx := s.screen.x * 0.5
	h := s.screen.y
	land := landscape(s)
	y := land ? h * 0.06 : h * 0.12
	text_mid(r, s, cx, y, "GOAL!", 4, {1, 0.95, 0.55, 1})
	y += ts * (land ? 4.6 : 6)
	text_mid(r, s, cx, y, run_clock(lv.time), 2.5, {1, 1, 1, 1})
	y += ts * 3.2
	pb := s.run.prev_best
	best: cstring
	if pb > 0 && lv.time < pb do best = "NEW BEST!"
	else if pb > 0 do best = fmt.ctprintf("BEST %s", run_clock(pb))
	if best != nil {
		text_mid(r, s, cx, y, best, 1.1, {1, 0.95, 0.55, 0.9})
		y += ts * 2
	}
	if lv.rings >= GOAL_RINGS {
		text_mid(r, s, cx, y, "TRIPLE LOLLIPOP!", 1.4, {1, 0.75, 0.9, 1})
		y += ts * 2.2
	}
	// The three Lollipops as pixel rings, no stems (Mark): each spins like
	// the real ones and the gold ones glint as they turn face-on. Gold for
	// each one gone through, a dim grey ring for each missed (a player who
	// got one learns there are three).
	{
		k := ts * 1.1
		for i in 0 ..< GOAL_RINGS {
			c := Vec2{cx + (f32(i) - 1) * k * 3.8, y + k * 1.7}
			draw_end_ring(r, s, c, k * 1.4, i, lv.passed[i])
		}
		y += k * 4.4
	}
	gap: f32 = land ? 1.6 : 2.4
	lines := [?]cstring{
		fmt.ctprintf("THROUGH THE RING  %.0f u/s", lv.pass_speed),
		fmt.ctprintf("SPLATS  %d    DEFEATED  %d", s.run.splats, run_defeated(s)),
		run_name(lv.seed),
	}
	for l in lines {
		text_mid(r, s, cx, y, l, 1.1, {1, 1, 1, 0.85})
		y += ts * gap
	}
	// The run report: time per zone, then the spots that splatted most.
	y += ts * gap * 0.25
	zl, sl := report_lines(s)
	for l in zl {
		text_mid(r, s, cx, y, l, 0.9, {0.75, 0.9, 1, 0.85})
		y += ts * gap * 0.8
	}
	for l in sl {
		text_mid(r, s, cx, y, l, 0.9, {1, 0.75, 0.6, 0.85})
		y += ts * gap * 0.8
	}
	draw_menu_buttons(r, s)
}

// One end-screen Lollipop ring, drawn in whole blocks so it matches the
// pixelated world (the end screen itself is drawn crisp, over the pixel
// pass). It spins about its upright axis: the width eases between
// face-on and nearly edge-on, the near half is lit, and a gold ring
// throws a little cross-shaped glint as it comes face-on.
draw_end_ring :: proc(r: ^sdl.Renderer, s: ^State, c: Vec2, rad: f32, i: int, got: bool) {
	b := pixel_block(s)
	if b <= 0 do b = max(math.round(3 * max(s.px_per_pt, 1)), 2)
	t := f32(s.frame_time)
	spin := t * (got ? 2.2 : 1.1) + f32(i) * 1.3
	w := max(abs(math.cos(spin)), 0.1) // (1 face-on, 0.1 edge-on)
	front := math.sin(spin) // which half faces us
	n := int(math.ceil(rad / b)) + 1
	th := max(rad * 0.22, b * 1.2) // the ring's band
	base := got ? [4]f32{1, 0.82, 0.35, 1} : [4]f32{0.7, 0.75, 0.8, 0.45}
	lit := got ? [4]f32{1, 0.97, 0.7, 1} : [4]f32{0.85, 0.9, 0.95, 0.55}
	dark := got ? [4]f32{0.8, 0.5, 0.2, 1} : [4]f32{0.5, 0.55, 0.6, 0.4}
	// Snap the middle to the block grid so every ring has the same cells.
	o := Vec2{math.round(c.x / b) * b, math.round(c.y / b) * b}
	ro := rad + th * 0.5
	ri := rad - th * 0.5
	for gy in -n ..= n do for gx in -n ..= n {
		p := Vec2{(f32(gx) + 0.5) * b, (f32(gy) + 0.5) * b}
		// Outer and inner ellipses; an edge-on ring keeps a band of its own
		// width so it never vanishes.
		ox := max(ro * w, th * 0.5)
		if (p.x / ox) * (p.x / ox) + (p.y / ro) * (p.y / ro) > 1 do continue
		ix := ri * w - th * 0.25
		if ix > 0 && (p.x / ix) * (p.x / ix) + (p.y / ri) * (p.y / ri) < 1 do continue
		col := base
		side := p.x * front
		if side < -b * 0.5 do col = lit
		else if side > b * 0.5 do col = dark
		if p.y < -rad * 0.55 && side <= 0 do col = lit // the top catches the light
		fill_rect(r, o + {f32(gx) * b, f32(gy) * b}, {b, b}, col)
	}
	// The glint: a small pixel cross at the top-left as it turns face-on.
	if !got do return
	g := clamp((w - 0.85) / 0.15, 0, 1)
	if g <= 0 do return
	gc := o + {math.round(-rad * 0.55 / b) * b, math.round(-rad * 0.6 / b) * b}
	white := [4]f32{1, 1, 1, g}
	fill_rect(r, gc, {b, b}, white)
	arm := g > 0.5 ? 2 : 1
	for a in 1 ..= arm {
		fa := f32(a) * b
		col := [4]f32{1, 1, 1, g * (a == 1 ? 0.9 : 0.5)}
		fill_rect(r, gc + {fa, 0}, {b, b}, col)
		fill_rect(r, gc - {fa, 0}, {b, b}, col)
		fill_rect(r, gc + {0, fa}, {b, b}, col)
		fill_rect(r, gc - {0, fa}, {b, b}, col)
	}
}
