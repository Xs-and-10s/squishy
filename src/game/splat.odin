package game

import "core:math"
import "core:math/linalg"

import sdl "vendor:sdl3"

/*
The splat (juice pass 2). The last hit bursts Squishy into goo:

1. Burst (health.splat_slow s of slow motion, then easing back to full
   speed): drops of every size fly out. Each one that hits a floor, wall or
   ceiling sticks there and flattens into a splotch. Splotches on a wall run
   slowly down it; ones on a ceiling hang, then a drip lets go and falls.
2. Fly back (after health.splat_time): the drops peel off and fly to the
   checkpoint in a swarm along arcs, each a little after the last, and the
   camera goes with them. If the checkpoint is farther than health.fly_far
   the screen fades instead, and the drops gather from all round the
   checkpoint.
3. Reform: they pull together into Squishy, who pops back up to size (a
   wobble) with Hang Tap ready.
*/

SPLAT_DROPS :: 22

Drop_State :: enum u8 {
	Flying,
	Stuck,
	Dripping, // fell from a ceiling splotch
}

Drop :: struct {
	pos, vel: Vec2,
	r:        f32,
	state:    Drop_State,
	normal:   Vec2, // Stuck: the surface's, toward the drop
	t:        f32,  // Stuck: s stuck (world time); its splash grows, then it runs or drips
	drip:     f32,  // Stuck on a ceiling: s until a drip lets go
	from:     Vec2, // where it left for the checkpoint
}

// The last hit: goo everywhere.
splat :: proc(s: ^State) {
	b := &s.ball
	l := &s.life
	l.dying, l.dead_t = true, 0
	if s.level.on {
		s.run.splats += 1
		if i := chunk_at(s, s.ball.pos.x); i >= 0 && s.run.spot_splats[i] < 255 do s.run.spot_splats[i] += 1
	}
	l.fly_from = s.camera
	rad := s.tuning.ball.radius
	for &d, i in l.drops {
		fi := f32(i)
		a := fi / SPLAT_DROPS * math.TAU + 0.35 * math.sin(fi * 7.1)
		speed := 7 + 6 * (0.5 + 0.5 * math.sin(fi * 3.7))
		// A few big ones, more small ones.
		size := 0.5 + 0.5 * math.sin(fi * 5.3 + 1)
		d = {}
		d.pos = b.pos + Vec2{math.cos(a), math.sin(a)} * rad * 0.4
		d.vel = Vec2{math.cos(a), math.sin(a) - 0.45} * speed * (1.2 - size * 0.4) + b.vel * 0.35
		d.r = rad * (0.2 + 0.34 * size * size)
		d.drip = 0.3 + 0.5 * (0.5 + 0.5 * math.sin(fi * 2.3))
	}
	b.vel, b.burst_t, b.hang_t = {}, 0, 0
	buzz(s, .Splat)
	note_input(s, "hurt: SPLAT")
}

// How fast the world runs during the splat: slow motion at first, easing
// back to full speed (so the goo can land and run).
splat_scale :: proc(s: ^State) -> f32 {
	ht := &s.tuning.health
	t := s.life.dead_t
	if t < ht.splat_slow do return ht.splat_scale
	k := clamp((t - ht.splat_slow) / 0.3, 0, 1)
	return ht.splat_scale + (1 - ht.splat_scale) * k
}

// How long the fly back takes for this distance (u).
fly_time :: proc(s: ^State, dist: f32) -> f32 {
	ht := &s.tuning.health
	return clamp(dist / max(ht.fly_speed, 1), ht.fly_min, ht.fly_max)
}

// The splat, each (real-time) tick while dying.
splat_tick :: proc(s: ^State, dt: f32) {
	ht := &s.tuning.health
	l := &s.life
	l.dead_t += dt
	target := respawn_point(s)
	if l.dead_t < ht.splat_time {
		wdt := dt * splat_scale(s)
		for &d in l.drops do drop_tick(s, &d, wdt)
		return
	}
	// The fly back.
	if !l.flying {
		l.flying = true
		l.fly_t = 0
		l.far = linalg.length(target - s.ball.pos) > ht.fly_far
		for &d, i in l.drops {
			d.from = d.pos
			if l.far {
				// Gathering from all round the checkpoint (after the fade).
				a := f32(i) / SPLAT_DROPS * math.TAU
				d.from = target + Vec2{math.cos(a), math.sin(a) * 0.6} * (3 + 1.5 * math.sin(f32(i) * 1.9))
			}
		}
		l.fly_len = l.far ? ht.fly_min : fly_time(s, linalg.length(target - s.ball.pos))
	}
	l.fly_t += dt
	wait := l.far ? ht.fade_time : 0 // (the fade out first)
	u := clamp((l.fly_t - wait) / l.fly_len, 0, 1)
	// The camera goes with the swarm (or cuts, behind the fade).
	if l.far {
		if l.fly_t >= wait do s.camera = target
	} else {
		s.camera = l.fly_from + (target - l.fly_from) * ease_in_out(u)
	}
	stagger := ht.fly_stagger
	for &d, i in l.drops {
		// Each a little after the last; all arrive by the end.
		start := stagger * f32(i) / SPLAT_DROPS
		k := ease_in_out(clamp((u - start) / max(1 - stagger, 0.01), 0, 1))
		// An arc: up over the way, a little to one side per drop.
		mid := (d.from + target) * 0.5 + Vec2{math.sin(f32(i) * 2.7) * 1.2, -1.5 - 0.15 * linalg.length(target - d.from)}
		p0 := d.from + (mid - d.from) * k
		p1 := mid + (target - mid) * k
		prev := d.pos
		d.pos = p0 + (p1 - p0) * k
		d.vel = (d.pos - prev) / max(dt, 1e-4)
		d.state = .Flying
	}
	if l.fly_t >= wait + l.fly_len {
		respawn(s)
		// Pops back up to size, with a wobble.
		s.life.shrink, s.life.shrink_v = 0.55, 0
		look_impact(&s.look, {0, -1}, 14, s.tuning.look)
		buzz(s, .Checkpoint)
	}
}

