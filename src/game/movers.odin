package game

import "core:math"
import "core:math/linalg"

import sdl "vendor:sdl3"

/*
Platforms that move (the second batch of platform types). All of them but
the belt are top only, like semisolids: you jump (or swim) up through them,
S drops through, and nothing ever squashes you (a platform that would push
you into a ceiling just lets you through).

- Mover, Shuttle: there and back between two points, easing at the ends
  (period s for the round trip).
- Mover, Loop: round a circle (a Ferris wheel: the planks stay level).
- Mover, Ride: waits at its first point until you stand on it, then (after
  movers.ride_delay) carries you to its second, at movers.ride_speed. Off it
  for movers.ride_return s, it heads home. (Switch-toggled ones come with
  the switches, in the next batch.)
- Belt: a conveyor. Solid; its top carries you along at its speed (roll
  against it and you go slower; with it, faster).
- Raft: floats on water. It bobs, sinks a little under you
  (movers.raft_sink) and drifts with the current (movers.raft_drift of it),
  stopping at the water's edge. A thump landing on it dips it under (a
  spring, so it bobs back past level).
- Seesaw: a plank on a pivot. Your weight (and an enemy's) tips it toward
  you (it rights itself when you're off). Tipped, it's slippery: you slide
  downhill unless you roll uphill, and so does a walker past its footing.
  A thump on one end slams it down and throws an enemy on the other end:
  straight up off a level plank, up and out off a tipped one.

Standing on any of them carries you (each tick you move with what's under
you). Leaving one, you keep its velocity: all of its sideways speed
(movers.carry_x) and its upward speed (movers.carry_up), so a jump off a
rising platform goes higher.
*/

Move_Mode :: enum u8 {
	None,
	Shuttle,
	Loop,
	Ride,
}

Mover :: struct {
	mode:   Move_Mode,
	a, b:   Vec2, // Shuttle/Ride: the rect's top-left at each end. Loop: a = the circle's center (where the plank's top middle goes round)
	radius: f32,  // Loop
	period: f32,  // Shuttle: s for there and back; Loop: s a turn
	phase:  f32,  // Shuttle/Loop: 0 to 1, where in the cycle it starts
	at:     f32,  // Ride: 0 (home) to 1 (there)
	wait:   f32,  // Ride: s you've been on it (to set off), or off it (to head home)
	was:    bool, // Ride: you were on it last tick
	chan:   Channel, // runs only while this channel is on (logic.odin; None: always)
	clock:  f32,  // Shuttle/Loop: its own running time (stops while its channel is off)
}

Seesaw :: struct {
	pivot: Vec2, // the plank's top middle (the fulcrum's under it)
	half:  f32,  // half its length
	angle: f32,  // radians, + = right end down
	omega: f32,  // rad/s
	turn:  f32,  // this tick's turn (carries what's on it)
}

MAX_SEESAWS :: 4
SEESAW_THICK :: 0.35

add_mover :: proc(r: ^Room, rect: Rect, m: Mover) {
	add_block(r, .Mover, rect)
	if r.block_n == 0 do return
	k := &r.blocks[r.block_n - 1]
	k.mover = m
	k.home = rect
	mover_place(k, 0)
}

add_belt :: proc(r: ^Room, rect: Rect, speed: f32) {
	add_block(r, .Belt, rect)
	if r.block_n > 0 do r.blocks[r.block_n - 1].belt = speed
}

add_raft :: proc(r: ^Room, rect: Rect) {
	add_block(r, .Raft, rect)
	if r.block_n > 0 do r.blocks[r.block_n - 1].home = rect
}

add_seesaw :: proc(r: ^Room, pivot: Vec2, half: f32) {
	if r.seesaw_n >= MAX_SEESAWS do return
	r.seesaws[r.seesaw_n] = {pivot = pivot, half = half}
	r.seesaw_n += 1
}

