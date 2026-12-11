// Moving platforms (platform batch 2): the moving-platform lab, east of
// the first lab.
package kick_test

import "core:testing"

import game "../../src/game"

// The block of this kind whose home (or rect) is nearest to p.
block_near :: proc(s: ^game.State, kind: game.Block_Kind, p: game.Vec2) -> int {
	best, bd := -1, f32(1e9)
	for k, i in s.room.blocks[:s.room.block_n] {
		if k.kind != kind do continue
		d := abs(k.rect.x - p.x) + abs(k.rect.y - p.y)
		if d < bd do best, bd = i, d
	}
	return best
}

// Ball resting on top of a block (center over x, frac along it).
stand_on :: proc(s: ^game.State, i: int, frac: f32 = 0.5) {
	k := s.room.blocks[i].rect
	s.ball.pos = {k.x + k.w * frac, k.y - s.tuning.ball.radius}
	s.ball.vel = {}
	game.tick(s, DT)
}

// [movers 1] A shuttle carries you: standing still on it you go where it
// goes, and stay on.
@(test)
shuttle_carries_you :: proc(t: ^testing.T) {
	s := setup({150, 29.5})
	defer free(s)
	i := block_near(s, .Mover, {143, 21})
	stand_on(s, i)
	off := s.ball.pos.x - s.room.blocks[i].rect.x
	x0 := s.ball.pos.x
	run(s, 2)
	k := s.room.blocks[i].rect
	testing.expectf(t, s.ball.grounded && s.ball.ride == i + 1, "still on it (%v)", s.ball.pos)
	testing.expectf(t, abs(s.ball.pos.x - k.x - off) < 0.1, "moved with it (%v vs plank %v)", s.ball.pos.x, k.x)
	testing.expectf(t, s.ball.pos.x - x0 > 2, "it went somewhere (%v -> %v)", x0, s.ball.pos.x)
}

// [movers 2] Jumping off a moving platform keeps its speed.
@(test)
jump_off_a_mover_keeps_its_speed :: proc(t: ^testing.T) {
	s := setup({150, 29.5})
	defer free(s)
	i := block_near(s, .Mover, {143, 21})
	stand_on(s, i)
	for _ in 0 ..< 400 {
		game.tick(s, DT)
		if s.room.blocks[i].vel.x > 3 do break // near its top speed, going right
	}
	pv := s.room.blocks[i].vel.x
	game.swipe(s, dir_deg(-90), {len = 60})
	run(s, 0.1)
	testing.expectf(t, !s.ball.grounded && s.ball.ride == 0, "off it")
	testing.expectf(t, abs(s.ball.vel.x - pv) < 0.6, "kept its speed: %v (plank %v)", s.ball.vel.x, pv)
}

// [movers 3] The elevator: carried up, and a jump off it while it rises
// goes higher than off the floor.
@(test)
elevator_carries_you_up :: proc(t: ^testing.T) {
	s := setup({150, 29.5})
	defer free(s)
	i := block_near(s, .Mover, {158.5, 29.5})
	stand_on(s, i)
	run(s, 3.5)
	testing.expectf(t, s.ball.grounded && s.ball.pos.y < 17, "up at the top (%v)", s.ball.pos)
	// Higher jumping off it on the way up.
	rise :: proc(s: ^game.State) -> f32 {
		y0 := s.ball.pos.y
		top := y0
		game.swipe(s, dir_deg(-90), {len = 60})
		for _ in 0 ..< 120 {
			game.tick(s, DT)
			top = min(top, s.ball.pos.y)
		}
		return y0 - top
	}
	up := setup({150, 29.5})
	defer free(up)
	j := block_near(up, .Mover, {158.5, 29.5})
	stand_on(up, j)
	for _ in 0 ..< 400 {
		game.tick(up, DT)
		if up.room.blocks[j].vel.y < -4 do break
	}
	testing.expect(t, up.ball.ride == j + 1, "riding it up")
	flat := setup({150, 29.5})
	defer free(flat)
	a, b := rise(up), rise(flat)
	testing.expectf(t, a > b + 0.5, "off the rising elevator %v u, off the floor %v u", a, b)
}

