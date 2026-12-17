// [boss 9] Dives and thumps onto or beside his body never end up inside
// it: what you see (the sagging body) is what you touch (boss.saggy_touch).
package kick_test

import "core:testing"
import game "../../src/game"

@(test)
boss_no_sinking_in :: proc(t: ^testing.T) {
	dirs := [3][2]f32{{0, 1}, {-0.7071, 0.7071}, {0.7071, 0.7071}}
	names := [3]string{"S", "SW", "SE"}
	for d, di in dirs do for dx := f32(-4); dx <= 4; dx += 0.5 do for hi := f32(0.3); hi <= 4; hi += 0.9 {
		s := setup({20, 29.5})
		boss_arena(s)
		_, i := boss_alive(s, .Big)
		boss_wait_rest(s, i)
		p := s.boss.pieces[i]
		r := game.boss_radius(s, p)
		if hi > 3 do s.boss.pieces[i].t = 0.05
		s.ball = {pos = {p.pos.x + dx, p.pos.y - r - 0.5 - hi}, shock_fx = -1}
		s.life.mercy_t = 3
		game.tick(s, DT)
		game.start_hang(s)
		game.handle_gesture(s, {kind = .Swipe, dir = d, len = 1000})
		inside, worst: f32
		for k in 0 ..< 90 {
			game.tick(s, DT)
			q := s.boss.pieces[i]
			if !q.alive do break
			if g, _, _ := game.saggy_touch(s, q, s.ball.pos, 0); g < -0.05 {inside += DT} else {inside = 0}
			worst = max(worst, inside)
		}
		testing.expectf(t, worst <= 0.04, "inside him: %s dx %.1f hi %.1f: %.2f s inside, hp %d", names[di], dx, hi, worst, s.boss.pieces[i].hp)
		free(s)
	}
}

// [boss 10] Perched on a plank too long, he quakes you off it (Big here).
@(test)
boss_quake_shakes_you_off :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	boss_arena(s)
	_, i := boss_alive(s, .Big)
	testing.expect(t, boss_wait_rest(s, i), "he lands")
	plank: game.Rect
	found := false
	for q in s.room.semis[:s.room.semi_n] do if q.x > s.boss.x0 && q.x + q.w < s.boss.x1 && q.y < s.boss.floor {
		plank, found = q, true
		break
	}
	testing.expect(t, found, "a plank in the arena")
	s.ball = {pos = {plank.x + plank.w * 0.5, plank.y - game.ball_radius(s) - 0.02}, shock_fx = -1}
	s.life.mercy_t = 20
	quaked := false
	for k := f32(0); k < 8; k += DT {
		game.tick(s, DT)
		s.life.mercy_t = 20
		if s.ball.pos.y > plank.y + 0.5 {
			quaked = true
			break
		}
	}
	testing.expect(t, quaked, "the quake drops you through the plank")
}

// [boss 11] On the floor close in front of Big: he lunges, swallows you,
// holds you, then spits you out with a wound.
@(test)
boss_lunge_swallows :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	boss_arena(s)
	_, i := boss_alive(s, .Big)
	testing.expect(t, boss_wait_rest(s, i), "he lands")
	p := &s.boss.pieces[i]
	r := game.boss_radius(s, p^)
	side: f32 = p.pos.x - s.boss.x0 > 8 ? -1 : 1
	s.ball = {pos = {p.pos.x + side * (r * 1.3 + 2), s.boss.floor - game.ball_radius(s)}, grounded = true, shock_fx = -1}
	p.hops, p.t = 1, 0.01
	s.boss.ripples = {} // (his landing's: not this test's)
	s.life.mercy_t = 0
	held := false
	for k := f32(0); k < 3; k += DT {
		game.tick(s, DT)
		if s.boss.swallowed > 0 do held = true
		if held && s.boss.swallowed == 0 do break
	}
	testing.expect(t, held, "swallowed")
	testing.expect(t, s.boss.swallowed == 0, "and spat out")
	testing.expectf(t, s.life.wounds == 1, "with a wound (%v)", s.life.wounds)
}

// [boss 12] Two pieces don't overlap: set on top of each other, they're
// pushed apart.
@(test)
boss_pieces_apart :: proc(t: ^testing.T) {
	s := setup({20, 29.5})
	defer free(s)
	boss_arena(s)
	bt := &s.tuning.boss
	r := bt.radius[.Medium]
	x := (s.boss.x0 + s.boss.x1) * 0.5 - 6
	s.boss.pieces = {}
	for k in 0 ..< 2 do s.boss.pieces[k] = {alive = true, size = .Medium, hp = 2, phase = .Rest, t = 5, pos = {x + f32(k) * 0.5, s.boss.floor - r}, ground = true, face = 1}
	s.life.mercy_t = 20
	run(s, 0.3)
	a, b := s.boss.pieces[0], s.boss.pieces[1]
	testing.expectf(t, abs(a.pos.x - b.pos.x) >= r * 2.2, "apart (%v)", abs(a.pos.x - b.pos.x))
}