// Sets a mover's rect for time t (Shuttle/Loop) or its progress (Ride).
mover_place :: proc(k: ^Block, t: f32) {
	m := &k.mover
	switch m.mode {
	case .None:
	case .Shuttle:
		f := 0.5 - 0.5 * math.cos(math.TAU * (t / m.period + m.phase))
		p := m.a + (m.b - m.a) * f
		k.rect.x, k.rect.y = p.x, p.y
	case .Loop:
		a := math.TAU * (t / m.period + m.phase)
		p := m.a + Vec2{math.cos(a), math.sin(a)} * m.radius
		k.rect.x, k.rect.y = p.x - k.rect.w * 0.5, p.y
	case .Ride:
		f := m.at * m.at * (3 - 2 * m.at) // eases off and in
		p := m.a + (m.b - m.a) * f
		k.rect.x, k.rect.y = p.x, p.y
	}
}

// Back where they started (on respawn): rides home, rafts back.
reset_movers :: proc(s: ^State) {
	for &k in s.room.blocks[:s.room.block_n] {
		#partial switch k.kind {
		case .Mover:
			if k.mover.mode == .Ride {
				k.mover.at, k.mover.wait = 0, 0
				mover_place(&k, 0)
			}
		case .Raft:
			k.rect, k.raft_vx, k.sink, k.dip, k.dip_v = k.home, 0, 0, 0, 0
		}
		k.delta, k.vel = {}, {}
	}
	for &w in s.room.seesaws[:s.room.seesaw_n] do w.angle, w.omega, w.turn = 0, 0, 0
	refresh_live(&s.room)
}

// Moves the movers, rafts and seesaws one (world) tick. Each block's delta
// and vel say how it moved (what's on it moves the same).
movers_tick :: proc(s: ^State, dt: f32) {
	if dt <= 0 do return
	mt := &s.tuning.movers
	t := f32(s.world_time)
	moved := false
	for &k, i in s.room.blocks[:s.room.block_n] {
		ridden := s.ball.ride == i + 1
		before := Vec2{k.rect.x, k.rect.y}
		#partial switch k.kind {
		case .Belt:
			k.delta, k.vel = {k.belt * dt, 0}, {k.belt, 0}
			continue
		case .Mover:
			m := &k.mover
			if m.mode == .Ride {
				if ridden != m.was do m.wait = 0 // just got on (or off)
				m.was = ridden
				if ridden {
					m.wait = m.at < 1 ? m.wait + dt : 0
					if m.wait >= mt.ride_delay {
						length := max(linalg.length(m.b - m.a), 0.01)
						m.at = min(m.at + mt.ride_speed * dt / length, 1)
					}
				} else {
					m.wait = m.at > 0 ? m.wait + dt : 0
					if m.wait >= mt.ride_return {
						length := max(linalg.length(m.b - m.a), 0.01)
						m.at = max(m.at - mt.ride_speed * dt / length, 0)
					}
				}
				if ridden && m.at >= 1 do m.wait = 0 // there: waits while you're on it
				mover_place(&k, 0)
			} else {
				if channel_on(s, m.chan) do m.clock += dt
				mover_place(&k, m.clock)
			}
		case .Raft:
			// Floats with raft_float of it under the surface, bobbing; sinks
			// under you; drifts with the current to the water's edge.
			w, ok := water_at(s, {k.home.x + k.home.w * 0.5, k.home.y + k.home.h})
			if !ok do continue
			goal := ridden ? mt.raft_sink : 0
			step := mt.raft_sink_rate * dt
			k.sink = clamp(goal, k.sink - step, k.sink + step)
			flow := water_flow(s, {k.rect.x + k.rect.w * 0.5, w.y + 0.3})
			k.raft_vx += (flow.x * mt.raft_drift - k.raft_vx) * min(dt * 2, 1)
			x := k.rect.x + k.raft_vx * dt
			if x < w.x || x + k.rect.w > w.x + w.w {
				x = clamp(x, w.x, w.x + w.w - k.rect.w)
				k.raft_vx = 0
			}
			bob := mt.raft_bob * math.sin(math.TAU * t / max(mt.raft_bob_period, 0.1) + k.home.x)
			// A landing's dip: a spring, so it bobs back up past level.
			k.dip_v += (-mt.raft_spring * k.dip - mt.raft_damp * k.dip_v) * dt
			k.dip = clamp(k.dip + k.dip_v * dt, -mt.raft_dip_max * 0.5, mt.raft_dip_max)
			k.rect.x = x
			k.rect.y = w.y - k.rect.h * (1 - mt.raft_float) + bob + k.sink + k.dip
		case:
			continue
		}
		k.delta = Vec2{k.rect.x, k.rect.y} - before
		k.vel = k.delta / dt
		if k.delta != {} do moved = true
	}
	if moved do refresh_live(&s.room)

	for &w, i in s.room.seesaws[:s.room.seesaw_n] {
		torque := -mt.seesaw_spring * w.angle - mt.seesaw_damp * w.omega
		if s.ball.ride_saw == i + 1 {
			tv := Vec2{math.cos(w.angle), math.sin(w.angle)}
			arm := linalg.dot(s.ball.pos - w.pivot, tv) / max(w.half, 0.01)
			torque += arm * mt.seesaw_weight
		}
		for e in s.enemies do if e.alive && e.saw == i + 1 {
			tv := Vec2{math.cos(w.angle), math.sin(w.angle)}
			arm := linalg.dot(e.pos - w.pivot, tv) / max(w.half, 0.01)
			torque += arm * mt.seesaw_weight * mt.seesaw_enemy
		}
		w.omega += torque * dt
		a := w.angle + w.omega * dt
		lim := mt.seesaw_max * math.RAD_PER_DEG
		if abs(a) > lim {
			a = math.sign(a) * lim
			w.omega = 0
		}
		w.turn = a - w.angle
		w.angle = a
	}
}

