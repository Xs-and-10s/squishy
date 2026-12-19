/*
Kick: the one swipe. The swipe's direction is first snapped to one of eight
(N, NE, E, SE, S, SW, W, NW), then, in this order:

	enemy     one in reach in that direction is kicked (the attack). If you're
	          also on a wall and the swipe is a wall move, you do that too;
	          otherwise you recoil (and pop up if airborne).
	wall      touching a wall (within kick.reach):
	            S                    same-wall jump: press into the wall and jump
	                                 up it, so repeated jumps climb it (Mega Man X)
	            SE/SW into the wall  opposite-wall jump: leap off, up and away,
	                                 to reach the wall or platform across
	            E/W into the wall    bounce off, vertical speed kept
	ceiling   airborne, N/NE/NW under a ceiling: propelled down
	ground    standing on (or just above) the floor, N/NE/NW: jump, toward
	          the swipe (kick.swipe_up_jumps). S/SE/SW only with
	          kick.swipe_down_jumps (off: swipes point where Squishy goes,
	          and S on the ground is saved for dropping through semisolid
	          platforms later); then a diagonal pushes away from the kick.
	air       N/NE/NW: double jump (once per airtime); it attacks only from
	          a hang (the hang's high/oblique jumps).
	          E/W, SE/SW: air dash, only during a hang (kick.air_dash_needs_hang),
	          and only a real one: a tap first or a rest on the column
	          (kick.hang_dash_arm), not a quick swipe that started there;
	          once per airtime. On the ground after a charge (a finger held on
	          Squishy's column), E/W is the ground dash.
	          SE/SW: a downward air dash, unless a floor
	          or wall is about to come in reach (then it waits for that).
	          Air dashes hurt plain enemies (kick.dash_hits).
	hang      after a hang tap (touch Squishy's column in the air: heavy slow
	          motion): N high jump, NE/NW oblique jump, E/W dash, S ground
	          thump (sideways speed killed, slams down, hurts what it lands
	          on and enemies within thump_radius; spiked ones only with
	          thump_hits_spiked, else you bounce off them unhurt).
	          Touching a floor or wall, or kicking an enemy in the air,
	          gives back the hang, double jump and air dash.

Jump height follows the swipe's physical length: a short flick is a hop, a
swipe of kick.full_jump_in inches a full jump. The jump launches as soon as
the swipe is recognized and keeps growing while the finger keeps going.
Falling is heavier than rising (SMW). Rolling at critical speed jumps higher.

A swipe with nothing to do waits for a target: S/SE/SW assist.jump_buffer
seconds (a swipe down just before landing still jumps), anything else
assist.kick_buffer (a swipe just before a wall or enemy is in reach).
*/
package game

import "core:math"
import "core:math/linalg"

import "../gestures"

// One of eight directions, y down: E, SE, S, SW, W, NW, N, NE.
snap8 :: proc(dir: Vec2) -> Vec2 {
	a := math.atan2(dir.y, dir.x)
	k := math.round(a / (math.PI / 4))
	a = k * (math.PI / 4)
	v := Vec2{math.cos(a), math.sin(a)}
	// Clean up the zeros so S is exactly {0, 1}.
	for &c in v do if abs(c) < 1e-6 do c = 0
	return v
}