// [movers 4] The Ferris wheel's planks stay level and carry you round.
@(test)
ferris_wheel_stays_level :: proc(t: ^testing.T) {
	s := setup({150, 29.5})
	defer free(s)
	i := block_near(s, .Mover, {161.5 - 1.25, 13})
	for k in s.room.blocks[:s.room.block_n] do if k.kind == .Mover && k.mover.mode == .Loop {
		testing.expect(t, k.rect.w == 2.5 && k.rect.h == 0.5, "level, the same size")
	}
	stand_on(s, i)
	y0 := s.ball.pos.y
	run(s, 3)
	testing.expectf(t, s.ball.ride == i + 1 && s.ball.pos.y < y0 - 2, "carried round and up (%v -> %v)", y0, s.ball.pos.y)
}

// [movers 5] A ride platform waits for you, carries you over, and goes
// home once you've got off.
@(test)
ride_platform_waits_for_you :: proc(t: ^testing.T) {
	s := setup({150, 29.5})
	defer free(s)
	i := block_near(s, .Mover, {152, 7})
	run(s, 2)
	testing.expect(t, s.room.blocks[i].rect.x == 152, "waits while nobody's on it")
	stand_on(s, i)
	run(s, 0.15)
	testing.expect(t, s.room.blocks[i].rect.x == 152, "a beat before it sets off")
	run(s, 3.8)
	k := s.room.blocks[i].rect
	testing.expectf(t, k.x == 141 && s.ball.ride == i + 1, "carried over to the far end (%v, ball %v)", k.x, s.ball.pos)
	// Off onto the top ledge.
	s.key_move = -1
	for i := 0; i < 240 && s.ball.pos.x > 139.5; i += 1 do game.tick(s, DT)
	s.key_move = 1 // brake, like a thumb sliding across
	for i := 0; i < 120 && s.ball.vel.x < -0.3; i += 1 do game.tick(s, DT)
	s.key_move = 0
	run(s, 0.6)
	testing.expectf(t, s.ball.grounded && s.ball.ride == 0 && s.ball.pos.x < 140, "on the ledge (%v)", s.ball.pos)
	testing.expect(t, s.room.blocks[i].rect.x == 141, "waits a moment...")
	run(s, 4)
	testing.expectf(t, s.room.blocks[i].rect.x == 152, "...then goes home (%v)", s.room.blocks[i].rect.x)
}

// [movers 6] Top only: jump up through a mover from below and land on it;
// S on it drops back through.
@(test)
mover_is_top_only :: proc(t: ^testing.T) {
	s := setup({150, 29.5})
	defer free(s)
	i := block_near(s, .Mover, {158.5, 29.5})
	// Wait till the elevator's at the top, then jump up through it from the ledge's floor.
	stand_on(s, i)
	run(s, 3.5)
	testing.expectf(t, s.room.blocks[i].rect.y < 17.2, "at the top (%v)", s.room.blocks[i].rect)
	s.ball.pos, s.ball.vel = {159.75, 19.5}, {0, -12}
	landed := false
	for _ in 0 ..< 120 {
		game.tick(s, DT)
		if s.ball.ride == i + 1 do landed = true
	}
	testing.expect(t, landed, "came up through it and landed on it")
	game.swipe(s, dir_deg(90), {len = 60})
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Drop)
	run(s, 0.3)
	testing.expectf(t, s.ball.pos.y > s.room.blocks[i].rect.y + 0.5, "dropped through (%v)", s.ball.pos)
}

// [belts] The floor belt runs back at you (rolling into it is slower) and
// carries you when you stand still; the raised one runs your way.
@(test)
belts_carry_you :: proc(t: ^testing.T) {
	s := setup({116, 29.5})
	defer free(s)
	x0 := s.ball.pos.x
	run(s, 0.5)
	testing.expectf(t, s.ball.pos.x < x0 - 1.5, "carried back (%v -> %v)", x0, s.ball.pos.x)
	// From rest, rolling right for 0.6 s: on the belt, and on plain floor.
	gain :: proc(x: f32) -> f32 {
		s := setup({x, 29.5})
		defer free(s)
		s.key_move = 1
		x0 := s.ball.pos.x
		run(s, 0.6)
		return s.ball.pos.x - x0
	}
	on, off := gain(112.3), gain(40)
	testing.expectf(t, on < off - 1.5, "into the belt %v u, plain floor %v u", on, off)
	r := setup({121, 26})
	defer free(r)
	x1 := r.ball.pos.x
	run(r, 0.4)
	testing.expectf(t, r.ball.ride > 0 && r.ball.pos.x > x1 + 2, "the raised belt carries you on (%v -> %v)", x1, r.ball.pos.x)
}

