// The run frame (frame.odin): title, pause, end screen, the HUD's hidden toggle.
package kick_test

import "core:testing"

import game "../../src/game"

mid :: proc(q: game.Rect) -> game.Vec2 {
	return {q.x + q.w / 2, q.y + q.h / 2}
}

menu_button :: proc(s: ^game.State, it: game.Menu_Item) -> game.Vec2 {
	for m, k in game.menu_items(s) do if m == it do return mid(game.menu_rect(s, k))
	return {-100, -100}
}

// [frame] The title shows a seed, with Squishy on his stage; NEW SEED
// rolls another; a tap anywhere else sends him off (jump, Hang Tap, dash
// east) and then plays the seed from the start, the clock at zero.
@(test)
phone_title_to_run :: proc(t: ^testing.T) {
	s := phone({50, 29.5})
	defer free(s)
	game.open_title(s, 4242)
	testing.expect(t, s.run.mode == .Title && !s.level.on && s.level.seed == 4242, "the title, seed 4242, on the stage")
	for _ in 0 ..< 60 do thumb_frame(s)
	testing.expect(t, s.level.time == 0, "no run yet")
	tap_at(s, 3, menu_button(s, .New_Seed))
	testing.expectf(t, s.run.mode == .Title && s.level.seed != 4242, "NEW SEED: another seed, still the title (%v)", s.level.seed)
	seed := s.level.seed
	tap_at(s, 3, {200, 280}) // the sky, off the buttons (and under the name: a tap there changes the theme)
	testing.expect(t, s.run.mode == .Title && s.run.demo.exiting, "a tap: off he goes")
	for _ in 0 ..< 30 do thumb_frame(s)
	testing.expect(t, s.ball.hang_t > 0 || s.ball.used_hang, "with a Hang Tap")
	tap_at(s, 3, menu_button(s, .Sandbox))
	testing.expect(t, s.run.mode == .Title, "the buttons wait while he goes")
	for _ in 0 ..< 70 do thumb_frame(s)
	testing.expect(t, s.run.mode == .Play && s.level.on && s.level.seed == seed, "then that seed's run")
	for _ in 0 ..< 60 do thumb_frame(s)
	testing.expectf(t, s.level.time > 0.9, "the clock runs (%v)", s.level.time)
}

// [frame] The title's demo: Squishy goes through every move in the list,
// comes home after each, never splats, and doesn't buzz the phone.
@(test)
phone_title_demo :: proc(t: ^testing.T) {
	s := phone({50, 29.5})
	defer free(s)
	game.open_title(s, 5)
	seen: [len(game.DEMO_MOVES)]bool
	kinds: bit_set[game.Kick_Kind]
	buzzed := false
	for _ in 0 ..< 60 * 100 {
		thumb_frame(s)
		d := s.run.demo
		seen[d.move] = true
		if k, ok := s.log[0].kind.(game.Kick_Kind); ok do kinds += {k}
		if d.resting && d.t > 0.5 {
			testing.expectf(t, abs(s.ball.pos.x - game.DEMO_HOME.x) < 0.5 && s.ball.grounded, "home between moves (move %v, %v)", d.move, s.ball.pos)
		}
		if len(game.take_haptics(s)) > 0 do buzzed = true
		testing.expect(t, !s.life.dying, "no splat")
		if s.life.dying do return
	}
	for v, i in seen do testing.expectf(t, v, "move %v shown", i)
	want := bit_set[game.Kick_Kind]{.Jump_Fallback, .Enemy, .Ground_Dash, .Hang, .Thump, .Hang_High_Jump, .Stroke, .Shock, .Double_Jump}
	testing.expectf(t, want <= kinds, "the moves happened (missing %v)", want - kinds)
	testing.expect(t, !buzzed, "no haptics on the title")
}

// [frame] SANDBOX leaves the level, with the debug buttons up.
@(test)
phone_title_sandbox :: proc(t: ^testing.T) {
	s := phone({50, 29.5})
	defer free(s)
	s.tuning.debug_overlay = false
	game.open_title(s)
	tap_at(s, 3, menu_button(s, .Sandbox))
	testing.expect(t, s.run.mode == .Play && !s.level.on, "in the sandbox")
	testing.expect(t, s.tuning.debug_overlay, "its buttons are up")
	testing.expect(t, s.room.lab.x > 60, "the labs are there")
}