// One drop, world time: flying (gravity, sticks to what it hits), stuck
// (its splash spreads; on a wall it runs down, on a ceiling it drips).
drop_tick :: proc(s: ^State, d: ^Drop, dt: f32) {
	g := s.tuning.ball.gravity
	switch d.state {
	case .Flying, .Dripping:
		d.vel.y += g * 0.7 * dt
		if _, wet := water_at(s, d.pos); wet do d.vel *= max(1 - 4 * dt, 0) // slowed in water
		d.pos += d.vel * dt
		if q, n, ok := drop_hits(s, d.pos, d.r * 0.6); ok {
			d.state, d.normal, d.t = .Stuck, n, 0
			d.pos = q + n * d.r * 0.35
			d.vel = {}
		}
	case .Stuck:
		d.t += dt
		if d.normal.y > 0.6 {
			// On a ceiling: hangs, then a drip lets go.
			if d.t > d.drip && d.r > s.tuning.ball.radius * 0.14 {
				d.state = .Dripping
				d.vel = {0, 1}
				d.r *= 0.8
				d.pos += d.normal * d.r
			}
		} else if abs(d.normal.x) > 0.6 {
			// On a wall: runs down slowly, until it's off the wall.
			d.pos.y += s.tuning.health.drip_speed * dt
			if _, _, ok := drop_hits(s, d.pos - d.normal * d.r * 0.5, d.r * 0.5); !ok {
				d.state = .Flying
				d.vel = {0, 0.5}
			}
		}
	}
}

// What a drop at p (radius r) has hit: the closest point and the surface's
// normal toward the drop. Solid blocks and floors count; top-only ones only
// from above.
drop_hits :: proc(s: ^State, p: Vec2, r: f32) -> (q, n: Vec2, ok: bool) {
	for rect, i in s.room.live[:s.room.live_n] {
		block := s.room.live_block[i]
		if top_only(s, block) && p.y > rect.y do continue
		c := closest_point(rect, p)
		d := p - c
		dist := linalg.length(d)
		if dist >= r do continue
		if dist < 1e-4 do return {p.x, rect.y}, {0, -1}, true
		return c, d / dist, true
	}
	for rect in s.room.semis[:s.room.semi_n] {
		if p.y > rect.y do continue
		c := closest_point(rect, p)
		if linalg.length(p - c) < r do return c, {0, -1}, true
	}
	return {}, {}, false
}

ease_in_out :: proc(k: f32) -> f32 {
	return k * k * (3 - 2 * k)
}

draw_splat :: proc(r: ^sdl.Renderer, s: ^State) {
	if !s.life.dying do return
	ppu := px_per_u(s)
	lt := &s.tuning.look
	core, rim := lt.color_core, lt.color_rim
	for d in s.life.drops {
		p := world_to_px(s, d.pos)
		rad := d.r * ppu
		ax, ay: Vec2
		switch d.state {
		case .Stuck:
			// A splotch, spread along the surface (it splashes out, then settles).
			tv := Vec2{-d.normal.y, d.normal.x}
			spread := 1.5 + 0.4 * math.exp(-d.t * 6)
			ax = tv * rad * spread
			ay = d.normal * rad * 0.55
		case .Flying, .Dripping:
			// Stretched along its flight.
			sp := linalg.length(d.vel)
			dir := sp > 0.01 ? d.vel / sp : Vec2{1, 0}
			st := 1 + min(sp / 25, 0.8)
			ax = dir * rad * st
			ay = Vec2{-dir.y, dir.x} * rad / math.sqrt(st)
		}
		soft_ellipse(r, p, ax, ay, {core.r, core.g, core.b, 0.85}, {rim.r, rim.g, rim.b, 0.7})
	}
}