// [raft] A raft floats; it sinks a little under you and the current carries
// it (and you) across the pool to the far edge.
@(test)
raft_floats_and_drifts :: proc(t: ^testing.T) {
	s := setup({150, 29.5})
	defer free(s)
	i := block_near(s, .Raft, {143, 26})
	run(s, 0.5)
	free_y := s.room.blocks[i].rect.y
	testing.expectf(t, abs(free_y + 0.6 * 0.6 - 26.5) < 0.15, "floats at the surface (%v)", free_y)
	testing.expect(t, s.room.blocks[i].rect.x > 143.2, "drifts on its own")
	stand_on(s, i)
	run(s, 1)
	testing.expectf(t, s.room.blocks[i].sink > 0.3 && s.ball.ride == i + 1, "sinks under you (%v)", s.room.blocks[i].sink)
	run(s, 8)
	k := s.room.blocks[i].rect
	testing.expectf(t, k.x + k.w > 156.9 && s.ball.ride == i + 1 && !s.ball.in_water, "carried you across, dry (%v, %v)", k, s.ball.pos)
	// Hop off onto the far side.
	s.key_move = 1
	game.swipe(s, dir_deg(-60), {len = 80})
	run(s, 1.2)
	testing.expectf(t, s.ball.pos.y > 29 && s.ball.pos.x > 158 && !s.ball.in_water, "hopped off (%v)", s.ball.pos)
	// It's back at the start when you respawn.
	game.respawn(s)
	testing.expectf(t, s.room.blocks[i].rect.x == 143, "back on respawn (%v)", s.room.blocks[i].rect.x)
}

// [seesaw] Your weight tips it toward you; off it, it rights itself. You
// can jump off it; a thump on an end slams it down.
@(test)
seesaw_tips_under_you :: proc(t: ^testing.T) {
	s := setup({131, 26.4})
	defer free(s)
	no_saw_spiky(s)
	w := &s.room.seesaws[0]
	run(s, 0.3)
	testing.expectf(t, s.ball.ride_saw == 1 && abs(w.angle) < 0.05, "on it, in the middle: level (%v)", w.angle)
	s.key_move = 1
	run(s, 0.3)
	s.key_move = 0
	run(s, 1)
	testing.expectf(t, w.angle > 0.2, "tipped right (%v, ball %v)", w.angle, s.ball.pos)
	game.swipe(s, dir_deg(-90), {len = 60})
	testing.expect(t, last_kick(s) == .Jump_Fallback || last_kick(s) == .Ground, "jumps off it")
	s.ball.pos, s.ball.vel = {128, 29.5}, {} // off it, on the floor
	run(s, 4)
	testing.expectf(t, abs(w.angle) < 0.03, "rights itself (%v)", w.angle)
	// A thump on the left end slams it.
	s.ball.pos, s.ball.vel = {128, 22}, {}
	s.ball.thump = true
	s.ball.vel.y = 20
	slam := f32(0)
	for _ in 0 ..< 40 {
		game.tick(s, DT)
		slam = min(slam, w.omega)
	}
	testing.expectf(t, slam < -2, "slammed down on the left (%v)", slam)
}

// [lab 2, 3] With a real thumb: the LAB button goes to the first lab, and
// from there to the moving-platform lab, then the logic lab.
@(test)
phone_lab_button_cycles :: proc(t: ^testing.T) {
	s := phone({20, 29.5})
	defer free(s)
	q := game.debug_button_rect(s, .Lab)
	tap := proc(s: ^game.State, q: game.Rect) {
		b := thumb_down(s, 9, {q.x + q.w * 0.5, q.y + q.h * 0.5})
		thumb_up(&b)
	}
	tap(s, q)
	testing.expectf(t, abs(s.ball.pos.x - s.room.lab.x) < 0.5, "first lab (%v)", s.ball.pos)
	tap(s, q)
	testing.expectf(t, abs(s.ball.pos.x - s.room.lab2.x) < 0.5, "moving-platform lab (%v)", s.ball.pos)
	tap(s, q)
	testing.expectf(t, abs(s.ball.pos.x - s.room.lab3.x) < 0.5, "logic lab (%v)", s.ball.pos)
	tap(s, q)
	testing.expectf(t, abs(s.ball.pos.x - s.room.lab.x) < 0.5, "and back (%v)", s.ball.pos)
}