// [frame] Pause stops the world and lets go of the rolling thumb; RESUME
// carries on; RESTART is the same seed from the start; QUIT is the title.
@(test)
phone_pause_menu :: proc(t: ^testing.T) {
	s := phone({50, 29.5})
	defer free(s)
	game.begin_run(s, 777)
	for _ in 0 ..< 30 do thumb_frame(s)
	roll := thumb_down(s, 1, {370, 600}) // right of Squishy: roll right
	for _ in 0 ..< 40 do thumb_frame(s)
	testing.expect(t, s.ball.vel.x > 2, "rolling")
	tap_at(s, 2, mid(game.pause_rect(s)))
	testing.expect(t, s.run.mode == .Paused, "paused")
	at, clock := s.ball.pos, s.level.time
	for _ in 0 ..< 60 do thumb_frame(s)
	testing.expect(t, s.ball.pos == at && s.level.time == clock, "everything waits")
	testing.expect(t, s.bed.roll == 0, "and goes quiet")
	thumb_up(&roll) // lifted over the menu: it was play's, so it presses nothing
	testing.expect(t, s.run.mode == .Paused, "a thumb from play can't press a button")
	tap_at(s, 3, menu_button(s, .Resume))
	testing.expect(t, s.run.mode == .Play, "RESUME")
	for _ in 0 ..< 30 do thumb_frame(s)
	testing.expect(t, s.level.time > clock, "the clock carries on")
	testing.expectf(t, abs(s.ball.vel.x) < 9, "no ghost thumb rolls him (%v)", s.ball.vel.x)
	tap_at(s, 2, mid(game.pause_rect(s)))
	tap_at(s, 3, menu_button(s, .Restart))
	testing.expect(t, s.run.mode == .Play && s.level.seed == 777 && s.level.time < 0.1, "RESTART: seed 777 from zero")
	testing.expect(t, abs(s.ball.pos.x - s.room.start.x) < 0.5, "at the start")
	tap_at(s, 2, mid(game.pause_rect(s)))
	tap_at(s, 3, menu_button(s, .Quit))
	testing.expect(t, s.run.mode == .Title && s.level.seed == 777, "QUIT: the title, same seed")
	testing.expect(t, game.back(s) == false, "Back at the title: the app may quit")
}

// [frame] The goal: GOAL!, then the end screen with the run's numbers.
// PLAY AGAIN is the same seed; a faster time is a new best; NEW LEVEL rolls.
@(test)
phone_end_screen :: proc(t: ^testing.T) {
	s := phone({50, 29.5})
	defer free(s)
	game.begin_run(s, 31337)
	for _ in 0 ..< 10 do thumb_frame(s)
	game.splat(s)
	testing.expect(t, s.run.splats == 1, "a splat counts")
	for _ in 0 ..< 300 do thumb_frame(s)
	s.stats.defeated += 3
	goal :: proc(s: ^game.State, secs: f32) {
		s.level.done, s.level.done_at, s.level.time, s.level.pass_speed = true, s.frame_time, secs, 17
	}
	goal(s, 40)
	for _ in 0 ..< 30 do thumb_frame(s)
	testing.expect(t, s.run.mode == .Play, "GOAL! first, while the burst plays")
	for _ in 0 ..< 60 do thumb_frame(s)
	testing.expect(t, s.run.mode == .End, "then the end screen")
	testing.expect(t, s.run.splats == 1 && game.run_defeated(s) == 3, "1 splat, 3 defeated")
	testing.expect(t, game.best_time(s, 31337) == 40, "the best so far")
	tap_at(s, 3, menu_button(s, .Again))
	testing.expect(t, s.run.mode == .Play && s.level.seed == 31337 && !s.level.done, "PLAY AGAIN: the same seed")
	testing.expect(t, s.run.splats == 0 && game.run_defeated(s) == 0, "the counts start over")
	testing.expect(t, s.run.prev_best == 40, "it knows the time to beat")
	goal(s, 35)
	for _ in 0 ..< 90 do thumb_frame(s)
	testing.expect(t, s.run.mode == .End && game.best_time(s, 31337) == 35, "a new best")
	tap_at(s, 3, menu_button(s, .New_Level))
	testing.expect(t, s.run.mode == .Play && s.level.seed != 31337, "NEW LEVEL: another seed")
}