// An enemy standing on a seesaw: it turns with the plank. A walker (plain)
// loses its footing past seesaw_slip and slides downhill (returns true);
// a Spiky hovers, so it never slides. An end slammed up under either
// throws it (the catapult): straight up off a level plank, up and out
// (away from the pivot) the more its end was tipped down.
seesaw_enemy :: proc(s: ^State, e: ^Enemy, dt: f32) -> (slipping: bool) {
	mt := &s.tuning.movers
	w := s.room.seesaws[e.saw - 1]
	d := e.pos - w.pivot
	c, sn := math.cos(w.turn), math.sin(w.turn)
	e.pos = w.pivot + Vec2{d.x * c - d.y * sn, d.x * sn + d.y * c}
	if !e.spiked && (e.stun > 0 || abs(w.angle) > mt.seesaw_slip * math.RAD_PER_DEG) {
		slipping = true
		e.vel.x += math.sin(w.angle) * s.tuning.ball.gravity * mt.seesaw_slide * dt
	}
	// The plank's speed under it, up through it: thrown.
	// (By how fast the plank swings, not where on it the enemy is.)
	sv := Vec2{-d.y, d.x} * w.omega
	if abs(w.omega) > mt.seesaw_fling_omega && sv.y < 0 && sv.y < e.vel.y {
		side := d.x < 0 ? f32(-1) : 1               // its end
		down := max(w.angle * side, 0)              // how far that end was tipped down
		e.vel = {side * mt.seesaw_fling * math.sin(down) * mt.seesaw_fling_out, -mt.seesaw_fling}
		e.stun = max(e.stun, mt.seesaw_fling / s.tuning.ball.gravity * 2) // limp until it lands
		e.saw = 0
		slipping = false
	}
	return
}

// The seesaw's top surface nearest p: the point, its up normal, and p's
// height above it (< 0: under it).
seesaw_surface :: proc(w: Seesaw, p: Vec2) -> (q: Vec2, up: Vec2, height: f32) {
	tv := Vec2{math.cos(w.angle), math.sin(w.angle)}
	up = {tv.y, -tv.x}
	u := clamp(linalg.dot(p - w.pivot, tv), -w.half, w.half)
	q = w.pivot + tv * u
	height = linalg.dot(p - w.pivot, up)
	return
}

// Before the ball moves: it goes along with what it's standing on.
carry :: proc(s: ^State) {
	b := &s.ball
	if b.ride > 0 {
		k := &s.room.blocks[b.ride - 1]
		b.pos += k.delta
	}
	if b.ride_saw > 0 {
		w := s.room.seesaws[b.ride_saw - 1]
		d := b.pos - w.pivot
		c, sn := math.cos(w.turn), math.sin(w.turn)
		b.pos = w.pivot + Vec2{d.x * c - d.y * sn, d.x * sn + d.y * c}
	}
}