// [movers] With real thumbs: on the shuttle over the pool, an up-flick
// with the move thumb held jumps off it toward the elevator side and keeps
// going (its speed and yours).
@(test)
phone_jump_off_the_shuttle :: proc(t: ^testing.T) {
	s := phone({150, 29.5})
	defer free(s)
	i := block_near(s, .Mover, {143, 21})
	stand_on(s, i)
	for _ in 0 ..< 600 {
		thumb_frame(s)
		if s.room.blocks[i].vel.x > 3 do break
	}
	testing.expect(t, s.ball.ride == i + 1, "riding it")
	x0 := s.ball.pos.x
	mv := thumb_down(s, 1, ball_pt(s) + {90, 150})
	fl := thumb_down(s, 2, ball_pt(s) + {-60, 220})
	thumb_stroke(&fl, {20, -90}, 0)
	thumb_up(&fl)
	testing.expectf(t, last_kick(s) == .Jump_Fallback, "jumped (%v)", last_kick(s))
	top := s.ball.vel.x
	for _ in 0 ..< 20 {
		thumb_frame(s)
		top = max(top, s.ball.vel.x)
	}
	thumb_up(&mv)
	testing.expectf(t, top > s.tuning.ball.roll_max * 0.5 && s.ball.pos.x > x0 + 1, "flying on (%v u/s, %v)", top, s.ball.pos)
}

// The lab 2 enemies on the seesaw (a walker, enemies[4], and a Spiky,
// enemies[5]), out of the way.
no_saw_spiky :: proc(s: ^game.State) {
	s.enemies[4], s.enemies[5] = {}, {}
	run(s, 0.3)
}

// [seesaw slide] On a tipped seesaw you slide downhill; sitting still you
// slide off the low end. A thumb held uphill still climbs it.
@(test)
phone_seesaw_slide :: proc(t: ^testing.T) {
	s := phone({132.5, 26.4})
	defer free(s)
	no_saw_spiky(s)
	s.room.seesaws[0].angle, s.room.seesaws[0].omega = 0, 0
	s.ball.pos, s.ball.vel = {132.5, 26.4}, {}
	w := &s.room.seesaws[0]
	for _ in 0 ..< 50 do thumb_frame(s)
	testing.expectf(t, w.angle > 0.2 && s.ball.vel.x > 1, "tipped right, sliding right (%v, %v)", w.angle, s.ball.vel.x)
	for _ in 0 ..< 60 do thumb_frame(s)
	testing.expectf(t, s.ball.ride_saw == 0 && s.ball.pos.x > 134.5, "slid off the low end (%v)", s.ball.pos)
	// Again, but hold the thumb left of Squishy: up the slope.
	c := phone({132.5, 26.4})
	defer free(c)
	no_saw_spiky(c)
	c.room.seesaws[0].angle, c.room.seesaws[0].omega = 0.3, 0
	c.ball.pos, c.ball.vel = {132.5, 26.2}, {}
	for _ in 0 ..< 2 do thumb_frame(c)
	th := thumb_down(c, 1, ball_pt(c) + {-250, 120})
	for _ in 0 ..< 45 do thumb_frame(c)
	testing.expectf(t, c.ball.pos.x < 131, "climbs against it (%v)", c.ball.pos)
	thumb_up(&th)
}

// [seesaw catapult] A thump slams one end down and throws what's on the
// other end: straight up off a level plank, up and out (away from the
// pivot) off a tipped one.
thump_left_end :: proc(s: ^game.State) {
	s.ball.pos, s.ball.vel = {128, 20}, {}
	game.tick(s, DT) // airborne
	game.start_hang(s)
	game.swipe(s, dir_deg(90), {len = 60})
}