swipe :: proc(s: ^State, raw: Vec2, info: Swipe_Info = {}) {
	b := &s.ball
	dir := snap8(raw)
	b.kick = info
	b.kick.dir = linalg.normalize0(raw)
	in_hang := b.hang_t > 0
	quick := false
	defer {
		names := [8]string{"E", "SE", "S", "SW", "W", "NW", "N", "NE"}
		k := int(math.round(math.atan2(dir.y, dir.x) / (math.PI / 4))) %% 8
		what := kick_name(s.log[0].kind) if s.log[0].at == s.frame_time else "nothing (waits)"
		note_input(s, "%s %.0fpt%s %.2fs%s: %s", names[k], info.len, info.charge ? " col" : "", info.hold,
			in_hang ? (quick ? " quick!" : " hang") : "", what)
	}
	if b.hang_t > 0 && info.finger != 0 && info.finger == b.hang_finger && info.hold < f64(hang_arm_for(s, dir)) {
		quick = true
		// A quick swipe that just happened to start on Squishy's column:
		// not a hang move. Take the hang back; it's a plain swipe (and in
		// the air a plain sideways swipe doesn't dash).
		b.hang_t, b.used_hang = 0, false
	}
	if b.hang_t > 0 && hang_move(s, dir) do return
	// (In water the stroke has its own cooldown, and queues.)
	if (b.kick_cd > 0 && !b.in_water) || !try_kick(s, dir, true) {
		log_event(s, gestures.Kind.Swipe, {}, dir)
		b.pending_kick = dir
		jumpy := s.tuning.kick.swipe_down_jumps ? dir.y > 0.5 : dir.y < -0.5
		b.pending_t = jumpy ? s.tuning.assist.jump_buffer : s.tuning.assist.kick_buffer
	}
}

// How long the touch that began the hang must rest on the column before
// its own swipe in this direction counts as a hang move. Jumps and the thump
// work in one motion (hang_arm, 0 by default); dashes (E/W/SE/SW) need a
// real hang tap (hang_dash_arm), since a quick sideways thumb swipe that
// happens to start on Squishy is rarely meant as a dash.
hang_arm_for :: proc(s: ^State, dir: Vec2) -> f32 {
	kt := &s.tuning.kick
	arm := kt.hang_arm
	if kt.hang_quick_up && dir.y < -0.5 do arm = 0
	if dir.x != 0 && dir.y >= 0 do arm = max(arm, kt.hang_dash_arm)
	return arm
}

Surface :: struct {
	found:  bool,
	point:  Vec2,
	normal: Vec2, // toward the ball
	gap:    f32,
	rect:   Rect, // the solid it's on
	block:  int,  // which block it is (Room.blocks), -1 if none
}

// The nearest surface of the room within kick.reach whose normal faces the
// given way: {0,-1} floor, {0,1} ceiling, {1,0} wall on the left, {-1,0} on
// the right.
near_surface :: proc(s: ^State, facing: Vec2) -> Surface {
	b := &s.ball
	r := ball_radius(s)
	best := Surface{gap = math.F32_MAX, block = -1}
	for k in 0 ..< s.room.live_n + s.room.semi_n {
		rect: Rect
		block := -1
		if k < s.room.live_n {
			rect = s.room.live[k]
			block = s.room.live_block[k]
			if top_only(s, block) && (facing.y >= 0 || b.pos.y >= rect.y || b.drop_t > 0) do continue
			if s.room.blocks[max(block, 0)].kind == .One_Way && passes(s, block, b.pos, {}, false) do continue
		} else {
			// A semisolid's top is a floor, from above (and not while
			// dropping through).
			rect = s.room.semis[k - s.room.live_n]
			if facing.y >= 0 || b.pos.y >= rect.y || b.drop_t > 0 do continue
		}
		q := closest_point(rect, b.pos)
		v := b.pos - q
		d := linalg.length(v)
		if d < 1e-5 do continue
		n := v / d
		if linalg.dot(n, facing) < 0.7 do continue
		// A wall is only a wall beside you, not the corner of a ledge you
		// just rolled off (that's coyote-time floor).
		if facing.y == 0 && (q.y <= rect.y + 0.01 || q.y >= rect.y + rect.h - 0.01) do continue
		if facing.y == 0 && slick(s, block) do continue // (glazed: nothing to kick off)
		gap := d - r
		if gap <= s.tuning.kick.reach && gap < best.gap {
			best = {true, q, n, gap, rect, block}
		}
	}
	if facing.y < 0 do seesaw_floor(s, &best)
	return best
}

// In the air on a wall, or just off one (wall coyote time).
on_wall :: proc(s: ^State) -> bool {
	b := &s.ball
	if b.grounded do return false
	side, _ := wall_near(s)
	return side != 0 || b.wall_coyote_t > 0
}