// The velocity of the surface under the ball (what it keeps on leaving).
ride_vel :: proc(s: ^State) -> Vec2 {
	b := &s.ball
	if b.ride > 0 do return s.room.blocks[b.ride - 1].vel
	if b.ride_saw > 0 {
		w := s.room.seesaws[b.ride_saw - 1]
		d := b.pos - w.pivot
		return Vec2{-d.y, d.x} * w.omega
	}
	return {}
}

// After the ball's collision: what it's standing on now. Leaving a moving
// surface keeps its velocity; a thump landing on a seesaw slams it.
update_ride :: proc(s: ^State, contacts: []Contact) {
	b := &s.ball
	mt := &s.tuning.movers
	old_vel := ride_vel(s)
	was := b.ride != 0 || b.ride_saw != 0
	old_ride := b.ride
	b.ride, b.ride_saw, b.on_top = 0, 0, false
	for c in contacts {
		if c.normal.y >= -0.6 do continue
		if top_only(s, c.block) do b.on_top = true
		if c.saw >= 0 {
			b.ride_saw = c.saw + 1
			if b.thump {
				w := &s.room.seesaws[c.saw]
				tv := Vec2{math.cos(w.angle), math.sin(w.angle)}
				arm := linalg.dot(b.pos - w.pivot, tv) / max(w.half, 0.01)
				w.omega += arm * mt.seesaw_thump
			}
		} else if c.block >= 0 {
			#partial switch s.room.blocks[c.block].kind {
			case .Mover, .Belt:
				b.ride = c.block + 1
			case .Raft:
				k := &s.room.blocks[c.block]
				if old_ride != c.block + 1 && c.impact > 0 {
					// Landing on it pushes it under: a thump hard (it splashes).
					push := b.thump ? mt.raft_thump : c.impact * mt.raft_land
					k.dip_v += push
					if b.thump do buzz(s, .Water_In, 1)
				}
				b.ride = c.block + 1
			}
		}
	}
	if was && b.ride == 0 && b.ride_saw == 0 && !b.grounded {
		b.vel.x += old_vel.x * mt.carry_x
		if old_vel.y < 0 do b.vel.y += old_vel.y * mt.carry_up
	}
}

// Seesaws in the ball's collision: top only (from above, not rising away,
// not dropping through). Adds contacts like collide_circle's.
collide_seesaws :: proc(s: ^State, pos, vel: ^Vec2, r: f32, out: []Contact, n: int, drop: bool) -> int {
	n := n
	SKIN :: 0.02
	for w, i in s.room.seesaws[:s.room.seesaw_n] {
		if drop do continue
		q, up, height := seesaw_surface(w, pos^)
		if height < -0.05 do continue // under it
		if linalg.dot(vel^, up) > 0.1 do continue // on the way up through it
		d := pos^ - q
		dist := linalg.length(d)
		if dist >= r + SKIN || dist < 1e-5 do continue
		normal := d / dist
		if pen := r - dist; pen > 0 do pos^ += normal * pen
		vn := linalg.dot(vel^, normal)
		impact := f32(0)
		if vn < 0 {
			impact = -vn
			vel^ -= vn * normal
		}
		dup := false
		for &c in out[:n] do if c.saw == i {
			c.impact = max(c.impact, impact)
			dup = true
		}
		if !dup && n < len(out) {
			out[n] = {normal = normal, impact = impact, block = -1, saw = i}
			n += 1
		}
	}
	return n
}

// A seesaw's top as a floor for a jump (near_surface): within reach, below.
seesaw_floor :: proc(s: ^State, best: ^Surface) {
	b := &s.ball
	r := ball_radius(s)
	for w in s.room.seesaws[:s.room.seesaw_n] {
		q, _, height := seesaw_surface(w, b.pos)
		if height < 0 || b.drop_t > 0 do continue
		v := b.pos - q
		d := linalg.length(v)
		if d < 1e-5 || linalg.dot(v / d, {0, -1}) < 0.7 do continue
		gap := d - r
		if gap <= s.tuning.kick.reach && gap < best.gap do best^ = {true, q, v / d, gap, {}, -1}
	}
}

