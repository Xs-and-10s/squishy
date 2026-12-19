/*
Juice pass 2, part 2: enemy deaths (Mark's list, 2026-12-11).

- Hit particles: a hit throws juice.bits bits off the enemy, the way it was
  hit.
- Fruit pop: a defeated enemy pops like a fruit. juice.pop_bits drops of
  its juice burst out, and its skin is left behind as a corpse (Remains). The
  corpse falls, lands, and flattens. A Spiky's skin keeps its spikes, wilted.
- Corpses (juice.corpses) stay after the enemy comes back, but not after
  Squishy respawns or the room is rebuilt. At most CORPSE_N are kept; the
  oldest makes room. One that falls into a pit is gone.
- Nibbly: frozen by the Shock, it rolls belly-up and floats up
  (juice.fish_float u/s) until it thaws, then rolls back. Every
  juice.bubbles s or so it breathes out a few bubbles, which wiggle side to
  side as they rise and pop at the surface.

All of it is drawing and particles: nothing here touches play (a corpse
collides with the room but nothing collides with it).
*/
package game

import "core:math"
import "core:math/linalg"
import sdl "vendor:sdl3"

CORPSE_N :: 8
BIT_N :: 96

Bit_Kind :: enum u8 {
	Spark,  // a hit's flying bit
	Juice,  // a drop of a popped enemy's juice
	Bubble, // Nibbly's breath
	Dust,   // a skid turn's puff (flair.odin): swells, slows and fades
}

Bit :: struct {
	kind:     Bit_Kind,
	pos, vel: Vec2,
	t, life:  f32, // s since, s it lasts (0 = a free slot)
	size:     f32, // u
	col:      [4]f32,
	seed:     f32, // (a bubble's wiggle phase)
}

Corpse :: struct {
	on:       bool,
	spiked:   bool,
	pos, vel: Vec2,
	facing:   f32,
	flat:     f32, // 0 round (falling) → 1 flattened on the ground
	ground:   bool,
	age:      f32,
}

Remains :: struct {
	bits:        [BIT_N]Bit,
	bit_next:    int,
	corpses:     [CORPSE_N]Corpse,
	corpse_next: int,
}

enemy_color :: proc(e: Enemy) -> [4]f32 {
	if e.flit {
		switch e.tier {
		case .Green: return {0.35, 0.85, 0.3, 1}
		case .Yellow: return {0.98, 0.82, 0.15, 1}
		case .Red: return {0.95, 0.2, 0.35, 1}
		}
	}
	return e.spiked ? [4]f32{0.85, 0.25, 0.3, 1} : [4]f32{0.95, 0.6, 0.2, 1}
}

// A Flit's juice: its colour, brighter.
flit_juice :: proc(t: Flit_Tier) -> [4]f32 {
	switch t {
	case .Yellow: return {1, 0.95, 0.45, 0.9}
	case .Red: return {1, 0.45, 0.55, 0.9}
	case .Green:
	}
	return {0.55, 1, 0.45, 0.9}
}

// The juice inside: brighter and a bit see-through.
juice_color :: proc(spiked: bool) -> [4]f32 {
	return spiked ? [4]f32{1, 0.35, 0.45, 0.9} : [4]f32{1, 0.78, 0.25, 0.9}
}

add_bit :: proc(s: ^State, b: Bit) {
	rm := &s.remains
	rm.bits[rm.bit_next] = b
	rm.bit_next = (rm.bit_next + 1) % BIT_N
}

// A hit (not a defeat): bits fly off the way it was hit.
hit_bits :: proc(s: ^State, e: Enemy, dir: Vec2) {
	jt := &s.tuning.juice
	if !jt.on || jt.bits <= 0 do return
	n := int(jt.bits)
	d := linalg.normalize0(dir)
	if d == {} do d = {0, -1}
	base := math.atan2(d.y, d.x)
	col := enemy_color(e)
	rad := enemy_radius(s, e)
	for i in 0 ..< n {
		a := base + (spark_rand(i * 7 + int(s.tick)) - 0.5) * 1.6
		v := Vec2{math.cos(a), math.sin(a)}
		sp := 5 + 6 * spark_rand(i * 11 + int(s.tick) + 3)
		c := i % 2 == 0 ? [4]f32{1, 1, 1, 1} : col
		add_bit(s, {kind = .Spark, pos = e.pos + v * rad * 0.8, vel = v * sp, life = 0.22 + 0.1 * spark_rand(i + int(s.tick)), size = 0.09, col = c})
	}
}

