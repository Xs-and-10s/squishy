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
	ground    standing on (or just above) the floor, S/SE/SW: jump; a diagonal
	          pushes you sideways, away from the kick. N/NE/NW also jumps
	          (kick.swipe_up_jumps), toward the swipe.
	air       N/NE/NW: double jump (once per airtime);
	          E/W: air dash (once per airtime) or, on the ground, ground dash.

Jumps are Super Mario World style: while the swipe's finger is still down
the jump rises on low gravity (up to kick.hold_max seconds), so a quick flick
is a hop and a long swipe-and-hold is a full jump; falling is heavier than
rising. Rolling at critical speed (ball.critical_speed) jumps higher.

A swipe with nothing to do waits kick.buffer seconds for a target, so a swipe
down just before landing still jumps.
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

swipe :: proc(s: ^State, raw: Vec2, finger: u64 = 0) {
	b := &s.ball
	dir := snap8(raw)
	b.kick_finger = finger
	if b.kick_cd > 0 || !try_kick(s, dir, true) {
		log_event(s, gestures.Kind.Swipe, {}, dir)
		b.pending_kick = dir
		b.pending_t = s.tuning.kick.buffer
	}
}

Surface :: struct {
	found:  bool,
	point:  Vec2,
	normal: Vec2, // toward the ball
	gap:    f32,
}

// The nearest surface of the room within kick.reach whose normal faces the
// given way: {0,-1} floor, {0,1} ceiling, {1,0} wall on the left, {-1,0} on
// the right.
near_surface :: proc(s: ^State, facing: Vec2) -> Surface {
	b := &s.ball
	r := ball_radius(s)
	best := Surface{gap = math.F32_MAX}
	for rect in s.room.solids[:s.room.solid_n] {
		q := closest_point(rect, b.pos)
		v := b.pos - q
		d := linalg.length(v)
		if d < 1e-5 do continue
		n := v / d
		if linalg.dot(n, facing) < 0.7 do continue
		gap := d - r
		if gap <= s.tuning.kick.reach && gap < best.gap {
			best = {true, q, n, gap}
		}
	}
	return best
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

	enemy := find_enemy(s, dir)
	side, wall := wall_near(s)
	into_wall := side != 0 && dir.x * f32(side) > 0.5

	// On the ground next to a wall, S is a plain jump.
	wall_kind := Kick_Kind.None
	if side != 0 {
		if dir == {0, 1} && !b.grounded do wall_kind = .Same_Wall_Jump
		else if down && into_wall do wall_kind = .Oppo_Wall_Jump
		else if flat && into_wall do wall_kind = .Wall_Bounce
	}

	if enemy >= 0 {
		hit_enemy(s, enemy, dir)
		if wall_kind == .None {
			b.vel = -dir * kt.enemy_recoil + Vec2{b.vel.x * 0.5, 0}
			if !b.grounded do b.vel.y = min(b.vel.y, -kt.enemy_pop)
		}
		finish_kick(s, .Enemy, s.enemies[enemy].pos, -dir, dir)
		if wall_kind == .None do return true
	}

	if wall_kind != .None {
		nx := wall.normal.x // points away from the wall
		#partial switch wall_kind {
		case .Same_Wall_Jump:
			b.vel = {-nx * kt.samewall_in, -jump_speed(s, kt.samewall_up)}
			start_jump(s)
		case .Oppo_Wall_Jump:
			b.vel = {nx * kt.oppo_out, -jump_speed(s, kt.oppo_up)}
			start_jump(s)
		case .Wall_Bounce:
			b.vel.x = nx * kt.wall_bounce // vertical speed kept
		}
		refresh_air_moves(s)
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

	floor := near_surface(s, {0, -1})
	if (b.grounded || floor.found) && (down || (up && kt.swipe_up_jumps && first)) {
		b.vel.y = min(b.vel.y, -jump_speed(s, kt.ground_speed))
		// Away from a diagonal kick at the ground; toward a diagonal swipe up.
		b.vel.x += (down ? -dir.x : dir.x) * kt.ground_lateral
		start_jump(s)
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
		b.vel.x += dir.x * kt.ground_lateral
		start_jump(s)
		finish_kick(s, .Double_Jump, b.pos + {0, ball_radius(s)}, {0, -1}, dir)
		return true
	}
	if flat {
		if b.grounded && ab.ground_dash {
			b.vel.x = dir.x * max(kt.dash_speed, abs(b.vel.x))
			b.dash_t = kt.dash_time
			finish_kick(s, .Ground_Dash, b.pos - dir * ball_radius(s), -dir, dir)
			return true
		}
		if !b.grounded && ab.air_dash && !b.used_dash {
			b.used_dash = true
			b.vel = {dir.x * max(kt.dash_speed, abs(b.vel.x)), 0}
			b.dash_t = kt.dash_time
			finish_kick(s, .Air_Dash, b.pos - dir * ball_radius(s), -dir, dir)
			return true
		}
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

// The swipe's finger, while it stays down, holds the jump up.
start_jump :: proc(s: ^State) {
	s.ball.jump_finger = s.ball.kick_finger
	s.ball.jump_t = 0
	s.ball.dash_t = 0
}

refresh_air_moves :: proc(s: ^State) {
	s.ball.used_double = false
	s.ball.used_dash = false
}

finish_kick :: proc(s: ^State, kind: Kick_Kind, point, normal, dir: Vec2) {
	b := &s.ball
	if b.form != .Ball do set_form(s, .Ball)
	b.kick_cd = s.tuning.kick.cooldown
	b.pending_t = 0
	s.stats.kicks[kind] += 1
	log_event(s, kind, point, dir)
	look_impact(&s.look, normal, 14, s.tuning.look)
	haptic(s, kind == .Enemy ? 1 : 0.7, kind == .Enemy ? 0.9 : 0.5)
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
		if !e.alive do continue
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