// Standing on a top-only block or a seesaw (S drops through).
on_top_only :: proc(s: ^State) -> bool {
	b := &s.ball
	return b.grounded && (b.ride_saw > 0 || b.on_top)
}

MOVER_COL :: [4]f32{0.85, 0.7, 0.3, 1}
BELT_COL :: [4]f32{0.16, 0.17, 0.2, 1}
WOOD :: [4]f32{0.55, 0.38, 0.22, 1}

draw_movers :: proc(r: ^sdl.Renderer, s: ^State) {
	k := px_per_u(s)
	line := max(k * 0.04, 1.5)
	t := f32(s.world_time)
	// Tracks first (under everything): where each mover goes.
	for b in s.room.blocks[:s.room.block_n] {
		if b.kind != .Mover do continue
		m := b.mover
		half := Vec2{b.rect.w * 0.5, b.rect.h * 0.5}
		TRACK :: [4]f32{0.85, 0.7, 0.3, 0.25}
		switch m.mode {
		case .None:
		case .Shuttle, .Ride:
			a, z := world_to_px(s, m.a + half), world_to_px(s, m.b + half)
			n := int(linalg.length(z - a) / (k * 0.4))
			for j in 0 ..= n do disc_fill(r, a + (z - a) * f32(j) / f32(max(n, 1)), k * 0.05, TRACK)
			disc_fill(r, a, k * 0.12, TRACK)
			disc_fill(r, z, k * 0.12, TRACK)
		case .Loop:
			c := world_to_px(s, m.a + {0, half.y})
			ring(r, c, m.radius * k, TRACK)
			disc_fill(r, c, k * 0.15, TRACK)
		}
	}
	for b, i in s.room.blocks[:s.room.block_n] {
		p := world_to_px(s, {b.rect.x, b.rect.y})
		size := Vec2{b.rect.w, b.rect.h} * k
		ridden := s.ball.ride == i + 1
		#partial switch b.kind {
		case .Mover:
			// A metal plank, gold-trimmed, top only (dashed underside, like a semi).
			fill_rect(r, p, size, {0.45, 0.42, 0.38, 1})
			fill_rect(r, p, {size.x, max(k * 0.09, 2)}, MOVER_COL)
			for x := k * 0.25; x < size.x - k * 0.1; x += k * 0.6 {
				disc_fill(r, p + {x, size.y * 0.6}, k * 0.05, {0.25, 0.23, 0.2, 1})
			}
			if b.mover.mode == .Ride {
				// An arrow toward where it goes: lit while you're on it.
				d := linalg.normalize0(b.mover.at < 1 ? b.mover.b - b.mover.a : b.mover.a - b.mover.b)
				c := p + size * 0.5 + {0, -k * 0.5}
				col := ridden ? [4]f32{1, 0.9, 0.4, 1} : [4]f32{0.85, 0.7, 0.3, 0.5}
				nv := Vec2{-d.y, d.x}
				tip := c + d * k * 0.25
				thick_line(r, tip, c - d * k * 0.15 + nv * k * 0.2, line * 1.5, col)
				thick_line(r, tip, c - d * k * 0.15 - nv * k * 0.2, line * 1.5, col)
			}
		case .Belt:
			// Dark rubber between two rollers, light chevrons running its way.
			fill_rect(r, p, size, BELT_COL)
			rad := size.y * 0.5
			disc_fill(r, p + {0, rad}, rad, BELT_COL)
			disc_fill(r, p + {size.x, rad}, rad, BELT_COL)
			ring(r, p + {0, rad}, rad * 0.5, {0.5, 0.52, 0.6, 1})
			ring(r, p + {size.x, rad}, rad * 0.5, {0.5, 0.52, 0.6, 1})
			dir := math.sign(b.belt)
			SP :: 0.8
			off := math.mod(t * b.belt, SP)
			if off < 0 do off += SP
			for x := off - SP; x < b.rect.w; x += SP {
				if x < 0.1 || x > b.rect.w - 0.3 do continue
				a := p + {x * k, k * 0.12}
				thick_line(r, a, a + {dir * k * 0.18, k * 0.12}, line, {0.75, 0.78, 0.85, 0.9})
				thick_line(r, a + {dir * k * 0.18, k * 0.12}, a + {0, k * 0.24}, line, {0.75, 0.78, 0.85, 0.9})
			}
		case .Raft:
			// Logs lashed together, seen end-on along the top.
			fill_rect(r, p + {0, size.y * 0.2}, {size.x, size.y * 0.8}, WOOD)
			n := max(int(b.rect.w / 0.6), 2)
			for j in 0 ..< n {
				c := p + {(f32(j) + 0.5) / f32(n) * size.x, size.y * 0.35}
				disc_fill(r, c, size.x / f32(n) * 0.5, {0.62, 0.44, 0.27, 1})
				ring(r, c, size.x / f32(n) * 0.3, {0.42, 0.28, 0.16, 1})
			}
			fill_rect(r, p + {size.x * 0.15, size.y * 0.55}, {k * 0.1, size.y * 0.4}, {0.3, 0.2, 0.12, 1})
			fill_rect(r, p + {size.x * 0.85 - k * 0.1, size.y * 0.55}, {k * 0.1, size.y * 0.4}, {0.3, 0.2, 0.12, 1})
			// Pushed under fast: water sprays up off both ends.
			if b.dip_v > 1 {
				spray := min(b.dip_v / 6, 1)
				for side in ([2]f32{-1, 1}) {
					end := p + {side < 0 ? 0 : size.x, size.y * 0.2}
					for j in 1 ..= 3 {
						f := f32(j) / 3
						d := end + {side * k * (0.15 + 0.35 * f), -k * spray * (0.9 - 0.5 * f) * f * 1.6}
						disc_fill(r, d, k * 0.09 * (1.2 - f * 0.5), {0.7, 0.88, 1, 0.85 * spray})
					}
				}
			}
		}
	}
	for w in s.room.seesaws[:s.room.seesaw_n] {
		tv := Vec2{math.cos(w.angle), math.sin(w.angle)}
		up := Vec2{tv.y, -tv.x}
		mid := w.pivot - up * SEESAW_THICK * 0.5
		// The fulcrum: a stone wedge under the middle, down to the floor.
		foot := floor_below(s, w.pivot + {0, SEESAW_THICK})
		hw := (foot - w.pivot.y) * 0.45
		fill_tri(r, world_to_px(s, w.pivot + {0, SEESAW_THICK * 0.5}), world_to_px(s, {w.pivot.x + hw, foot}), world_to_px(s, {w.pivot.x - hw, foot}), SOLID)
		fill_tri(r, world_to_px(s, w.pivot + {0, SEESAW_THICK * 0.5}), world_to_px(s, {w.pivot.x + hw * 0.25, foot}), world_to_px(s, {w.pivot.x - hw * 0.35, foot}), SOLID_TOP)
		a := world_to_px(s, mid - tv * w.half)
		z := world_to_px(s, mid + tv * w.half)
		thick_line(r, a, z, SEESAW_THICK * k, WOOD)
		thick_line(r, a - up * k * SEESAW_THICK * 0.4, z - up * k * SEESAW_THICK * 0.4, max(k * 0.07, 2), {0.75, 0.55, 0.33, 1})
		disc_fill(r, world_to_px(s, mid), k * 0.1, {0.3, 0.2, 0.12, 1})
	}
}

// The y of the first solid top under p (the room's bottom if none).
floor_below :: proc(s: ^State, p: Vec2) -> f32 {
	y := s.room.lo.y + s.room.size.y
	for rect in s.room.solids[:s.room.solid_n] {
		if p.x < rect.x || p.x > rect.x + rect.w || rect.y < p.y do continue
		y = min(y, rect.y)
	}
	return y
}

fill_tri :: proc(r: ^sdl.Renderer, a, b, c: Vec2, col: [4]f32) {
	fc := sdl.FColor{col.r, col.g, col.b, col.a}
	verts := [3]sdl.Vertex{{position = {a.x, a.y}, color = fc}, {position = {b.x, b.y}, color = fc}, {position = {c.x, c.y}, color = fc}}
	sdl.SetRenderDrawBlendMode(r, {.BLEND})
	sdl.RenderGeometry(r, nil, &verts[0], 3, nil, 0)
}