// A defeat: the fruit pops. Juice bursts out all round (more the way it was
// hit), and the skin is left as a corpse.
enemy_pop :: proc(s: ^State, e: Enemy, dir: Vec2) {
	jt := &s.tuning.juice
	if !jt.on do return
	buzz(s, .Fruit_Pop)
	rad := enemy_radius(s, e)
	juice := e.flit ? flit_juice(e.tier) : juice_color(e.spiked)
	d := linalg.normalize0(dir)
	n := int(jt.pop_bits)
	for i in 0 ..< n {
		a := f32(i) / f32(max(n, 1)) * math.TAU + spark_rand(i * 5 + int(s.tick)) * 0.5
		v := Vec2{math.cos(a), math.sin(a)}
		sp := 4 + 5 * spark_rand(i * 13 + int(s.tick) + 1)
		vel := v * sp + d * 3 + Vec2{0, -4}
		add_bit(s, {kind = .Juice, pos = e.pos + v * rad * 0.6, vel = vel, life = 0.5 + 0.3 * spark_rand(i * 3 + int(s.tick)), size = 0.07 + 0.07 * spark_rand(i + 17), col = juice})
	}
	if !jt.corpses || e.flit do return // (a Flit just bursts: no skin left)
	rm := &s.remains
	rm.corpses[rm.corpse_next] = {on = true, spiked = e.spiked, pos = e.pos, vel = e.vel * 0.6 + Vec2{0, -2}, facing = e.facing}
	rm.corpse_next = (rm.corpse_next + 1) % CORPSE_N
}

// The first juice.zap s of a Shock's freeze: Nibbly is electrocuted
// (it shakes, and flickers to an x-ray of its bones).
fish_zapping :: proc(s: ^State, e: Enemy) -> bool {
	jt := &s.tuning.juice
	return jt.on && e.fish && e.stun > 0 && e.stun > s.tuning.enemy.fish_stun - jt.zap
}

// Nibbly's breath: a few bubbles out of its mouth.
fish_bubbles :: proc(s: ^State, e: Enemy) {
	rad := s.tuning.enemy.radius
	mouth := e.pos + {e.facing * rad * 0.95, rad * 0.1}
	n := 2 + int(spark_rand(int(s.tick)) * 2)
	for i in 0 ..< n {
		add_bit(s, {kind = .Bubble, pos = mouth + {0, -f32(i) * 0.12}, vel = {e.facing * 0.8, -0.6 - 0.25 * f32(i)}, life = 4, size = 0.06 + 0.04 * spark_rand(i + int(s.tick) * 3), col = {0.85, 0.95, 1, 0.75}, seed = spark_rand(i * 9 + int(s.tick)) * math.TAU})
	}
}

// World dt (slows with the Hang Tap and a hit's slow-mo).
remains_tick :: proc(s: ^State, dt: f32) {
	rm := &s.remains
	jt := &s.tuning.juice
	if !jt.on {
		rm^ = {}
		return
	}
	g := s.tuning.ball.gravity
	for &b in rm.bits {
		if b.life <= 0 do continue
		b.t += dt
		if b.t >= b.life {
			b = {}
			continue
		}
		switch b.kind {
		case .Spark:
			b.vel -= b.vel * min(6 * dt, 1)
		case .Juice:
			b.vel.y += g * 0.7 * dt
			if _, wet := water_at(s, b.pos); wet do b.vel -= b.vel * min(5 * dt, 1)
		case .Dust:
			// Kicked out fast, it stops quickly and drifts up a little.
			b.vel -= b.vel * min(7 * dt, 1)
			b.vel.y -= 0.8 * dt
		case .Bubble:
			// Rising, wiggling side to side; it pops out of the water.
			b.vel.x -= b.vel.x * min(3 * dt, 1)
			b.vel.y += (-1.3 - b.vel.y) * min(2 * dt, 1)
			b.pos.x += math.cos(b.t * 5 + b.seed) * 0.6 * dt // (about ±0.12 u)
			if _, wet := water_at(s, b.pos); !wet {
				b = {}
				continue
			}
		}
		b.pos += b.vel * dt
	}

	// Corpses: they fall and land; on the ground they flatten.
	rad := s.tuning.enemy.radius
	for &c in rm.corpses {
		if !c.on do continue
		c.age += dt
		_, wet := water_at(s, c.pos)
		c.vel.y += g * (wet ? 0.15 : 1) * dt
		if wet do c.vel -= c.vel * min(3 * dt, 1)
		if c.ground do c.vel.x -= c.vel.x * min(10 * dt, 1)
		c.pos += c.vel * dt
		contacts: [MAX_CONTACTS]Contact
		n := collide_circle(s, &c.pos, &c.vel, rad * 0.6, contacts[:], 0, 6)
		c.ground = false
		for k in contacts[:n] do if k.normal.y < -0.6 do c.ground = true
		if c.ground do c.flat = min(c.flat + dt / max(jt.corpse_flat, 0.01), 1)
		if c.pos.y > s.room.lo.y + s.room.size.y + 4 do c = {} // (into a pit)
	}

	// Nibbly breathes.
	if jt.bubbles > 0 {
		every := jt.bubbles
		for &e, i in s.enemies {
			if !e.alive || !e.fish || e.stun > 0 do continue
			// Each fish on its own beat (staggered by its index).
			t0 := f32(s.world_time) + f32(i) * 0.83
			if int(t0 / every) != int((t0 - dt) / every) do fish_bubbles(s, e)
		}
	}
}

