package game

import "core:math"
import "core:math/linalg"

import sdl "vendor:sdl3"

/*
Weights on seesaws, and the seesaw throw (Mark's design, 2026-12-11).

Everything has a mass: Squishy and the enemies 1, the iron kettlebell
("100") 4. When a seesaw's plank swings faster than
movers.seesaw_fling_omega (a slam), it throws whatever sits on its rising
end. How fast depends on how hard the slam was and how heavy the thing is:

	speed = seesaw_fling × (|swing| / seesaw_thump's swing) / mass^seesaw_mass_power

capped at seesaw_fling_max. Off a level plank it goes straight up; off a
tipped one up and out (away from the pivot), the more its end was tipped
down (seesaw_fling_out).

Who slams: Squishy's thump (seesaw_thump), and a weight landing on an end
(its mass × landing speed × seesaw_slam). So: thump one end and the
kettlebell on the other pops up a little, then drops back and throws you
(on the low end now) up and out.

The kettlebell doesn't tip the seesaw at rest (it sits pinned where it
landed, the plank rights itself under it). Knocked off the seesaw, it goes
home after weight_home_time s on the ground.
*/

MAX_WEIGHTS :: 2
WEIGHT_RADIUS :: 0.7

Weight :: struct {
	pos, vel: Vec2,
	home:     Vec2,
	mass:     f32,
	saw:      int, // the seesaw it sits on (+1; 0 none)
	u:        f32, // where along the plank (from the pivot)
	idle_t:   f32, // s on the ground off a seesaw (then home)
}

add_weight :: proc(r: ^Room, pos: Vec2, mass: f32) {
	if r.weight_n >= MAX_WEIGHTS do return
	r.weights[r.weight_n] = {pos = pos, home = pos, mass = mass}
	r.weight_n += 1
}

reset_weights :: proc(s: ^State) {
	for &g in s.room.weights[:s.room.weight_n] do g.pos, g.vel, g.saw, g.idle_t = g.home, {}, 0, 0
}

// How fast a seesaw swinging at omega throws something of this mass, and
// which way: up, and out by how far its end (side) was tipped down.
seesaw_throw :: proc(s: ^State, w: Seesaw, side, mass: f32) -> Vec2 {
	mt := &s.tuning.movers
	speed := mt.seesaw_fling * abs(w.omega) / max(mt.seesaw_thump, 0.01) / math.pow(max(mass, 0.1), mt.seesaw_mass_power)
	speed = min(speed, mt.seesaw_fling_max)
	down := max(w.angle * side, 0)
	return {side * speed * math.sin(down) * mt.seesaw_fling_out, -speed}
}

// Is the end at d (from the pivot) rising fast enough to throw?
seesaw_slamming :: proc(s: ^State, w: Seesaw, d: Vec2) -> bool {
	sv := Vec2{-d.y, d.x} * w.omega
	return abs(w.omega) > s.tuning.movers.seesaw_fling_omega && sv.y < 0
}

// Squishy on the rising end of a slam: thrown (before he moves).
seesaw_throw_ball :: proc(s: ^State) {
	b := &s.ball
	if b.ride_saw == 0 || b.form != .Ball do return
	w := s.room.seesaws[b.ride_saw - 1]
	d := b.pos - w.pivot
	if !seesaw_slamming(s, w, d) do return
	b.vel = seesaw_throw(s, w, d.x < 0 ? -1 : 1, 1)
	b.grounded, b.coyote_t, b.thump = false, 0, false
	b.ride_saw = 0
	refresh_air_moves(s)
	look_impact(&s.look, {0, -1}, 30, s.tuning.look)
	buzz(s, .Spring)
}