@(test)
seesaw_catapult :: proc(t: ^testing.T) {
	// The lab's puzzle, first try: the walker (left) and the Spiky (right)
	// keep it about level, so the Spiky goes straight up and lands back.
	s := setup({120, 29.5})
	defer free(s)
	walker, spiky := &s.enemies[4], &s.enemies[5]
	w := &s.room.seesaws[0]
	run(s, 3)
	testing.expectf(t, walker.saw == 1 && spiky.saw == 1 && abs(w.angle) < 0.25, "both on it, about level (%v)", w.angle)
	x0 := spiky.pos.x
	thump_left_end(s)
	testing.expect_value(t, last_kick(s), game.Kick_Kind.Thump)
	top, drift := spiky.pos.y, f32(0)
	for _ in 0 ..< 240 {
		game.tick(s, DT)
		if spiky.pos.y < top do top, drift = spiky.pos.y, spiky.pos.x - x0
	}
	testing.expectf(t, top < 23.5 && abs(drift) < 1, "straight up (top %v, drift %v)", top, drift)
	testing.expectf(t, spiky.alive && spiky.saw == 1, "and back down on it (%v)", spiky.pos)

	// Second try: the walker's gone, so the Spiky tips its end down. The
	// thump on the high end throws it up and out, into the moat.
	r := setup({120, 29.5})
	defer free(r)
	r.enemies[4] = {}
	sp := &r.enemies[5]
	run(r, 3)
	testing.expectf(t, r.room.seesaws[0].angle > 0.3, "tipped under the Spiky (%v)", r.room.seesaws[0].angle)
	thump_left_end(r)
	for _ in 0 ..< 240 do game.tick(r, DT)
	testing.expectf(t, !sp.alive, "up and out, into the moat (%v)", sp.pos)
	testing.expectf(t, r.life.wounds == 0 && !r.life.dying, "you're fine (%v)", r.ball.pos)
}

// [seesaw walker] A plain landing on the end a walker's on tips it past
// its footing: it slides down at you, and the bump hurts. (A Spiky hovers:
// it doesn't slide.)
@(test)
seesaw_walker_slides_into_you :: proc(t: ^testing.T) {
	s := setup({120, 29.5})
	defer free(s)
	s.enemies[5] = {} // just the walker
	walker := &s.enemies[4]
	run(s, 2)
	s.ball.pos, s.ball.vel = {127.9, 22}, {}
	s.key_move = 1 // hold your ground: uphill
	slid := false
	for _ in 0 ..< 180 {
		game.tick(s, DT)
		if walker.vel.x < -2 do slid = true
	}
	testing.expect(t, slid, "slid down at you")
	testing.expectf(t, s.life.wounds > 0 || s.life.dying, "bumped into you (%v, %v)", walker.pos, s.ball.pos)
}

// [raft dip] A thump onto the raft pushes it under; it bobs back up past
// level and settles. You stay dry.
@(test)
raft_dips_on_a_thump :: proc(t: ^testing.T) {
	s := setup({150, 29.5})
	defer free(s)
	i := block_near(s, .Raft, {143, 26})
	run(s, 0.5)
	k := &s.room.blocks[i]
	s.ball.pos, s.ball.vel = {k.rect.x + k.rect.w * 0.5, k.rect.y - 4}, {}
	game.tick(s, DT)
	game.start_hang(s)
	game.swipe(s, dir_deg(90), {len = 60})
	deepest, highest := f32(0), f32(0)
	wet := false
	for _ in 0 ..< 240 {
		game.tick(s, DT)
		deepest = max(deepest, k.dip)
		if deepest > 0.2 do highest = min(highest, k.dip)
		wet ||= s.ball.in_water
	}
	testing.expectf(t, deepest > 0.35 && deepest <= s.tuning.movers.raft_dip_max, "pushed under (%v)", deepest)
	testing.expectf(t, highest < -0.03, "bobs back up past level (%v)", highest)
	testing.expectf(t, abs(k.dip) < 0.05 && !wet && s.ball.ride == i + 1, "settled, you dry on it (%v)", k.dip)
	// A plain step onto it barely dips it.
	stand_on(s, i)
	run(s, 0.5)
	testing.expectf(t, abs(k.dip) < 0.1, "a plain landing: a little (%v)", k.dip)
}