// Drawing ---------------------------------------------------------------------

draw_corpses :: proc(r: ^sdl.Renderer, s: ^State) {
	if !s.tuning.juice.on do return
	k := px_per_u(s)
	rad := s.tuning.enemy.radius * k
	for c in s.remains.corpses {
		if !c.on do continue
		// A flattened skin: wide and low, sitting on the ground; a little
		// overshoot as it splats flat.
		f := c.flat
		over := f < 1 ? math.sin(f * math.PI) * 0.15 : 0
		w := rad * (0.8 + 0.6 * f + over)
		h := rad * (0.75 - 0.4 * f)
		base := world_to_px(s, c.pos) + {0, rad * 0.6 * f} // (its bottom stays on the floor)
		p := base + {0, -h * 0.4 * f}
		skin := c.spiked ? [4]f32{0.55, 0.2, 0.24, 1} : [4]f32{0.7, 0.45, 0.18, 1}
		if c.spiked {
			// Its spikes, wilted: short and drooping out to the sides.
			for i in 0 ..< 6 {
				a := (f32(i) / 5 - 0.5) * math.PI * 0.9 - math.PI * 0.5
				d := Vec2{math.cos(a) * w, math.sin(a) * h}
				dn := linalg.normalize0(d)
				tip := p + d + (dn * 0.5 + {0, 0.4}) * rad * 0.35
				thick_line(r, p + d * 0.85, tip, max(rad * 0.12, thin_line(s)), {0.45, 0.16, 0.2, 1})
			}
		}
		soft_ellipse(r, p, {w, 0}, {0, h}, skin, skin)
		// A wrinkle along it, and x eyes.
		thick_line(r, p + {-w * 0.55, h * 0.15}, p + {w * 0.55, h * 0.15}, thin_line(s), {skin.r * 0.7, skin.g * 0.7, skin.b * 0.7, 1})
		ex := p + {c.facing * w * 0.35, -h * 0.25}
		e := max(rad * 0.12, thin_line(s))
		dark := [4]f32{0.1, 0.06, 0.05, 1}
		thick_line(r, ex - {e, e}, ex + {e, e}, thin_line(s), dark)
		thick_line(r, ex + {-e, e}, ex + {e, -e}, thin_line(s), dark)
	}
}

// front: only the skid's dust, which is drawn over Squishy (it bursts out
// at his foot, where he'd hide it).
draw_bits :: proc(r: ^sdl.Renderer, s: ^State, front := false) {
	if !s.tuning.juice.on do return
	k := px_per_u(s)
	for b in s.remains.bits {
		if b.life <= 0 || (b.kind == .Dust) != front do continue
		f := 1 - b.t / b.life
		p := world_to_px(s, b.pos)
		size := max(b.size * k, s.pixel.block * 0.5)
		switch b.kind {
		case .Spark:
			col := b.col
			col.a *= f
			// A short streak along its flight.
			thick_line(r, p, p - b.vel * 0.025 * k, max(size, thin_line(s)), col)
		case .Juice:
			col := b.col
			col.a *= min(f * 2, 1)
			disc_fill(r, p, size, col)
		case .Dust:
			// A soft puff: it swells fast, then thins out.
			k := b.t / b.life
			rad := size * (0.6 + 1.1 * ease_out(k))
			col := b.col
			col.a *= (1 - k) * (1 - k)
			edge := col
			edge.a *= 0.35
			soft_ellipse(r, p, {rad, 0}, {0, rad * 0.85}, col, edge)
		case .Bubble:
			col := b.col
			col.a *= min(f * 4, 1)
			ring(r, p, max(size, s.pixel.block), col)
			disc_fill(r, p + {-size * 0.3, -size * 0.3}, max(size * 0.3, s.pixel.block * 0.5), {1, 1, 1, col.a})
		}
	}
}
