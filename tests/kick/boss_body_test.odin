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
