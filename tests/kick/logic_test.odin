// Level logic (platform batch 3): the logic lab, east of the moving-platform lab.
package kick_test

import "core:testing"

import game "../../src/game"

// Is block i there (solid) right now?
present :: proc(s: ^game.State, i: int) -> bool {
	return !s.room.blocks[i].gone
}

// [switch] A jump bonks the switch box from below: red flips ON, the red
// bridge is there and the blue wall's gone. Again: back OFF.
@(test)
switch_box_flips_red_and_blue :: proc(t: ^testing.T) {
	s := setup({181.5, 29.5})
	defer free(s)
	bridge := block_near(s, .Toggle, {188, 27})
	wall := block_near(s, .Toggle, {195, 26})
	over := block_near(s, .Toggle, {181, 21})
	testing.expect(t, !present(s, bridge) && present(s, wall) && present(s, over), "OFF: no bridge, the blue wall, the blue row overhead")
	game.swipe(s, dir_deg(-90), {len = 60})
	run(s, 0.6)
	testing.expect(t, s.room.channel[.Red], "bonked: ON")
	testing.expect(t, present(s, bridge) && !present(s, wall) && !present(s, over), "ON: the bridge, no wall, no blue row")
	run(s, 0.5)
	game.swipe(s, dir_deg(-90), {len = 60})
	run(s, 0.6)
	testing.expect(t, !s.room.channel[.Red] && !present(s, bridge), "bonked again: OFF")
	// A plain jump beside it doesn't touch it.
	s.ball.pos = {179, 29.5}
	run(s, 0.3)
	game.swipe(s, dir_deg(-90), {len = 60})
	run(s, 0.8)
	testing.expect(t, !s.room.channel[.Red], "a jump beside it: nothing")
}

// [switch] Red ON stays ON when you respawn; a toggle block coming back
// where you are waits until you're out of it.
@(test)
toggle_waits_for_you :: proc(t: ^testing.T) {
	s := setup({188, 26})
	defer free(s)
	bridge := block_near(s, .Toggle, {188, 27})
	s.room.channel[.Red] = true
	// The ball sits where a red tile is (inside it).
	s.ball.pos, s.ball.vel = {188.5, 27.5}, {}
	game.tick(s, DT)
	tile := -1
	for k, i in s.room.blocks[:s.room.block_n] do if k.kind == .Toggle && k.rect.x == 188 && k.rect.y == 27 do tile = i
	testing.expect(t, tile >= 0 && !present(s, tile), "waits while you're in it")
	testing.expect(t, present(s, bridge) || bridge == tile, "the rest are there")
	game.respawn(s)
	testing.expect(t, s.room.channel[.Red], "ON stays ON on respawn")
}

// [button] Step on the button: green steps for button_time, flickering at
// the end, then gone; climb them in time.
@(test)
button_brings_green_steps :: proc(t: ^testing.T) {
	s := setup({212.7, 29.5})
	defer free(s)
	step := block_near(s, .Toggle, {216.5, 27})
	testing.expect(t, !present(s, step), "no steps yet")
	s.key_move = 1
	for i := 0; i < 240 && !s.room.channel[.Green]; i += 1 do game.tick(s, DT)
	s.key_move = 0
	testing.expect(t, s.room.channel[.Green], "rolling onto it presses it")
	run(s, 0.1)
	testing.expect(t, present(s, step), "the steps are there")
	run(s, s.tuning.logic.button_time + 0.3)
	testing.expectf(t, !s.room.channel[.Green] && !present(s, step), "gone after %v s", s.tuning.logic.button_time)
	// A button with its own time.
	b := setup({212.7, 29.5})
	defer free(b)
	b.room.blocks[block_near(b, .Button, {213.5, 29.85})].hold = 3
	b.key_move = 1
	for i := 0; i < 240 && !b.room.channel[.Green]; i += 1 do game.tick(b, DT)
	b.key_move = 0
	run(b, 3.3)
	testing.expect(t, !b.room.channel[.Green], "its own 3 s")
}