weights_tick :: proc(s: ^State, dt: f32) {
	if dt <= 0 do return
	mt := &s.tuning.movers
	for &g in s.room.weights[:s.room.weight_n] {
		if g.saw > 0 {
			// Sitting on the plank, pinned where it landed: no tipping.
			w := s.room.seesaws[g.saw - 1]
			tv := Vec2{math.cos(w.angle), math.sin(w.angle)}
			up := Vec2{tv.y, -tv.x}
			g.pos = w.pivot + tv * g.u + up * (WEIGHT_RADIUS + 0.001)
			g.vel = {}
			if seesaw_slamming(s, w, g.pos - w.pivot) {
				g.vel = seesaw_throw(s, w, g.u < 0 ? -1 : 1, g.mass)
				g.saw = 0
				g.pos += g.vel * dt
			}
			weight_push_ball(s, &g)
			continue
		}
		g.vel.y += s.tuning.ball.gravity * dt
		g.pos += g.vel * dt
		contacts: [MAX_CONTACTS]Contact
		n := collide_circle(s, &g.pos, &g.vel, WEIGHT_RADIUS, contacts[:], 0, 99)
		grounded := false
		for c in contacts[:n] {
			if c.normal.y >= -0.6 do continue
			grounded = true
			if c.saw >= 0 {
				// Landing on an end slams it: mass × landing speed.
				w := &s.room.seesaws[c.saw]
				tv := Vec2{math.cos(w.angle), math.sin(w.angle)}
				g.u = linalg.dot(g.pos - w.pivot, tv)
				w.omega += g.u / max(w.half, 0.01) * g.mass * c.impact * mt.seesaw_slam
				g.saw = c.saw + 1
				g.vel = {}
				if c.impact > 3 do buzz(s, .Thump_Land, min(c.impact / 15, 1))
			}
		}
		if grounded && g.saw == 0 {
			g.vel.x *= 1 - min(8 * dt, 1) // iron doesn't roll far
			g.idle_t += dt
		} else {
			g.idle_t = 0
		}
		lost := g.pos.y > s.room.lo.y + s.room.size.y + 5
		if g.idle_t > mt.weight_home_time || lost do g.pos, g.vel, g.idle_t = g.home, {}, 0
		weight_push_ball(s, &g)
	}
}

// The kettlebell is solid to Squishy: he's pushed out of it (iron wins).
weight_push_ball :: proc(s: ^State, g: ^Weight) {
	b := &s.ball
	d := b.pos - g.pos
	dist := linalg.length(d)
	gap := ball_radius(s) + WEIGHT_RADIUS - dist
	if gap <= 0 || dist < 1e-5 do return
	n := d / dist
	b.pos += n * gap
	if vn := linalg.dot(b.vel, n); vn < 0 do b.vel -= vn * n
	if n.y < -0.6 do b.grounded = true // standing on it
}

draw_weights :: proc(r: ^sdl.Renderer, s: ^State) {
	k := px_per_u(s)
	IRON :: [4]f32{0.45, 0.47, 0.52, 1}
	DARK :: [4]f32{0.3, 0.31, 0.35, 1}
	for g in s.room.weights[:s.room.weight_n] {
		p := world_to_px(s, g.pos)
		rad := WEIGHT_RADIUS * k
		// A kettlebell: the handle's loop on top, the iron ball, a flat foot.
		handle := p + {0, -rad * 1.0}
		thick := max(rad * 0.16, 2)
		N :: 20
		for i in 0 ..< N {
			// An arch from the ball's left shoulder over to its right one.
			t0, t1 := f32(i) / N, f32(i + 1) / N
			a0, a1 := math.PI * (1 + t0), math.PI * (1 + t1)
			q0 := handle + Vec2{math.cos(a0), math.sin(a0)} * rad * 0.55
			q1 := handle + Vec2{math.cos(a1), math.sin(a1)} * rad * 0.55
			thick_line(r, q0, q1, thick, DARK)
		}
		thick_line(r, handle + {-rad * 0.55, 0}, handle + {-rad * 0.45, rad * 0.4}, thick, DARK)
		thick_line(r, handle + {rad * 0.55, 0}, handle + {rad * 0.45, rad * 0.4}, thick, DARK)
		fill_rect(r, p + {-rad * 0.6, rad * 0.7}, {rad * 1.2, rad * 0.3}, DARK)
		disc_fill(r, p, rad, IRON)
		disc_fill(r, p + {-rad * 0.42, -rad * 0.55}, rad * 0.18, {0.65, 0.68, 0.73, 0.8}) // a dull shine
		// Stamped with its weight, sized to the bell.
		sc := max(rad * 1.3 / (3 * f32(sdl.DEBUG_TEXT_FONT_CHARACTER_SIZE)), 0.5)
		sdl.SetRenderScale(r, sc, sc)
		set_color(r, {0.16, 0.17, 0.2, 1})
		cw := f32(sdl.DEBUG_TEXT_FONT_CHARACTER_SIZE) * sc
		sdl.RenderDebugText(r, (p.x - cw * 1.5) / sc, (p.y - cw * 0.3) / sc, "100")
		sdl.SetRenderScale(r, 1, 1)
	}
}