// On a true wall (in the air or on the ground (Mark), beside a solid at least kick.wall_aid_height
// tall, not a platform's edge) in a room that turns the learning aids on:
// the glow and the climb/leap arrows. Returns its side.
wall_aid_side :: proc(s: ^State) -> int {
	if !s.room.wall_aids || (s.room.wall_aids_x1 != 0 && s.ball.pos.x > s.room.wall_aids_x1) || s.ball.in_water || s.ball.form != .Ball do return 0
	side, w := wall_near(s)
	if side == 0 || w.rect.h < s.tuning.kick.wall_aid_height do return 0
	return side
}

// The wall the ball is on: -1 left, +1 right, 0 none.
wall_near :: proc(s: ^State) -> (side: int, surf: Surface) {
	if l := near_surface(s, {1, 0}); l.found do return -1, l
	if r := near_surface(s, {-1, 0}); r.found do return 1, r
	return 0, {}
}

// Does what a swipe in dir (already snapped) does, if anything. first is
// true for the swipe itself, false for buffered retries (which only look for
// a surface or enemy, never spend an air move).
try_kick :: proc(s: ^State, dir: Vec2, first: bool) -> bool {
	b := &s.ball
	kt := &s.tuning.kick
	up := dir.y < -0.5
	down := dir.y > 0.5
	flat := dir.y == 0

	// In water every swipe is a stroke (no kicks, jumps or air moves; the
	// column touch is the shock), except S on a semisolid: drop through.
	if b.in_water {
		if down && semi_drop(s, dir) do return true
		return stroke(s, dir)
	}

	if spring_kick(s, dir) do return true
	enemy := find_enemy(s, dir)
	side, wall := wall_near(s)
	if side == 0 && b.wall_coyote_t > 0 && !b.grounded {
		// Just drifted off a wall: it still counts.
		side = b.wall_last
		wall = {found = true, point = {b.wall_x, b.pos.y}, normal = {-f32(side), 0}}
	}
	into_wall := side != 0 && dir.x * f32(side) > 0.5

	// On the ground next to a wall, S is a plain jump.
	wall_kind := Kick_Kind.None
	if side != 0 {
		// Just rolled off a ledge (coyote time), S is the ground jump.
		if dir == {0, 1} && !b.grounded && b.coyote_t == 0 do wall_kind = .Same_Wall_Jump
		// N climbs too (Mark: the up-swipe is what you reach for), unless
		// the floor's right there (that's a jump).
		else if dir == {0, -1} && kt.up_climbs && !b.grounded && b.coyote_t == 0 && !near_surface(s, {0, -1}).found do wall_kind = .Same_Wall_Jump
		else if down && into_wall do wall_kind = .Oppo_Wall_Jump
		else if flat && into_wall do wall_kind = .Wall_Bounce
	}

	if enemy >= 0 {
		hit_enemy(s, enemy, dir)
		if wall_kind == .None {
			// Kicks have no knockback (Mark): the enemy flies, Squishy
			// doesn't. On the ground a kick plants you: it stops your roll
			// toward the enemy, so running into a kick doesn't feel wrong.
			// (kick.enemy_recoil / enemy_pop > 0 bring the old recoil back.)
			if b.grounded {
				if b.vel.x * dir.x > 0 do b.vel.x = 0
			}
			b.vel += -dir * kt.enemy_recoil
			if !b.grounded && kt.enemy_pop > 0 do b.vel.y = min(b.vel.y, -kt.enemy_pop)
			// The one exception: a downward air kick (S, SE, SW) pops you off
			// it like a stomp (kick.stomp_pop), so a row can be hop-kicked.
			if !b.grounded && dir.y > 0.5 do b.vel.y = min(b.vel.y, -kt.stomp_pop)
		}
		if !b.grounded && kt.enemy_refresh do refresh_air_moves(s)
		finish_kick(s, .Enemy, s.enemies[enemy].pos, -dir, dir)
		if wall_kind == .None do return true
	}
	if enemy < 0 {
		if i := find_boss_piece(s, dir); i >= 0 {
			kick_boss_piece(s, i, dir)
			return true
		}
	}
	if enemy < 0 && kick_block(s, dir) do return true

	if wall_kind != .None {
		nx := wall.normal.x // points away from the wall
		#partial switch wall_kind {
		case .Same_Wall_Jump:
			if kt.wall_snap {
				// Right back against the wall, so climbing never drifts off it.
				p := Vec2{wall.point.x + nx * (ball_radius(s) + 0.005), b.pos.y}
				if !overlaps_any(s, p, ball_radius(s) - 0.02) do snap_to(s, p)
			}
			b.vel = {-nx * kt.samewall_in, -jump_speed(s, kt.samewall_up)}
			start_jump(s)
		case .Oppo_Wall_Jump:
			b.vel = {nx * kt.oppo_out, -jump_speed(s, kt.oppo_up)}
			start_jump(s)
		case .Wall_Bounce:
			b.vel.x = nx * kt.wall_bounce // vertical speed kept
		}
		refresh_air_moves(s)
		b.wall_coyote_t = 0
		finish_kick(s, wall_kind, wall.point, wall.normal, dir)
		return true
	}

	if up && !b.grounded {
		if c := near_surface(s, {0, 1}); c.found {
			b.vel.y = max(b.vel.y, kt.ceiling_speed)
			b.vel.x -= dir.x * kt.ground_lateral
			finish_kick(s, .Ceiling, c.point, c.normal, dir)
			return true
		}
	}

	if down && semi_drop(s, dir) do return true
	// Down on solid ground is a duck (Mark, 2026-12-18): S/SE/SW on the
	// ground ducks, as on a semisolid it drops. (With swipe_down_jumps it
	// jumps instead, as it always did.)
	if down && b.grounded && kt.drag_duck && !kt.swipe_down_jumps && duck(s) do return true

	floor := near_surface(s, {0, -1})
	// Ground jumps: up-swipes (toward the jump), and down-swipes (kicking
	// the ground) only with kick.swipe_down_jumps. With down-swipes off, an
	// up-swipe is buffered like one (a swipe just before landing jumps).
	down_jumps := down && kt.swipe_down_jumps
	up_jumps := up && kt.swipe_up_jumps && (first || !kt.swipe_down_jumps)
	// Charged (a finger held on Squishy's column first), N/NE/NW from the
	// ground: the super jump, higher than any jump.
	if up && b.grounded && s.tuning.abilities.super_jump && b.kick.hold >= f64(kt.dash_charge) && b.kick.charge {
		b.vel.y = -kt.super_jump
		b.vel.x += dir.x * kt.ground_lateral
		b.grounded, b.coyote_t = false, 0
		b.charge_finger, b.charge_t = 0, 0
		finish_kick(s, .Super_Jump, b.pos + {0, ball_radius(s)}, {0, -1}, dir)
		return true
	}
	if up_jumps && !b.grounded && floor.found && floor.block >= 0 && s.room.blocks[floor.block].kind == .Spring {
		// Coming down onto a spring: the up-swipe waits for the bounce (and
		// boosts it), it isn't a jump off the spring's top.
		return false
	}
	if (b.grounded || floor.found || b.coyote_t > 0) && (down_jumps || up_jumps) {
		base := jump_speed(s, kt.ground_speed)
		v := jump_for_length(s, base, b.kick.len)
		b.vel.y = min(b.vel.y, -v)
		// Away from a diagonal kick at the ground; toward a diagonal swipe up.
		b.vel.x += (down ? -dir.x : dir.x) * kt.ground_lateral
		start_jump(s)
		b.jump_base, b.jump_v = base, v
		k := down ? Kick_Kind.Ground : Kick_Kind.Jump_Fallback
		p := floor.found ? floor.point : b.pos + {0, ball_radius(s)}
		finish_kick(s, k, p, {0, -1}, dir)
		return true
	}

	if !first do return false
	ab := &s.tuning.abilities
	if up && !b.grounded && ab.double_jump && !b.used_double {
		b.used_double = true
		b.vel.y = min(b.vel.y, -kt.double_jump_speed)
		if dir.x != 0 {
			// NE/NW: a real diagonal, even turning round.
			sx := math.sign(dir.x)
			b.vel.x = sx * max(kt.double_jump_side, b.vel.x * sx)
		}
		start_jump(s)
		finish_kick(s, .Double_Jump, b.pos + {0, ball_radius(s)}, {0, -1}, dir)
		return true
	}
	if flat {
		// Ground dash only after a charge: a finger held on Squishy's column.
		charged := b.kick.hold >= f64(kt.dash_charge)
		if b.grounded && ab.ground_dash && charged {
			// The same explosive launch as a hang move: full burst speed for a
			// moment, then the dash's own speed.
			burst(s, {dir.x * kt.hang_dash, 0}, max(kt.dash_speed, abs(b.vel.x)))
			b.dash_t = kt.hang_burst_time
			finish_kick(s, .Ground_Dash, b.pos - dir * ball_radius(s), -dir, dir)
			return true
		}
		if !b.grounded && air_dash_ok(s) {
			b.used_dash = true
			b.vel = {dir.x * max(kt.dash_speed, abs(b.vel.x)), 0}
			b.dash_t = kt.dash_time
			finish_kick(s, .Air_Dash, b.pos - dir * ball_radius(s), -dir, dir)
			return true
		}
	}
	// SE/SW in the air: a downward air dash, unless a floor or wall is about
	// to come in reach (then it waits for that: a buffered jump or wall jump).
	if down && dir.x != 0 && !b.grounded && air_dash_ok(s) && !surface_soon(s) {
		b.used_dash = true
		if b.hang_t > 0 {
			// From a hang tap: the explosive launch, like every hang move.
			start_jump(s)
			burst(s, dash_aim(s, dir) * kt.hang_dash, kt.hang_dash_carry)
			b.dash_t = kt.hang_burst_time
		} else {
			b.vel = dir * max(kt.dash_speed, linalg.dot(b.vel, dir))
			b.dash_t = kt.dash_time
		}
		finish_kick(s, .Air_Dash, b.pos - dir * ball_radius(s), -dir, dir)
		return true
	}
	return false
}