// [thump plate] Rolling or landing on the thump plate does nothing; a
// thump presses it and the purple door opens for good (shut again on
// respawn).
@(test)
thump_plate_opens_the_door :: proc(t: ^testing.T) {
	s := setup({226.5, 17.5})
	defer free(s)
	door := block_near(s, .Toggle, {230, 25})
	run(s, 0.5)
	testing.expect(t, !s.room.channel[.Purple] && present(s, door), "standing on it: nothing, door shut")
	s.ball.pos, s.ball.vel = {226.5, 13}, {}
	run(s, 0.8)
	testing.expect(t, !s.room.channel[.Purple], "landing on it: nothing")
	s.ball.pos, s.ball.vel = {226.5, 13}, {}
	game.tick(s, DT) // airborne again
	game.start_hang(s)
	game.swipe(s, dir_deg(90), {len = 60})
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Thump)
	run(s, 1)
	testing.expect(t, s.room.channel[.Purple] && !present(s, door), "thumped: the door's open")
	run(s, 10)
	testing.expect(t, !present(s, door), "for good")
	game.respawn(s)
	run(s, 0.1)
	testing.expect(t, present(s, door), "shut again on respawn")
}

// [ghost] Ghost blocks come and go in a wave: one you stand on goes from
// under you (after a flicker).
@(test)
ghost_blocks_come_and_go :: proc(t: ^testing.T) {
	s := setup({197, 29.5})
	defer free(s)
	g := block_near(s, .Ghost, {199, 27})
	seen_on, seen_off := false, false
	for _ in 0 ..< 400 {
		game.tick(s, DT)
		if present(s, g) do seen_on = true
		else do seen_off = true
	}
	testing.expect(t, seen_on && seen_off, "comes and goes")
	// Wait till it's just come, stand on it: it goes from under you.
	for i := 0; i < 800 && !(present(s, g) && s.room.blocks[g].gone_t < 0.05); i += 1 do game.tick(s, DT)
	s.ball.pos, s.ball.vel = {200, 26.5}, {}
	run(s, 0.2)
	testing.expect(t, s.ball.grounded, "on it")
	run(s, 2)
	testing.expectf(t, s.ball.pos.y > 27.5 || s.life.dying, "it went from under you (%v)", s.ball.pos)
}

// [red mover] The red shuttle over the ghosts runs only while red is ON.
@(test)
red_mover_runs_only_when_on :: proc(t: ^testing.T) {
	s := setup({197, 29.5})
	defer free(s)
	m := block_near(s, .Mover, {199, 23})
	x0 := s.room.blocks[m].rect.x
	run(s, 2)
	testing.expect(t, s.room.blocks[m].rect.x == x0, "OFF: it waits")
	s.room.channel[.Red] = true
	run(s, 2)
	testing.expectf(t, s.room.blocks[m].rect.x > x0 + 2, "ON: it runs (%v)", s.room.blocks[m].rect.x)
	s.room.channel[.Red] = false
	x1 := s.room.blocks[m].rect.x
	run(s, 1)
	testing.expect(t, s.room.blocks[m].rect.x == x1, "OFF again: it stops where it is")
}

// [one-way wall] Roll east through it; roll west and it's a wall (and you
// can wall-jump on that side).
@(test)
one_way_wall :: proc(t: ^testing.T) {
	s := setup({175, 29.5})
	defer free(s)
	s.key_move = 1
	for i := 0; i < 240 && s.ball.pos.x < 179; i += 1 do game.tick(s, DT)
	testing.expectf(t, s.ball.pos.x > 179, "through it east (%v)", s.ball.pos)
	s.key_move = -1
	run(s, 1.5)
	testing.expectf(t, s.ball.pos.x > 178 && s.ball.pos.x < 178.6, "stopped west (%v)", s.ball.pos)
	s.key_move = 0
	s.ball.pos, s.ball.vel = {178.45, 25}, {-1, 0}
	s.ball.grounded = false
	run(s, 0.05)
	side, _ := game.wall_near(s)
	testing.expect_value(t, side, -1)
	w := setup({179.5, 25})
	defer free(w)
	w.ball.pos, w.ball.vel = {176.6, 25}, {0, 0}
	run(w, 0.02)
	side2, _ := game.wall_near(w)
	testing.expect(t, side2 == 0, "no wall on the open side")
}

