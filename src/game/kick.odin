/*
Kick: the one swipe. The game looks for the nearest kickable thing in the
swipe's direction (within reach of the ball's surface) and kicks it; the
ball goes the other way.

	ground   a jump (a diagonal swipe also pushes you away sideways)
	wall     straight into it: bounce off, vertical speed kept
	         down along it: wall-jump upward
	         oblique-down into it: ricochet back along the mirror of the
	         swipe, toward the opposite wall or platform
	ceiling  propel downward
	enemy    the attack: knocks it along the swipe, you recoil (and pop up
	         if airborne)

A swipe with nothing in reach is remembered for kick.buffer seconds, so a
swipe down just before landing still jumps. With kick.swipe_up_jumps, a
swipe up with nothing above jumps anyway while grounded, because that is
what most players will try first.
*/
package game

import "core:math"
import "core:math/linalg"

import "../gestures"

Kick_Target :: struct {
	kind:   Kick_Kind, // Ground, Wall_*, Ceiling or Enemy (wall kind decided on kick)
	point:  Vec2,      // closest point of the target, u
	normal: Vec2,      // surface normal toward the ball
	enemy:  int,       // index, when kind == .Enemy
	score:  f32,
}

swipe :: proc(s: ^State, dir: Vec2) {
	b := &s.ball
	if b.kick_cd > 0 || !try_kick(s, dir, true) {
		log_event(s, gestures.Kind.Swipe, {}, dir)
		b.pending_kick = dir
		b.pending_t = s.tuning.kick.buffer
	}
}

// Kicks the best target for dir, if any. first is true for the swipe itself
// (fallbacks allowed), false for buffered retries.
try_kick :: proc(s: ^State, dir: Vec2, first: bool) -> bool {
	b := &s.ball
	kt := &s.tuning.kick
	target := find_kick_target(s, dir)
	kind := target.kind
	if kind == .None {
		if first && kt.swipe_up_jumps && b.grounded && dir.y < -0.5 {
			kind = .Jump_Fallback
		} else {
			return false
		}
	}
	if b.form != .Ball do set_form(s, .Ball)

	switch kind {
	case .Ground:
		b.vel.y = min(b.vel.y, -kt.ground_speed)
		b.vel.x -= dir.x * kt.ground_lateral
	case .Jump_Fallback:
		b.vel.y = min(b.vel.y, -kt.ground_speed)
		b.vel.x += dir.x * kt.ground_lateral
		target.normal = {0, -1}
		target.point = b.pos + {0, ball_radius(s)}
	case .Ceiling:
		b.vel.y = max(b.vel.y, kt.ceiling_speed)
		b.vel.x -= dir.x * kt.ground_lateral
	case .Wall_Bounce, .Wall_Jump, .Ricochet:
		kind = wall_kick_kind(s, dir, target.normal)
		nx := math.sign(target.normal.x)
		switch kind {
		case .Wall_Bounce:
			b.vel.x = nx * kt.wall_bounce // vertical speed kept
		case .Wall_Jump:
			b.vel = {nx * kt.walljump_out, -kt.walljump_up}
		case .Ricochet:
			// Mirror the swipe off the wall: down-into-wall becomes up-and-away.
			b.vel = -dir * kt.ricochet
		case .None, .Ground, .Ceiling, .Enemy, .Jump_Fallback:
		}
	case .Enemy:
		hit_enemy(s, target.enemy, dir)
		b.vel = -dir * kt.enemy_recoil + Vec2{b.vel.x * 0.5, 0}
		if !b.grounded do b.vel.y = min(b.vel.y, -kt.enemy_pop)
	case .None:
	}

	b.kick_cd = kt.cooldown
	s.stats.kicks[kind] += 1
	log_event(s, kind, target.point, dir)
	look_impact(&s.look, target.normal, 14, s.tuning.look)
	haptic(s, kind == .Enemy ? 1 : 0.7, kind == .Enemy ? 0.9 : 0.5)
	return true
}

// Which of the three wall kicks a swipe is, from its angle below horizontal
// (into the wall). normal points from the wall toward the ball.
wall_kick_kind :: proc(s: ^State, dir, normal: Vec2) -> Kick_Kind {
	kt := &s.tuning.kick
	into := linalg.dot(dir, -normal)
	below := math.atan2(dir.y, max(into, 0)) * math.DEG_PER_RAD // 0 = straight in, 90 = straight down
	if below >= kt.wall_down do return .Wall_Jump
	if below <= kt.wall_flat do return .Wall_Bounce
	return .Ricochet
}

find_kick_target :: proc(s: ^State, dir: Vec2) -> Kick_Target {
	b := &s.ball
	kt := &s.tuning.kick
	r := ball_radius(s)
	best := Kick_Target{score = math.F32_MAX}
	cos_cone := math.cos(kt.cone * math.RAD_PER_DEG)

	for rect in s.room.solids[:s.room.solid_n] {
		q := closest_point(rect, b.pos)
		v := q - b.pos
		d := linalg.length(v)
		if d < 1e-5 do continue
		gap := d - r
		if gap > kt.reach do continue
		to := v / d // toward the surface
		normal := -to
		kind: Kick_Kind
		cosang := linalg.dot(dir, to)
		if normal.y < -0.5 {
			kind = .Ground
		} else if normal.y > 0.5 {
			kind = .Ceiling
		} else {
			kind = .Wall_Bounce // which wall kick is decided by the angle
			// Walls take swipes from wall_up above horizontal round to
			// straight down along them, as long as they head at the wall.
			into := linalg.dot(dir, to)
			below := math.atan2(dir.y, max(into, 0)) * math.DEG_PER_RAD
			if into < -0.05 || below < -kt.wall_up || below > 92 do continue
			cosang = max(cosang, math.cos(min(abs(below), 90) * math.RAD_PER_DEG * 0.5))
		}
		if kind != .Wall_Bounce && cosang < cos_cone do continue
		ang := math.acos(clamp(cosang, -1, 1))
		score := max(gap, 0) + kt.angle_weight * ang
		if score < best.score {
			best = {kind = kind, point = q, normal = normal, score = score}
		}
	}

	er := s.tuning.enemy.radius
	for &e, i in s.enemies {
		if !e.alive do continue
		v := e.pos - b.pos
		d := linalg.length(v)
		if d < 1e-5 do continue
		gap := d - r - er
		if gap > kt.enemy_reach do continue
		to := v / d
		cosang := linalg.dot(dir, to)
		if cosang < cos_cone do continue
		score := max(gap, 0) + kt.angle_weight * math.acos(clamp(cosang, -1, 1)) - kt.enemy_bias
		if score < best.score {
			best = {kind = .Enemy, point = e.pos - to * er, normal = -to, enemy = i, score = score}
		}
	}
	return best
}