// An air dash is unlocked, unspent, and (kick.air_dash_needs_hang) asked
// for during a hang tap.
air_dash_ok :: proc(s: ^State) -> bool {
	b := &s.ball
	if !s.tuning.abilities.air_dash || b.used_dash do return false
	return b.hang_t > 0 || !s.tuning.kick.air_dash_needs_hang
}

// Will a surface not in reach now come in reach within the jump buffer, on
// the current path?
surface_soon :: proc(s: ^State) -> bool {
	b := &s.ball
	reach := ball_radius(s) + s.tuning.kick.reach
	// Something already in reach didn't take the kick (a wall behind you):
	// dash away from it.
	if overlaps_any(s, b.pos, reach) do return false
	g := s.tuning.ball.gravity * s.tuning.ball.fall_gravity
	for k in 1 ..= 4 {
		t := s.tuning.assist.jump_buffer * f32(k) / 4
		p := b.pos + b.vel * t + {0, 0.5 * g * t * t}
		if overlaps_any(s, p, reach) do return true
	}
	return false
}

// A jump's launch speed: more at critical speed.
jump_speed :: proc(s: ^State, base: f32) -> f32 {
	if is_critical(s) do return base * s.tuning.ball.critical_jump
	return base
}

is_critical :: proc(s: ^State) -> bool {
	return s.tuning.ball.critical_speed > 0 && abs(s.ball.vel.x) >= s.tuning.ball.critical_speed
}