// [gate] Roll into the boss gate: it opens, you pass, it shuts behind you
// and stays shut (until a respawn).
@(test)
boss_gate_shuts_behind_you :: proc(t: ^testing.T) {
	s := setup({231.5, 29.5})
	defer free(s)
	s.room.channel[.Purple] = true // the door's open
	g := block_near(s, .Gate, {234, 22})
	s.key_move = 1
	run(s, 0.4)
	testing.expect(t, s.room.blocks[g].gate != .Closed, "touched: it opens")
	run(s, 1.5)
	s.key_move = 0
	testing.expectf(t, s.ball.pos.x > 235, "through (%v)", s.ball.pos)
	run(s, 1)
	testing.expect_value(t, s.room.blocks[g].gate, game.Gate_State.Locked)
	s.key_move = -1
	run(s, 1)
	testing.expectf(t, s.ball.pos.x > 235 && s.room.blocks[g].gate == .Locked, "shut behind you (%v)", s.ball.pos)
	game.respawn(s)
	testing.expect_value(t, s.room.blocks[g].gate, game.Gate_State.Closed)
}

// [switch, phone] With real thumbs: under the switch box an up-flick jumps
// and bonks it.
@(test)
phone_bonk_the_switch :: proc(t: ^testing.T) {
	s := phone({181.5, 29.5})
	defer free(s)
	fl := thumb_down(s, 1, ball_pt(s) + {80, 200})
	thumb_stroke(&fl, {0, -90}, 0)
	thumb_up(&fl)
	for _ in 0 ..< 40 do thumb_frame(s)
	testing.expectf(t, s.room.channel[.Red], "bonked it ON (%v)", last_kick(s))
}

// [thump plate, phone] A held thumb rolls Squishy up onto the thump plate
// from beside it (its low edge is no corner to stop on); then jump, Hang
// Tap and S: the thump presses it.
@(test)
phone_roll_onto_the_thump_plate :: proc(t: ^testing.T) {
	s := phone({224.6, 17.5})
	defer free(s)
	mv := thumb_down(s, 1, ball_pt(s) + {70, 150})
	for i := 0; i < 120 && s.ball.pos.x < 226; i += 1 do thumb_frame(s)
	thumb_up(&mv)
	for _ in 0 ..< 60 do thumb_frame(s)
	on := s.ball.pos.x > 225.5 && s.ball.pos.x < 227.5 && abs(s.ball.pos.y - 17.4) < 0.05
	testing.expectf(t, on && s.ball.grounded, "rolled up onto it (%v)", s.ball.pos)
	testing.expect(t, !s.room.channel[.Purple], "rolling on it doesn't press it")
	// Jump straight up, then the Hang Tap (a tap on the column) and S.
	fl := thumb_down(s, 2, ball_pt(s) + {90, 200})
	thumb_stroke(&fl, {0, -90}, 0)
	thumb_up(&fl)
	for _ in 0 ..< 18 do thumb_frame(s)
	tap := thumb_down(s, 3, ball_pt(s) + {0, 60})
	thumb_up(&tap)
	testing.expect(t, s.ball.hang_t > 0, "hang tap")
	sw := thumb_down(s, 4, ball_pt(s) + {0, 60})
	thumb_stroke(&sw, {0, 90}, 0)
	thumb_up(&sw)
	for _ in 0 ..< 90 do thumb_frame(s)
	testing.expectf(t, s.room.channel[.Purple], "the thump pressed it (%v, %v)", last_kick(s), s.ball.pos)
}