// [frame] The overlay is hidden in a run: its buttons do nothing. Three
// quick taps on the timer bring it up (and three more hide it); the
// timer's taps never reach the game.
@(test)
phone_hidden_overlay_toggle :: proc(t: ^testing.T) {
	s := phone({50, 29.5})
	defer free(s)
	s.tuning.debug_overlay = false
	game.begin_run(s, 99)
	for _ in 0 ..< 30 do thumb_frame(s)
	seed := s.level.seed
	lvl := game.debug_button_rect(s, .Level)
	tap_at(s, 3, mid(lvl))
	testing.expect(t, s.level.seed == seed, "LVL is hidden")
	q := mid(game.timer_rect(s))
	tap_at(s, 4, q)
	tap_at(s, 4, q)
	testing.expect(t, !s.tuning.debug_overlay, "two taps: not yet")
	tap_at(s, 4, q)
	testing.expect(t, s.tuning.debug_overlay, "three: the overlay")
	testing.expect(t, s.ball.grounded && s.log[0].at == 0, "no jump, no kick from the timer's taps")
	for _ in 0 ..< 120 do thumb_frame(s)
	q = mid(game.timer_rect(s)) // (it moves down, under the debug buttons)
	for _ in 0 ..< 3 do tap_at(s, 4, q)
	testing.expect(t, !s.tuning.debug_overlay, "three more: hidden")
}

// [frame] The HUD's zone: the Meadow, for now.
@(test)
level_zone_name :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.start_level(s, 5)
	testing.expect(t, game.current_zone(s) == .Meadow, "zone 1")
	testing.expect(t, string(game.zone_name(.Meadow)) == "1 MEADOW", "its name")
}

// [frame] A tap on the title's name changes the theme (not in tester builds: Mark
// tries them on his phone); it doesn't start the run. THEME does the same.
@(test)
phone_title_name_changes_theme :: proc(t: ^testing.T) {
	s := phone({50, 29.5})
	defer free(s)
	game.open_title(s, 4242)
	for _ in 0 ..< 10 do thumb_frame(s)
	q := game.title_name_rect(s)
	tap_at(s, 3, {q.x + q.w * 0.5, q.y + q.h * 0.6})
	testing.expect(t, s.run.mode == .Title && !s.run.demo.exiting && s.run.title_song == 1, "the name: the next theme, still the title")
	tap_at(s, 3, menu_button(s, .Theme))
	testing.expect(t, s.run.title_song == 2, "THEME: the next again")
}

// [frame] A run started from the title (his way out, then the run): the
// pause menu and the end screen's buttons still take taps.
@(test)
phone_menus_after_title_start :: proc(t: ^testing.T) {
	s := phone({50, 29.5})
	defer free(s)
	game.open_title(s, 4242)
	for _ in 0 ..< 30 do thumb_frame(s)
	tap_at(s, 3, menu_button(s, .New_Seed))
	testing.expect(t, s.level.seed != 4242, "NEW SEED: a new number")
	tap_at(s, 3, {200, 280})
	for _ in 0 ..< 120 do thumb_frame(s)
	testing.expect(t, s.run.mode == .Play, "playing")
	tap_at(s, 2, mid(game.pause_rect(s)))
	tap_at(s, 3, menu_button(s, .Resume))
	testing.expect(t, s.run.mode == .Play, "RESUME works")
	s.level.done, s.level.done_at, s.level.time = true, s.frame_time, 30
	for _ in 0 ..< 90 do thumb_frame(s)
	testing.expect(t, s.run.mode == .End, "the end screen")
	seed := s.level.seed
	tap_at(s, 3, menu_button(s, .Again))
	testing.expect(t, s.run.mode == .Play && s.level.seed == seed && !s.level.done, "PLAY AGAIN works")
	s.level.done, s.level.done_at = true, s.frame_time
	for _ in 0 ..< 90 do thumb_frame(s)
	tap_at(s, 3, menu_button(s, .Title))
	testing.expect(t, s.run.mode == .Title, "TITLE works")
}