// A launch speed for a swipe len pt long: base for a short flick, up to
// base x full_jump_speed / ground_speed at full_jump_in inches.
jump_for_length :: proc(s: ^State, base, len: f32) -> f32 {
	kt := &s.tuning.kick
	full := max(kt.full_jump_in * kt.pt_per_inch, 1)
	k := clamp(len / full, 0, 1)
	return base * math.lerp(f32(1), kt.full_jump_speed / max(kt.ground_speed, 0.1), k)
}

// Fixed-height jumps (walls, double jump): the swipe doesn't grow them.
start_jump :: proc(s: ^State) {
	b := &s.ball
	b.jump = b.kick
	b.jump_t = 0
	b.jump_base, b.jump_v = 0, 0
	b.dash_t = 0
	b.burst_t = 0
	b.hang_t = 0
	b.coyote_t = 0 // a jump spends the grace
}

// While the launching swipe's finger keeps going (for jump_grow_time), the
// jump grows with its length: a flick is a hop, a full-length swipe a full
// jump, and you never wait for the lift.
grow_jump :: proc(s: ^State) {
	b := &s.ball
	kt := &s.tuning.kick
	if b.jump_base == 0 || b.jump.finger == 0 || b.jump_t > kt.jump_grow_time || b.vel.y >= 0 do return
	pos, _, ok := gestures.finger_pos(&s.recognizer, b.jump.finger)
	if !ok {
		b.jump.finger = 0
		return
	}
	along := linalg.dot(pos - b.jump.from, b.jump.dir)
	v := jump_for_length(s, b.jump_base, along)
	if v > b.jump_v {
		b.vel.y -= v - b.jump_v
		b.jump_v = v
	}
}

