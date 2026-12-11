package kick_test

import "core:testing"

import game "../../src/game"

// Juice pass 2, impact (juice.odin).

// An enemy sitting still at p (it doesn't pace).
juice_enemy :: proc(s: ^game.State, p: game.Vec2) -> ^game.Enemy {
	e := &s.enemies[0]
	e.pos, e.home, e.x0, e.x1, e.vel = p, p, p.x, p.x, {}
	return e
}

// A stomp: the world freezes for juice.stop_kill (Squishy too), then runs
// slow for juice.slow, then normal. The screen shakes and flashes.
@(test)
juice_hit_stop_then_slow_mo :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	jt := s.tuning.juice
	juice_enemy(s, {46, 29.45})
	run(s, 0.2)
	s.ball.pos, s.ball.vel, s.ball.grounded = {46, 28.2}, {0, 6}, false
	for i := 0; i < 40 && s.stats.defeated == 0; i += 1 do game.tick(s, DT)
	testing.expect(t, s.stats.defeated == 1, "stomped it")
	testing.expectf(t, s.impact.stop > 0, "frozen (%v)", s.impact.stop)
	testing.expect(t, s.impact.shake > 0 && s.impact.flash > 0, "shake and flash")
	testing.expect(t, game.impact_shake(s) != {} || s.impact.shake > 0, "shaking")
	p, v := s.ball.pos, s.ball.vel
	game.tick(s, DT)
	testing.expectf(t, s.ball.pos == p && s.ball.vel == v, "Squishy waits too (%v -> %v)", p, s.ball.pos)
	for i := 0; i < 60 && s.impact.stop > 0; i += 1 do game.tick(s, DT)
	testing.expect_value(t, game.impact_scale(s), jt.slow_scale)
	// Slow: he moves, but less than a normal tick's worth.
	y0 := s.ball.pos.y
	game.tick(s, DT)
	dy := abs(s.ball.pos.y - y0)
	testing.expectf(t, dy > 0 && dy < abs(s.ball.vel.y) * DT * 0.6, "slow (moved %v at %v u/s)", dy, s.ball.vel.y)
	run(s, jt.slow + 0.05)
	testing.expect_value(t, game.impact_scale(s), f32(1))
}

// JUI off: no freeze, no shake, no flash.
@(test)
juice_off_does_nothing :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.tuning.debug_overlay = true
	s.screen, s.px_per_pt = {1179, 2556}, 3
	game.debug_press(s, .Juice)
	testing.expect(t, !s.tuning.juice.on, "JUI flips it off")
	game.hurt(s)
	game.hit_enemy(s, 0, {1, 0})
	testing.expect(t, s.impact == {}, "nothing")
	testing.expect_value(t, game.impact_scale(s), f32(1))
	game.debug_press(s, .Juice)
	testing.expect(t, s.tuning.juice.on, "and back on")
}

// Squishy hurt: the biggest stop, a flash, and the whole picture stretches
// along his knockback (both scales >= 1: no edge shows).
@(test)
juice_hurt_squashes_the_screen :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	game.bump_off(s, {-1, 0})
	testing.expect_value(t, s.impact.stop, s.tuning.juice.stop_hurt)
	testing.expect(t, s.impact.flash > 0, "flash")
	for _ in 0 ..< 20 do game.tick(s, DT) // (into the stretch)
	k := game.impact_squash(s)
	testing.expectf(t, k.x > 1 && k.y >= 1 && k.x > k.y, "stretched sideways along the knockback (%v)", k)
	run(s, 0.5)
	testing.expect_value(t, game.impact_squash(s), game.Vec2{1, 1})
}

// An enemy knocked into spikes: a shake, but no flash and no freeze
// (Squishy isn't in it).
@(test)
juice_spiked_enemy_no_flash :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	sp := s.room.spikes[0]
	juice_enemy(s, {sp.area.x + sp.area.w * 0.5, sp.area.y - 0.1})
	for i := 0; i < 30 && s.enemies[0].alive; i += 1 do game.tick(s, DT)
	testing.expect(t, !s.enemies[0].alive, "spiked")
	testing.expect(t, s.impact.shake > 0, "a shake")
	testing.expect(t, s.impact.flash == 0 && s.impact.stop == 0, "no flash, no freeze")
}

// On the phone: tap Squishy's column in the air (a Hang Tap), swipe E
// through an enemy: the dash plows through it, and it rumbles.
@(test)
phone_hang_dash_pierce_rumbles :: proc(t: ^testing.T) {
	s := phone({40, 29.5})
	defer free(s)
	s.tuning.ball.speed_hit = 0 // (no ram: only the dash)
	juice_enemy(s, {45, 29.45})
	s.ball.pos, s.ball.vel, s.ball.coyote_t, s.ball.grounded = {41, 29.1}, {}, 0, false
	thumb_frame(s)
	game.take_sfx(s)
	game.take_haptics(s)
	tap := thumb_down(s, 1, ball_pt(s) + {0, 140})
	for _ in 0 ..< 3 do thumb_frame(s)
	thumb_up(&tap)
	for _ in 0 ..< 4 do thumb_frame(s)
	sw := thumb_down(s, 2, ball_pt(s) + {0, 140})
	thumb_move(&sw, {90, 0}, 5)
	thumb_up(&sw)
	pierced := false
	for i := 0; i < 40 && !pierced; i += 1 {
		pierced = has_sfx(s, .Pierce)
		thumb_frame(s)
	}
	testing.expectf(t, s.stats.kicks[.Hang_Dash] == 1, "a Hang Tap dash (log %v)", s.log[0].kind)
	testing.expectf(t, s.stats.defeated == 1, "through it (ball %v)", s.ball.pos)
	testing.expect(t, pierced, "the pierce rumble")
	for _ in 0 ..< 20 do thumb_frame(s)
	testing.expectf(t, s.ball.pos.x > 46, "and on past it (%v)", s.ball.pos)
}

// A plain air dash (no Hang Tap) through an enemy doesn't rumble.
@(test)
juice_plain_dash_no_rumble :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	s.tuning.ball.speed_hit = 0
	s.tuning.kick.enemy_reach = 0
	s.tuning.kick.air_dash_needs_hang = false // (a plain air dash E, no Hang Tap)
	juice_enemy(s, {46, 29.45})
	run(s, 0.2)
	s.ball.pos, s.ball.vel, s.ball.coyote_t, s.ball.grounded = {44.3, 29.1}, {}, 0, false
	game.take_sfx(s)
	game.swipe(s, dir_deg(0))
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Air_Dash)
	for i := 0; i < 36 && s.enemies[0].alive; i += 1 do game.tick(s, DT)
	testing.expect(t, !s.enemies[0].alive, "dashed through it")
	testing.expect(t, !has_sfx(s, .Pierce), "no rumble")
}