// Hang tap: in the air, a touch on Squishy's column stops you for
// kick.hang_time, once per airtime. Then a swipe picks the move.
start_hang :: proc(s: ^State) -> bool {
	b := &s.ball
	// From a ball or a disc (it stays a disc through the slow motion).
	if !s.tuning.abilities.hang || b.grounded || b.used_hang || b.form == .Duck do return false
	b.used_hang = true
	b.hang_t = s.tuning.kick.hang_time
	b.dash_t = 0
	b.jump_base = 0
	log_event(s, Kick_Kind.Hang, b.pos)
	look_impact(&s.look, {0, -1}, 6, s.tuning.look)
	buzz(s, .Hang)
	hatch_lock(s) // (a hatch over you: its first opening comes on cue)
	return true
}

// A swipe during a hang: N high jump, NE/NW oblique jump, E/W dash, S drop.
// Anything else (or a wall or enemy in the way) falls through to a kick.
hang_move :: proc(s: ^State, dir: Vec2) -> bool {
	b := &s.ball
	kt := &s.tuning.kick
	// (An enemy in reach: a kick instead. Not a yellow Flit: a kick only
	// clinks off one, so the Hang Tap move goes ahead, and pops it.)
	if i := find_enemy(s, dir); i >= 0 && !(s.enemies[i].flit && s.enemies[i].tier == .Yellow) do return false
	kind := Kick_Kind.None
	speed, carry: f32
	switch {
	case dir == {0, -1}:
		speed, carry, kind = kt.hang_high, kt.hang_high_carry, .Hang_High_Jump
	case dir.y < -0.5:
		speed, carry, kind = kt.hang_oblique, kt.hang_oblique_carry, .Hang_Oblique_Jump
	case dir.y == 0:
		speed, carry, kind = kt.hang_dash, kt.hang_dash_carry, .Hang_Dash
	case dir == {0, 1}:
		// Ground thump: all sideways speed gone, straight down hard.
		speed, carry, kind = kt.thump_speed, kt.thump_speed, .Thump
	case:
		return false
	}
	start_jump(s) // ends the hang
	burst(s, (kind == .Hang_Dash ? dash_aim(s, dir) : dir) * speed, carry)
	if kind == .Hang_Dash do b.dash_t = kt.hang_burst_time // it hits like a dash
	finish_kick(s, kind, b.pos - dir * ball_radius(s), -dir, dir)
	return true
}

// Every hang move launches explosively, like the thump from on high: for
// kick.hang_burst_time it flies at full speed (vel), no gravity, no
// control, then eases to carry along the same line. A wall, floor or
// ceiling in the way ends it.
burst :: proc(s: ^State, vel: Vec2, carry: f32, time: f32 = -1) {
	b := &s.ball
	b.vel, b.burst_vel, b.burst_carry = vel, vel, carry
	b.bumped = false
	b.burst_t = time > 0 ? time : s.tuning.kick.hang_burst_time
	b.burst_len = b.burst_t
	b.burst_from, b.burst_at = b.pos, s.frame_time
	hatch_hold(s)
}

refresh_air_moves :: proc(s: ^State) {
	s.ball.used_double = false
	s.ball.used_dash = false
	s.ball.used_hang = false
}

finish_kick :: proc(s: ^State, kind: Kick_Kind, point, normal, dir: Vec2) {
	b := &s.ball
	if b.form != .Ball do set_form(s, .Ball)
	b.kick_cd = s.tuning.kick.cooldown
	b.pending_t = 0
	b.hang_t = 0
	b.thump = kind == .Thump
	b.super_rise = kind == .Super_Jump
	// Jumps that attack what they rise into: the hang jumps, and the plain
	// double jump unless that takes a hang (kick.double_jump_attacks_need_hang).
	if s.tuning.kick.double_jump_attacks {
		#partial switch kind {
		case .Hang_High_Jump, .Hang_Oblique_Jump: b.double_attack = true
		case .Double_Jump: b.double_attack = !s.tuning.kick.double_jump_attacks_need_hang
		case: b.double_attack = false
		}
	} else {
		b.double_attack = false
	}
	#partial switch kind {
	case .Air_Dash, .Ground_Dash, .Hang_Dash:
		b.dash_dir = snap8(dir)
	}
	s.stats.kicks[kind] += 1
	log_event(s, kind, point, dir)
	#partial switch kind {
	case .Hang_High_Jump, .Hang_Oblique_Jump, .Hang_Dash, .Thump:
		look_kick(&s.look, dir, s.tuning.look.kick_hang, s.tuning.look)
	case .Air_Dash:
		look_kick(&s.look, dir, b.burst_t > 0 ? s.tuning.look.kick_hang : 1, s.tuning.look)
	case .Super_Jump:
		look_kick(&s.look, {0, 1}, s.tuning.look.kick_hang, s.tuning.look)
	case .Stroke, .Surface_Hop:
		// A jellyfish bell pulse: the goo pushes out the back.
		look_kick(&s.look, -dir, s.tuning.water.pulse, s.tuning.look)
	case .Ground, .Jump_Fallback:
		// A jump off the ground kicks the ground, whichever way the swipe
		// went: the foot pushes back against the jump (down for N, down
		// and left for NE...).
		push := linalg.normalize0(-b.vel)
		if push.y < 0.3 do push = {0, 1}
		look_kick(&s.look, push, 1, s.tuning.look)
	case:
		look_kick(&s.look, dir, 1, s.tuning.look)
		// Exaggerated (juice): the foot reaches past what it kicks, into it.
		if into := kick_reach_into(s, kind, point, dir); into > 0 {
			if to := linalg.normalize0(point - b.pos); to != {} do s.look.foot_dir = to
			s.look.foot_into = into
			// It's out at once (the hit's freeze holds it there, in the
			// enemy), then pulls back as usual.
			s.look.foot_t = s.tuning.look.kick_foot_time * 0.3
		}
	}
	kick_flair(s, kind, point) // (and a little star where it lands)
	#partial switch kind {
	case .Enemy:                                  buzz(s, .Enemy_Hit)
	case .Ground, .Jump_Fallback, .Surface_Hop:   buzz(s, .Jump)
	case .Super_Jump:                             buzz(s, .Hang_Move)
	case .Double_Jump:                            buzz(s, .Double_Jump)
	case .Same_Wall_Jump, .Oppo_Wall_Jump:        buzz(s, .Wall_Jump)
	case .Hang_High_Jump, .Hang_Oblique_Jump, .Thump: buzz(s, .Hang_Move)
	case .Air_Dash, .Ground_Dash, .Hang_Dash:     buzz(s, .Dash)
	case .Spring_Boost:                           buzz(s, .Spring)
	case .Drop:                                   buzz(s, .Back_To_Ball)
	case .Stroke:                                 buzz(s, .Stroke)
	case .Break, .Switch:                         // (the block's own)
	case:                                         buzz(s, .Kick)
	}
}

// S (or SE/SW) standing on a semisolid platform: drop through it (SE/SW
// drifting that way: swipes point where you go).
semi_drop :: proc(s: ^State, dir: Vec2) -> bool {
	b := &s.ball
	kt := &s.tuning.kick
	if kt.semi_drop <= 0 do return false
	if _, ok := on_semi(s); !ok do return false
	b.drop_t = kt.semi_drop
	b.vel.y = max(b.vel.y, kt.semi_drop_speed)
	if dir.x != 0 {
		sx := math.sign(dir.x)
		b.vel.x = sx * max(kt.semi_drop_side, b.vel.x * sx)
	}
	b.grounded, b.coyote_t = false, 0
	b.pos.y += 0.05
	finish_kick(s, .Drop, b.pos + {0, ball_radius(s)}, {0, -1}, dir)
	return true
}

// The enemy to kick for dir: in reach and within kick.cone of it, nearest.
find_enemy :: proc(s: ^State, dir: Vec2) -> int {
	b := &s.ball
	kt := &s.tuning.kick
	r := ball_radius(s)
	er := s.tuning.enemy.radius
	cos_cone := math.cos(kt.cone * math.RAD_PER_DEG)
	best, best_gap := -1, f32(math.F32_MAX)
	for &e, i in s.enemies {
		if !e.alive || e.fish do continue // (kicks don't reach a fish)
		v := e.pos - b.pos
		d := linalg.length(v)
		if d < 1e-5 do continue
		gap := d - r - er
		if gap > kt.enemy_reach do continue
		if linalg.dot(dir, v / d) < cos_cone do continue
		if gap < best_gap {
			best, best_gap = i, gap
		}
	}
	return best
}

// A Hang Tap dash's aim assist, for Saggy's pieces and Flits only (on
// Smoothies it opened the smoothie ladder's lock): the nearest one within
// kick.dash_aim degrees of the dash's line and kick.dash_aim_reach u bends
// the dash straight onto it. Otherwise the dash's own direction.
dash_aim :: proc(s: ^State, dir: Vec2) -> Vec2 {
	kt := &s.tuning.kick
	if kt.dash_aim <= 0 || kt.dash_aim_reach <= 0 do return dir
	b := &s.ball
	d := linalg.normalize0(dir)
	cos_aim := math.cos(kt.dash_aim * math.RAD_PER_DEG)
	best := d
	best_dist := f32(math.F32_MAX)
	consider :: proc(b: ^Ball, d: Vec2, at: Vec2, reach, cos_aim: f32, best: ^Vec2, best_dist: ^f32) {
		v := at - b.pos
		dist := linalg.length(v)
		if dist < 1e-4 || dist > reach || dist >= best_dist^ do return
		if linalg.dot(v / dist, d) < cos_aim do return
		best^, best_dist^ = v / dist, dist
	}
	if s.boss.started && !s.boss.cleared {
		for p in s.boss.pieces do if p.alive do consider(b, d, p.pos, kt.dash_aim_reach, cos_aim, &best, &best_dist)
	}
	// Flits too: they hang in the air with nothing under them (Mark's,
	// 2026-12-18), so a near miss is a fall. (Not a yellow one unless it's
	// an aim spot: the canyon's crosses the dash's line, and bending onto
	// it there would dive you into the canyon.)
	for e in s.enemies do if e.alive && e.flit && (e.tier != .Yellow || e.aim) do consider(b, d, e.pos, kt.dash_aim_reach, cos_aim, &best, &best_dist)
	return best
}
